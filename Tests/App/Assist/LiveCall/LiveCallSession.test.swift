@testable import HomeAssistant
@testable import Shared
import XCTest

/// The session joins the live run of the server with the audio of the phone, and reports what
/// happens to the run as call events.
final class LiveCallSessionTests: XCTestCase {
    private var service: MockAssistService!
    private var engine: FakeLiveCallAudioEngine!
    private var events: [LiveCallEvent] = []
    private var sut: LiveCallSession!

    override func setUp() {
        super.setUp()
        service = MockAssistService()
        engine = FakeLiveCallAudioEngine()
        events = []
        sut = makeSession()
    }

    override func tearDown() {
        sut.stop()
        sut = nil
        engine = nil
        service = nil
        super.tearDown()
    }

    private func makeSession(startTimeout: TimeInterval = 60) -> LiveCallSession {
        let session = LiveCallSession(
            request: LiveCallRequest(server: .fake(), entityId: "live_conversation.live_echo", startMessage: "Hello"),
            assistService: service,
            audioEngine: engine,
            startTimeout: startTimeout
        )
        session.onEvent = { [weak self] in self?.events.append($0) }
        return session
    }

    func testStartRunsTheAudioEngineAndAsksForALiveRun() {
        sut.start()

        XCTAssertTrue(engine.isRunning)
        XCTAssertEqual(
            service.assistSource,
            .live(entityId: "live_conversation.live_echo", audioSampleRate: 16000, startMessage: "Hello")
        )
        XCTAssertTrue(events.isEmpty)
    }

    /// The agent speaks as soon as the run starts, so a run without audio must not start.
    func testAudioEngineThatDoesNotStartFailsTheCallWithoutARun() {
        engine.startError = NSError(domain: "audio", code: 1)

        sut.start()

        XCTAssertEqual(events, [.failed(message: L10n.LiveCall.Error.audio)])
        XCTAssertNil(service.assistSource)
    }

    func testMicrophoneAudioGoesToTheRun() {
        sut.start()

        engine.onInput?(Data([1, 2]))
        engine.onInput?(Data([3, 4]))

        XCTAssertEqual(service.audioChunksSent, [Data([1, 2]), Data([3, 4])])
    }

    func testRunEventsBecomeCallEvents() {
        sut.start()

        service.delegate?.didReceiveGreenLightForAudioInput()
        service.delegate?.didEndRun(reason: .hangUp)

        XCTAssertEqual(events, [.runStarted, .runEnded(.hangUp)])
    }

    func testRunErrorFailsTheCallWithTheMessageOfTheServer() {
        sut.start()

        service.delegate?.didReceiveError(code: "live-error", message: "The model is not available")

        XCTAssertEqual(events, [.failed(message: "The model is not available")])
    }

    func testChatLogDeltasAreHandedOver() throws {
        var deltas: [AssistResponse.AssistData.ChatLogDelta] = []
        sut.onChatLogDelta = { deltas.append($0) }
        sut.start()

        try service.delegate?.didReceiveChatLogDelta(.init(data: .dictionary(["role": "user", "content": "Yes"])))

        XCTAssertEqual(deltas.map(\.content), ["Yes"])
    }

    /// The server ends the run after the empty chunk, so the run is not cancelled right away.
    func testHangUpReleasesTheAudioAndTellsTheServer() {
        sut.start()

        sut.hangUp()

        XCTAssertFalse(engine.isRunning)
        XCTAssertNil(engine.onInput)
        XCTAssertTrue(service.finishSendingAudioCalled)
        XCTAssertFalse(service.cancelRunCalled)
    }

    func testStopReleasesTheAudioAndTheRun() {
        sut.start()

        sut.stop()

        XCTAssertFalse(engine.isRunning)
        XCTAssertNil(engine.onInput)
        XCTAssertTrue(service.cancelRunCalled)
        XCTAssertNil(service.delegate)
        XCTAssertFalse(service.finishSendingAudioCalled)
    }

    func testRunThatDoesNotStartInTimeFailsTheCall() {
        sut = makeSession(startTimeout: 0.05)
        sut.start()

        let failed = expectation(for: NSPredicate { [weak self] _, _ in
            self?.events == [.failed(message: L10n.LiveCall.Error.noConnection)]
        }, evaluatedWith: nil)
        wait(for: [failed], timeout: 30)
    }

    func testRunThatStartedDoesNotTimeOut() {
        sut = makeSession(startTimeout: 0.05)
        sut.start()
        service.delegate?.didReceiveGreenLightForAudioInput()

        let failed = expectation(for: NSPredicate { [weak self] _, _ in
            self?.events.count ?? 0 > 1
        }, evaluatedWith: nil)
        failed.isInverted = true
        wait(for: [failed], timeout: 0.5)
        XCTAssertEqual(events, [.runStarted])
    }
}
