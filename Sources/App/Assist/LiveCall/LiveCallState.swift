import Foundation

enum LiveCallState: Equatable {
    case idle
    /// The incoming call is shown and waits for an answer.
    case ringing
    /// The user answered and the live run is starting.
    case connecting
    case inCall
    case ended(LiveCallEndReason)

    /// Whether a call is in progress, from the incoming call until it ends.
    var isActive: Bool {
        switch self {
        case .ringing, .connecting, .inCall: return true
        case .idle, .ended: return false
        }
    }
}
