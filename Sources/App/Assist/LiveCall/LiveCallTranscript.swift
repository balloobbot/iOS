import Foundation
import Shared

/// What was said during a live call, built from the chat log deltas of the server.
struct LiveCallTranscript: Equatable {
    private(set) var messages: [LiveCallTranscriptMessage] = []
    /// Whether the chat log message in progress is one that the transcript shows. A tool call or a
    /// tool result is not shown, and its later deltas must not be added to the message before it.
    private var showsCurrentMessage = false

    mutating func apply(_ delta: AssistResponse.AssistData.ChatLogDelta) {
        if let role = delta.role {
            switch role {
            case .user:
                start(.user)
            case .assistant:
                start(.assistant)
            case .toolResult, .unknown:
                showsCurrentMessage = false
            }
        }
        guard showsCurrentMessage, let content = delta.content, !content.isEmpty else { return }
        messages[messages.count - 1].text += content
    }

    private mutating func start(_ speaker: LiveCallTranscriptMessage.Speaker) {
        showsCurrentMessage = true
        // The agent can start a message that only calls a tool and has no text. Do not keep it.
        if let last = messages.last, last.text.isEmpty {
            messages.removeLast()
        }
        // One sentence of the agent can arrive as two messages with a tool call between them.
        if let last = messages.last, last.speaker == speaker {
            if !last.text.hasSuffix(" ") {
                messages[messages.count - 1].text += " "
            }
            return
        }
        messages.append(.init(id: (messages.last?.id ?? 0) + 1, speaker: speaker, text: ""))
    }
}
