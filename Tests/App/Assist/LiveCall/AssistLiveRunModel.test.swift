import HAKit
@testable import Shared
import Testing

/// The fields a live run adds to the Assist WebSocket API, decoded from what a server sent.
struct AssistLiveRunModelTests {
    private func response(type: String, data: [String: Any]) throws -> AssistResponse {
        try AssistResponse(data: .dictionary([
            "type": type,
            "timestamp": "2026-12-13T22:49:12.602151+00:00",
            "data": data,
        ]))
    }

    @Test func pipelineListNamesThePipelinesThatSupportALiveRun() throws {
        let response = try PipelineResponse(data: .dictionary([
            "pipelines": [
                ["id": "01m9kbd1rbg7ypg0xa81hfccjq", "name": "Home Assistant"],
                ["id": "conversation.google_ai_live", "name": "Google AI Live"],
            ],
            "live_pipelines": ["conversation.google_ai_live"],
            "preferred_pipeline": "01m9kbd1rbg7ypg0xa81hfccjq",
        ]))

        #expect(response.livePipelines == ["conversation.google_ai_live"])
        #expect(response.pipelines.count == 2)
    }

    @Test func pipelineListOfAServerWithoutLiveRunsHasNoLivePipelines() throws {
        let response = try PipelineResponse(data: .dictionary([
            "pipelines": [["id": "01m9kbd1rbg7ypg0xa81hfccjq", "name": "Home Assistant"]],
            "preferred_pipeline": "01m9kbd1rbg7ypg0xa81hfccjq",
        ]))

        #expect(response.livePipelines == nil)
    }

    @Test func runStartOfALiveRunHasTheHandlerAndTheAudioStream() throws {
        let response = try response(type: "run-start", data: [
            "pipeline": "conversation.google_ai_live",
            "language": "en",
            "conversation_id": "01M9RSH34T49JBX54R2K6RBKB8",
            "runner_data": ["stt_binary_handler_id": 1, "timeout": 300],
            "live": true,
            "tts_output": [
                "token": "token.wav",
                "url": "/api/assist_pipeline/live_audio/token.wav",
                "mime_type": "audio/x-wav",
                "stream_response": true,
            ],
        ])

        #expect(response.type == .runStart)
        #expect(response.data?.live == true)
        #expect(response.data?.runnerData?.sttBinaryHandlerId == 1)
        #expect(response.data?.ttsOutput?.urlPath == "/api/assist_pipeline/live_audio/token.wav")
        #expect(response.data?.ttsOutput?.mimeType == "audio/x-wav")
    }

    @Test func runStartOfAnOrdinaryRunIsNotLive() throws {
        let response = try response(type: "run-start", data: ["runner_data": ["stt_binary_handler_id": 1]])

        #expect(response.data?.live == false)
    }

    @Test func chatLogDeltaEventHasTheDelta() throws {
        let start = try response(type: "chat-log-delta", data: ["delta": ["role": "user"]])
        let content = try response(type: "chat-log-delta", data: ["delta": ["content": "Yes please"]])

        #expect(start.type == .chatLogDelta)
        #expect(start.data?.chatLogDelta?.role == .user)
        #expect(start.data?.chatLogDelta?.content == nil)
        #expect(content.data?.chatLogDelta?.role == nil)
        #expect(content.data?.chatLogDelta?.content == "Yes please")
    }

    @Test func intentProgressStillHasItsChatLogDelta() throws {
        let response = try response(type: "intent-progress", data: [
            "chat_log_delta": ["role": "assistant", "content": "It is sunny"],
        ])

        #expect(response.data?.chatLogDelta?.role == .assistant)
        #expect(response.data?.chatLogDelta?.content == "It is sunny")
    }

    @Test(arguments: [
        ("hang_up", AssistRunEndReason.hangUp),
        ("closed", .closed),
        ("error", .error),
        ("a_new_reason", .unknown),
    ])
    func runEndHasTheReason(rawValue: String, reason: AssistRunEndReason) throws {
        let response = try response(type: "run-end", data: ["reason": rawValue])

        #expect(response.type == .runEnd)
        #expect(response.data?.reason == reason)
    }

    @Test func runEndOfAnOrdinaryRunHasNoReason() throws {
        // An ordinary run sends `"data": null`.
        let response = try AssistResponse(data: .dictionary([
            "type": "run-end",
            "timestamp": "2026-12-13T22:49:12.602151+00:00",
        ]))

        #expect(response.data?.reason == nil)
    }

    @Test func liveRunCommandAsksForALiveRunWithTheStartMessage() throws {
        let request = AssistRequests.assistLiveTypedSubscription(
            pipelineId: "conversation.google_ai_live",
            audioSampleRate: 16000,
            startMessage: "Hello, this is your home.",
            hassDeviceId: nil
        ).request

        #expect(request.type == .webSocket("assist_pipeline/run"))
        #expect(request.data["live"] as? Bool == true)
        #expect(request.data["live_start_message"] as? String == "Hello, this is your home.")
        #expect(request.data["pipeline"] as? String == "conversation.google_ai_live")
        #expect(request.data["start_stage"] as? String == "stt")
        #expect(request.data["end_stage"] as? String == "tts")
        #expect((request.data["input"] as? [String: Any])?["sample_rate"] as? Double == 16000)
        #expect(request.data["device_id"] == nil)
    }

    @Test func liveRunCommandWithoutAStartMessageLeavesItOut() {
        let request = AssistRequests.assistLiveTypedSubscription(
            pipelineId: "conversation.live_echo",
            audioSampleRate: 16000,
            startMessage: nil,
            hassDeviceId: "device"
        ).request

        #expect(request.data["live_start_message"] == nil)
        #expect(request.data["device_id"] as? String == "device")
    }
}
