import Foundation

/// Why a live Assist run ended, from the `run-end` event.
public enum AssistRunEndReason: String {
    /// The live conversation entity ended the call.
    case hangUp = "hang_up"
    /// The client ended the call.
    case closed
    /// The server ended the call because nobody spoke.
    case silence
    case error
    case unknown
}
