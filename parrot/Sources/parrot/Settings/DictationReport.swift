import Foundation

/// What the Playground shows about the last dictation.
struct DictationReport: Equatable {
    var outcome: DictationOutcome
    var modelName: String
    var recordingSeconds: Double = 0
    /// From letting go of the shortcut until the text was ready.
    var waitSeconds: Double = 0
    /// The engine's words, before replacements and spoken punctuation.
    var heard = ""
    var typed = ""
}
