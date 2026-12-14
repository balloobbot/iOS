import Foundation
import Shared

/// Reads the speech of the server: one endless WAV stream over HTTP that lasts as long as the run.
final class LiveCallAudioStream: NSObject, URLSessionDataDelegate {
    /// Gets whole frames of PCM as they arrive. Called on the queue of the stream.
    var onSamples: ((Data, LiveCallWAVHeader) -> Void)?
    /// Called once when the stream ends, with the error if it failed. Not called after `cancel()`.
    var onEnd: ((Error?) -> Void)?

    private let url: URL
    private let connection: ConnectionInfo
    private var session: URLSession?
    private var decoder = LiveCallWAVStreamDecoder()
    private var isCancelled = false

    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "live-call-audio-stream"
        return queue
    }()

    init(url: URL, connection: ConnectionInfo) {
        self.url = url
        self.connection = connection
    }

    func start() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        // The stream has no end, so only a pause in the data can time out.
        configuration.timeoutIntervalForResource = .greatestFiniteMagnitude
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        self.session = session
        session.dataTask(with: url).resume()
    }

    func cancel() {
        queue.addOperation { [weak self] in
            self?.isCancelled = true
        }
        session?.invalidateAndCancel()
        session = nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !isCancelled else { return }
        do {
            let samples = try decoder.append(data)
            if let header = decoder.header, !samples.isEmpty {
                onSamples?(samples, header)
            }
        } catch {
            Current.Log.error("Live call audio stream is not a WAV stream that can be played: \(error)")
            finish(error: error)
            session.invalidateAndCancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200 ..< 300).contains(status) {
            Current.Log.error("Live call audio stream answered with status \(status)")
            finish(error: URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(error: error)
        session.finishTasksAndInvalidate()
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let (disposition, credential) = connection.evaluate(challenge)
        completionHandler(disposition, credential)
    }

    private func finish(error: Error?) {
        guard !isCancelled else { return }
        isCancelled = true
        onEnd?(error)
    }
}
