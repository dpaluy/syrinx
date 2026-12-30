import Foundation

/// One gzip file from the pinned TinyASR model revision.
struct TinyASRFile: Equatable, Sendable {
    let name: String
    let compressedSize: Int
    let compressedSHA256: String
    let size: Int
    let sha256: String

    var url: URL {
        URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(TinyASRPack.revision)/models/\(name).gz")!
    }
}

/// The files behind one selectable TinyASR model.
struct TinyASRPack: Sendable {
    static let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"

    let modelID: String
    let recognizer: TinyASRFile

    var files: [TinyASRFile] { [recognizer, Self.voiceDetector, Self.languageDetector] }

    static let voiceDetector = TinyASRFile(
        name: "silero_vad.onnx",
        compressedSize: 1_936_861,
        compressedSHA256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
        size: 2_204_103,
        sha256: "f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31"
    )
    static let languageDetector = TinyASRFile(
        name: "tinylid.bin",
        compressedSize: 3_877_996,
        compressedSHA256: "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876",
        size: 4_443_098,
        sha256: "fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc"
    )

    static let all: [TinyASRPack] = [
        TinyASRPack(
            modelID: "tinyasr-en-es-it-pt",
            recognizer: TinyASRFile(
                name: "en-es-it-pt.tzf",
                compressedSize: 32_201_841,
                compressedSHA256: "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20",
                size: 36_923_569,
                sha256: "93d31b5893148bc52012611ad0075fd84d1b51eee5b32bac8fca39fa1c8afdf3"
            )
        ),
        TinyASRPack(
            modelID: "tinyasr-en-ru-uk",
            recognizer: TinyASRFile(
                name: "en-ru-uk.tzf",
                compressedSize: 33_400_935,
                compressedSHA256: "5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53",
                size: 38_257_705,
                sha256: "78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69"
            )
        ),
    ]

    static func find(modelID: String) -> TinyASRPack? {
        all.first { $0.modelID == modelID }
    }
}
