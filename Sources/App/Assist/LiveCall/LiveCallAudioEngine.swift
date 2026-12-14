import AVFoundation
import Shared

/// The microphone and the speaker of a live call, on one audio engine with voice processing, so the
/// microphone does not hear what the speaker plays.
final class LiveCallAudioEngine: LiveCallAudioEngineProtocol {
    /// The format the server gets: 16 bit signed little endian, mono, at this rate.
    static let inputSampleRate: Double = 16000

    private enum Constants {
        /// 20 ms at 16 kHz, 16 bit, mono.
        static let inputChunkSize = 640
        /// Played before the first speech, so short network delays do not make gaps.
        static let playbackCushion: TimeInterval = 0.1
        /// Queued speech cannot be interrupted. When more than this waits, it is dropped.
        static let maximumPlaybackBacklog: TimeInterval = 0.5
    }

    /// The Simulator takes its microphone from the Mac, and macOS asks for consent on the first use.
    /// When nobody answers on the Mac, the audio unit aborts the app. With the launch argument
    /// `-LiveCallWithoutMicrophone` the Simulator does not open the microphone and sends silence.
    static let usesMicrophone: Bool = {
        #if targetEnvironment(simulator)
        return !ProcessInfo.processInfo.arguments.contains("-LiveCallWithoutMicrophone")
        #else
        return true
        #endif
    }()

    var onInput: ((Data) -> Void)?

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    /// Starting, stopping and scheduling run here. A player that is told to play after its engine
    /// stopped raises an exception, so a stop must not overtake a buffer that is being scheduled.
    private let queue = DispatchQueue(label: "live-call-audio-engine", qos: .userInteractive)
    private var isRunning = false
    private var silenceTimer: DispatchSourceTimer?
    private var playbackFormat: AVAudioFormat?

    // Only used on the thread of the input tap.
    private var inputConverter: AVAudioConverter?
    private var chunker = LiveCallAudioChunker(chunkSize: Constants.inputChunkSize)

    private let backlogLock = NSLock()
    /// Frames that are scheduled on the player and not played yet. Guarded by `backlogLock`.
    private var queuedFrames = 0
    /// Bumped when the queue of the player is dropped, so buffers of the old queue do not count.
    private var queueGeneration = 0

    var isMuted: Bool {
        get { Self.usesMicrophone && engine.inputNode.isVoiceProcessingInputMuted }
        set {
            guard Self.usesMicrophone else { return }
            engine.inputNode.isVoiceProcessingInputMuted = newValue
        }
    }

    func start() throws {
        try queue.sync { try startEngine() }
    }

    func stop() {
        queue.sync { stopEngine() }
    }

    func play(_ samples: Data, header: LiveCallWAVHeader) {
        queue.async { [weak self] in
            self?.schedule(samples, header: header)
        }
    }

    private func startEngine() throws {
        guard !isRunning else { return }
        if Self.usesMicrophone {
            // Voice processing on the input also turns it on for the output of the same engine.
            try engine.inputNode.setVoiceProcessingEnabled(true)
        }

        engine.attach(player)
        startCapture()

        engine.prepare()
        do {
            try engine.start()
        } catch {
            stopCapture()
            engine.detach(player)
            throw error
        }
        isRunning = true
    }

