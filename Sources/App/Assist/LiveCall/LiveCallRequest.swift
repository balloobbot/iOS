import Foundation
import Shared

/// What is needed to start a live call. A push handler can build one from its payload and pass it to
/// `LiveCallManager.reportIncomingCall(_:)`.
struct LiveCallRequest {
    let server: Server
    /// The live conversation entity that takes the call.
    let entityId: String
    /// What Home Assistant says first, or nil to let the user speak first.
    let startMessage: String?
}
