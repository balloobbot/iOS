import Foundation
import Shared

/// The states of a live call and the transitions between them.
struct LiveCallStateMachine {
    private(set) var state: LiveCallState = .idle

    /// Applies `event` and returns whether the state changed. An event that does not apply to the
    /// current state, such as a late `run-end` after the user hung up, changes nothing.
    @discardableResult
    mutating func handle(_ event: LiveCallEvent) -> Bool {
        guard let next = Self.nextState(from: state, on: event), next != state else { return false }
        state = next
        return true
    }

    private static func nextState(from state: LiveCallState, on event: LiveCallEvent) -> LiveCallState? {
        switch (state, event) {
        case (.idle, .incoming), (.ended, .incoming):
            return .ringing
        case (.ringing, .answered):
            return .connecting
        case (.ringing, .localHangUp):
            return .ended(.declined)
        case (.connecting, .runStarted):
            return .inCall
        case (.connecting, .localHangUp), (.inCall, .localHangUp):
            return .ended(.localHangUp)
        case let (.connecting, .runEnded(reason)), let (.inCall, .runEnded(reason)):
            return .ended(endReason(for: reason))
        case (.connecting, .audioStreamEnded), (.inCall, .audioStreamEnded):
            return .ended(.connectionLost)
        case let (.ringing, .failed(message)), let (.connecting, .failed(message)), let (.inCall, .failed(message)):
            return .ended(.failed(message: message))
        default:
            return nil
        }
    }

    private static func endReason(for reason: AssistRunEndReason?) -> LiveCallEndReason {
        switch reason {
        case .hangUp, .silence:
            return .remoteHangUp
        case .closed:
            return .localHangUp
        case .error, .unknown, nil:
            return .failed(message: L10n.LiveCall.Error.runFailed)
        }
    }
}
