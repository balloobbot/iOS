import Foundation

struct LiveCallTranscriptMessage: Identifiable, Equatable {
    enum Speaker: Equatable {
        case user
        case assistant
    }

    let id: Int
    let speaker: Speaker
    var text: String
}
