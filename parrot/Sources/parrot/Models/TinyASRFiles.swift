import Foundation

/// One gzip file from the pinned TinyASR model revision.
struct TinyASRFile: Equatable, Sendable {
    let name: String
    let compressedSize: Int
    let compressedSHA256: String
    let size: Int
    let sha256: String

    var url: URL {
        URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(TinyASRFiles.revision)/models/\(name).gz")!
    }
}

/// The files behind the TinyASR English model.
enum TinyASRFiles {
    static let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

    /// Upstream has no English-only recognizer. Syrinx always runs this one in English.
    static let recognizer = TinyASRFile(
        name: "en-es-it-pt.tzf",
        compressedSize: 32_201_841,
        compressedSHA256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20",
        size: 36_923_569,
        sha256: "93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3"
    )
    static let voiceDetector = TinyASRFile(
        name: "silero_vad.onnx",
        compressedSize: 1_936_861,
        compressedSHA256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
        size: 2_204_103,
        sha256: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31"
    )

    static let all = [recognizer, voiceDetector]
}
