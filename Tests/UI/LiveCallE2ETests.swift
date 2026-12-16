import XCTest

/// Drives a live call from the debug screen against a Home Assistant that has a live conversation
/// entity.
///
/// The Simulator cannot show a CallKit call, so the app shows its own incoming call screen here.
/// `E2E_LIVE_CALL_ENTITY` names the entity to call, and `E2E_LIVE_CALL_SECONDS` how long the call
/// stays up before the test hangs up. The call sends silence, because the microphone of the Simulator
/// needs a person who gives consent on the Mac. `E2E_LIVE_CALL_MICROPHONE=1` uses the microphone.
final class LiveCallE2ETests: XCTestCase {
    private enum Call {
        static let entity = ProcessInfo.processInfo.environment["E2E_LIVE_CALL_ENTITY"] ?? ""
        static let settingsURL = URL(string: "homeassistant-dev://settings")!
        static let usesMicrophone = ProcessInfo.processInfo.environment["E2E_LIVE_CALL_MICROPHONE"] == "1"
        static let seconds = TimeInterval(ProcessInfo.processInfo.environment["E2E_LIVE_CALL_SECONDS"] ?? "") ?? 15
    }

    private var app: XCUIApplication!
    private var flow: E2EFlow!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = E2EFlow.launchArguments + (Call.usesMicrophone ? [] : ["-LiveCallWithoutMicrophone"])
        app.launch()
        flow = E2EFlow(app: app)
    }

    func testLiveCallFromDebugScreen() {
        startIncomingCall()
        attachScreenshot("2-incoming")
        app.buttons[.liveCallAnswer].tap()

        let state = app.staticTexts[.liveCallState]
        waitForState(state, "In call")
        attachScreenshot("3-in-call")
        RunLoop.current.run(until: Date().addingTimeInterval(Call.seconds))
        attachScreenshot("4-transcript")

        // The agent can end the call first. Then the hang-up button is already gone.
        let hangUp = app.buttons[.liveCallHangUp]
        if hangUp.exists, state.label == "In call" {
            hangUp.tap()
        }
        waitForState(state, "Call ended")
        attachScreenshot("5-ended")
        flow.waitUntilGone(state, timeout: E2EFlow.Timeout.screen, "call screen")
        attachScreenshot("6-closed")
    }

    func testDecliningTheCallClosesTheCallScreen() {
        startIncomingCall()
        app.buttons[.liveCallDecline].tap()

        let state = app.staticTexts[.liveCallState]
        waitForState(state, "Call declined")
        attachScreenshot("2-declined")
        flow.waitUntilGone(state, timeout: E2EFlow.Timeout.screen, "call screen")
    }

    /// Goes from the launch of the app to the incoming call screen.
    private func startIncomingCall() {
        if app.buttons[.onboardingWelcomeContinue].waitForExistence(timeout: E2EFlow.Timeout.optional) {
            flow.onboard()
        }
        openNativeSettings()
        openLiveCallPicker()
        attachScreenshot("1-entities")

        let row = Call.entity.isEmpty
            ? app.buttons.matching(identifierPrefix: .liveCallEntityRow).firstMatch
            : app.buttons["\(AccessibilityIdentifier.liveCallEntityRow.rawValue).\(Call.entity)"]
        flow.tap(row, timeout: E2EFlow.Timeout.screen, "live conversation entity row")

        // The first call asks for the microphone, over the incoming call screen.
        let answer = app.buttons[.liveCallAnswer]
        if !answer.waitForExistence(timeout: E2EFlow.Timeout.optional) || !answer.isHittable {
            let allow = NSPredicate(format: "label BEGINSWITH[c] 'Allow'")
            flow.systemAlertButton(matching: allow, timeout: E2EFlow.Timeout.optional)?.tap()
        }
        flow.wait(for: answer, timeout: E2EFlow.Timeout.screen, "incoming call screen")
    }

    /// Opens the settings with the URL of the app. The frontend of a server on the development version
    /// does not always show the sidebar that `E2EFlow.openNativeSettingsFromFrontend()` uses.
    private func openNativeSettings() {
        flow.wait(for: app.webViews.firstMatch, timeout: E2EFlow.Timeout.frontend, "frontend")
        // The app drops a URL that arrives before its scene is ready, so the URL is sent again.
        let settings = app.descendants(matching: .any)[.settingsList]
        for _ in 0 ..< 3 where !settings.exists {
            XCUIDevice.shared.system.open(Call.settingsURL)
            _ = settings.waitForExistence(timeout: E2EFlow.Timeout.optional)
        }
        XCTAssertTrue(settings.exists, "Timed out waiting for the native settings screen")
    }

    private func openLiveCallPicker() {
        let debugging = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Debugging'")).firstMatch
        flow.scrollTo(debugging, "debugging row")
        debugging.tap()

        // The logo is the last row of a lazy list. It does not exist until the list shows it.
        let unlock = app.buttons[.debugDeveloperUnlock]
        flow.wait(for: app.staticTexts["Debug"], timeout: E2EFlow.Timeout.screen, "debug screen")
        flow.scrollTo(unlock, "developer unlock logo")
        for _ in 0 ..< 10 {
            unlock.tap()
        }

        let start = app.buttons[.debugLiveCallStart]
        flow.scrollTo(start, "start call row")
        start.tap()
    }

    private func waitForState(_ element: XCUIElement, _ label: String) {
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(
            XCTWaiter().wait(for: [reached], timeout: E2EFlow.Timeout.screen),
            .completed,
            "The call did not reach the state \"\(label)\", it shows \"\(element.exists ? element.label : "nothing")\""
        )
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

private extension XCUIElementQuery {
    func matching(identifierPrefix prefix: AccessibilityIdentifier) -> XCUIElementQuery {
        matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix.rawValue))
    }
}
