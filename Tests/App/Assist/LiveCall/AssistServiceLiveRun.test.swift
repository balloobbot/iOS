import HAKit
import HAKit_Mocks
@testable import HomeAssistant
@testable import Shared
import XCTest

/// A live run is one `assist_pipeline/live_session/run` subscription in which the live conversation
/// entity hears and speaks all the time. The service starts it without a pipeline, hands over the
/// audio stream at `run-start`, and reports why the run ended.
final class AssistServiceLiveRunTests: XCTestCase {
    private var previousServers: ServerManager!
    private var previousCachedApis: [Identifier<Server>: HomeAssistantAPI]!
    private var connection: HAMockConnection!
    private var delegate: SpyAssistServiceDelegate!
    private var sut: AssistService!

    private let streamURL = URL(string: "http://homeassistant.local:8123/api/assist_pipeline/live_audio/token.wav")!

    override func setUp() {
        super.setUp()
        previousServers = Current.servers
        previousCachedApis = Current.cachedApis
        let servers = FakeServerManager()
        Current.servers = servers
        let server = servers.addFake()

        let api = HomeAssistantAPI(server: server)
        connection = HAMockConnection()
        api.connection = connection
        Current.cachedApis[server.identifier] = api

        delegate = SpyAssistServiceDelegate()
        sut = AssistService(server: server)
        sut.delegate = delegate
    }

    override func tearDown() {
        // Unanswered requests and subscriptions would keep the fake API alive into later tests.
        connection.pendingRequests.removeAll()
        connection.pendingSubscriptions.removeAll()
        Current.cachedApis = previousCachedApis
        Current.servers = previousServers
        sut = nil
        delegate = nil
        connection = nil
        super.tearDown()
    }

    /// A live run has no pipeline, so the service does not check the speech engines of one.
    func testLiveRunStartsWithoutAskingForThePipelines() throws {
        startLiveRun()

        let request = try XCTUnwrap(connection.pendingSubscriptions.last).request
        XCTAssertEqual(request.type, .webSocket("assist_pipeline/live_session/run"))
        XCTAssertEqual(request.data["entity_id"] as? String, "live_conversation.live_echo")
        XCTAssertEqual(request.data["start_message"] as? String, "Hello")
        XCTAssertTrue(connection.pendingRequests.isEmpty)
        XCTAssertTrue(delegate.errors.isEmpty)
    }

    func testRunStartOpensTheMicrophoneAndHandsOverTheAudioStream() throws {
        startLiveRun()
        try initiate()

        try deliver(runStart)

        XCTAssertEqual(delegate.greenLights, 1)
        XCTAssertEqual(delegate.mediaUrls, [streamURL])
    }

    func testAudioGoesToTheHandlerOfTheRun() throws {
        startLiveRun()
        try initiate()
        sut.sendAudioData(Data([9, 9]))
        XCTAssertTrue(connection.pendingRequests.isEmpty, "No audio is sent before the run has a handler")

        try deliver(runStart)
        sut.sendAudioData(Data([1, 2]))

        let request = try XCTUnwrap(connection.pendingRequests.last).request
        XCTAssertEqual(request.type, .sttData(.init(rawValue: 7)))
        XCTAssertEqual(request.data["audioData"] as? String, Data([1, 2]).base64EncodedString())
    }

    /// The hang-up of the client is a message with the handler and no audio.
    func testHangUpSendsAnEmptyChunk() throws {
        startLiveRun()
        try initiate()
        try deliver(runStart)

        sut.finishSendingAudio()

        let request = try XCTUnwrap(connection.pendingRequests.last).request
        XCTAssertEqual(request.type, .sttData(.init(rawValue: 7)))
        XCTAssertNil(request.data["audioData"])
    }

    func testChatLogDeltasReachTheDelegate() throws {
        startLiveRun()
        try initiate()
        try deliver(runStart)

        try deliver(event("chat-log-delta", ["delta": ["role": "assistant"]]))
        try deliver(event("chat-log-delta", ["delta": ["content": "Hello"]]))

        XCTAssertEqual(delegate.deltas.map(\.role), [.assistant, nil])
        XCTAssertEqual(delegate.deltas.map(\.content), [nil, "Hello"])
    }