    private func startCapture() {
        guard Self.usesMicrophone else {
            // An engine starts only when a node is connected to its output.
            engine.connect(player, to: engine.mainMixerNode, format: nil)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in
                self?.onInput?(Data(count: Constants.inputChunkSize))
            }
            timer.resume()
            silenceTimer = timer
            return
        }
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        Current.Log.info("Live call microphone format: \(inputFormat)")
        input.installTap(onBus: 0, bufferSize: 960, format: inputFormat) { [weak self] buffer, _ in
            self?.handleInput(buffer)
        }
    }

    private func stopCapture() {
        silenceTimer?.cancel()
        silenceTimer = nil
        if Self.usesMicrophone {
            engine.inputNode.removeTap(onBus: 0)
        }
    }

    private func stopEngine() {
        guard isRunning else { return }
        isRunning = false
        stopCapture()
        player.stop()
        engine.stop()
        engine.detach(player)
        if Self.usesMicrophone {
            try? engine.inputNode.setVoiceProcessingEnabled(false)
        }
        playbackFormat = nil
        dropBacklog()
    }

    private func dropBacklog() {
        backlogLock.withLock {
            queuedFrames = 0
            queueGeneration += 1
        }
    }

    private func schedule(_ samples: Data, header: LiveCallWAVHeader) {
        guard isRunning, !samples.isEmpty else { return }
        guard let format = playbackFormat(for: header),
              let buffer = Self.makeBuffer(samples, header: header, format: format) else { return }

        let backlog = backlogLock.withLock { Double(queuedFrames) / format.sampleRate }
        if backlog > Constants.maximumPlaybackBacklog {
            Current.Log.info("Live call playback is \(backlog) s behind, dropping queued audio")
            player.stop()
            dropBacklog()
        }
        if !player.isPlaying {
            let cushion = AVAudioFrameCount(format.sampleRate * Constants.playbackCushion)
            if let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: cushion) {
                silence.frameLength = cushion
                enqueue(silence)
            }
            player.play()
        }
        enqueue(buffer)
    }

    private func enqueue(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        let generation = backlogLock.withLock {
            queuedFrames += frames
            return queueGeneration
        }
        player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self] _ in
            self?.didConsume(frames: frames, generation: generation)
        }
    }

    private func didConsume(frames: Int, generation: Int) {
        backlogLock.withLock {
            if generation == queueGeneration {
                queuedFrames -= frames
            }
        }
    }

    /// The player format for the stream. The player is connected when the first samples arrive,
    /// because only the stream says its sample rate.
    private func playbackFormat(for header: LiveCallWAVHeader) -> AVAudioFormat? {
        if let playbackFormat, Int(playbackFormat.sampleRate) == header.sampleRate,
           Int(playbackFormat.channelCount) == header.channels {
            return playbackFormat
        }
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(header.sampleRate),
            channels: AVAudioChannelCount(header.channels),
            interleaved: false
        ) else {
            Current.Log.error("Live call cannot play \(header.sampleRate) Hz with \(header.channels) channels")
            return nil
        }
        Current.Log.info("Live call playback format: \(format)")
        player.stop()
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        playbackFormat = format
        dropBacklog()
        return format
    }

    private static func makeBuffer(
        _ samples: Data,
        header: LiveCallWAVHeader,
        format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let frames = samples.count / header.bytesPerFrame
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        samples.withUnsafeBytes { raw in
            for frame in 0 ..< frames {
                for channel in 0 ..< header.channels {
                    let offset = (frame * header.channels + channel) * 2
                    let sample = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: Int16.self))
                    channels[channel][frame] = Float(sample) / 32768
                }
            }
        }
        return buffer
    }

    private func handleInput(_ buffer: AVAudioPCMBuffer) {
        guard let onInput, let data = convertInput(buffer) else { return }
        for chunk in chunker.append(data) {
            onInput(chunk)
        }
    }

    private func convertInput(_ buffer: AVAudioPCMBuffer) -> Data? {
        if inputConverter?.inputFormat != buffer.format {
            guard let outputFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Self.inputSampleRate,
                channels: 1,
                interleaved: true
            ), let converter = AVAudioConverter(from: buffer.format, to: outputFormat) else {
                Current.Log.error("Live call cannot convert microphone audio from \(buffer.format)")
                return nil
            }
            converter.downmix = true
            converter.primeMethod = .none
            inputConverter = converter
        }
        guard let converter = inputConverter else { return nil }

        let ratio = converter.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else {
            return nil
        }
        var supplied = false
        var error: NSError?
        // The converter stays for the whole call, so the resampler keeps its position between buffers.
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, output.frameLength > 0, let samples = output.int16ChannelData else {
            return nil
        }
        return Data(bytes: samples[0], count: Int(output.frameLength) * 2)
    }
}
