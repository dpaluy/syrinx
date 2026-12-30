import CryptoKit
import Foundation

enum TinyASRError: Error, LocalizedError, CustomStringConvertible {
    case downloadFailed(String)
    case checksumMismatch(String)
    case loadFailed(String)
    case recognitionFailed(String)

    var description: String {
        switch self {
        case .downloadFailed(let reason): return "Download failed: \(reason)"
        case .checksumMismatch(let name): return "\(name) failed its integrity check"
        case .loadFailed(let reason): return "Could not load the model: \(reason)"
        case .recognitionFailed(let reason): return "Recognition failed: \(reason)"
        }
    }

    var errorDescription: String? { description }
}

/// Downloads, verifies, and unpacks TinyASR model files.
struct TinyASRModelStore: Sendable {
    /// Fetches a URL into memory and reports the completed fraction.
    typealias Fetch = @Sendable (URL, @escaping @Sendable (Double) -> Void) async throws -> Data

    let directory: URL
    private let fetch: Fetch

    init(directory: URL? = nil, fetch: @escaping Fetch = { try await Self.download($0, progress: $1) }) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Syrinx/TinyASR/\(TinyASRFiles.revision)", isDirectory: true)
        self.fetch = fetch
    }

    func url(for file: TinyASRFile) -> URL {
        directory.appendingPathComponent(file.name)
    }

    /// Installs every missing or damaged file. Intact files are not downloaded again.
    func install(
        _ files: [TinyASRFile],
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let missing = files.filter { !isInstalled($0) }
        guard !missing.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let total = Double(missing.reduce(0) { $0 + $1.compressedSize })
        var completed = 0.0
        progress(0)
        for file in missing {
            let start = completed
            let compressed = try await fetch(file.url) { fraction in
                progress((start + fraction * Double(file.compressedSize)) / total)
            }
            try Self.unpack(compressed, as: file).write(to: url(for: file), options: .atomic)
            completed += Double(file.compressedSize)
        }
    }

    private func isInstalled(_ file: TinyASRFile) -> Bool {
        guard let data = try? Data(contentsOf: url(for: file), options: .mappedIfSafe) else {
            return false
        }
        return data.count == file.size && Self.sha256(data) == file.sha256
    }

    static func unpack(_ compressed: Data, as file: TinyASRFile) throws -> Data {
        guard compressed.count == file.compressedSize,
              sha256(compressed) == file.compressedSHA256
        else { throw TinyASRError.checksumMismatch(file.name) }
        // The digest covers the gzip header, so its layout is known: ten fixed
        // bytes, then a NUL-terminated file name when the FNAME flag is set.
        // An 8-byte trailer follows the deflate data.
        var body = compressed.dropFirst(10)
        if compressed[compressed.startIndex + 3] & 0x08 != 0 {
            body = body.drop { $0 != 0 }.dropFirst()
        }
        let deflated = Data(body.dropLast(8))
        let data = try (deflated as NSData).decompressed(using: .zlib) as Data
        guard data.count == file.size, sha256(data) == file.sha256 else {
            throw TinyASRError.checksumMismatch(file.name)
        }
        return data
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func download(
        _ url: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Data {
        let relay = ProgressRelay(progress)
        return try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: url) { file, response, error in
                relay.finish()
                do {
                    if let error { throw error }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200, let file else {
                        throw TinyASRError.downloadFailed("HTTP \(status)")
                    }
                    continuation.resume(returning: try Data(contentsOf: file))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            relay.observe(task.progress)
            task.resume()
        }
    }
}

/// Forwards download progress until the download ends. A later update would
/// overwrite the ready or failed state that follows it.
private final class ProgressRelay: @unchecked Sendable {
    private let lock = NSLock()
    private let report: @Sendable (Double) -> Void
    private var observation: NSKeyValueObservation?
    private var finished = false

    init(_ report: @escaping @Sendable (Double) -> Void) {
        self.report = report
    }

    func observe(_ progress: Progress) {
        observation = progress.observe(\.fractionCompleted) { [weak self] value, _ in
            self?.forward(value.fractionCompleted)
        }
    }

    func finish() {
        lock.withLock { finished = true }
        observation?.invalidate()
    }

    private func forward(_ fraction: Double) {
        lock.withLock {
            if !finished { report(fraction) }
        }
    }
}
