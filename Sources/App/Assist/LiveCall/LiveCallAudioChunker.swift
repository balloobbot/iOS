import Foundation

/// Cuts a stream of PCM bytes into chunks of one size. The server wants chunks of 10 to 40 ms, and the
/// microphone delivers larger buffers.
struct LiveCallAudioChunker {
    let chunkSize: Int
    private var pending = Data()

    init(chunkSize: Int) {
        self.chunkSize = chunkSize
    }

    /// - Returns: The whole chunks that are complete with `data`. The rest waits for the next call.
    mutating func append(_ data: Data) -> [Data] {
        pending.append(data)
        var chunks: [Data] = []
        while pending.count >= chunkSize {
            chunks.append(Data(pending.prefix(chunkSize)))
            pending = Data(pending.dropFirst(chunkSize))
        }
        return chunks
    }
}
