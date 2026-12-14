import HAKit
@testable import HomeAssistant
@testable import Shared
import Testing

struct LiveCallTranscriptTests {
    private func delta(role: String? = nil, content: String? = nil) throws -> AssistResponse.AssistData.ChatLogDelta {
        var dictionary: [String: Any] = [:]
        dictionary["role"] = role
        dictionary["content"] = content
        return try .init(data: .dictionary(dictionary))
    }

    @Test func aDeltaWithARoleStartsAMessageAndTheNextDeltasContinueIt() throws {
        var transcript = LiveCallTranscript()

        try transcript.apply(delta(role: "assistant"))
        try transcript.apply(delta(content: "Hello, this is "))
        try transcript.apply(delta(content: "your home."))
        try transcript.apply(delta(role: "user", content: "Yes, "))
        try transcript.apply(delta(content: "close it."))

        #expect(transcript.messages == [
            .init(id: 1, speaker: .assistant, text: "Hello, this is your home."),
            .init(id: 2, speaker: .user, text: "Yes, close it."),
        ])
    }

    @Test func aToolResultIsNotShownAndDoesNotContinueTheMessageBeforeIt() throws {
        var transcript = LiveCallTranscript()

        try transcript.apply(delta(role: "assistant", content: "I close it."))
        try transcript.apply(delta(role: "tool_result"))
        try transcript.apply(delta(content: "{\"success\": true}"))

        #expect(transcript.messages == [.init(id: 1, speaker: .assistant, text: "I close it.")])
    }

    @Test func anAssistantMessageWithoutTextIsNotKept() throws {
        var transcript = LiveCallTranscript()

        // The agent starts a message that only calls a tool, then answers in a second message.
        try transcript.apply(delta(role: "assistant"))
        try transcript.apply(delta(role: "tool_result"))
        try transcript.apply(delta(role: "assistant", content: "Done."))

        #expect(transcript.messages.map(\.text) == ["Done."])
    }

    /// Seen with Gemini Live: "Goodbye! Ending the", the tool call that hangs up, then "call now.".
    @Test func aSentenceThatAToolCallSplitsStaysOneMessage() throws {
        var transcript = LiveCallTranscript()

        try transcript.apply(delta(role: "user", content: "Goodbye."))
        try transcript.apply(delta(role: "assistant"))
        try transcript.apply(delta(content: "Goodbye! Ending the"))
        try transcript.apply(delta(role: "assistant"))
        try transcript.apply(delta())
        try transcript.apply(delta(role: "tool_result"))
        try transcript.apply(delta(role: "assistant"))
        try transcript.apply(delta(content: "call now."))

        #expect(transcript.messages == [
            .init(id: 1, speaker: .user, text: "Goodbye."),
            .init(id: 2, speaker: .assistant, text: "Goodbye! Ending the call now."),
        ])
    }

    @Test func aDeltaBeforeAnyRoleIsIgnored() throws {
        var transcript = LiveCallTranscript()

        try transcript.apply(delta(content: "stray"))

        #expect(transcript.messages.isEmpty)
    }
}
