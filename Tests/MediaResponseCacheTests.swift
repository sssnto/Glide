import Foundation
import Testing
@testable import GlideCore

struct MediaResponseCacheTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let server = MediaServer(name: "Test", kind: .webDAV, address: URL(string: "https://example.invalid/")!, username: "demo")
    private let jellyfin = MediaServer(name: "Media", kind: .jellyfin, address: URL(string: "https://example.invalid/jellyfin")!, username: "demo", userID: "user1")
    private let folder = MediaFolder(id: "home", name: "Family", primaryImageTag: "poster1")
    private let cover = FolderRotationCover(folderId: "home", itemId: "video-1", revision: String(repeating: "a", count: 64))

    @Test func coverIsBoundToAccountServerAndPoster() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        await cache.updateCover(cover, server: jellyfin, folder: folder, epoch: 0)
        let cold = MediaCache(directory: directory)
        #expect(await cold.savedCover(server: jellyfin, folder: folder) == cover)
        var other = jellyfin
        other.userID = "user2"
        #expect(await cold.savedCover(server: other, folder: folder) == nil)
        other = jellyfin
        other.address = other.address.appendingPathComponent("new")
        #expect(await cold.savedCover(server: other, folder: folder) == nil)
        var changed = folder
        changed.isLocked = true
        #expect(await cold.savedCover(server: jellyfin, folder: changed) == nil)
        changed.isLocked = false
        changed.primaryImageTag = "poster2"
        #expect(await cold.savedCover(server: jellyfin, folder: changed) == nil)
        let wrong = FolderRotationCover(folderId: "unrelated", itemId: cover.itemId, revision: cover.revision)
        await cold.updateCover(wrong, server: jellyfin, folder: folder, epoch: 0)
        #expect(await cold.savedCover(server: jellyfin, folder: folder) == cover)
    }

    @Test func coverRevisionCanChangeAndBeRevokedAcrossLaunches() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        await cache.updateCover(cover, server: jellyfin, folder: folder, epoch: 0)
        let restored = FolderRotationCover(folderId: folder.id, itemId: cover.itemId, revision: String(repeating: "b", count: 64))
        #expect(cover.previewURL(on: jellyfin) != restored.previewURL(on: jellyfin))
        await cache.updateCover(restored, server: jellyfin, folder: folder, epoch: 0)
        let cold = MediaCache(directory: directory)
        #expect(await cold.savedCover(server: jellyfin, folder: folder) == restored)
        await cold.updateCover(nil, server: jellyfin, folder: folder, epoch: 0)
        #expect(await cold.savedCover(server: jellyfin, folder: folder) == nil)
        #expect(await MediaCache(directory: directory).savedCover(server: jellyfin, folder: folder) == nil)
    }

    @Test func catalogRefreshPreservesCoverButClearBlocksLateWrites() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        let scope = MediaCache.rotationScope(jellyfin)
        let epoch = await cache.epoch(scope: scope)
        await cache.updateCover(cover, server: jellyfin, folder: folder, epoch: epoch)
        try await cache.storeThumbnail(Data([42]), scope: scope, key: "frame", epoch: epoch)
        await cache.clear(server: jellyfin, preservingRotationCovers: true)
        #expect(await cache.savedCover(server: jellyfin, folder: folder) == cover)
        #expect(await cache.cachedData(scope: scope, key: "frame", ttl: .infinity) == Data([42]))
        await cache.clear(server: jellyfin)
        await cache.updateCover(cover, server: jellyfin, folder: folder, epoch: epoch)
        #expect(await cache.savedCover(server: jellyfin, folder: folder) == nil)
        #expect(await cache.cachedData(scope: scope, key: "frame", ttl: .infinity) == nil)
    }

    @Test func discardingCorruptPreviewDoesNotEvictAReplacement() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        let scope = MediaCache.rotationScope(jellyfin)
        let bad = Data([0]), replacement = Data([42])
        try await cache.storeThumbnail(bad, scope: scope, key: "frame", epoch: 0)
        await cache.discard(scope: scope, key: "frame", matching: bad)
        #expect(await MediaCache(directory: directory).cachedData(scope: scope, key: "frame", ttl: .infinity) == nil)
        try await cache.storeThumbnail(replacement, scope: scope, key: "frame", epoch: 0)
        await cache.discard(scope: scope, key: "frame", matching: bad)
        #expect(await cache.cachedData(scope: scope, key: "frame", ttl: .infinity) == replacement)
    }

    @Test func pressureReleasesOnlyMemoryAndLeavesDiskAndEpochIntact() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        let scope = MediaCache.scope(server)
        let epoch = await cache.epoch(scope: scope)
        let initial = try await cache.data(scope: scope, key: "poster", ttl: 60) { Data([42]) }
        await cache.discardMemory()
        #expect(await cache.epoch(scope: scope) == epoch)
        #expect(await cache.cachedData(scope: scope, key: "poster", ttl: 60) == initial)
        try FileManager.default.removeItem(at: directory)
        await cache.discardMemory()
        #expect(await cache.cachedData(scope: scope, key: "poster", ttl: 60) == nil)
    }

    @Test func warmHitSurvivesDiskEvictionButHonorsTTLAndRefresh() async throws {
        let cache = MediaCache(directory: directory)
        let scope = MediaCache.scope(server)
        defer { try? FileManager.default.removeItem(at: directory) }
        let initial = try await cache.data(scope: scope, key: "poster", ttl: 60) { Data([1]) }
        let disk = MediaCache(directory: directory)
        #expect(await disk.cachedData(scope: scope, key: "poster", ttl: 60) == initial)
        try FileManager.default.removeItem(at: directory)
        #expect(await cache.cachedData(scope: scope, key: "poster", ttl: 60) == initial)
        #expect(await cache.cachedData(scope: scope, key: "poster", ttl: 0) == nil)
        let updated = try await cache.data(scope: scope, key: "poster", ttl: 60, refresh: true) { Data([2]) }
        #expect(updated == Data([2]))
        #expect(await cache.cachedData(scope: scope, key: "poster", ttl: 60) == updated)
    }

    @Test func clearingInvalidatesOutstandingThumbnailAndPreservesOtherSources() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        let scope = MediaCache.scope(server)
        let epoch = await cache.epoch(scope: scope)
        try await cache.storeThumbnail(Data([1]), scope: scope, key: "item", epoch: epoch)
        try await cache.storeThumbnail(Data([2]), scope: "other", key: "item", epoch: 0)
        await cache.clear(server: server)
        await #expect(throws: CancellationError.self) {
            try await cache.storeThumbnail(Data([3]), scope: scope, key: "item", epoch: epoch)
        }
        #expect(await cache.cachedData(scope: scope, key: "item", ttl: 60) == nil)
        #expect(await cache.cachedData(scope: "other", key: "item", ttl: 60) == Data([2]))
    }

    @Test func invalidatedRequestCannotOverwriteNewDownload() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = MediaCache(directory: directory)
        let scope = MediaCache.scope(server)
        let started = AsyncStream<Void>.makeStream()
        let gate = AsyncStream<Void>.makeStream()
        let stale = Task {
            try await cache.data(scope: scope, key: "item", ttl: 60) {
                started.continuation.finish()
                for await _ in gate.stream {}
                return Data([1])
            }
        }
        for await _ in started.stream {}
        await cache.clear(server: server)
        let value = try await cache.data(scope: scope, key: "item", ttl: 60) { Data([2]) }
        gate.continuation.finish()
        await #expect(throws: CancellationError.self) { try await stale.value }
        #expect(value == Data([2]))
        #expect(await cache.cachedData(scope: scope, key: "item", ttl: 60) == value)
    }
}
