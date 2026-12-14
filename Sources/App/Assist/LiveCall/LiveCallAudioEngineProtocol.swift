import Foundation

/// The microphone and the speaker of a live call.
protocol LiveCallAudioEngineProtocol: AnyObject {
    /// Gets the audio of the microphone as 16 bit signed little endian PCM, mono, at
    /// `LiveCallAudioEngine.inputSampleRate`, in chunks of 20 ms. Called on an audio thread.
    var onInput: ((Data) -> Void)? { get set }
    var isMuted: Bool { get set }
    /// Starts the microphone and the player. The audio session must be active.
    func start() throws
    func stop()
    /// Plays samples of the server right away, after what is already queued.
    /// - Parameter samples: Whole frames of 16 bit signed little endian PCM in the format of `header`.
    func play(_ samples: Data, header: LiveCallWAVHeader)
}
