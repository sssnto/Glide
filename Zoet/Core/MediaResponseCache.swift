import Foundation
import CryptoKit

/// Purgeable, account-scoped bytes. Callers provide sanitized metadata or artwork.
/// A cache hit in memory needs neither a file stat nor a SHA-256 computation.
actor MediaCache {
    static let shared = MediaCache()

    private final class Entry {
        let data: Data
        let date: Date
        init(_ data: Data, date: Date) { self.data = data; self.date = date }
        func isFresh(at now: Date, ttl: TimeInterval) -> Bool {
            let age = now.timeIntervalSince(date)
            return age >= 0 && age < ttl
        }
    }

    private struct FlightKey: Hashable {
        let scope: String
        let key: String
        let epoch: Int
    }

    private let memory = NSCache<NSString, Entry>()
    private var flights: [FlightKey: Task<Data, Error>] = [:]
    private var versions: [String: Int] = [:]
    private let root: URL

    init(directory: URL? = nil) {
        root = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GlideMediaCache-v1")
        memory.totalCostLimit = 32 * 1024 * 1024
        memory.countLimit = 1024
    }

    static func scope(_ server: MediaServer) -> String {
        server.id.uuidString + "-" + server.kind.rawValue + "-" + (server.userID ?? "dav")
    }

    // Revision-addressed images survive catalog invalidation. Both the small
    // per-folder reference and the shared JPEG still count toward the disk cap.
    static func rotationScope(_ server: MediaServer) -> String {
        "rotation-" + scope(server)
    }

    private func coverKey(_ server: MediaServer, _ folder: MediaFolder) -> String {
        ["folder-cover-v1", server.address.absoluteString, folder.id, folder.primaryImageTag ?? ""]
            .joined(separator: "\u{0}")
    }

    func savedCover(server: MediaServer, folder: MediaFolder) -> FolderRotationCover? {
        guard server.kind == .jellyfin, folder.checksRotationCover,
              let bytes = cachedData(scope: Self.rotationScope(server), key: coverKey(server, folder), ttl: .infinity),
              let cover = try? JSONDecoder().decode(FolderRotationCover.self, from: bytes),
              cover.folderId == folder.id, cover.valid else { return nil }
        return cover
    }

    /// A successful empty lookup revokes the previous association. A timeout
    /// must leave it untouched. Never persist a URL or authentication header.
    func updateCover(_ cover: FolderRotationCover?, server: MediaServer, folder: MediaFolder, epoch: Int) {
        let scope = Self.rotationScope(server)
        guard !Task.isCancelled, server.kind == .jellyfin, folder.checksRotationCover,
              self.epoch(scope: scope) == epoch else { return }
        let key = coverKey(server, folder)
        if let cover {
            guard cover.valid, cover.folderId == folder.id, savedCover(server: server, folder: folder) != cover,
                  let data = try? JSONEncoder().encode(cover) else { return }
            try? store(data, scope: scope, key: key)
        } else if savedCover(server: server, folder: folder) != nil {
            discard(scope: scope, key: key)
        }
    }

    func discard(scope: String, key: String, matching data: Data? = nil) {
        if let data, cachedData(scope: scope, key: key, ttl: .infinity) != data { return }
        memory.removeObject(forKey: (scope + ":" + key) as NSString)
        try? FileManager.default.removeItem(at: file(scope: scope, key: key))
    }

    private func file(scope: String, key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(scope).appendingPathComponent(hash)
    }

    func cachedData(scope: String, key: String, ttl: TimeInterval) -> Data? {
        guard ttl > 0 else { return nil }
        let identity = (scope + ":" + key) as NSString
        let now = Date()
        if let cached = memory.object(forKey: identity) {
            return cached.isFresh(at: now, ttl: ttl) ? cached.data : nil
        }
        let url = file(scope: scope, key: key)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date, now >= date, now.timeIntervalSince(date) < ttl,
              let data = try? Data(contentsOf: url) else { return nil }
        memory.setObject(Entry(data, date: date), forKey: identity, cost: data.count)
        return data
    }

    func epoch(scope: String) -> Int { versions[scope, default: 0] }

    private func store(_ data: Data, scope: String, key: String) throws {
        let url = file(scope: scope, key: key)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        memory.setObject(Entry(data, date: Date()), forKey: (scope + ":" + key) as NSString, cost: data.count)
        trim()
    }

    func storeThumbnail(_ data: Data, scope: String, key: String, epoch: Int) throws {
        guard epoch == self.epoch(scope: scope) else { throw CancellationError() }
        guard data.count <= 2 * 1024 * 1024 else { throw MediaError.message("视频预览图片过大。") }
        try store(data, scope: scope, key: key)
    }

    func data(scope: String, key: String, ttl: TimeInterval, refresh: Bool = false,
              fetch: @escaping @Sendable () async throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        if !refresh, let value = cachedData(scope: scope, key: key, ttl: ttl) { return value }
        let id = FlightKey(scope: scope, key: key, epoch: epoch(scope: scope))
        if let existing = flights[id] {
            let value = try await existing.value
            try Task.checkCancellation()
            guard id.epoch == epoch(scope: scope) else { throw CancellationError() }
            return value
        }
        let task = Task { try await fetch() }
        flights[id] = task
        defer { flights[id] = nil }
        let data = try await task.value
        guard id.epoch == epoch(scope: scope) else { throw CancellationError() }
        if data.count <= 15 * 1024 * 1024 { try? store(data, scope: scope, key: key) }
        try Task.checkCancellation()
        return data
    }

    /// Keep disk contents, authentication epochs and in-flight reads intact.
    func discardMemory() { memory.removeAllObjects() }

    func clear(server: MediaServer, preservingRotationCovers: Bool = false) {
        clear(scope: Self.scope(server))
        if !preservingRotationCovers { clear(scope: Self.rotationScope(server)) }
        memory.removeAllObjects()
    }

    private func clear(scope: String) {
        versions[scope, default: 0] += 1
        for (id, task) in flights where id.scope == scope { task.cancel() }
        try? FileManager.default.removeItem(at: root.appendingPathComponent(scope))
    }

    private var lastTrim = Date.distantPast
    private func trim() {
        guard Date().timeIntervalSince(lastTrim) > 60 else { return }; lastTrim = Date()
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return }
        var entries: [(URL, Int, Date)] = []; var size = 0
        for case let url as URL in files {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let bytes = v.fileSize ?? 0; size += bytes; entries.append((url, bytes, v.contentModificationDate ?? .distantPast))
        }
        for entry in entries.sorted(by: { $0.2 < $1.2 }) where size > 256 * 1024 * 1024 {
            try? FileManager.default.removeItem(at: entry.0); size -= entry.1
        }
    }
}
