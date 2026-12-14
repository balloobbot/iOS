import AVFoundation
import CallKit
import Shared

/// Shows a live call in the system call UI with CallKit and reports what the user does there.
final class LiveCallCallKitController: NSObject, CXProviderDelegate {
    var onAnswer: (() -> Void)?
    /// The user ended or declined the call, or the system ended it.
    var onEnd: (() -> Void)?
    var onMute: ((Bool) -> Void)?
    /// The system activated the audio session of the call. The audio may start now.
    var onAudioSessionActivated: (() -> Void)?

    private let provider: CXProvider
    private let callController = CXCallController()

    override init() {
        let configuration = CXProviderConfiguration()
        configuration.supportsVideo = false
        configuration.maximumCallGroups = 1
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportedHandleTypes = [.generic]
        configuration.includesCallsInRecents = false
        self.provider = CXProvider(configuration: configuration)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    deinit {
        provider.invalidate()
    }

    func reportIncomingCall(uuid: UUID, completion: @escaping (Error?) -> Void) {
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: L10n.LiveCall.callerName)
        update.localizedCallerName = L10n.LiveCall.callerName
        update.hasVideo = false
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        provider.reportNewIncomingCall(with: uuid, update: update, completion: completion)
    }

    /// Tells the system that the call ended without an action of the user in the system call UI.
    func reportEnded(uuid: UUID, reason: CXCallEndedReason) {
        provider.reportCall(with: uuid, endedAt: nil, reason: reason)
    }

    /// Asks the system to end the call, for a hang-up in the app. The system answers with an end
    /// action, which reaches `onEnd`.
    func requestEnd(uuid: UUID) {
        callController.request(CXTransaction(action: CXEndCallAction(call: uuid))) { [weak self] error in
            guard let error else { return }
            Current.Log.error("CallKit refused to end the live call: \(error.localizedDescription)")
            DispatchQueue.main.async {
                self?.reportEnded(uuid: uuid, reason: .remoteEnded)
                self?.onEnd?()
            }
        }
    }

    // MARK: - CXProviderDelegate

    func providerDidReset(_ provider: CXProvider) {
        onEnd?()
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        // The category is set before the system activates the session. The system activates it.
        do {
            try LiveCallAudioSession.configure()
        } catch {
            Current.Log.error("Failed to configure the audio session of the live call: \(error)")
        }
        onAnswer?()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        onEnd?()
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        onMute?(action.isMuted)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        onAudioSessionActivated?()
    }
}
