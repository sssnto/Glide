import Foundation
import Testing
@testable import GlideCore

struct MediaBatchSelectionTests {
    private func video(_ n: Int) -> Video {
        Video(id: "\(n)", title: "Clip \(n)", subtitle: "", remoteID: "remote-\(n)", mediaType: "Video", fileSize: 10)
    }

    @Test func mergingPagesPreservesReviewOrderAndSkipsIneligibleItems() throws {
        var batch = MediaBatchSelection()
        var offline = video(3), link = video(4), invalid = video(5)
        offline.offlineOnly = true
        link.streamLinkID = UUID()
        invalid.remoteID = nil
        try batch.add([video(2), offline, video(0), video(2), link, invalid])
        try batch.add([video(0), video(1)])
        #expect(batch.videos.map(\.id) == ["2","0","1"])
        #expect(batch.totalSize == 30)
        #expect(batch.supportsFiles)
        batch.remove(video(0))
        #expect(!batch.contains(video(0)))
        try batch.add([video(0)])
        #expect(batch.videos.map(\.id) == ["2","1","0"])
    }

    @Test func fileAndRotationLimitsAreIndependentAndAtomic() throws {
        var batch = MediaBatchSelection()
        try batch.add((0..<500).map(video))
        #expect(batch.supportsFiles)
        try batch.add([video(500)])
        #expect(!batch.supportsFiles)
        #expect(throws: MediaError.self) { try batch.add((501...1000).map(video)) }
        #expect(batch.count == 501)
        var offline = video(1000)
        offline.offlineOnly = true
        try batch.add((0..<1000).map(video) + [offline])
        #expect(batch.count == 1000)
        #expect(!batch.contains(offline))
    }

    @Test func unknownAndOverflowSizesNeverLookLikeCompleteTotals() throws {
        var batch = MediaBatchSelection()
        var huge = video(1), episode = video(2)
        huge.fileSize = .max
        episode.mediaType = "Episode"
        episode.fileSize = nil
        try batch.add([video(0), huge])
        #expect(batch.totalSize == nil)
        batch.remove(huge)
        try batch.add([episode])
        #expect(batch.totalSize == nil)
        #expect(!batch.supportsFiles)
    }

    @Test func serverInspectionMustMatchEverySelectedIDExactlyOnce() throws {
        func check(_ n: Int) -> FileActionInspection {
            .init(itemId: "REMOTE-\(n)", mediaSourceId: "file", title: "File", version: "v1", relatedFiles: 0, errorCode: nil)
        }
        let chosen = [video(1), video(0)]
        let sorted = try FileActionInspection.ordered([check(0), check(1)], for: chosen)
        #expect(sorted.map(\.itemId) == ["REMOTE-1", "REMOTE-0"])
        for wrong in [[check(1)], [check(1), check(1)], [check(0), check(2)]] {
            #expect(throws: MediaError.self) { try FileActionInspection.ordered(wrong, for: chosen) }
        }
    }
}
