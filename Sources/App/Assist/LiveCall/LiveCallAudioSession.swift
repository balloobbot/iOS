import AVFoundation

/// The audio session setup of a live call. The voice chat mode routes the call like a phone call and
/// lets the system cancel the echo of the speaker.
enum LiveCallAudioSession {
    static func configure(_ audioSession: AVAudioSession = .sharedInstance()) throws {
        guard LiveCallAudioEngine.usesMicrophone else {
            try audioSession.setCategory(.playback)
            return
        }
        try audioSession.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP])
        try audioSession.setPreferredSampleRate(48000)
        try audioSession.setPreferredIOBufferDuration(0.02)
    }

    /// Only for a call without CallKit. CallKit activates and deactivates the session itself.
    static func activate(_ audioSession: AVAudioSession = .sharedInstance()) throws {
        try configure(audioSession)
        try audioSession.setActive(true)
    }

    static func deactivate(_ audioSession: AVAudioSession = .sharedInstance()) {
        try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
