import Foundation
@testable import HomeAssistant

final class FakeLiveCallAudioEngine: LiveCallAudioEngineProtocol {
    var onInput: ((Data) -> Void)?
    var isMuted = false
    var startError: Error?
    private(set) var isRunning = false
    private(set) var startCount = 0
    private(set) var played: [Data] = []

    func start() throws {
        if let startError { throw startError }
        startCount += 1
        isRunning = true
    }

    func stop() {
        isRunning = false
    }

    func play(_ samples: Data, header: LiveCallWAVHeader) {
        played.append(samples)
    }
}
