import Foundation

/// The format of a WAV stream, read from its header.
struct LiveCallWAVHeader: Equatable {
    let sampleRate: Int
    let channels: Int
    let bitsPerSample: Int
    /// Where the samples start, in bytes from the start of the stream.
    let dataOffset: Int

    var bytesPerFrame: Int { channels * bitsPerSample / 8 }

    enum ParseError: Error, Equatable {
        case notWAV
        /// Only integer PCM of 16 bits is played.
        case unsupportedFormat
    }

    /// Reads the header from the first bytes of a stream.
    ///
    /// The size fields of the `RIFF` and `data` chunks are not read: a stream without a known length
    /// has no valid sizes there.
    /// - Returns: nil when `data` does not hold the whole header yet.
    static func parse(_ data: Data) throws -> LiveCallWAVHeader? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else {
            if !bytes.isEmpty, !Array("RIFF".utf8).starts(with: bytes.prefix(4)) {
                throw ParseError.notWAV
            }
            return nil
        }
        guard tag(bytes, at: 0) == "RIFF", tag(bytes, at: 8) == "WAVE" else {
            throw ParseError.notWAV
        }

        var format: (sampleRate: Int, channels: Int, bitsPerSample: Int)?
        var offset = 12
        while bytes.count >= offset + 8 {
            let chunk = tag(bytes, at: offset)
            let size = Int(uint32(bytes, at: offset + 4))
            let body = offset + 8
            if chunk == "data" {
                guard let format else { throw ParseError.notWAV }
                return LiveCallWAVHeader(
                    sampleRate: format.sampleRate,
                    channels: format.channels,
                    bitsPerSample: format.bitsPerSample,
                    dataOffset: body
                )
            }
            if chunk == "fmt " {
                guard size >= 16 else { throw ParseError.notWAV }
                guard bytes.count >= body + 16 else { return nil }
                let formatTag = uint16(bytes, at: body)
                let channels = Int(uint16(bytes, at: body + 2))
                let sampleRate = Int(uint32(bytes, at: body + 4))
                let bitsPerSample = Int(uint16(bytes, at: body + 14))
                guard formatTag == 1, bitsPerSample == 16, channels > 0, sampleRate > 0 else {
                    throw ParseError.unsupportedFormat
                }
                format = (sampleRate, channels, bitsPerSample)
            }
            // Chunks are padded to an even size.
            offset = body + size + (size % 2)
        }
        return nil
    }

    private static func tag(_ bytes: [UInt8], at offset: Int) -> String {
        String(bytes: bytes[offset ..< offset + 4], encoding: .ascii) ?? ""
    }

    private static func uint16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    private static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(uint16(bytes, at: offset)) | UInt32(uint16(bytes, at: offset + 2)) << 16
    }
}
