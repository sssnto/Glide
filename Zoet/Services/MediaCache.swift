import Foundation
import UIKit
import ImageIO

actor ArtworkCache {
    static let shared = ArtworkCache()
    private let rotationGate = ArtworkWorkGate(limit: 2)
    private let decoded = NSCache<NSString, UIImage>()
    init() { decoded.totalCostLimit = 48 * 1024 * 1024 }
    func image(server: MediaServer, url: URL, pixels: Int, version: String = "", cachedOnly: Bool = false) async throws -> UIImage {
        guard ServerURL.sameOrigin(server.address, url) else { throw MediaError.message("图片地址与媒体来源不匹配。") }
        let rotation = server.kind == .jellyfin && url.path.hasSuffix("/RotationPreview")
        let scope = rotation ? MediaCache.rotationScope(server) : MediaCache.scope(server)
        let resource = "art:" + url.absoluteString + version
        let key = scope + resource + ":" + String(pixels)
        if let value = decoded.object(forKey: key as NSString) { return value }
        let ttl: TimeInterval = rotation ? .infinity : 7 * 86400
        if rotation || cachedOnly, let data = await MediaCache.shared.cachedData(scope: scope, key: resource, ttl: ttl) {
            do { return try decode(data, pixels: pixels, key: key) }
            catch is MediaError {
                // A corrupt file must not poison this immutable revision forever.
                await MediaCache.shared.discard(scope: scope, key: resource, matching: data)
            }
        }
        guard !cachedOnly else { throw URLError(.resourceUnavailable) }
        let permit: ArtworkWorkGate.Permit?
        if rotation {
            // Fast scrolling cancels waiting tiles. Only two uncached preview
            // requests can reach the server, where extraction is also serial.
            try await Task.sleep(for: .milliseconds(200))
            permit = try await rotationGate.acquire(key: MediaCache.scope(server) + url.absoluteString + version)
        } else { permit = nil }
        defer { if let permit { Task { await rotationGate.release(permit) } } }
        try Task.checkCancellation()
        if let value = decoded.object(forKey: key as NSString) { return value }
        guard let credential = Credentials.read(server.id) else { throw MediaError.message("请重新登录。") }
        let data = try await MediaCache.shared.data(scope: scope, key: resource, ttl: ttl) {
            if server.kind == .smb { return try await SMBSourceProvider.image(server: server, url: url) }
            let header = server.kind.isCatalogSource ? MediaClient.shared.authorization(credential, server: server) : MediaClient.shared.basic(server: server, password: credential)
            let data = try await MediaClient.shared.request(url, headers: ["Authorization": header])
            if server.kind == .webDAV && data.count > 16 * 1024 * 1024 { throw MediaError.message("预览图片过大。") }
            return data
        }
        return try decode(data, pixels: pixels, key: key)
    }
    func image(data: Data, pixels: Int) throws -> UIImage {
        try decode(data, pixels: pixels, key: "offline-art:" + String(data.hashValue) + ":" + String(pixels))
    }
    private func decode(_ data: Data, pixels: Int, key: String) throws -> UIImage {
        try Task.checkCancellation()
        if let value = decoded.object(forKey: key as NSString) { return value }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw MediaError.message("图片不可用。") }
        let image = UIImage(cgImage: cg)
        decoded.setObject(image, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
        return image
    }
    func clear() { decoded.removeAllObjects() }
}

extension MediaClient {
    func cached<T: Codable>(_ type: T.Type, server: MediaServer, path: String, query: [String: String] = [:], refresh: Bool = false) async throws -> T {
        guard let token = Credentials.read(server.id) else { throw MediaError.message("请重新登录 \(server.kind.title)。") }
        let url = ServerURL.endpoint(server.address, path, query: query)
        let data = try await MediaCache.shared.data(scope: MediaCache.scope(server), key: "metadata:" + url.absoluteString, ttl: 900, refresh: refresh) {
            let raw = try await self.request(url, headers: ["Authorization": self.authorization(token, server: server)])
            // Decode/re-encode known display fields, excluding server paths and stream credentials.
            return try JSONEncoder().encode(JSONDecoder().decode(T.self, from: raw))
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
