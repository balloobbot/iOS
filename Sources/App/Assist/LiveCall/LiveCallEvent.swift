import Foundation
import Shared

/// What can happen to a live call. `LiveCallStateMachine` maps each event to the next state.
enum LiveCallEvent: Equatable {
    case incoming
    case answered
    /// The server started the live run.
    case runStarted
    /// The user hung up or declined, in the app or in the system call UI.
    case localHangUp
    /// The server ended the live run.
    case runEnded(AssistRunEndReason?)
    /// The audio stream of the server ended without a `run-end` event.
    case audioStreamEnded
    case failed(message: String)
}
