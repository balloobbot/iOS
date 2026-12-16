import AVFoundation
import CallKit
import Shared
import SwiftUI
import UIKit

/// Runs a live call with Home Assistant: the incoming call, the live run after the answer, and the
/// release of everything at the end. There is one call at a time.
@MainActor
final class LiveCallManager: ObservableObject {
    static let shared = LiveCallManager()

    /// Whether the system call UI of CallKit can show the call. The Simulator and the Mac have none,
    /// so the app shows its own incoming call screen there.
    nonisolated static var isSystemCallUIAvailable: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return !Current.isCatalyst
        #endif
    }

    private enum Constants {
        /// How long the screen stays after the call ended, so the user can read why it ended.
        static let dismissDelay: TimeInterval = 1.5
    }

    @Published private(set) var state: LiveCallState = .idle
    @Published private(set) var transcript = LiveCallTranscript()

    private var machine = LiveCallStateMachine()
    private var request: LiveCallRequest?
    private var session: LiveCallSession?
    /// The call in the system call UI, or nil when the app shows the call itself.
    private var systemCallUUID: UUID?
    /// Whether the system call UI already knows that the call ended, because the user ended it there.
    private var systemCallEnded = false
    private var isAudioSessionActive = false
    private lazy var callKit = makeCallKitController()
    private weak var callViewController: UIViewController?

    /// - Parameters:
    ///   - state: The state to show. Other than `idle` only for previews and tests.
    init(state: LiveCallState = .idle, transcript: LiveCallTranscript = LiveCallTranscript()) {
        self.state = state
        self.transcript = transcript
    }

    /// Shows an incoming call from Home Assistant. This is the one entry point of a call: the debug
    /// screen calls it, and a PushKit handler can call it with the live conversation entity and the
    /// start message of its payload.
    /// - Parameter usesSystemCallUI: Whether CallKit shows the call. A call from a push must use it.
    func reportIncomingCall(
        _ request: LiveCallRequest,
        usesSystemCallUI: Bool = LiveCallManager.isSystemCallUIAvailable
    ) {
        guard !state.isActive else {
            Current.Log.error("Ignoring an incoming live call during another call")
            return
        }
        self.request = request
        transcript = LiveCallTranscript()
        systemCallEnded = false
        isAudioSessionActive = false
        handle(.incoming)

        guard usesSystemCallUI else {
            systemCallUUID = nil
            presentCallView()
            return
        }
        let uuid = UUID()
        systemCallUUID = uuid
        callKit.reportIncomingCall(uuid: uuid) { [weak self] error in
            guard let error else { return }
            Current.Log.error("CallKit refused the incoming live call: \(error.localizedDescription)")
            Task { @MainActor in
                guard let self, self.systemCallUUID == uuid else { return }
                self.systemCallEnded = true
                self.handle(.failed(message: error.localizedDescription))
            }
        }
    }

    /// Answers the call from the incoming call screen of the app.
    func answer() {
        handle(.answered)
    }

    /// Hangs up or declines, from the app.
    func hangUp() {
        if let systemCallUUID, !systemCallEnded {
            // The system answers with an end action, which ends the call here.
            callKit.requestEnd(uuid: systemCallUUID)
        } else {
            handle(.localHangUp)
        }
    }

    private func handle(_ event: LiveCallEvent) {
        guard machine.handle(event) else { return }
        state = machine.state
        Current.Log.info("Live call state: \(state)")
        switch state {
        case .connecting:
            presentCallView()
            if systemCallUUID == nil {
                activateAudioSession()
            } else if isAudioSessionActive {
                startSession()
            }
        case let .ended(reason):
            end(reason)
        case .idle, .ringing, .inCall:
            break
        }
    }

    /// Without CallKit, the app activates the audio session itself.
    private func activateAudioSession() {
        Task {
            guard await AVCaptureDevice.requestAccess(for: .audio) else {
                handle(.failed(message: L10n.LiveCall.Error.microphone))
                return
            }
            guard state == .connecting else { return }
            do {
                try LiveCallAudioSession.activate()
            } catch {
                Current.Log.error("Failed to activate the audio session of the live call: \(error)")
                handle(.failed(message: L10n.LiveCall.Error.audio))
                return
            }
            isAudioSessionActive = true
            startSession()
        }
    }

    private func startSession() {
        guard let request, session == nil, state == .connecting else { return }
        let session = LiveCallSession(request: request)
        session.onEvent = { [weak self, weak session] event in
            // A session that was replaced or released must not act on the call.
            guard let self, let session, self.session === session else { return }
            handle(event)
        }
        session.onChatLogDelta = { [weak self, weak session] delta in
            guard let self, let session, self.session === session else { return }
            transcript.apply(delta)
        }
        self.session = session
        session.start()
    }

    private func end(_ reason: LiveCallEndReason) {
        if let session {
            self.session = nil
            switch reason {
            case .localHangUp:
                session.hangUp()
            case .remoteHangUp, .declined, .connectionLost, .failed:
                session.stop()
            }
        }

        if let systemCallUUID {
            if !systemCallEnded {
                systemCallEnded = true
                let systemReason: CXCallEndedReason
                switch reason {
                case .remoteHangUp, .localHangUp, .declined: systemReason = .remoteEnded
                case .connectionLost, .failed: systemReason = .failed
                }
                callKit.reportEnded(uuid: systemCallUUID, reason: systemReason)
            }
        } else if isAudioSessionActive {
            LiveCallAudioSession.deactivate()
        }
        isAudioSessionActive = false
        request = nil

        DispatchQueue.main.asyncAfter(deadline: .now() + Constants.dismissDelay) { [weak self] in
            guard let self, !self.state.isActive else { return }
            dismissCallView()
        }
    }

    private func makeCallKitController() -> LiveCallCallKitController {
        let controller = LiveCallCallKitController()
        controller.onAnswer = { [weak self] in
            self?.handle(.answered)
        }
        controller.onEnd = { [weak self] in
            self?.systemCallEnded = true
            self?.handle(.localHangUp)
        }
        controller.onMute = { [weak self] isMuted in
            self?.session?.isMuted = isMuted
        }
        controller.onAudioSessionActivated = { [weak self] in
            self?.isAudioSessionActive = true
            self?.startSession()
        }
        return controller
    }

    private func presentCallView() {
        guard callViewController == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var presenter = (scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first)?.rootViewController
        while let presented = presenter?.presentedViewController {
            presenter = presented
        }
        guard let presenter else {
            Current.Log.error("No view controller to present the live call screen on")
            return
        }
        let controller = UIHostingController(rootView: LiveCallView(manager: self))
        controller.modalPresentationStyle = .fullScreen
        callViewController = controller
        presenter.present(controller, animated: true)
    }

    private func dismissCallView() {
        callViewController?.dismiss(animated: true)
        callViewController = nil
    }
}
