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

    var enabled: Bool { !term.isEmpty || favorites != nil }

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
            if term.isEmpty || video.title.localizedCaseInsensitiveContains(term) { result.append(video) }
        }
        return result
    }
}

/// Keep conversion, natural sorting and local path validation off the UI executor.
enum FileVideoIndex {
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
