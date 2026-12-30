import CTinyASR
import Foundation

/// Runs TinyASR in process. Each dictation is recognized in one language,
/// which the bundled language detector picks from the model's languages.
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
            guard let pack = TinyASRPack.find(modelID: modelID) else {
                throw TinyASRError.unknownModel(modelID)
            }
            let stateHandler = self.stateHandler
            try await store.install(pack.files) { progress in
                stateHandler?(.downloading(progress: progress))
            }
            stateHandler?(.downloaded)
            stateHandler?(.loading)
            recognizer = try await TinyASRRecognizer.load(
                recognizer: store.url(for: pack.recognizer),
                voiceDetector: store.url(for: TinyASRPack.voiceDetector),
                languageDetector: store.url(for: TinyASRPack.languageDetector)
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

/// Owns the C models. Every call after loading runs on one serial queue.
final class TinyASRRecognizer: @unchecked Sendable {
    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private static let errorCapacity = 512

    private let queue = DispatchQueue(label: "com.dpaluy.syrinx.tinyasr", qos: .userInitiated)
    private let models: OpaquePointer
    private let languageDetector: OpaquePointer
    private let languages: String

    private init(models: OpaquePointer, languageDetector: OpaquePointer) {
        self.models = models
        self.languageDetector = languageDetector
        self.languages = (0..<tinyasr_lang_count(models))
            .compactMap { tinyasr_lang(models, $0).map { String(cString: $0) } }
            .joined(separator: ",")
        let threads = Self.performanceCoreCount()
        tinyasr_set_threads(models, threads)
        tinylid_set_threads(languageDetector, threads)
    }

    deinit {
        tinyasr_free(models)
        tinylid_free(languageDetector)
    }

    static func load(
        recognizer: URL,
        voiceDetector: URL,
        languageDetector: URL
    ) async throws -> TinyASRRecognizer {
        try await Task.detached(priority: .userInitiated) {
            let voiceData = try Data(contentsOf: voiceDetector)
            let languageData = try Data(contentsOf: languageDetector)
            let detector = languageData.withUnsafeBytes {
                tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count)
            }
            guard let detector else {
                throw TinyASRError.loadFailed("invalid language detector")
            }
            let voiceStatus = voiceData.withUnsafeBytes {
                tinylid_set_vad(detector, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
            }
            guard voiceStatus == 0 else {
                tinylid_free(detector)
                throw TinyASRError.loadFailed("invalid voice detector")
            }
            var message = [CChar](repeating: 0, count: errorCapacity)
            guard let models = tinyasr_load_file(
                recognizer.path, voiceDetector.path, &message, message.count
            ) else {
                tinylid_free(detector)
                throw TinyASRError.loadFailed(String(cString: message))
            }
            return TinyASRRecognizer(models: models, languageDetector: detector)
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
        var language = [CChar](repeating: 0, count: 32)
        let detected = tinylid_detect(
            languageDetector, audio, audio.count, languages, &language, language.count, nil
        )
        guard detected >= 0 else {
            throw TinyASRError.recognitionFailed("language detection failed")
        }
        // Zero means that the recording contains no speech.
        guard detected == 1 else { return "" }

        var message = [CChar](repeating: 0, count: Self.errorCapacity)
        guard let file = tinyasr_file_new(models, language, 0, &message, message.count) else {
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
