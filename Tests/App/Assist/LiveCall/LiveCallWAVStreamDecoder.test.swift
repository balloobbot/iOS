import Foundation
@testable import HomeAssistant
import Testing

struct LiveCallWAVStreamDecoderTests {
    private let header = LiveCallWAVHeaderTests.serverHeader

    @Test func returnsTheSamplesThatFollowTheHeader() throws {
        var decoder = LiveCallWAVStreamDecoder()

        let samples = try decoder.append(header + Data([1, 2, 3, 4]))

        #expect(samples == Data([1, 2, 3, 4]))
        #expect(decoder.header?.sampleRate == 24000)
    }

    @Test func readsAHeaderThatArrivesInParts() throws {
        var decoder = LiveCallWAVStreamDecoder()

        let first = try decoder.append(header.prefix(10))
        #expect(decoder.header == nil)
        let second = try decoder.append(header.dropFirst(10).prefix(30))
        let third = try decoder.append(header.dropFirst(40) + Data([1, 2]))

        #expect(first.isEmpty)
        #expect(second.isEmpty)
        #expect(third == Data([1, 2]))
        #expect(decoder.header?.dataOffset == 44)
    }

    @Test func keepsAPartOfAFrameForTheNextData() throws {
        var decoder = LiveCallWAVStreamDecoder()
        _ = try decoder.append(header)

        let samples = try [Data([1, 2, 3]), Data([4]), Data([5]), Data([6, 7, 8])].map { try decoder.append($0) }

        #expect(samples == [Data([1, 2]), Data([3, 4]), Data(), Data([5, 6, 7, 8])])
    }

    @Test func keepsFramesOfTwoChannelsWhole() throws {
        var decoder = LiveCallWAVStreamDecoder()
        _ = try decoder.append(LiveCallWAVHeaderTests.header(channels: 2))

        let samples = try [Data([1, 2, 3, 4, 5, 6]), Data([7, 8])].map { try decoder.append($0) }

        #expect(samples == [Data([1, 2, 3, 4]), Data([5, 6, 7, 8])])
    }

    @Test func failsOnAStreamThatIsNotWAV() {
        var decoder = LiveCallWAVStreamDecoder()

        #expect(throws: LiveCallWAVHeader.ParseError.notWAV) {
            try decoder.append(Data("<html><body>404: Not Found</body></html>".utf8))
        }
    }
}
