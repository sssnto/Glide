import CryptoKit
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

// MARK: - iCloud Cross-Device Sync & Encrypted Backup Archive

struct SyncedStreamLink: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var url: URL
    var createdAt: Date
}

struct CloudSyncEnvelope: Codable, Equatable, Sendable {
    enum Shard: String, CaseIterable, Sendable {
        case servers = "zoet.sync.v1.servers"
        case progress = "zoet.sync.v1.progress"
        case discovery = "zoet.sync.v1.discovery"
        case highlights = "zoet.sync.v1.highlights"
    }

    static let maxShardBytes = 220_000
    static let maxPositions = 1_500
    static let maxBookmarks = 100
    static let maxMoments = 500
    static let maxChannels = 50
    static let maxTombstones = 500

    var remoteServers: [MediaServer] = []
    var deletedServerIDs: [UUID: TimeInterval] = [:]
    var favorites: Set<String> = []
    var removedFavorites: [String: TimeInterval] = [:]
    var positions: [String: Double] = [:]
    var positionTimestamps: [String: TimeInterval] = [:]
    var bookmarks: [DirectoryBookmark] = []
    var channels: [PrivateChannel] = []
    var timeScopes: [DiscoveryScope] = []
    var moments: [MediaMoment] = []
    var clips: ClipLibrarySnapshot = ClipLibrarySnapshot()
    var streamLinks: [SyncedStreamLink] = []
    var updatedAt: TimeInterval = 0

    var isEmpty: Bool {
        remoteServers.isEmpty && deletedServerIDs.isEmpty && favorites.isEmpty && removedFavorites.isEmpty
            && positions.isEmpty && bookmarks.isEmpty && channels.isEmpty && timeScopes.isEmpty
            && moments.isEmpty && clips.clips.isEmpty && clips.collections.isEmpty && streamLinks.isEmpty
            && updatedAt == 0
    }

