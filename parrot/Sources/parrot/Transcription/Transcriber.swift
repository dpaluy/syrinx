import Foundation

public protocol Transcriber: Sendable {
    var modelID: String { get }
    func prepare() async throws
    func transcribe(_ audio: [Float]) async throws -> String
    /// Starts transcribing a recording while it is still being made. Returns
    /// nil when the engine needs the whole recording first.
    func startLive() -> (any LiveTranscription)?
}

extension Transcriber {
    public func startLive() -> (any LiveTranscription)? { nil }
}

/// One recording that is transcribed as it arrives.
public protocol LiveTranscription: AnyObject, Sendable {
    /// Adds the next samples. Returns at once, so the audio thread can call it.
    func push(_ samples: [Float])
    /// Transcribes the samples of `recording` that were not pushed and returns
    /// the full text. Later pushes are ignored.
    func finish(_ recording: [Float]) async throws -> String
    /// Drops the recording.
    func cancel()
}