    func testRunEndReportsTheReasonAndDropsTheSubscription() throws {
        startLiveRun()
        try initiate()
        try deliver(runStart)

        try deliver(event("run-end", ["reason": "hang_up"]))

        XCTAssertEqual(delegate.endReasons, [.hangUp])
        XCTAssertEqual(connection.cancelledSubscriptions.count, 1)
        let requests = connection.pendingRequests.count
        sut.sendAudioData(Data([1, 2]))
        XCTAssertEqual(connection.pendingRequests.count, requests, "No audio is sent after the run ended")
    }

    func testRejectedRunReportsTheError() throws {
        startLiveRun()

        try XCTUnwrap(connection.pendingSubscriptions.last).initiated(.failure(.external(.init(
            code: "live-conversation-entity-not-found",
            message: "Live conversation entity not found: live_conversation.live_echo"
        ))))

        XCTAssertEqual(delegate.errors.map(\.code), ["live-conversation-entity-not-found"])
        XCTAssertEqual(connection.cancelledSubscriptions.count, 1)
    }

    /// HAKit sends a subscription again after a reconnect. A second live run would be a second
    /// call, so the service cancels it and reports the end of the run.
    func testRunThatStartsAgainAfterAReconnectIsEnded() throws {
        startLiveRun()
        try initiate()
        try deliver(runStart)

        try initiate()

        XCTAssertEqual(delegate.endReasons, [.error])
        XCTAssertEqual(connection.cancelledSubscriptions.count, 1)
    }

    // MARK: - Helpers

    private func startLiveRun() {
        sut.assist(source: .live(
            entityId: "live_conversation.live_echo",
            audioSampleRate: 16000,
            startMessage: "Hello"
        ))
    }

    private func initiate() throws {
        try XCTUnwrap(connection.pendingSubscriptions.last).initiated(.success(.dictionary([:])))
    }

    private func deliver(_ data: HAData) throws {
        let subscription = try XCTUnwrap(connection.pendingSubscriptions.last)
        subscription.handler(subscription.cancellable, data)
    }

    private func event(_ type: String, _ data: [String: Any]) -> HAData {
        .dictionary([
            "type": type,
            "timestamp": "2026-12-13T22:49:12.602151+00:00",
            "data": data,
        ])
    }

    private var runStart: HAData {
        event("run-start", [
            "entity_id": "live_conversation.live_echo",
            "conversation_id": "01M9YNHNAVFWFJGDGSJKE93C03",
            "runner_data": ["stt_binary_handler_id": 7, "timeout": NSNull()],
            "live": true,
            "tts_output": [
                "token": "token.wav",
                "url": "/api/assist_pipeline/live_audio/token.wav",
                "mime_type": "audio/x-wav",
                "stream_response": true,
            ],
        ])
    }

    private final class SpyAssistServiceDelegate: AssistServiceDelegate {
        private(set) var greenLights = 0
        private(set) var mediaUrls: [URL] = []
        private(set) var deltas: [AssistResponse.AssistData.ChatLogDelta] = []
        private(set) var endReasons: [AssistRunEndReason?] = []
        private(set) var errors: [(code: String, message: String)] = []

        func didReceiveEvent(_ event: AssistEvent) {}
        func didReceiveSttContent(_ content: String) {}
        func didReceiveIntentEndContent(_ content: String) {}
        func didReceiveStreamResponseChunk(_ content: String) {}

        func didReceiveGreenLightForAudioInput() {
            greenLights += 1
        }

        func didReceiveTtsMediaUrl(_ mediaUrl: URL) {
            mediaUrls.append(mediaUrl)
        }

        func didReceiveError(code: String, message: String) {
            errors.append((code, message))
        }

        func didReceiveChatLogDelta(_ delta: AssistResponse.AssistData.ChatLogDelta) {
            deltas.append(delta)
        }

        func didEndRun(reason: AssistRunEndReason?) {
            endReasons.append(reason)
        }
    }
}
