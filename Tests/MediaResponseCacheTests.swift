import Foundation
import Testing
@testable import GlideCore

struct MediaResponseCacheTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let server = MediaServer(name: "Test", kind: .webDAV, address: URL(string: "https://example.invalid/")!, username: "demo")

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
