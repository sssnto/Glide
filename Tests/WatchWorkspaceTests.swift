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

    @Test func previewWindowNeverReordersOrExpandsTheQueue() {
        let clips = (0..<100).map { video(String($0)) }
        let lineup = WatchLineup(lead: clips[7], directory: clips, episodes: [:])
        #expect(Array(lineup.previewIndices) == [7,8,9,10,11])
        let picked = lineup.focusing(9)
        #expect(picked.index == 9)
        #expect(picked.videos == clips)
        #expect(picked.following.first?.id == "10")
        #expect(lineup.focusing(-1).index == 7)
        #expect(lineup.focusing(100).index == 7)
        #expect(lineup.focusing(99).previewIndices.count == 1)
        let lone = WatchLineup(lead: video("other"), directory: clips, episodes: [:])
        #expect(lone.previewIndices == 0..<1)
    }

    @Test func unfinishedUsesLocalPositionOverRemoteProgressAndCombinesWithSearch() async throws {
        var values = ["a","b","c","d","e"].map(video)
        for i in values.indices { values[i].duration = 100; values[i].resume = 12 }
        values[4].title = "Other"
        let filter = LibraryQuery(scope: "test", term: "clip", favorites: nil,
                                  positions: ["a": 0, "b": 96, "c": 5])
        #expect(filter.enabled)
        let filtered = try await filter.matches(values)
        #expect(filtered.map(\.id) == ["c","d"])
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

extension WatchWorkspaceTests {
    @Test func lineupKeepsCurrentPositionAndDoesNotQueueUnrelatedHistory() {
        let items = ["a","b","c","d"].map(video)
        let feed = WatchLineup(lead: items[1], directory: items, episodes: [:])
        #expect(feed.scope == .directory)
        #expect(feed.following.map(\.id) == ["c","d"])
        #expect(feed.videos[feed.index] == items[1])
        let isolated = WatchLineup(lead: video("other"), directory: items, episodes: [:])
        #expect(isolated.scope == .single && isolated.following.isEmpty)
        #expect(WatchLineup(lead: items[3], directory: items, episodes: [:]).following.isEmpty)
    }

    @Test func episodesDoNotIncludeExtrasOrAnotherServer() throws {
        let source = UUID()
        func episode(_ id: String, _ season: Int = 1, _ server: UUID? = nil) -> Video {
            Video(id: id, title: id, subtitle: "", sourceID: server ?? source, mediaType: "Episode", seriesID: "show", seasonNumber: season)
        }
        let lead = episode("one")
        let key = try #require(ContinuousWatching.seriesKey(lead))
        let catalog = [key: [episode("first special",0),lead,episode("other",1,UUID()),episode("two"),episode("extra",0)]]
        let lineup = WatchLineup(lead: lead, directory: [lead, video("film")], episodes: catalog)
        #expect(lineup.scope == .series && lineup.following.map(\.id) == ["two"])
        let specials = WatchLineup(lead: episode("first special",0), directory: [], episodes: catalog)
        #expect(specials.following.map(\.id) == ["extra"])
        #expect(WatchLineup(lead: lead, directory: [lead,video("film")], episodes: [:]).scope == .single)
    }

    @Test func recentDirectoriesAreBoundedReorderableAndAccountScoped() throws {
        var source = MediaServer(name: "Test", kind: .jellyfin, address: URL(string: "https://example.invalid")!, username: "", userID: "one")
        func entry(_ name: String) -> DirectoryBookmark {
            DirectoryBookmark(sourceID: source.id, name: name, jellyPath: [.init(id: name, name: name)], davPath: [], mode: .random, accountID: "one")
        }
        var places = WatchPlaces()
        for i in 1...9 { places.visit(entry(String(i)), on: source) }
        places.visit(entry("6"), on: source)
        #expect(places.entries.map(\.name) == ["6","9","8","7","5","4"])
        #expect(places.entries.first?.mode == nil)
        let data = try JSONEncoder().encode(places)
        #expect(try JSONDecoder().decode(WatchPlaces.self, from: data) == places)
        source.userID = "two"
        #expect(!WatchPlaces.accepts(entry("6"), server: source))
        places.forget(entry("9").id)
        #expect(places.entries.count == 5)
        places.removeSource(source.id)
        #expect(places.entries.isEmpty)
    }

    @Test func networkPlacesValidateRootsAndRespectFilePrivacy() {
        for kind in [SourceKind.smb, .webDAV] {
            let scheme = kind == .smb ? "smb" : "https"
            let root = URL(string: scheme + "://example.invalid/media/")!
            let server = MediaServer(name: "Share", kind: kind, address: root, username: "")
            var places = WatchPlaces()
            for path in ["media/a","media/b","other/c","media/b?token=secret"] {
                let url = URL(string: scheme + "://example.invalid/" + path)!
                let item = DirectoryBookmark(sourceID: server.id, name: url.lastPathComponent, jellyPath: [], davPath: [url])
                places.visit(item, on: server)
            }
            #expect(places.entries.map(\.name) == ["b"])
            #expect(places.entries.first?.davPath.last?.query == nil)
        }
    }
}
