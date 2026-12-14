import Foundation

/// Turns the bytes of an endless WAV stream, as they arrive, into the header and whole PCM frames.
struct LiveCallWAVStreamDecoder {
    private(set) var header: LiveCallWAVHeader?
    /// Bytes that arrived but are not returned yet: the start of the header, or a part of a frame.
    private var pending = Data()

    /// - Returns: The samples that are complete with `data`. Empty until the header is complete.
    mutating func append(_ data: Data) throws -> Data {
        pending.append(data)
        if header == nil {
            guard let parsed = try LiveCallWAVHeader.parse(pending) else { return Data() }
            header = parsed
            pending = Data(pending.dropFirst(parsed.dataOffset))
        }
        guard let header else { return Data() }
        let usable = pending.count - pending.count % header.bytesPerFrame
        let samples = Data(pending.prefix(usable))
        pending = Data(pending.dropFirst(usable))
        return samples
    }
}
