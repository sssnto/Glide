import Foundation
import AVFoundation
import CryptoKit
import Photos
import UIKit

enum LocalMediaStore {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ImportedMedia", isDirectory: true)
    }
    static func managedDirectory(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString, isDirectory: true) }
    static func access(_ server: MediaServer) throws -> LocalFileAccess {
        guard server.kind == .local else { throw MediaError.message("此来源不是本地目录。") }
        let root: URL
        if let bookmark = server.localBookmark {
            var stale = false
            root = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        } else { root = managedDirectory(server.id) }
        return LocalFileAccess(root: root)
    }
    static func mount(_ url: URL) throws -> MediaServer {
        let access = LocalFileAccess(root: url)
        defer { withExtendedLifetime(access) {} }
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw MediaError.message("请选择一个视频目录。") }
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        return MediaServer(name: url.lastPathComponent, kind: .local, address: url, username: "", localBookmark: bookmark)
    }
    static func fileURL(for video: Video, server: MediaServer) throws -> (URL, LocalFileAccess) {
        let access = try access(server)
        let relative = try video.localRelativePath ?? video.url.map { try LocalMediaIdentity.relativePath(root: server.address, file: $0) }
        guard let relative, !relative.isEmpty else { throw MediaError.message("找不到本地视频，请重新选择目录。") }
        let url = try LocalMediaIdentity.fileURL(root: access.root, relativePath: relative)
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw MediaError.message("本地文件已移动或无法读取，请在来源管理中重新授权目录。") }
        return (url, access)
    }
    static func playback(_ video: Video, server: MediaServer) throws -> PlaybackResource {
        let (url, access) = try fileURL(for: video, server: server)
        if DirectoryScope.isSTRM(url) {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, size <= 65_536 else { throw MediaError.message("STRM 文件为空或超过 64 KB。") }
            let data = try Data(contentsOf: url)
            let payload = try StreamLinkPayload.strm(data)
            return PlaybackResource(url: payload.url, headers: payload.headers, delivery: .direct, sourcePath: url.path, localAccess: access)
        }
        return PlaybackResource(url: url, delivery: .local, localAccess: access)
    }

    /// Stage the whole selection first, so cancellation/failure never publishes half an import.
    static func importFiles(_ urls: [URL], server: MediaServer) async throws -> Int {
        let operation = Task.detached {
            let root = managedDirectory(server.id), manager = FileManager.default
            try manager.createDirectory(at: root, withIntermediateDirectories: true)
            let staging = root.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? manager.removeItem(at: staging) }
            var staged: [URL] = [], published: [URL] = []
            do {
                for url in urls {
                    try Task.checkCancellation()
                    guard DirectoryScope.isVideo(url) else { throw MediaError.message("请选择视频文件。") }
                    let access = LocalFileAccess(root: url)
                    defer { withExtendedLifetime(access) {} }
                    let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
                    guard values.isSymbolicLink != true, values.isRegularFile == true else {
                        throw MediaError.message("请选择原始视频文件。")
                    }
                    let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
                    var name = url.lastPathComponent, suffix = 2
                    while manager.fileExists(atPath: staging.appendingPathComponent(name).path) || manager.fileExists(atPath: root.appendingPathComponent(name).path) {
                        name = "\(base) (\(suffix)).\(ext)"; suffix += 1
                    }
                    let target = staging.appendingPathComponent(name)
                    let coordinator = NSFileCoordinator()
                    var coordinatorError: NSError?, copyError: Error?
                    coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { readable in
                        do { try manager.copyItem(at: readable, to: target) } catch { copyError = error }
                    }
                    if let error = coordinatorError { throw error }
                    if let error = copyError { throw error }
                    staged.append(target)
                }
                try Task.checkCancellation()
                for file in staged {
                    let target = root.appendingPathComponent(file.lastPathComponent)
                    try manager.moveItem(at: file, to: target); published.append(target)
                }
                return published.count
            } catch {
                published.forEach { try? manager.removeItem(at: $0) }
                throw error
            }
        }
        return try await withTaskCancellationHandler { try await operation.value } onCancel: { operation.cancel() }
    }
}

