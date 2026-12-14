import Foundation

enum LiveCallEndReason: Equatable {
    /// The user hung up.
    case localHangUp
    /// Home Assistant ended the call.
    case remoteHangUp
    /// The user declined the incoming call.
    case declined
    /// The connection to the server dropped during the call.
    case connectionLost
    case failed(message: String)
}
