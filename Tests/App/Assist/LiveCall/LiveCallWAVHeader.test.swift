import Foundation
@testable import HomeAssistant
import Testing

struct LiveCallWAVHeaderTests {
    /// The first 44 bytes of the live audio stream of a Home Assistant server. The sizes of the
    /// `RIFF` and `data` chunks are `0xFFFFFFFF`, because the stream has no known length.
    static let serverHeader = Data([
        0x52, 0x49, 0x46, 0x46, 0xFF, 0xFF, 0xFF, 0xFF, 0x57, 0x41, 0x56, 0x45,
        0x66, 0x6D, 0x74, 0x20, 0x10, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00,
        0xC0, 0x5D, 0x00, 0x00, 0x80, 0xBB, 0x00, 0x00, 0x02, 0x00, 0x10, 0x00,
        0x64, 0x61, 0x74, 0x61, 0xFF, 0xFF, 0xFF, 0xFF,
    ])

    static func header(
        formatTag: UInt16 = 1,
        channels: UInt16 = 1,
        sampleRate: UInt32 = 24000,
        bitsPerSample: UInt16 = 16,
        extraChunk: Data = Data()
    ) -> Data {
        var data = Data("RIFF".utf8) + littleEndian(UInt32.max) + Data("WAVE".utf8)
        data += Data("fmt ".utf8) + littleEndian(UInt32(16))
        data += littleEndian(formatTag) + littleEndian(channels) + littleEndian(sampleRate)
        data += littleEndian(sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8))
        data += littleEndian(channels * bitsPerSample / 8) + littleEndian(bitsPerSample)
        data += extraChunk
        data += Data("data".utf8) + littleEndian(UInt32.max)
        return data
    }

    private static func littleEndian(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    @Test func readsTheFormatOfTheServerStream() throws {
        let parsed = try LiveCallWAVHeader.parse(Self.serverHeader)
        let header = try #require(parsed)

        #expect(header == LiveCallWAVHeader(sampleRate: 24000, channels: 1, bitsPerSample: 16, dataOffset: 44))
        #expect(header.bytesPerFrame == 2)
    }

    @Test func readsTheSampleRateAndTheChannelsFromTheHeader() throws {
        let parsed = try LiveCallWAVHeader.parse(Self.header(channels: 2, sampleRate: 16000))
        let header = try #require(parsed)

        #expect(header.sampleRate == 16000)
        #expect(header.channels == 2)
        #expect(header.bytesPerFrame == 4)
    }

    @Test func waitsForTheWholeHeader() throws {
        for length in 0 ..< Self.serverHeader.count {
            try #expect(LiveCallWAVHeader.parse(Self.serverHeader.prefix(length)) == nil)
        }
    }

    @Test func skipsChunksItDoesNotKnow() throws {
        // A chunk with an odd size has one byte of padding after it.
        let list = Data("LIST".utf8) + Data([3, 0, 0, 0]) + Data([1, 2, 3, 0])
        let parsed = try LiveCallWAVHeader.parse(Self.header(extraChunk: list))
        let header = try #require(parsed)

        #expect(header.dataOffset == 44 + list.count)
    }

    @Test func rejectsAStreamThatIsNotWAV() {
        #expect(throws: LiveCallWAVHeader.ParseError.notWAV) {
            try LiveCallWAVHeader.parse(Data("ID3 not a wave file".utf8))
        }
        #expect(throws: LiveCallWAVHeader.ParseError.notWAV) {
            try LiveCallWAVHeader.parse(Data("<h".utf8))
        }
    }

    @Test func rejectsAFormatItCannotPlay() {
        // Format tag 3 is floating point PCM.
        #expect(throws: LiveCallWAVHeader.ParseError.unsupportedFormat) {
            try LiveCallWAVHeader.parse(Self.header(formatTag: 3))
        }
        #expect(throws: LiveCallWAVHeader.ParseError.unsupportedFormat) {
            try LiveCallWAVHeader.parse(Self.header(bitsPerSample: 8))
        }
    }
}
