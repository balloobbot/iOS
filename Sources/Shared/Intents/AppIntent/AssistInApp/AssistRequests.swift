import Foundation
import HAKit

public enum AssistRequests {
    static var runCommand = "assist_pipeline/run"
    static var liveSessionRunCommand = "assist_pipeline/live_session/run"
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

    /// A live run: the live conversation entity hears the user and speaks all the time.
    /// - Parameter startMessage: What the entity says first, or nil to let the user speak first.
    public static func assistLiveTypedSubscription(
        entityId: String,
        audioSampleRate: Double,
        startMessage: String?,
        hassDeviceId: String?
    ) -> HATypedSubscription<AssistResponse> {
        // The server rejects keys that it does not know, such as the stages of a pipeline run.
        var data: [String: Any] = [
            "entity_id": entityId,
            "input": [
                "sample_rate": audioSampleRate,
            ],
        ]
        if let startMessage {
            data["start_message"] = startMessage
        }
        if let hassDeviceId {
            data["device_id"] = hassDeviceId
        }
        return .init(request: .init(type: .webSocket(liveSessionRunCommand), data: data))
    }

    public static var fetchPipelinesTypedRequest: HATypedRequest<PipelineResponse> {
        .init(request: HARequest(type: .webSocket("assist_pipeline/pipeline/list")))
    }
}