@MainActor enum LocalArtwork {
    private static let cache: NSCache<NSString, UIImage> = {
        let result = NSCache<NSString, UIImage>(); result.totalCostLimit = 24 * 1024 * 1024; return result
    }()
    private static var active = 0
    static func clear() { cache.removeAllObjects() }
    static func image(video: Video, server: MediaServer) async -> UIImage? {
        guard let (url, access) = try? LocalMediaStore.fileURL(for: video, server: server) else { return nil }
        defer { withExtendedLifetime(access) {} }
        let dir = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let manager = FileManager.default
        for candidateName in SidecarArtworkMatcher.localPosterCandidates(for: stem) {
            let candidate = dir.appendingPathComponent(candidateName)
            guard DirectoryScope.contains(root: access.root, child: candidate),
                  manager.isReadableFile(atPath: candidate.path) else { continue }
            let modified = (try? candidate.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
            let key = ("sidecar:" + candidate.path + ":" + String(modified)) as NSString
            if let cached = cache.object(forKey: key) { return cached }
            if let loaded = UIImage(contentsOfFile: candidate.path) {
                let cost = Int(loaded.size.width * loaded.scale * loaded.size.height * loaded.scale * 4)
                cache.setObject(loaded, forKey: key, cost: max(1, cost))
                return loaded
            }
        }
        if DirectoryScope.isSTRM(url) { return nil }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let key = (video.id + ":" + String(modified)) as NSString
        if let image = cache.object(forKey: key) { return image }
        while active >= 2 {
            do { try await Task.sleep(for: .milliseconds(75)) } catch { return nil }
        }
        guard !Task.isCancelled else { return nil }
        active += 1; defer { active -= 1 }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        do {
            let generated = try await withTaskCancellationHandler {
                try await generator.image(at: CMTime(seconds: 0, preferredTimescale: 600))
            } onCancel: { generator.cancelAllCGImageGeneration() }
            try Task.checkCancellation()
            let image = UIImage(cgImage: generated.image)
            cache.setObject(image, forKey: key, cost: generated.image.bytesPerRow * generated.image.height)
            return image
        } catch { return nil }
    }
}

// MARK: - System Photos Zero-Copy Long Video Service

enum PhotosMediaService {
    static let scheme = "zoet-photo"

    enum GroupKind: Hashable, Sendable {
        case long5Min
        case long1Min
        case all
        case favorites
        case year(Int)
        case album(id: String, title: String)
    }

    struct PhotoAlbumGroup: Identifiable, Hashable, Sendable {
        var kind: GroupKind
        var title: String
        var symbol: String
        var count: Int
        var id: String {
            switch kind {
            case .long5Min: "smart.long5"
            case .long1Min: "smart.long1"
            case .all: "smart.all"
            case .favorites: "smart.favorites"
            case .year(let y): "year.\(y)"
            case .album(let id, _): "album." + id
            }
        }
    }

