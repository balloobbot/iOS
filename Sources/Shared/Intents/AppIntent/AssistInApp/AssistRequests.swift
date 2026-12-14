import Foundation
import HAKit

public enum AssistRequests {
    static var runCommand = "assist_pipeline/run"
    public static func assistByVoiceTypedSubscription(
        preferredPipelineId: String?,
        audioSampleRate: Double,
        conversationId: String?,
        hassDeviceId: String?,
        tts: Bool
    ) -> HATypedSubscription<AssistResponse> {
        var data: [String: Any] = [
            "start_stage": "stt",
            "end_stage": tts ? "tts" : "intent",
            "input": [
                "sample_rate": audioSampleRate,
            ],
        ]
        // An empty pipeline id means "Preferred": omit the key so the backend uses its preferred pipeline.
        if let preferredPipelineId, !preferredPipelineId.isEmpty {
            data["pipeline"] = preferredPipelineId
        }
        if let conversationId {
            data["conversation_id"] = conversationId
        }
        if let hassDeviceId {
            data["device_id"] = hassDeviceId
        }
        return .init(request: .init(type: .webSocket(runCommand), data: data))
    }

    public static func assistByTextTypedSubscription(
        preferredPipelineId: String?,
        inputText: String,
        conversationId: String?,
        hassDeviceId: String?,
        tts: Bool
    ) -> HATypedSubscription<AssistResponse> {
        var data: [String: Any] = [
            "start_stage": "intent",
            "end_stage": tts ? "tts" : "intent",
            "input": [
                "text": inputText,
            ],
        ]
        // An empty pipeline id means "Preferred": omit the key so the backend uses its preferred pipeline.
        if let preferredPipelineId, !preferredPipelineId.isEmpty {
            data["pipeline"] = preferredPipelineId
        }
        if let conversationId {
            data["conversation_id"] = conversationId
        }
        if let hassDeviceId {
            data["device_id"] = hassDeviceId
        }
        return .init(request: .init(type: .webSocket(runCommand), data: data))
    }

    /// A live run: the conversation agent of the pipeline hears the user and speaks all the time.
    /// - Parameter startMessage: What the agent says first, or nil to let the user speak first.
    public static func assistLiveTypedSubscription(
        pipelineId: String?,
        audioSampleRate: Double,
        startMessage: String?,
        hassDeviceId: String?
    ) -> HATypedSubscription<AssistResponse> {
        var data: [String: Any] = [
            "start_stage": "stt",
            "end_stage": "tts",
            "input": [
                "sample_rate": audioSampleRate,
            ],
            "live": true,
        ]
        if let pipelineId, !pipelineId.isEmpty {
            data["pipeline"] = pipelineId
        }
        if let startMessage {
            data["live_start_message"] = startMessage
        }
        if let hassDeviceId {
            data["device_id"] = hassDeviceId
        }
        return .init(request: .init(type: .webSocket(runCommand), data: data))
    }

    public static var fetchPipelinesTypedRequest: HATypedRequest<PipelineResponse> {
        .init(request: HARequest(type: .webSocket("assist_pipeline/pipeline/list")))
    }
}
