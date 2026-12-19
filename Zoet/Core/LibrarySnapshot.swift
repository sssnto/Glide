import Foundation

struct LibrarySnapshot: Codable, Equatable {
    var servers: [MediaServer]
    var directoryPreferences: [String: BrowseOptions]
    var folderSortPreferences: [String: FolderSort]
    var bookmarks: [DirectoryBookmark]
    var personalVideos: [String: PersonalVideo]
    var favorites: Set<String>
    var positions: [String: Double]
    var progressSnapshots: [String: ProgressSnapshot]
    var episodeCatalog: [String: [Video]]
    var progressBase: UUID? = nil

    static func legacy(from defaults: UserDefaults) throws -> LibrarySnapshot {
        func value<T: Decodable>(_ key: String, _ fallback: T) throws -> T {
            guard let stored = defaults.object(forKey: key) else { return fallback }
            guard let data = stored as? Data else { throw MediaError.message("旧版本机数据无法读取：" + key) }
            return try JSONDecoder().decode(T.self, from: data)
        }
        let favorites = defaults.object(forKey: "favorites")
        let positions = defaults.object(forKey: "positions")
        guard favorites == nil || favorites is [String], positions == nil || positions is [String: Double] else {
            throw MediaError.message("旧版本机收藏或进度无法读取。")
        }
        return try LibrarySnapshot(servers: value("servers", []), directoryPreferences: value("directoryPreferences.v1", [:]),
            folderSortPreferences: value("folderSortPreferences.v1", [:]), bookmarks: value("directoryBookmarks.v1", []),
            personalVideos: value("personalVideos.v1", [:]), favorites: Set(favorites as? [String] ?? []),
            positions: positions as? [String: Double] ?? [:],
            progressSnapshots: value("progressSnapshots.v1", [:]), episodeCatalog: value("episodeCatalog.v1", [:]))
    }
}

// Deltas are valid only for the snapshot that produced them. A delayed write
// from a previous generation must never resurrect removed history or accounts.
struct PlaybackChanges: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        let position: Double
        let progress: ProgressSnapshot
        let history: PersonalVideo?
    }
    let base: UUID?
    var entries: [String: Entry] = [:]
    var removedHistory: Set<String> = []

    mutating func record(_ id: String, progress: ProgressSnapshot, history: PersonalVideo?, removed: Set<String> = []) {
        for key in removed {
            removedHistory.insert(key)
            if let old = entries[key] { entries[key] = Entry(position: old.position, progress: old.progress, history: nil) }
        }
        if history != nil { removedHistory.remove(id) }
        entries[id] = Entry(position: progress.position, progress: progress, history: history)
    }

    func apply(to snapshot: inout LibrarySnapshot) {
        guard snapshot.progressBase == base else { return }
        for id in removedHistory { snapshot.personalVideos[id] = nil }
        for (id, delta) in entries {
            snapshot.positions[id] = delta.position
            snapshot.progressSnapshots[id] = delta.progress
            snapshot.personalVideos[id] = delta.history
        }
    }

    static func store(for snapshot: URL) -> RecoverableStore<Self> {
        RecoverableStore(file: snapshot.appendingPathExtension("playback"))
    }
}

actor PlaybackChangeWriter {
    private var newest: UInt64 = 0
    func save(_ value: PlaybackChanges, for snapshot: URL, sequence: UInt64) throws {
        guard sequence > newest else { return }
        newest = sequence
        try PlaybackChanges.store(for: snapshot).save(value)
    }
}