    private final class ResumeGuard: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.withLock {
                if done { return false }
                done = true
                return true
            }
        }
    }

    @MainActor private static let thumbCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 24 * 1024 * 1024
        return c
    }()

    static func isPhotoVideo(_ video: Video) -> Bool {
        video.url?.scheme?.lowercased() == scheme
    }

    static func photoURL(for localIdentifier: String) -> URL? {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard let encoded = localIdentifier.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(scheme)://asset/\(encoded)")
    }

    static func assetIdentifier(from url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let raw = components.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !raw.isEmpty else { return nil }
        return raw.removingPercentEncoding ?? raw
    }

    static func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    static func fetchGroups() async -> [PhotoAlbumGroup] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else { return [] }
        return await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let allAssets = PHAsset.fetchAssets(with: options)

            var long5 = 0
            var long1 = 0
            var favCount = 0
            var yearCounts: [Int: Int] = [:]
            let calendar = Calendar.current

            allAssets.enumerateObjects { asset, _, _ in
                if asset.duration >= 300 { long5 += 1 }
                if asset.duration >= 60 { long1 += 1 }
                if asset.isFavorite { favCount += 1 }
                if let date = asset.creationDate {
                    let y = calendar.component(.year, from: date)
                    yearCounts[y, default: 0] += 1
                }
            }

            var groups: [PhotoAlbumGroup] = [
                PhotoAlbumGroup(kind: .long5Min, title: "长视频（≥5分钟）", symbol: "film", count: long5),
                PhotoAlbumGroup(kind: .long1Min, title: "长视频（≥1分钟）", symbol: "video", count: long1),
                PhotoAlbumGroup(kind: .all, title: "全部相册视频", symbol: "photo.on.rectangle.angled", count: allAssets.count)
            ]
            if favCount > 0 {
                groups.append(PhotoAlbumGroup(kind: .favorites, title: "个人收藏视频", symbol: "heart.fill", count: favCount))
            }
            for year in yearCounts.keys.sorted(by: >) {
                groups.append(PhotoAlbumGroup(kind: .year(year), title: "\(year) 年", symbol: "calendar", count: yearCounts[year] ?? 0))
            }

            let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
            userAlbums.enumerateObjects { collection, _, _ in
                let albumOptions = PHFetchOptions()
                albumOptions.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
                let count = PHAsset.fetchAssets(in: collection, options: albumOptions).count
                guard count > 0, let title = collection.localizedTitle, !title.isEmpty else { return }
                groups.append(PhotoAlbumGroup(kind: .album(id: collection.localIdentifier, title: title), title: title, symbol: "rectangle.stack", count: count))
            }
            return groups
        }.value
    }

    static func fetchVideos(for group: PhotoAlbumGroup) async -> [Video] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else { return [] }
        let kind = group.kind
        return await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

            let fetchResult: PHFetchResult<PHAsset>
            switch kind {
            case .long5Min:
                options.predicate = NSPredicate(format: "mediaType == %d AND duration >= %f", PHAssetMediaType.video.rawValue, 300.0)
                fetchResult = PHAsset.fetchAssets(with: options)
            case .long1Min:
                options.predicate = NSPredicate(format: "mediaType == %d AND duration >= %f", PHAssetMediaType.video.rawValue, 60.0)
                fetchResult = PHAsset.fetchAssets(with: options)
            case .all:
                options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
                fetchResult = PHAsset.fetchAssets(with: options)
            case .favorites:
                options.predicate = NSPredicate(format: "mediaType == %d AND favorite == YES", PHAssetMediaType.video.rawValue)
                fetchResult = PHAsset.fetchAssets(with: options)
            case .year(let year):
                let cal = Calendar.current
                var startComp = DateComponents(); startComp.year = year; startComp.month = 1; startComp.day = 1
                var endComp = DateComponents(); endComp.year = year + 1; endComp.month = 1; endComp.day = 1
                if let start = cal.date(from: startComp), let end = cal.date(from: endComp) {
                    options.predicate = NSPredicate(format: "mediaType == %d AND creationDate >= %@ AND creationDate < %@", PHAssetMediaType.video.rawValue, start as NSDate, end as NSDate)
                } else {
                    options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
                }
                fetchResult = PHAsset.fetchAssets(with: options)
            case .album(let id, _):
                guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else {
                    return []
                }
                options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
                fetchResult = PHAsset.fetchAssets(in: collection, options: options)
            }

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm"

            var videos: [Video] = []
            videos.reserveCapacity(fetchResult.count)
            fetchResult.enumerateObjects { asset, _, _ in
                guard let url = photoURL(for: asset.localIdentifier) else { return }
                let resources = PHAssetResource.assetResources(for: asset)
                let filename = resources.first(where: { $0.type == .video || $0.type == .fullSizeVideo })?.originalFilename
                    ?? resources.first?.originalFilename
                let stem = filename.map { ($0 as NSString).deletingPathExtension }?.trimmingCharacters(in: .whitespacesAndNewlines)
                let dateText = asset.creationDate.map { formatter.string(from: $0) }
                let title = (stem?.isEmpty == false ? stem! : nil) ?? dateText ?? "相册视频"
                let subtitle = [dateText, asset.duration > 0 ? asset.duration.mediaTime : nil].compactMap { $0 }.joined(separator: " · ")
                videos.append(Video(
                    id: "photos:" + asset.localIdentifier,
                    title: title,
                    subtitle: subtitle,
                    url: url,
                    duration: asset.duration,
                    addedAt: asset.creationDate,
                    fileModifiedAt: asset.modificationDate
                ))
            }
            return videos
        }.value
    }

    @MainActor static func thumbnail(for video: Video, pixels: Int) async -> UIImage? {
        guard let url = video.url, let id = assetIdentifier(from: url) else { return nil }
        let targetSide = max(128, min(720, pixels))
        let cacheKey = "\(id):\(targetSide)" as NSString
        if let cached = thumbCache.object(forKey: cacheKey) { return cached }

        let result: UIImage? = await withCheckedContinuation { continuation in
            let guardFlag = ResumeGuard()
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
            guard let asset = assets.firstObject else {
                if guardFlag.claim() { continuation.resume(returning: nil) }
                return
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: targetSide, height: targetSide),
                contentMode: .aspectFill,
                options: options
            ) { image, info in
                let cancelled = (info?[PHImageCancelledKey] as? Bool) == true
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) == true
                if degraded && !cancelled { return }
                if guardFlag.claim() {
                    continuation.resume(returning: cancelled ? nil : image)
                }
            }
        }
        if let result {
            let cost = Int(result.size.width * result.scale * result.size.height * result.scale * 4)
            thumbCache.setObject(result, forKey: cacheKey, cost: max(1, cost))
        }
        return result
    }

    static func playback(_ video: Video) async throws -> PlaybackResource {
        guard let url = video.url, let id = assetIdentifier(from: url) else {
            throw MediaError.message("相册视频标识无效。")
        }
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw MediaError.message("请先在系统设置中授予 Zoet 访问相册视频的权限。")
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = assets.firstObject else {
            throw MediaError.message("找不到该相册视频，可能已被删除或移除访问授权。")
        }

        let avAsset: AVAsset = try await withCheckedThrowingContinuation { continuation in
            let guardFlag = ResumeGuard()
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { resolved, _, info in
                guard guardFlag.claim() else { return }
                if let resolved {
                    continuation.resume(returning: resolved)
                } else {
                    let inCloud = (info?[PHImageResultIsInCloudKey] as? Bool) == true
                    let error = info?[PHImageErrorKey] as? Error
                    let message = error?.localizedDescription ?? (inCloud ? "该相册视频位于 iCloud 照片中，暂时无法读取。" : "暂时无法读取该相册视频。")
                    continuation.resume(throwing: MediaError.message(message))
                }
            }
        }

        if let urlAsset = avAsset as? AVURLAsset {
            return PlaybackResource(url: urlAsset.url, delivery: .local, sourcePath: urlAsset.url.path)
        }

        // Slow-motion or edited AVComposition: passthrough export into temporary cache.
        let cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("ZoetPhotos", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: Data(id.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let outURL = cacheDir.appendingPathComponent("\(hash).mov")
        if FileManager.default.fileExists(atPath: outURL.path) {
            return PlaybackResource(url: outURL, delivery: .local, sourcePath: outURL.path)
        }
        guard let exporter = AVAssetExportSession(asset: avAsset, presetName: AVAssetExportPresetPassthrough) else {
            throw MediaError.message("无法准备此相册合成视频的播放文件。")
        }
        if #available(iOS 18, *) {
            try await exporter.export(to: outURL, as: .mov)
        } else {
            exporter.outputURL = outURL
            exporter.outputFileType = .mov
            await exporter.export()
            if let error = exporter.error { throw error }
            guard exporter.status == .completed else {
                throw MediaError.message("无法封装此相册合成视频。")
            }
        }
        return PlaybackResource(url: outURL, delivery: .local, sourcePath: outURL.path)
    }
}
