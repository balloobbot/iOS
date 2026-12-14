import Foundation

/// Why a live Assist run ended, from the `run-end` event.
public enum AssistRunEndReason: String {
    /// The conversation agent ended the call.
    case hangUp = "hang_up"
    /// The client ended the call.
    case closed
    case error
    case unknown
}
