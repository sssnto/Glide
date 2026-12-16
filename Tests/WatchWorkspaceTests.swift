import Foundation
import Testing
@testable import GlideCore

struct WatchWorkspaceTests {
    private func video(_ id: String) -> Video { Video(id: id, title: "Clip " + id, subtitle: "") }
    private func item(_ id: String) -> ContinueWatchingItem {
        .init(id: "series-" + id, video: video(id), historyIDs: [id], lastPlayedAt: .distantPast)
    }

    @Test func historyPrecedesLibraryAndNeverRepeatsAVisibleVideo() {
        let feed = WatchWorkspace(history: [item("2"), item("1")], current: ["1","2","3","3","4"].map(video))
        #expect(feed.lead?.id == "2")
        #expect(feed.resume?.id == "series-2")
        #expect(feed.upNext.map(\.video.id) == ["1"])
        #expect(feed.shelf.map(\.id) == ["3","4"])
    }

    @Test func emptyAndFirstLaunchRemainPlayable() {
        #expect(WatchWorkspace(history: [], current: []).lead == nil)
        let feed = WatchWorkspace(history: [], current: (0..<20).map { video(String($0)) })
        #expect(feed.resume == nil)
        #expect(feed.lead?.id == "0")
        #expect(feed.shelf.count == 8)
        #expect(feed.shelf.first?.id == "1")
    }

    @Test func structuredFilterKeepsDelimitersDistinctAndQueueStable() async throws {
        let query = LibraryQuery(scope: "x", term: "clip", favorites: ["b","a|c"])
        #expect(query != LibraryQuery(scope: "x", term: "clip", favorites: ["b","a","c"]))
        let result = try await query.matches(["a|c","a","b","c"].map(video))
        #expect(result.map(\.id) == ["a|c","b"])
        let empty = LibraryQuery(scope: "x", term: "", favorites: [])
        #expect(empty.enabled)
        #expect(try await empty.matches([video("a")]).isEmpty)
    }

    @Test func flatScanSkipsRedundantPreviewAndAppliesChosenOrderOnce() async throws {
        let root = URL(string: "https://example.invalid/share/")!
        let server = MediaServer(name: "NAS", kind: .webDAV, address: root, username: "")
        let entries = ["a10.mp4","a2.mp4"].map { DAVEntry(url: root.appendingPathComponent($0), name: $0, isDirectory: false) }
        var previews = 0
        let all = try await ScopedQueueCollector.webDAV(root: root, orderByPath: false, fetch: { _ in entries }, progress: { _ in }, partial: { _ in previews += 1 })
        #expect(previews == 0)
        #expect(all == entries)
        let list = try await FileVideoIndex.prepare(all, server: server, sort: .nameAscending)
        #expect(list.map(\.title) == ["a2.mp4","a10.mp4"])
        #expect(list.allSatisfy { $0.sourceID == server.id })
    }

    @Test func recursiveScanStillDeliversEarlyPreview() async throws {
        let root = URL(string: "https://example.invalid/share/")!
        let folder = DAVEntry(url: root.appendingPathComponent("child/"), name: "child", isDirectory: true)
        let first = DAVEntry(url: root.appendingPathComponent("a.mp4"), name: "a.mp4", isDirectory: false)
        let second = DAVEntry(url: folder.url.appendingPathComponent("b.mp4"), name: "b.mp4", isDirectory: false)
        var previews: [[DAVEntry]] = []
        let all = try await ScopedQueueCollector.webDAV(root: root, fetch: { $0 == root ? [first, folder] : [second] }, progress: { _ in }, partial: { previews.append($0) })
        #expect(previews == [[first]])
        #expect(all == [first,second])
    }
}

extension WatchWorkspaceTests {
    @Test func playbackCheckpointSurvivesRelaunchAndCannotReviveRemovedHistory() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("library.json")
        var library = LibrarySnapshot(servers: [], directoryPreferences: [:], folderSortPreferences: [:], bookmarks: [],
            personalVideos: ["old": PersonalVideo(video: video("old"))], favorites: [], positions: [:],
            progressSnapshots: [:], episodeCatalog: [:])
        var update = PlaybackChanges(base: nil)
        let progress = ProgressSnapshot(position: 37, updatedAt: Date(), pending: true)
        update.record("v", progress: progress, history: PersonalVideo(video: video("v")), removed: ["old"])
        let writer = PlaybackChangeWriter()
        try await writer.save(update, for: file, sequence: 2)
        try await writer.save(PlaybackChanges(base: nil), for: file, sequence: 1)
        let loaded = try #require(PlaybackChanges.store(for: file).load()?.value)
        loaded.apply(to: &library)
        #expect(library.personalVideos["old"] == nil)
        #expect(library.positions["v"] == 37)
        #expect(library.progressSnapshots["v"]?.pending == true)
        library.progressBase = UUID()
        library.personalVideos["v"] = nil
        library.positions["v"] = nil
        loaded.apply(to: &library)
        #expect(library.positions["v"] == nil && library.personalVideos["v"] == nil)
    }
}
