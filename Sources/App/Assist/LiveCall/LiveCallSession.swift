import Foundation
import Shared

/// One live run on the server with its audio: the microphone goes to the run over the WebSocket, and
/// the speech of the run comes back over an HTTP stream.
///
/// Use it from the main queue. It reports on the main queue.
final class LiveCallSession: AssistServiceDelegate {
    /// What happened to the run. After an event that ends the call, the owner calls `stop()`.
    var onEvent: ((LiveCallEvent) -> Void)?
    var onChatLogDelta: ((AssistResponse.AssistData.ChatLogDelta) -> Void)?

    private enum Constants {
        /// How long the server gets to end the run after a hang-up before the run is cancelled.
        static let hangUpTimeout: TimeInterval = 2
        /// How long the run gets to start. HAKit waits for a connection without a limit.
        static let startTimeout: TimeInterval = 15
    }

    private let request: LiveCallRequest
    private var assistService: AssistServiceProtocol
    private let audioEngine: LiveCallAudioEngineProtocol
    private var audioStream: LiveCallAudioStream?
    private var isStopped = false
    private var hasRunStarted = false
    private let startTimeout: TimeInterval

    var isMuted: Bool {
        get { audioEngine.isMuted }
        set { audioEngine.isMuted = newValue }
    }

    init(
        request: LiveCallRequest,
        assistService: AssistServiceProtocol? = nil,
        audioEngine: LiveCallAudioEngineProtocol = LiveCallAudioEngine(),
        startTimeout: TimeInterval = Constants.startTimeout
    ) {
        self.request = request
        self.startTimeout = startTimeout
        self.assistService = assistService ?? AssistService(server: request.server)
        self.audioEngine = audioEngine
    }

    /// Starts the audio engine and then the run. The audio session must be active: the agent speaks
    /// as soon as the run starts, and speech that arrives before the engine runs is lost.
    func start() {
        do {
            try audioEngine.start()
        } catch {
            Current.Log.error("Live call audio engine failed to start: \(error)")
            onEvent?(.failed(message: L10n.LiveCall.Error.audio))
            return
        }
        // The service takes no audio before the run has started.
        audioEngine.onInput = { [assistService] data in
            assistService.sendAudioData(data)
        }
        assistService.delegate = self
        assistService.assist(source: .live(
            pipelineId: request.pipelineId,
            audioSampleRate: LiveCallAudioEngine.inputSampleRate,
            startMessage: request.startMessage
        ))
        DispatchQueue.main.asyncAfter(deadline: .now() + startTimeout) { [weak self] in
            guard let self, !isStopped, !hasRunStarted else { return }
            Current.Log.error("Live call run did not start in time")
            onEvent?(.failed(message: L10n.LiveCall.Error.noConnection))
        }
    }

    /// Tells the server that the user hung up and releases the audio. The run is cancelled when the
    /// server does not end it in time.
    func hangUp() {
        guard !isStopped else { return }
        releaseAudio()
        assistService.finishSendingAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + Constants.hangUpTimeout) { [self] in
            stop()
        }
    }

    /// Releases the run and the audio. Safe to call more than once.
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        releaseAudio()
        assistService.cancelRun()
        assistService.delegate = nil
    }

    private func releaseAudio() {
        audioEngine.onInput = nil
        audioEngine.stop()
        audioStream?.cancel()
        audioStream = nil
    }

    // MARK: - AssistServiceDelegate

    func didReceiveGreenLightForAudioInput() {
        hasRunStarted = true
        onEvent?(.runStarted)
    }

    func didReceiveTtsMediaUrl(_ mediaUrl: URL) {
        guard !isStopped, audioStream == nil else { return }
        let stream = LiveCallAudioStream(url: mediaUrl, connection: request.server.info.connection)
        stream.onSamples = { [audioEngine] samples, header in
            audioEngine.play(samples, header: header)
        }
        stream.onEnd = { [weak self] error in
            if let error {
                Current.Log.error("Live call audio stream failed: \(error.localizedDescription)")
            }
            DispatchQueue.main.async {
                guard let self, !self.isStopped else { return }
                self.onEvent?(.audioStreamEnded)
            }
        }
        audioStream = stream
        stream.start()
    }

    func didReceiveChatLogDelta(_ delta: AssistResponse.AssistData.ChatLogDelta) {
        onChatLogDelta?(delta)
    }

    func didEndRun(reason: AssistRunEndReason?) {
        onEvent?(.runEnded(reason))
    }

    func didReceiveError(code: String, message: String) {
        Current.Log.error("Live call run failed: \(code) \(message)")
        onEvent?(.failed(message: message))
    }

    func didReceiveEvent(_ event: AssistEvent) {}
    func didReceiveSttContent(_ content: String) {}
    func didReceiveIntentEndContent(_ content: String) {}
    func didReceiveStreamResponseChunk(_ content: String) {}
}
