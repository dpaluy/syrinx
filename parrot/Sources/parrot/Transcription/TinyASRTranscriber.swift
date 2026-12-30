import CTinyASR
import Foundation
import os

/// Runs TinyASR in process. Every dictation is recognized as English.
actor TinyASRTranscriber: Transcriber {
    let modelID: String
    private let store: TinyASRModelStore
    private let stateHandler: (@Sendable (ModelLifecycleState) -> Void)?
    /// Locked rather than isolated so a recording can start without waiting.
    private let recognizer = OSAllocatedUnfairLock<TinyASRRecognizer?>(initialState: nil)

    init(
        model: TranscriptionModel,
        store: TinyASRModelStore = TinyASRModelStore(),
        onStateChange: (@Sendable (ModelLifecycleState) -> Void)? = nil
    ) {
        self.modelID = model.id
        self.store = store
        self.stateHandler = onStateChange
    }

    func prepare() async throws {
        if recognizer.withLock({ $0 }) != nil { return }
        stateHandler?(.checking)
        do {
            let stateHandler = self.stateHandler
            try await store.install(TinyASRFiles.all) { progress in
                stateHandler?(.downloading(progress: progress))
            }
            stateHandler?(.downloaded)
            stateHandler?(.loading)
            let loaded = try await TinyASRRecognizer.load(
                recognizer: store.url(for: TinyASRFiles.recognizer),
                voiceDetector: store.url(for: TinyASRFiles.voiceDetector)
            )
            recognizer.withLock { $0 = loaded }
            stateHandler?(.ready)
        } catch {
            stateHandler?(.failed(String(describing: error)))
            throw error
        }
    }

    func transcribe(_ audio: [Float]) async throws -> String {
        try await prepare()
        guard let live = startLive() else { throw TranscriberError.notLoaded }
        return try await live.finish(audio)
    }

    nonisolated func startLive() -> (any LiveTranscription)? {
        recognizer.withLock { $0 }.map(TinyASRLiveTranscription.init)
    }
}

/// Owns the C model. Every call after loading runs on one serial queue.
final class TinyASRRecognizer: @unchecked Sendable {
    fileprivate static let errorCapacity = 512

    fileprivate let queue = DispatchQueue(label: "com.dpaluy.syrinx.tinyasr", qos: .userInitiated)
    fileprivate let models: OpaquePointer

    private init(models: OpaquePointer) {
        self.models = models
        tinyasr_set_threads(models, Self.performanceCoreCount())
    }

    deinit {
        tinyasr_free(models)
    }

    static func load(recognizer: URL, voiceDetector: URL) async throws -> TinyASRRecognizer {
        try await Task.detached(priority: .userInitiated) {
            var message = [CChar](repeating: 0, count: errorCapacity)
            guard let models = tinyasr_load_file(
                recognizer.path, voiceDetector.path, &message, message.count
            ) else {
                throw TinyASRError.loadFailed(String(cString: message))
            }
            return TinyASRRecognizer(models: models)
        }.value
    }

    private static func performanceCoreCount() -> UInt32 {
        var count: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0)
        return UInt32(max(1, count))
    }
}

/// Feeds one recording to TinyASR, which decodes each sentence as it ends.
final class TinyASRLiveTranscription: LiveTranscription, @unchecked Sendable {
    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private struct Intake {
        var pushedCount = 0
        var closed = false
        var cancelled = false
    }

    private let recognizer: TinyASRRecognizer
    private let intake = OSAllocatedUnfairLock(initialState: Intake())
    // Used only on the recognizer's queue.
    private var file: OpaquePointer?
    private var text = ""
    private var failure: Error?

    init(recognizer: TinyASRRecognizer) {
        self.recognizer = recognizer
    }

    /// Queued work retains this object, so none is left when it is freed.
    deinit {
        tinyasr_file_free(file)
    }

    func push(_ samples: [Float]) {
        // Queued under the lock so chunks keep their order.
        intake.withLock { state in
            guard !state.closed else { return }
            state.pushedCount += samples.count
            recognizer.queue.async { self.recognize(samples) }
        }
    }

    func finish(_ recording: [Float]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            intake.withLock { state in
                state.closed = true
                let rest = Array(recording.dropFirst(state.pushedCount))
                recognizer.queue.async {
                    self.recognize(rest, isLast: true)
                    continuation.resume(with: Result {
                        if let failure = self.failure { throw failure }
                        return TextOutputPolicy.sanitize(self.text)
                    })
                }
            }
        }
    }

    func cancel() {
        intake.withLock { state in
            state.closed = true
            state.cancelled = true
        }
    }

    private func recognize(_ samples: [Float], isLast: Bool = false) {
        guard failure == nil, !intake.withLock({ $0.cancelled }) else { return }
        do {
            let file = try openFile()
            tinyasr_file_push(file, samples, samples.count)
            if isLast { tinyasr_file_finish(file) }
            while let json = tinyasr_file_next(file) {
                let words = try JSONDecoder().decode([Word].self, from: Data(String(cString: json).utf8))
                for word in words {
                    if !text.isEmpty, word.join != true { text += " " }
                    text += word.text
                }
            }
        } catch {
            failure = error
        }
    }

    private func openFile() throws -> OpaquePointer {
        if let file { return file }
        var message = [CChar](repeating: 0, count: TinyASRRecognizer.errorCapacity)
        guard let opened = tinyasr_file_new(recognizer.models, "en", 0, &message, message.count) else {
            throw TinyASRError.recognitionFailed(String(cString: message))
        }
        file = opened
        return opened
    }
}
