import Foundation

/// The step a model failed in, which decides what the user should try.
public enum ModelFailure: Equatable, Sendable {
    case download
    case load
}

/// Assigns ordered sequence numbers before model updates cross actors.
final class ModelStateRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var nextValue: UInt64 = 0
    private var failure: ModelFailure = .download

    func record(_ state: ModelLifecycleState) -> (sequence: UInt64, failure: ModelFailure) {
        lock.lock()
        defer { lock.unlock() }
        nextValue &+= 1
        switch state {
        case .checking, .downloading: failure = .download
        case .downloaded, .loading: failure = .load
        case .ready, .failed: break
        }
        return (nextValue, failure)
    }
}
