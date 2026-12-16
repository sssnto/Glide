import Foundation

/// A projection of already available media. Opening Watch never starts a directory scan.
struct WatchWorkspace {
    let lead: Video?
    let resume: ContinueWatchingItem?
    let upNext: [ContinueWatchingItem]
    let shelf: [Video]

    init(history: [ContinueWatchingItem], current: [Video]) {
        resume = history.first
        lead = history.first?.video ?? current.first
        upNext = Array(history.dropFirst().prefix(7))
        var shown = Set(history.prefix(8).map(\.video.id))
        if let lead { shown.insert(lead.id) }
        var remaining: [Video] = []
        for video in current where shown.insert(video.id).inserted {
            remaining.append(video)
            if remaining.count == 8 { break }
        }
        shelf = remaining
    }
}

/// Search results have a scope, a content generation and a retry lifetime.
/// Favorites are a value snapshot. No sort, string joining or delimiter escaping per scroll.
struct LibraryQuery: Equatable {
    let scope: String
    let term: String
    let favorites: Set<String>?

    var positions: [String: Double]? = nil

    var enabled: Bool { !term.isEmpty || favorites != nil || positions != nil }

    struct Request: Equatable {
        let query: LibraryQuery
        let revision: UUID
        let loading: Bool
        let showingVideos: Bool
        let attempt: Int
    }

    func matches(_ videos: [Video]) async throws -> [Video] {
        var result: [Video] = []
        for (index, video) in videos.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            if let favorites, !favorites.contains(video.id) { continue }
            if let positions, !WatchProgress.canResume(position: positions[video.id] ?? video.resume, duration: video.duration) { continue }
            if term.isEmpty || video.title.localizedCaseInsensitiveContains(term) { result.append(video) }
        }
        return result
    }
}

/// Keep conversion, natural sorting and local path validation off the UI executor.
enum FileVideoIndex {
    /// A file scan can back recursive search and playback. Only project the
    /// immediate files into a mixed directory, keeping their existing sort.
    static func directChildren(_ videos: [Video], in directory: URL) async throws -> [Video] {
        let root = directory.standardized.pathComponents
        return try videos.filter { video in
            try Task.checkCancellation()
            guard let url = video.url else { return false }
            return url.deletingLastPathComponent().standardized.pathComponents == root
        }
    }

    static func video(_ entry: DAVEntry, server: MediaServer) throws -> Video {
        let relative = server.kind == .local ? try LocalMediaIdentity.relativePath(root: server.address, file: entry.url) : nil
        return Video(id: relative.map { LocalMediaIdentity.id(sourceID: server.id, relativePath: $0) } ?? server.id.uuidString + entry.id,
                     title: entry.name, subtitle: server.name, sourceID: server.id, url: entry.url,
                     artwork: entry.artwork, addedAt: entry.displayDate, localRelativePath: relative,
                     fileModifiedAt: entry.modifiedAt, fileSize: entry.fileSize)
    }

    static func prepare(_ entries: [DAVEntry], server: MediaServer, sort: VideoSort) async throws -> [Video] {
        let values = try entries.map { entry in
            try Task.checkCancellation()
            return try video(entry, server: server)
        }
        return try await ordered(values, by: sort)
    }

    static func ordered(_ videos: [Video], by sort: VideoSort) async throws -> [Video] {
        try Task.checkCancellation()
        let result = sort.sorted(videos)
        try Task.checkCancellation()
        return result
    }
}

/// The strip and the player share one ordered scope. In particular, another
/// history entry is never implicitly queued after a film.
struct WatchLineup {
    enum Scope: Equatable { case single, directory, series }
    let scope: Scope
    let videos: [Video]
    let index: Int
    var following: ArraySlice<Video> { videos.dropFirst(index + 1) }

    // Never build preview views for an entire remote directory.
    var previewIndices: Range<Int> { index..<min(index + 5, videos.count) }

    func focusing(_ offset: Int) -> Self {
        guard videos.indices.contains(offset) else { return self }
        return Self(scope: scope, videos: videos, index: offset)
    }

    private init(scope: Scope, videos: [Video], index: Int) {
        self.scope = scope
        self.videos = videos
        self.index = index
    }

    init(lead: Video, directory: [Video], episodes: [String: [Video]]) {
        if let key = ContinuousWatching.seriesKey(lead) {
            let sameSeries = (episodes[key] ?? []).filter {
                ContinuousWatching.seriesKey($0) == key && ($0.seasonNumber == 0) == (lead.seasonNumber == 0)
            }
            if let offset = sameSeries.firstIndex(where: { $0.id == lead.id }) {
                scope = .series
                videos = sameSeries
                index = offset
                return
            }
        } else if lead.mediaType != "Episode", !directory.isEmpty,
                  directory.first?.sourceID == lead.sourceID,
                  let offset = directory.firstIndex(where: { $0.id == lead.id }) {
            scope = .directory
            videos = directory
            index = offset
            return
        }
        scope = .single
        videos = [lead]
        index = 0
    }
}

/// A small, device-local list independent of the full library snapshot.
/// Relative local paths survive a security-scoped bookmark changing its root.
struct WatchPlaces: Codable, Equatable {
    private(set) var entries: [DirectoryBookmark] = []

    static func accepts(_ item: DirectoryBookmark, server: MediaServer) -> Bool {
        guard item.sourceID == server.id, item.accountID == nil || item.accountID == server.userID else { return false }
        switch server.kind {
        case .webDAV, .smb:
            return item.jellyPath.isEmpty && item.localPath == nil && item.davPath.allSatisfy {
                $0.user == nil && $0.password == nil && $0.query == nil && $0.fragment == nil &&
                DirectoryScope.contains(root: server.address, child: $0)
            }
        case .local:
            guard let relative = item.localPath else { return false }
            return !relative.hasPrefix("/") && !relative.split(separator: "/").contains { $0 == "." || $0 == ".." }
        case .jellyfin, .emby:
            return item.davPath.isEmpty && item.localPath == nil
        }
    }

    mutating func visit(_ item: DirectoryBookmark, on server: MediaServer) {
        guard Self.accepts(item, server: server), !item.name.isEmpty else { return }
        var clean = item
        clean.mode = nil
        clean.options = nil
        if server.kind == .local { clean.davPath = [] }
        // File sources with progress recording disabled only remember the
        // latest location, matching the browser's existing restore behavior.
        entries.removeAll {
            $0.id == clean.id || ($0.sourceID == server.id && server.kind.isFileSource && server.remembersPlayback != true)
        }
        entries.insert(clean, at: 0)
        entries = Array(entries.prefix(6))
    }

    mutating func forget(_ id: String) { entries.removeAll { $0.id == id } }
    mutating func removeSource(_ id: UUID) { entries.removeAll { $0.sourceID == id } }
}