    func sanitized() -> CloudSyncEnvelope {
        var copy = self
        let localIDs = Set(copy.remoteServers.filter { $0.kind == .local }.map(\.id))
        copy.remoteServers = copy.remoteServers.compactMap { server in
            guard server.kind != .local else { return nil }
            var clean = server
            clean.localBookmark = nil
            return clean
        }
        let allowedServerIDs = Set(copy.remoteServers.map(\.id))
        copy.bookmarks = Array(copy.bookmarks.filter { !localIDs.contains($0.sourceID) && $0.localPath == nil }.prefix(Self.maxBookmarks))
        copy.channels = Array(copy.channels.compactMap { channel -> PrivateChannel? in
            var c = channel
            c.scopes = c.scopes.filter { scope in
                guard let id = scope.sourceID else { return scope.kind == .demo }
                return !localIDs.contains(id) && (allowedServerIDs.isEmpty || !copy.deletedServerIDs.keys.contains(id))
            }
            return c.scopes.isEmpty ? nil : c
        }.prefix(Self.maxChannels))
        copy.timeScopes = Array(copy.timeScopes.filter { scope in
            guard let id = scope.sourceID else { return scope.kind == .demo }
            return !localIDs.contains(id)
        }.prefix(16))
        copy.moments = Array(copy.moments.filter { moment in
            moment.reference.kind != .local && moment.reference.kind != .offline
                && !(moment.video.sourceID.map { localIDs.contains($0) } ?? false)
        }.prefix(Self.maxMoments))
        copy.clips.clips = Array(copy.clips.clips.filter { clip in
            clip.moment.reference.kind != .local && clip.moment.reference.kind != .offline
                && !(clip.moment.video.sourceID.map { localIDs.contains($0) } ?? false)
        }.prefix(1000))
        let validClipIDs = Set(copy.clips.clips.map(\.id))
        copy.clips.collections = Array(copy.clips.collections.map { collection in
            var c = collection
            c.clipIDs = Array(c.clipIDs.filter { validClipIDs.contains($0) }.prefix(100))
            if let cover = c.coverID, !c.clipIDs.contains(cover) { c.coverID = nil }
            if let cursor = c.cursor, !c.clipIDs.contains(cursor.clipID) { c.cursor = nil }
            return c
        }.prefix(100))
        copy.streamLinks = Array(copy.streamLinks.filter { link in
            ["http", "https"].contains(link.url.scheme?.lowercased() ?? "") && link.url.host != nil
        }.prefix(200))
        copy.trimPositions(limit: Self.maxPositions)
        if copy.deletedServerIDs.count > Self.maxTombstones {
            let kept = copy.deletedServerIDs.sorted { $0.value > $1.value }.prefix(Self.maxTombstones)
            copy.deletedServerIDs = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        if copy.removedFavorites.count > Self.maxTombstones {
            let kept = copy.removedFavorites.sorted { $0.value > $1.value }.prefix(Self.maxTombstones)
            copy.removedFavorites = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        return copy
    }

    private mutating func trimPositions(limit: Int) {
        positions = positions.filter { $0.value.isFinite && $0.value >= 0 }
        guard positions.count > limit else { return }
        let ordered = positions.keys.sorted { lhs, rhs in
            let lt = positionTimestamps[lhs] ?? 0
            let rt = positionTimestamps[rhs] ?? 0
            if lt != rt { return lt > rt }
            let lp = positions[lhs] ?? 0
            let rp = positions[rhs] ?? 0
            if lp != rp { return lp > rp }
            return lhs < rhs
        }
        let kept = Set(ordered.prefix(limit))
        positions = positions.filter { kept.contains($0.key) }
        positionTimestamps = positionTimestamps.filter { kept.contains($0.key) }
    }

    static func merge(local rawLocal: CloudSyncEnvelope, remote rawRemote: CloudSyncEnvelope) -> CloudSyncEnvelope {
        let local = rawLocal.sanitized()
        let remote = rawRemote.sanitized()
        if local.isEmpty { return remote }
        if remote.isEmpty { return local }

        var result = CloudSyncEnvelope()
        result.updatedAt = max(local.updatedAt, remote.updatedAt)

        // 1. Deleted server tombstones (latest timestamp wins).
        var deleted = local.deletedServerIDs
        for (id, ts) in remote.deletedServerIDs {
            deleted[id] = max(deleted[id] ?? 0, ts)
        }
        result.deletedServerIDs = deleted

        // 2. Remote servers (apply tombstones + deduplicate by ID and by (kind, normalizedAddress, username)).
        func serverIdentity(_ server: MediaServer) -> String {
            let addr = server.address.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            return "\(server.kind.rawValue)|\(addr)|\(server.username.lowercased())"
        }

        let preferLocal = local.updatedAt >= remote.updatedAt
        let primaryServers = preferLocal ? local.remoteServers : remote.remoteServers
        let secondaryServers = preferLocal ? remote.remoteServers : local.remoteServers

        var mergedServers: [MediaServer] = []
        var seenServerIDs = Set<UUID>()
        var seenIdentities = Set<String>()
        for server in primaryServers + secondaryServers {
            guard server.kind != .local, deleted[server.id] == nil else { continue }
            let identity = serverIdentity(server)
            guard seenServerIDs.insert(server.id).inserted, seenIdentities.insert(identity).inserted else { continue }
            var clean = server
            clean.localBookmark = nil
            mergedServers.append(clean)
        }
        result.remoteServers = mergedServers

        // 3. Favorites & removed tombstones.
        var removedFavs = local.removedFavorites
        for (id, ts) in remote.removedFavorites {
            removedFavs[id] = max(removedFavs[id] ?? 0, ts)
        }
        var mergedFavs = local.favorites.union(remote.favorites)
        for (id, removedAt) in removedFavs {
            let localReadded = local.favorites.contains(id) && local.updatedAt > removedAt
            let remoteReadded = remote.favorites.contains(id) && remote.updatedAt > removedAt
            if !localReadded && !remoteReadded {
                mergedFavs.remove(id)
            }
        }
        result.favorites = mergedFavs
        result.removedFavorites = removedFavs

        // 4. Playback positions & timestamps.
        let allPositionIDs = Set(local.positions.keys).union(remote.positions.keys)
        for id in allPositionIDs {
            let lp = local.positions[id]
            let rp = remote.positions[id]
            let lt = local.positionTimestamps[id]
            let rt = remote.positionTimestamps[id]
            switch (lp, rp) {
            case let (l?, r?):
                if let lt, let rt, lt != rt {
                    if lt > rt { result.positions[id] = l; result.positionTimestamps[id] = lt }
                    else { result.positions[id] = r; result.positionTimestamps[id] = rt }
                } else if let lt, lt > 0, rt == nil {
                    result.positions[id] = l; result.positionTimestamps[id] = lt
                } else if let rt, rt > 0, lt == nil {
                    result.positions[id] = r; result.positionTimestamps[id] = rt
                } else {
                    result.positions[id] = max(l, r)
                    if let ts = lt ?? rt { result.positionTimestamps[id] = ts }
                }
            case let (l?, nil):
                result.positions[id] = l
                if let lt { result.positionTimestamps[id] = lt }
            case let (nil, r?):
                result.positions[id] = r
                if let rt { result.positionTimestamps[id] = rt }
            case (nil, nil):
                break
            }
        }

        // 5. Bookmarks.
        var seenBookmarks = Set<String>()
        result.bookmarks = (local.bookmarks + remote.bookmarks).filter { bookmark in
            deleted[bookmark.sourceID] == nil && bookmark.localPath == nil && seenBookmarks.insert(bookmark.id).inserted
        }

        // 6. Channels & Time scopes.
        var channelsByID: [UUID: PrivateChannel] = [:]
        var channelOrder: [UUID] = []
        for channel in (preferLocal ? local.channels + remote.channels : remote.channels + local.channels) {
            if var existing = channelsByID[channel.id] {
                for (videoID, date) in channel.lastStarted {
                    if let old = existing.lastStarted[videoID] {
                        if date > old { existing.lastStarted[videoID] = date }
                    } else {
                        existing.lastStarted[videoID] = date
                    }
                }
                channelsByID[channel.id] = existing
            } else {
                var clean = channel
                clean.scopes = clean.scopes.filter { $0.sourceID.map { deleted[$0] == nil } ?? true }
                guard !clean.scopes.isEmpty else { continue }
                channelsByID[channel.id] = clean
                channelOrder.append(channel.id)
            }
        }
        result.channels = channelOrder.compactMap { channelsByID[$0] }

        let primaryScopes = preferLocal ? (local.timeScopes.isEmpty ? remote.timeScopes : local.timeScopes)
            : (remote.timeScopes.isEmpty ? local.timeScopes : remote.timeScopes)
        result.timeScopes = primaryScopes.filter { $0.sourceID.map { deleted[$0] == nil } ?? true }

        // 7. Moments.
        var momentsByID: [UUID: MediaMoment] = [:]
        for moment in local.moments + remote.moments {
            if let sourceID = moment.video.sourceID, deleted[sourceID] != nil { continue }
            if let existing = momentsByID[moment.id] {
                if moment.createdAt > existing.createdAt { momentsByID[moment.id] = moment }
            } else {
                momentsByID[moment.id] = moment
            }
        }
        result.moments = momentsByID.values.sorted { $0.createdAt > $1.createdAt }

        // 8. Clips & collections.
        var clipsByID: [UUID: MediaClip] = [:]
        var clipOrder: [UUID] = []
        for clip in local.clips.clips + remote.clips.clips {
            if let sourceID = clip.moment.video.sourceID, deleted[sourceID] != nil { continue }
            if clipsByID[clip.id] == nil {
                clipsByID[clip.id] = clip
                clipOrder.append(clip.id)
            } else if clip.moment.createdAt > (clipsByID[clip.id]?.moment.createdAt ?? .distantPast) {
                clipsByID[clip.id] = clip
            }
        }
        let mergedClips = clipOrder.compactMap { clipsByID[$0] }
        let validClipIDs = Set(mergedClips.map(\.id))

        var collectionsByID: [UUID: ClipCollection] = [:]
        var collectionOrder: [UUID] = []
        for collection in (preferLocal ? local.clips.collections + remote.clips.collections : remote.clips.collections + local.clips.collections) {
            if var existing = collectionsByID[collection.id] {
                var seen = Set(existing.clipIDs)
                for cid in collection.clipIDs where validClipIDs.contains(cid) && seen.insert(cid).inserted {
                    existing.clipIDs.append(cid)
                }
                if existing.coverID == nil, let cover = collection.coverID, existing.clipIDs.contains(cover) {
                    existing.coverID = cover
                }
                if existing.cursor == nil, let cursor = collection.cursor, existing.clipIDs.contains(cursor.clipID) {
                    existing.cursor = cursor
                }
                collectionsByID[collection.id] = existing
            } else {
                var clean = collection
                clean.clipIDs = clean.clipIDs.filter { validClipIDs.contains($0) }
                collectionsByID[collection.id] = clean
                collectionOrder.append(collection.id)
            }
        }
        result.clips = ClipLibrarySnapshot(clips: mergedClips, collections: collectionOrder.compactMap { collectionsByID[$0] })

        // 9. Public stream links.
        var linksByID: [UUID: SyncedStreamLink] = [:]
        var seenURLs = Set<String>()
        for link in (local.streamLinks + remote.streamLinks).sorted(by: { $0.createdAt > $1.createdAt }) {
            let urlKey = link.url.absoluteString.lowercased()
            if linksByID[link.id] == nil && seenURLs.insert(urlKey).inserted {
                linksByID[link.id] = link
            }
        }
        result.streamLinks = linksByID.values.sorted { $0.createdAt > $1.createdAt }

        return result.sanitized()
    }

    // MARK: Compression & KVS Shards

    static func compress(_ data: Data) throws -> Data {
        try (data as NSData).compressed(using: .lzfse) as Data
    }

    static func decompress(_ data: Data) throws -> Data {
        try (data as NSData).decompressed(using: .lzfse) as Data
    }

    private struct ServersShard: Codable {
        var remoteServers: [MediaServer]
        var deletedServerIDs: [UUID: TimeInterval]
        var bookmarks: [DirectoryBookmark]
        var streamLinks: [SyncedStreamLink]
        var updatedAt: TimeInterval
    }

    private struct ProgressShard: Codable {
        var favorites: Set<String>
        var removedFavorites: [String: TimeInterval]
        var positions: [String: Double]
        var positionTimestamps: [String: TimeInterval]
        var updatedAt: TimeInterval
    }

    private struct DiscoveryShard: Codable {
        var channels: [PrivateChannel]
        var timeScopes: [DiscoveryScope]
        var updatedAt: TimeInterval
    }

    private struct HighlightsShard: Codable {
        var moments: [MediaMoment]
        var clips: ClipLibrarySnapshot
        var updatedAt: TimeInterval
    }

    func encodedShards() throws -> [Shard: Data] {
        let clean = sanitized()
        let encoder = JSONEncoder()

        func encodeBounded<T: Encodable>(_ value: T) throws -> Data {
            let compressed = try Self.compress(try encoder.encode(value))
            guard compressed.count < Self.maxShardBytes else {
                throw MediaError.message("同步分片超出 iCloud 单键容量上限。")
            }
            return compressed
        }

        let serversData = try encodeBounded(ServersShard(
            remoteServers: clean.remoteServers,
            deletedServerIDs: clean.deletedServerIDs,
            bookmarks: clean.bookmarks,
            streamLinks: clean.streamLinks,
            updatedAt: clean.updatedAt
        ))

        var progressCopy = clean
        var progressData = try Self.compress(try encoder.encode(ProgressShard(
            favorites: progressCopy.favorites,
            removedFavorites: progressCopy.removedFavorites,
            positions: progressCopy.positions,
            positionTimestamps: progressCopy.positionTimestamps,
            updatedAt: progressCopy.updatedAt
        )))
        var limit = Self.maxPositions
        while progressData.count >= Self.maxShardBytes && limit > 100 {
            limit /= 2
            progressCopy.trimPositions(limit: limit)
            progressData = try Self.compress(try encoder.encode(ProgressShard(
                favorites: progressCopy.favorites,
                removedFavorites: progressCopy.removedFavorites,
                positions: progressCopy.positions,
                positionTimestamps: progressCopy.positionTimestamps,
                updatedAt: progressCopy.updatedAt
            )))
        }
        guard progressData.count < Self.maxShardBytes else {
            throw MediaError.message("播放进度数据超出 iCloud 单键容量上限。")
        }

        let discoveryData = try encodeBounded(DiscoveryShard(
            channels: clean.channels,
            timeScopes: clean.timeScopes,
            updatedAt: clean.updatedAt
        ))

        var momentsSlice = clean.moments
        var clipsSlice = clean.clips
        var highlightsData = try Self.compress(try encoder.encode(HighlightsShard(
            moments: momentsSlice,
            clips: clipsSlice,
            updatedAt: clean.updatedAt
        )))
        while highlightsData.count >= Self.maxShardBytes && (momentsSlice.count > 50 || clipsSlice.clips.count > 50) {
            if momentsSlice.count > 50 { momentsSlice = Array(momentsSlice.prefix(momentsSlice.count / 2)) }
            if clipsSlice.clips.count > 50 {
                clipsSlice.clips = Array(clipsSlice.clips.prefix(clipsSlice.clips.count / 2))
                let valid = Set(clipsSlice.clips.map(\.id))
                clipsSlice.collections = clipsSlice.collections.map { c in
                    var next = c; next.clipIDs = next.clipIDs.filter { valid.contains($0) }; return next
                }
            }
            highlightsData = try Self.compress(try encoder.encode(HighlightsShard(
                moments: momentsSlice,
                clips: clipsSlice,
                updatedAt: clean.updatedAt
            )))
        }
        guard highlightsData.count < Self.maxShardBytes else {
            throw MediaError.message("时刻与片段数据超出 iCloud 单键容量上限。")
        }

        return [
            .servers: serversData,
            .progress: progressData,
            .discovery: discoveryData,
            .highlights: highlightsData
        ]
    }

    static func decodeShards(_ shards: [Shard: Data]) -> CloudSyncEnvelope {
        let decoder = JSONDecoder()
        var envelope = CloudSyncEnvelope()
        if let raw = shards[.servers], let data = try? decompress(raw),
           let shard = try? decoder.decode(ServersShard.self, from: data) {
            envelope.remoteServers = shard.remoteServers
            envelope.deletedServerIDs = shard.deletedServerIDs
            envelope.bookmarks = shard.bookmarks
            envelope.streamLinks = shard.streamLinks
            envelope.updatedAt = max(envelope.updatedAt, shard.updatedAt)
        }
        if let raw = shards[.progress], let data = try? decompress(raw),
           let shard = try? decoder.decode(ProgressShard.self, from: data) {
            envelope.favorites = shard.favorites
            envelope.removedFavorites = shard.removedFavorites
            envelope.positions = shard.positions
            envelope.positionTimestamps = shard.positionTimestamps
            envelope.updatedAt = max(envelope.updatedAt, shard.updatedAt)
        }
        if let raw = shards[.discovery], let data = try? decompress(raw),
           let shard = try? decoder.decode(DiscoveryShard.self, from: data) {
            envelope.channels = shard.channels
            envelope.timeScopes = shard.timeScopes
            envelope.updatedAt = max(envelope.updatedAt, shard.updatedAt)
        }
        if let raw = shards[.highlights], let data = try? decompress(raw),
           let shard = try? decoder.decode(HighlightsShard.self, from: data) {
            envelope.moments = shard.moments
            envelope.clips = shard.clips
            envelope.updatedAt = max(envelope.updatedAt, shard.updatedAt)
        }
        return envelope.sanitized()
    }
}

enum ZoetBackupArchive {
    static let magic = Data("ZOETBK01".utf8)
    static let saltLength = 16
    static let iterations = 50_000

    struct Payload: Codable, Equatable, Sendable {
        var createdAt: Date
        var appVersion: String
        var syncEnvelope: CloudSyncEnvelope
        var credentials: [String: String]? = nil
    }

    static func encrypt(_ payload: Payload, password: String) throws -> Data {
        guard password.count >= 4 else {
            throw MediaError.message("请设置至少 4 个字符的备份口令。")
        }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let key = deriveKey(password: password, salt: salt)
        let json = try JSONEncoder().encode(payload)
        let compressed = try CloudSyncEnvelope.compress(json)
        let sealed = try AES.GCM.seal(compressed, using: key)
        guard let combined = sealed.combined else {
            throw MediaError.message("无法生成加密备份数据。")
        }
        var output = Data(capacity: magic.count + salt.count + combined.count)
        output.append(magic)
        output.append(salt)
        output.append(combined)
        return output
    }

    static func decrypt(_ data: Data, password: String) throws -> Payload {
        let invalid = MediaError.message("备份口令错误或备份文件已损坏。")
        guard !password.isEmpty,
              data.count > magic.count + saltLength + 28,
              data.prefix(magic.count) == magic else {
            throw invalid
        }
        let saltStart = magic.count
        let saltEnd = saltStart + saltLength
        let salt = data[saltStart..<saltEnd]
        let combined = data[saltEnd...]
        let key = deriveKey(password: password, salt: Data(salt))
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            let compressed = try AES.GCM.open(box, using: key)
            let json = try CloudSyncEnvelope.decompress(compressed)
            return try JSONDecoder().decode(Payload.self, from: json)
        } catch {
            throw invalid
        }
    }

    /// Standard single-block PBKDF2-HMAC-SHA256 (32-byte / 256-bit key).
    private static func deriveKey(password: String, salt: Data) -> SymmetricKey {
        let passwordKey = SymmetricKey(data: Data(password.utf8))
        var blockInput = salt
        blockInput.append(contentsOf: [0, 0, 0, 1])
        var u = Data(HMAC<SHA256>.authenticationCode(for: blockInput, using: passwordKey))
        var derived = [UInt8](u)
        for _ in 1..<iterations {
            u = Data(HMAC<SHA256>.authenticationCode(for: u, using: passwordKey))
            for i in 0..<derived.count {
                derived[i] ^= u[i]
            }
        }
        return SymmetricKey(data: Data(derived))
    }
}
