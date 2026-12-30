import CTinyASR
import Foundation

/// Runs TinyASR in process. Every dictation is recognized as English.
actor TinyASRTranscriber: Transcriber {
    let modelID: String
    private let store: TinyASRModelStore
    private let stateHandler: (@Sendable (ModelLifecycleState) -> Void)?
    private var recognizer: TinyASRRecognizer?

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
        if recognizer != nil { return }
        stateHandler?(.checking)
        do {
            let stateHandler = self.stateHandler
            try await store.install(TinyASRFiles.all) { progress in
                stateHandler?(.downloading(progress: progress))
            }
            stateHandler?(.downloaded)
            stateHandler?(.loading)
            recognizer = try await TinyASRRecognizer.load(
                recognizer: store.url(for: TinyASRFiles.recognizer),
                voiceDetector: store.url(for: TinyASRFiles.voiceDetector)
            )
            stateHandler?(.ready)
        } catch {
            stateHandler?(.failed(String(describing: error)))
            throw error
        }
    }

    func transcribe(_ audio: [Float]) async throws -> String {
        if recognizer == nil { try await prepare() }
        guard let recognizer else { throw TranscriberError.notLoaded }
        return try await recognizer.transcribe(audio)
    }
}

/// Owns the C model. Every call after loading runs on one serial queue.
final class TinyASRRecognizer: @unchecked Sendable {
    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private static let errorCapacity = 512

    private let queue = DispatchQueue(label: "com.dpaluy.syrinx.tinyasr", qos: .userInitiated)
    private let models: OpaquePointer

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

    func transcribe(_ audio: [Float]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.recognize(audio) })
            }
        }
    }

    private func recognize(_ audio: [Float]) throws -> String {
        var message = [CChar](repeating: 0, count: Self.errorCapacity)
        guard let file = tinyasr_file_new(models, "en", 0, &message, message.count) else {
            throw TinyASRError.recognitionFailed(String(cString: message))
        }
        defer { tinyasr_file_free(file) }
        tinyasr_file_push(file, audio, audio.count)
        tinyasr_file_finish(file)

        var text = ""
        while let json = tinyasr_file_next(file) {
            let words = try JSONDecoder().decode([Word].self, from: Data(String(cString: json).utf8))
            for word in words {
                if !text.isEmpty, word.join != true { text += " " }
                text += word.text
            }
        }
        return TextOutputPolicy.sanitize(text)
    }

    private static func performanceCoreCount() -> UInt32 {
        var count: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0)
        return UInt32(max(1, count))
    }
}
