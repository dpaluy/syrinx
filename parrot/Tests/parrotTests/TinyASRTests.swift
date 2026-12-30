import AVFoundation
import XCTest
@testable import SyrinxClient

final class TinyASRTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testStoreInstallsOnceAndReplacesDamagedFiles() async throws {
        let contents = Data("model contents".utf8)
        let (file, compressed) = try makeFile(contents)
        let fetches = FetchCounter()
        let store = TinyASRModelStore(directory: directory.appendingPathComponent("models")) { _, _ in
            await fetches.increment()
            return compressed
        }

        try await store.install([file]) { _ in }
        try await store.install([file]) { _ in }
        let intactFetches = await fetches.count
        XCTAssertEqual(intactFetches, 1)

        try Data("model c0ntents".utf8).write(to: store.url(for: file))
        try await store.install([file]) { _ in }
        let repairedFetches = await fetches.count
        XCTAssertEqual(repairedFetches, 2)
        XCTAssertEqual(try Data(contentsOf: store.url(for: file)), contents)
    }

    func testStoreRejectsTruncatedDownload() async throws {
        let (file, compressed) = try makeFile(Data("model contents".utf8))
        let store = TinyASRModelStore(directory: directory.appendingPathComponent("models")) { _, _ in
            compressed.dropLast()
        }

        do {
            try await store.install([file]) { _ in }
            XCTFail("Expected an integrity failure")
        } catch TinyASRError.checksumMismatch(let name) {
            XCTAssertEqual(name, file.name)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(for: file).path))
    }

    /// Downloads both real packs and recognizes speech from macOS system voices.
    func testRealModelsRecognizeSpeech() async throws {
        guard ProcessInfo.processInfo.environment["SYRINX_TINYASR_REAL_MODELS"] == "1" else {
            throw XCTSkip("Set SYRINX_TINYASR_REAL_MODELS=1 to download and run the real models")
        }
        let store = TinyASRModelStore(directory: directory.appendingPathComponent("models"))
        let english = try speech("The train leaves the station at seven in the morning.", voice: "Samantha")
        // Process decomposes accents in arguments, so `say` cannot find voices such as Mónica.
        let spanish = try speech("Mañana vamos a la biblioteca con mi hermana.", voice: "Paulina")

        for pack in TinyASRPack.all {
            let model = try XCTUnwrap(ModelRegistry.find(pack.modelID))
            let transcriber = TinyASRTranscriber(model: model, store: store)
            try await transcriber.prepare()

            let text = try await transcriber.transcribe(english)
            print("\(pack.modelID): \(text)")
            XCTAssertTrue(text.lowercased().contains("train leaves the station"), text)

            let silence = try await transcriber.transcribe([Float](repeating: 0, count: 16_000))
            XCTAssertEqual(silence, "")

            if model.languages.contains("es") {
                let text = try await transcriber.transcribe(spanish)
                print("\(pack.modelID): \(text)")
                XCTAssertTrue(text.lowercased().contains("biblioteca"), text)
            }
        }
    }

    private func makeFile(_ contents: Data) throws -> (TinyASRFile, Data) {
        let source = directory.appendingPathComponent("model.bin")
        try contents.write(to: source)
        try run("/usr/bin/gzip", ["-k", source.path])
        let compressed = try Data(contentsOf: source.appendingPathExtension("gz"))
        return (
            TinyASRFile(
                name: "model.bin",
                compressedSize: compressed.count,
                compressedSHA256: TinyASRModelStore.sha256(compressed),
                size: contents.count,
                sha256: TinyASRModelStore.sha256(contents)
            ),
            compressed
        )
    }

    private func speech(_ text: String, voice: String) throws -> [Float] {
        let url = directory.appendingPathComponent("\(voice).wav")
        try run("/usr/bin/say", ["-v", voice, "-o", url.path, "--data-format=LEF32@16000", text])
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(file.length)
        ))
        try file.read(into: buffer)
        let samples = try XCTUnwrap(buffer.floatChannelData)[0]
        return Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
    }

    private func run(_ executable: String, _ arguments: [String]) throws {
        let process = try Process.run(URL(fileURLWithPath: executable), arguments: arguments)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, executable)
    }
}

private actor FetchCounter {
    private(set) var count = 0
    func increment() { count += 1 }
}
