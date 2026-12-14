import Foundation
@testable import HomeAssistant
import Testing

struct LiveCallAudioChunkerTests {
    @Test func cutsALargeBufferIntoChunksOfOneSize() {
        var chunker = LiveCallAudioChunker(chunkSize: 4)

        let chunks = chunker.append(Data(0 ..< 10))

        #expect(chunks == [Data([0, 1, 2, 3]), Data([4, 5, 6, 7])])
    }

    @Test func keepsTheRestForTheNextBuffer() {
        var chunker = LiveCallAudioChunker(chunkSize: 4)
        _ = chunker.append(Data(0 ..< 10))

        let chunks = [Data([10]), Data([11, 12])].map { chunker.append($0) }

        #expect(chunks == [[], [Data([8, 9, 10, 11])]])
    }
}
