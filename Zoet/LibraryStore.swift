import Foundation
import LocalAuthentication
import Observation

@MainActor @Observable
final class PrivacyLockStore {
    static let shared = PrivacyLockStore()
    private(set) var isUnlocked = false
    private(set) var authError: String?

    func unlock() async -> Bool {
        authError = nil
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            authError = error?.localizedDescription ?? "此设备未启用面容 ID、触控 ID 或设备密码。"
            return false
        }
        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁私密媒体来源与观看记录")
            isUnlocked = success
            if !success { authError = "未能验证身份。" }
            return success
        } catch {
            authError = error.localizedDescription
            return false
        }
    }

    func lock() {
        isUnlocked = false
        authError = nil
    }
}

@MainActor @Observable
final class LibraryStore {
    let rotationQueue = RotationQueueStore()
    let fileActions = FileManagementStore()
    let cleanup = CleanupModel()
    func refreshAfterFileManagement(_ server: MediaServer) async {
        snapshots = snapshots.filter { !$0.key.hasPrefix(server.id.uuidString + ":") }
        await MediaCache.shared.clear(server: server)
        if selectedID == server.id { await reload() }
    }
    var servers: [MediaServer] = []
    var selectedID: UUID?
    private(set) var rotationIDs: [String] = []
    var videos: [Video] = [] {
        didSet {
            cachedLineup = nil
            rotationIDs = selectedServer?.kind == .jellyfin ? videos.compactMap(\.remoteID) : []
        }
    }
    var directories: [DAVEntry] = []
    var path: [URL] = []
    var jellyPath: [MediaFolder] = []
    var folders: [MediaFolder] = []
    var folderNextIndex = 0
    var folderTotal = 0
    var hasMoreFolders: Bool { folderNextIndex < folderTotal }
    var nextIndex = 0
    var hasMore: Bool { selectedServer?.kind.isCatalogSource == true && !jellyPath.isEmpty && nextIndex < total }
    var hasParent: Bool { !path.isEmpty || !jellyPath.isEmpty }
    var currentDirectoryName: String { jellyPath.last?.name ?? path.last?.lastPathComponent ?? (selectedServer?.kind.isCatalogSource == true ? "媒体库" : selectedServer?.name ?? "离线演示") }
    var locationKey: String {
        if let server = selectedServer, server.kind == .local {
            return server.id.uuidString + ":local:" + ((try? LocalMediaIdentity.relativePath(root: server.address, file: path.last ?? server.address)) ?? "")
        }
        return (selectedID?.uuidString ?? "demo") + ":" + (jellyPath.last?.id ?? path.last?.absoluteString ?? "root")
    }
    var scopeKey: String { locationKey + ":" + browseOptions.key }
    private(set) var browseOptions = BrowseOptions()
    private var directoryPreferences: [String: BrowseOptions] = [:]
    private(set) var folderSort: FolderSort = .nameAscending
    private var folderSortPreferences: [String: FolderSort] = [:]
    var bookmarks: [DirectoryBookmark] = []
    var canPinDirectory: Bool { selectedServer != nil && (selectedServer?.kind.isFileSource == true || !jellyPath.isEmpty) }
    var isDirectoryPinned: Bool { bookmarks.contains { $0.id == locationKey } }
    var loading = false
    private(set) var scannedVideoCount = 0
    private(set) var scanStopped = false
    private(set) var directoryScanDate: Date?
    private var storedWatchPlaces = WatchPlaces() {
        didSet {
            guard storedWatchPlaces != oldValue, let data = try? JSONEncoder().encode(storedWatchPlaces) else { return }
            UserDefaults.standard.set(data, forKey: "watch.recent.v1")
        }
    }
    var watchPlaces: WatchPlaces {
        guard !PrivacyLockStore.shared.isUnlocked, hasPrivacyLockedSources else { return storedWatchPlaces }
        var visible = WatchPlaces()
        for item in storedWatchPlaces.entries.reversed() {
            if !isSourceHidden(item.sourceID), let server = servers.first(where: { $0.id == item.sourceID }) {
                visible.visit(item, on: server)
            }
        }
        return visible
    }
    var hasPrivacyLockedSources: Bool { servers.contains { $0.isPrivacyLocked == true } }
    var visibleServers: [MediaServer] {
        PrivacyLockStore.shared.isUnlocked ? servers : servers.filter { $0.isPrivacyLocked != true }
    }
    func isSourceHidden(_ sourceID: UUID?) -> Bool {
        guard !PrivacyLockStore.shared.isUnlocked, let sourceID else { return false }
        return servers.first(where: { $0.id == sourceID })?.isPrivacyLocked == true
    }
    func setFileLibraryStyle(_ style: FileLibraryStyle, for serverID: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == serverID }), servers[index].kind.isFileSource else { return }
        guard servers[index].effectiveFileStyle != style else { return }
        servers[index].fileLibraryStyle = style
        persist()
    }
    func setPrivacyLocked(_ locked: Bool, for serverID: UUID) {
        guard let index = servers.firstIndex(where: { $0.id == serverID }) else { return }
        servers[index].isPrivacyLocked = locked ? true : nil
        persist()
        if locked && !PrivacyLockStore.shared.isUnlocked {
            enforcePrivacyLock()
        }
    }
    func enforcePrivacyLock() {
        guard let current = selectedServer, current.isPrivacyLocked == true, !PrivacyLockStore.shared.isUnlocked else { return }
        if let fallback = visibleServers.first {
            beginBrowsing(fallback.id)
            Task { await loadIfNeeded() }
        } else {
            showDemo()
        }
    }
    @ObservationIgnored private let directoryCache: DirectoryListingCache
    @ObservationIgnored private var directoryScanTask: Task<Void,Never>?
    func cancelDirectoryScan() {
        guard selectedServer?.kind.isFileSource == true else { return }
        directoryScanTask?.cancel();directoryScanTask=nil
        loadID = UUID(); SMBSourceProvider.cancelBrowsing(); loading = false; scanStopped = true;contentsKey=nil
        remember(videos)
    }
    var error: String?
    private(set) var storageMessage: String?
    @ObservationIgnored private var changes = PlaybackChanges(base: nil)
    @ObservationIgnored private var checkpointSequence: UInt64 = 0
    @ObservationIgnored private let changeWriter = PlaybackChangeWriter()
    @ObservationIgnored private var checkpoint: Task<Void, Never>?
    private var storageBlocked = false
    private var storageWriteFailed = false
    var total = 0
    var favorites: Set<String> = []
    var positions: [String: Double] = [:]
    var progressSnapshots: [String: ProgressSnapshot] = [:]
    var personalVideos: [String: PersonalVideo] = [:]
    @ObservationIgnored var syncDeletedServers: [UUID: TimeInterval] = [:]
    @ObservationIgnored var syncRemovedFavorites: [String: TimeInterval] = [:]
    @ObservationIgnored var lastLocalMutationAt: TimeInterval = 0
    var contentRevision: UUID { loadID }
    private(set) var artworkRevision=UUID()
    func refreshArtworkAfterFileChange() { artworkRevision=UUID();WebDAVArtwork.clearMisses() }
    var selectedServer: MediaServer? { servers.first { $0.id == selectedID } }
    private var loadID = UUID()
    private var loadingMore = false
    private struct BrowseSnapshot {
        var videos: [Video]; var folders: [MediaFolder]; var directories: [DAVEntry]
        var total: Int; var nextIndex: Int; var folderTotal: Int; var folderNextIndex: Int
        var scanDate: Date?
    }
    @ObservationIgnored private var snapshots: [String: BrowseSnapshot] = [:]
    @ObservationIgnored private var snapshotOrder: [String] = []
    private var contentsKey: String?
    @ObservationIgnored var browserPositions: [String: String] = [:]
    private var snapshotKey: String { scopeKey + ":" + folderSort.rawValue + ":" + (selectedServer?.userID ?? "dav") }
    private(set) var episodeCatalog: [String: [Video]] = [:] {
        didSet { cachedLineup = nil }
    }
    @ObservationIgnored private var cachedLineup: (lead: Video, value: WatchLineup)?

    func lineup(for lead: Video) -> WatchLineup {
        // Read both observable inputs even on a hit. Arrays share storage until mutated.
        let directory = videos, catalog = episodeCatalog
        if let cachedLineup, cachedLineup.lead == lead { return cachedLineup.value }
        let result = WatchLineup(lead: lead, directory: directory, episodes: catalog)
        cachedLineup = (lead, result)
        return result
    }
    private var snapshotStore: RecoverableStore<LibrarySnapshot> {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-rotation-fixture") { return RecoverableStore(file:root.appendingPathComponent("JellyfinRotationQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-artwork-probe") { return RecoverableStore(file:root.appendingPathComponent("WebDAVArtworkQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-playback-probe") { return RecoverableStore(file:root.appendingPathComponent("WebDAVPlaybackQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-presentation-fixture") { return RecoverableStore(file:root.appendingPathComponent("WebDAVPresentationQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-directory-cache-probe") { return RecoverableStore(file:root.appendingPathComponent("DirectoryCacheQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-rotation-fixture") { return RecoverableStore(file: root.appendingPathComponent("RotationQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture") { return RecoverableStore(file: root.appendingPathComponent("DuoQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-clip-fixture") { return RecoverableStore(file: root.appendingPathComponent("ClipsQA/library-v1.json")) }
        if ProcessInfo.processInfo.arguments.contains("--glide-unified-fixture") { return RecoverableStore(file: root.appendingPathComponent("UnifiedLibraryQA/library-v1.json")) }
#endif
        return RecoverableStore(file: root.appendingPathComponent("LibraryState/library-v1.json"))
    }
    init(directoryCache: DirectoryListingCache? = nil) {
        self.directoryCache=directoryCache ?? .shared
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-rotation-fixture") { return }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-artwork-probe") { return }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-playback-probe") { return }
        if ProcessInfo.processInfo.arguments.contains("--glide-webdav-presentation-fixture") { return }
        if ProcessInfo.processInfo.arguments.contains("--glide-directory-cache-probe") { return }
        if ProcessInfo.processInfo.arguments.contains("--glide-rotation-fixture") { return }
        if ProcessInfo.processInfo.arguments.contains("--glide-unified-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-clip-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture") { return }
#endif
        if let data = UserDefaults.standard.data(forKey: "directoryPreferences.v1") { directoryPreferences = (try? JSONDecoder().decode([String: BrowseOptions].self, from: data)) ?? [:] }
        if let data = UserDefaults.standard.data(forKey: "folderSortPreferences.v1") { folderSortPreferences = (try? JSONDecoder().decode([String: FolderSort].self, from: data)) ?? [:] }
        if let data = UserDefaults.standard.data(forKey: "directoryBookmarks.v1") { bookmarks = (try? JSONDecoder().decode([DirectoryBookmark].self, from: data)) ?? [] }

        if let data = UserDefaults.standard.data(forKey: "servers") { servers = (try? JSONDecoder().decode([MediaServer].self, from: data)) ?? [] }
        if let data = UserDefaults.standard.data(forKey: "personalVideos.v1") { personalVideos = (try? JSONDecoder().decode([String: PersonalVideo].self, from: data)) ?? [:] }
        favorites = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? [])
        positions = UserDefaults.standard.dictionary(forKey: "positions") as? [String: Double] ?? [:]
        if let data = UserDefaults.standard.data(forKey: "progressSnapshots.v1") { progressSnapshots = (try? JSONDecoder().decode([String: ProgressSnapshot].self, from: data)) ?? [:] }
        if let data = UserDefaults.standard.data(forKey: "episodeCatalog.v1") {
            episodeCatalog = (try? JSONDecoder().decode([String: [Video]].self, from: data)) ?? [:]
        }
        do {
            if let saved = try snapshotStore.load() {
                var value = saved.value
                changes = PlaybackChanges(base: value.progressBase)
                do {
                    if let delta = try PlaybackChanges.store(for: snapshotStore.file).load(), delta.value.base == value.progressBase {
                        changes = delta.value
                        changes.apply(to: &value)
                        if delta.recovered { storageMessage = "播放进度已从备份恢复。" }
                    }
                } catch { storageMessage = "最近的播放进度无法读取，已使用片库中上次保存的位置。" }
                servers = value.servers; directoryPreferences = value.directoryPreferences
                folderSortPreferences = value.folderSortPreferences; bookmarks = value.bookmarks
                personalVideos = value.personalVideos; favorites = value.favorites; positions = value.positions
                progressSnapshots = value.progressSnapshots; episodeCatalog = value.episodeCatalog
                if saved.recovered { storageMessage = "本机数据已从备份恢复。" }
            } else {
                // Reject corrupt legacy JSON instead of silently migrating empty collections.
                let legacy = try LibrarySnapshot.legacy(from: .standard)
                try snapshotStore.save(legacy)
                guard let check = try snapshotStore.load(), check.value == legacy else {
                    throw MediaError.message("本机数据迁移校验未完成。")
                }
            }
        } catch {
            storageBlocked = true
            storageMessage = "本机数据无法读取，已保留原文件和旧版记录。请勿卸载应用，可向支持反馈。"
        }
        if let data = UserDefaults.standard.data(forKey: "watch.recent.v1"),
           let places = try? JSONDecoder().decode(WatchPlaces.self, from: data) {
            for item in places.entries.reversed() {
                if let server = servers.first(where: { $0.id == item.sourceID }) {
                    storedWatchPlaces.visit(item, on: server)
                }
            }
        }
        if let data = UserDefaults.standard.data(forKey: "sync.deletedServers.v1"),
           let decoded = try? JSONDecoder().decode([UUID: TimeInterval].self, from: data) {
            syncDeletedServers = decoded
        }
        if let data = UserDefaults.standard.data(forKey: "sync.removedFavorites.v1"),
           let decoded = try? JSONDecoder().decode([String: TimeInterval].self, from: data) {
            syncRemovedFavorites = decoded
        }
        lastLocalMutationAt = UserDefaults.standard.double(forKey: "sync.lastLocalMutationAt.v1")
        selectedID = UserDefaults.standard.string(forKey: "selectedServer").flatMap(UUID.init(uuidString:))
        if !servers.contains(where: { $0.id == selectedID }) || isSourceHidden(selectedID) {
            selectedID = visibleServers.first?.id
        }
        if selectedID == nil { showDemo() }
        else { restoreLocation(); restoreBrowseOptions() }
    }
    func showDemo() {
        directoryScanTask?.cancel();directoryScanTask=nil;directoryScanDate=nil;contentsKey=nil
        SMBSourceProvider.cancelBrowsing()
        scannedVideoCount = 0; scanStopped = false
        browseOptions = BrowseOptions()
        folderSort = .nameAscending
        folderNextIndex = 0; folderTotal = 0
        selectedID = nil; path = []; jellyPath = []; folders = []; nextIndex = 0; directories = []; error = nil; loading = false; loadID = UUID()
        videos = [("静谧山野", "越过山脊，慢下来。"), ("落日海岸", "把日落留在这一刻。"), ("蓝色时分", "在夜色里，继续漫游。")].enumerated().compactMap { index, value in
            guard let url = Bundle.main.url(forResource: "demo\(index)", withExtension: "mp4") else { return nil }
            return Video(id: "demo-\(index)", title: value.0, subtitle: value.1, url: url, duration: 12, demoIndex: index)
        }
        total = videos.count
        UserDefaults.standard.removeObject(forKey: "selectedServer")
    }
    @discardableResult func persist() -> Bool {
        guard !storageBlocked else { return false }
        do {
            let base = changes.entries.isEmpty ? changes.base : UUID()
            try snapshotStore.save(LibrarySnapshot(servers: servers, directoryPreferences: directoryPreferences,
                folderSortPreferences: folderSortPreferences, bookmarks: bookmarks, personalVideos: personalVideos,
                favorites: favorites, positions: positions, progressSnapshots: progressSnapshots, episodeCatalog: episodeCatalog, progressBase: base))
            changes = PlaybackChanges(base: base)
            checkpointSequence += 1
            if storageWriteFailed { storageMessage = nil; storageWriteFailed = false }
            if !CloudSyncService.shared.isApplyingRemote {
                markLocalMutation()
                CloudSyncService.shared.schedulePush(library: self)
            }
            return true
        } catch {
            storageWriteFailed = true
            storageMessage = "本机数据尚未保存：请检查设备存储空间，避免退出前丢失本轮修改。"
            return false
        }
    }
    func add(name: String, kind: SourceKind, address: String, username: String, password: String, smb: SMBOptions? = nil, verifiedSMB: SMBVerification? = nil, remembersPlayback: Bool = false, fileLibraryStyle: FileLibraryStyle? = nil, isPrivacyLocked: Bool? = nil) async throws {
        guard kind.requiresCredentials else { throw MediaError.message("请通过文件或目录入口添加本地来源。") }
        let url = try kind == .smb ? SMBLocation.parse(address: address) : ServerURL.parse(address)
        var server = MediaServer(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (url.host ?? kind.title) : name, kind: kind, address: url, username: username)
        server.smb = kind == .smb ? (smb ?? SMBOptions()) : nil
        server.remembersPlayback = kind.isFileSource ? remembersPlayback : nil
        server.fileLibraryStyle = kind.isFileSource ? fileLibraryStyle : nil
        server.isPrivacyLocked = isPrivacyLocked == true ? true : nil
        var smbEntries: [DAVEntry]?
        if kind.isCatalogSource {
            let (token, userID) = try await MediaClient.shared.signIn(server: server, password: password)
            server.userID = userID
            try Task.checkCancellation()
            try Credentials.save(token, for: server.id)
        } else if kind == .smb {
            if let verifiedSMB, verifiedSMB.matches(server, password: password) {
                server.id = verifiedSMB.server.id; smbEntries = verifiedSMB.entries
            } else { smbEntries = try await SMBSourceProvider.entries(server: server, directory: nil, password: password) }
            try Task.checkCancellation()
            try Credentials.save(password, for: server.id)
        } else {
            _ = try await MediaClient.shared.webDAV(server: server, password: password)
            try Task.checkCancellation()
            try Credentials.save(password, for: server.id)
        }
        servers.append(server)
        guard persist() else { servers.removeAll { $0.id == server.id }; Credentials.delete(server.id); throw MediaError.message(storageMessage ?? "无法保存来源。") }
        if let smbEntries { SMBSourceProvider.seed(server: server, entries: smbEntries) }
        if server.isPrivacyLocked == true && !PrivacyLockStore.shared.isUnlocked {
            enforcePrivacyLock()
        } else {
            await select(server.id)
        }
    }
    func mountLocalDirectory(_ url: URL, replacing original: MediaServer? = nil) async throws {
        var server = try LocalMediaStore.mount(url)
        if let original {
            let previous = (try? LocalMediaStore.access(original))?.root ?? original.address
            guard previous.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL.resolvingSymlinksInPath() else {
                throw MediaError.message("重新授权请选择原目录。其他目录请添加为新来源，以免混合收藏。")
            }
            server.id = original.id; server.name = original.name
        }
        let oldServers = servers
        if let index = servers.firstIndex(where: { $0.id == server.id }) { servers[index] = server }
        else { servers.append(server) }
        guard persist() else { servers = oldServers; throw MediaError.message(storageMessage ?? "无法保存目录授权。") }
        if server.isPrivacyLocked == true && !PrivacyLockStore.shared.isUnlocked {
            enforcePrivacyLock()
        } else {
            await select(server.id)
        }
    }
    func importLocalVideos(_ urls: [URL]) async throws -> Int {
        guard !urls.isEmpty else { return 0 }
        guard !storageBlocked else { throw MediaError.message(storageMessage ?? "本机数据无法保存。") }
        var source = servers.first { $0.kind == .local && $0.localBookmark == nil }
        let isNew = source == nil
        if source == nil {
            let id = UUID()
            source = MediaServer(id: id, name: "导入的视频", kind: .local, address: LocalMediaStore.managedDirectory(id), username: "")
        }
        let server = source!
        let count = try await LocalMediaStore.importFiles(urls, server: server)
        if isNew {
            servers.append(server)
            guard persist() else {
                servers.removeAll { $0.id == server.id }
                try? FileManager.default.removeItem(at: LocalMediaStore.managedDirectory(server.id))
                throw MediaError.message(storageMessage ?? "无法保存导入记录。")
            }
        }
        await select(server.id)
        return count
    }
    func canDeleteImportedVideo(_ video: Video) -> Bool {
        servers.contains { $0.id == video.sourceID && $0.kind == .local && $0.localBookmark == nil }
    }
    func deleteImportedVideo(_ video: Video) async throws {
        guard canDeleteImportedVideo(video), let server = servers.first(where: { $0.id == video.sourceID }) else {
            throw MediaError.message("只能删除 Zoet 内导入的视频副本。")
        }
        let resource = try LocalMediaStore.playback(video, server: server)
        let trash = resource.url.deletingLastPathComponent().appendingPathComponent(".deleted-" + UUID().uuidString)
        let manager = FileManager.default
        // Rename first; put the file back if saving the matching library change fails.
        try manager.moveItem(at: resource.url, to: trash)
        let oldPersonal = personalVideos, oldFavorites = favorites, oldPositions = positions, oldProgress = progressSnapshots
        personalVideos.removeValue(forKey: video.id); favorites.remove(video.id)
        positions.removeValue(forKey: video.id); progressSnapshots.removeValue(forKey: video.id)
        guard persist() else {
            personalVideos = oldPersonal; favorites = oldFavorites; positions = oldPositions; progressSnapshots = oldProgress
            try manager.moveItem(at: trash, to: resource.url)
            throw MediaError.message(storageMessage ?? "无法保存删除结果。")
        }
        try manager.removeItem(at: trash)
        do { try SubtitleSource.store.remove(videoID: video.id) }
        catch { storageMessage = "视频副本已删除，但字幕记忆暂未清理。" }
        do { try PlaybackSkipSession.remove(videoID: video.id) }
        catch { storageMessage = "视频副本已删除，但跳过规则暂未清理。" }
        snapshots.removeAll(); snapshotOrder.removeAll(); LocalArtwork.clear()
        await reload()
    }
    func remove(_ server: MediaServer, includingDownloads: Bool = false) {
        guard server.kind != .local || server.localBookmark != nil else {
            error = "导入的视频保留在本机，可在视频列表中删除不需要的文件。"; return
        }
        DownloadStore.shared.removeServer(server.id, includingCompleted: includingDownloads)
        Task { await directoryCache.remove(sourceID:server.id) }
        snapshots = snapshots.filter { !$0.key.hasPrefix(server.id.uuidString + ":") }
        browserPositions = browserPositions.filter { !$0.key.hasPrefix(server.id.uuidString + ":") }
        episodeCatalog = episodeCatalog.filter { !$0.key.hasPrefix(server.id.uuidString + ":") }
        Task { await MediaCache.shared.clear(server: server); await ArtworkCache.shared.clear() }
        bookmarks.removeAll { $0.sourceID == server.id }
        storedWatchPlaces.removeSource(server.id)
        directoryPreferences = directoryPreferences.filter { !$0.key.hasPrefix(server.id.uuidString + ":") }
        folderSortPreferences = folderSortPreferences.filter { !$0.key.hasPrefix(server.id.uuidString + ":") }
        Credentials.delete(server.id)
        do { try SubtitleSource.store.remove(sourceID: server.id) }
        catch { storageMessage = "来源已移除，但字幕记忆暂未清理，可稍后重试。" }
        do { try PlaybackSkipSession.remove(sourceID: server.id) }
        catch { storageMessage = "来源已移除，但跳过规则暂未清理，可稍后重试。" }
        UserDefaults.standard.removeObject(forKey: "jellyPath." + server.id.uuidString)
        UserDefaults.standard.removeObject(forKey: "davPath." + server.id.uuidString)
        UserDefaults.standard.removeObject(forKey: "localPath." + server.id.uuidString)
        var removedIDs = Set(personalVideos.values.filter { $0.video.sourceID == server.id }.map(\.id))
        removedIDs.formUnion(positions.keys.filter { $0.hasPrefix(server.id.uuidString) })
        removedIDs.formUnion(progressSnapshots.keys.filter { $0.hasPrefix(server.id.uuidString) })
        personalVideos = personalVideos.filter { !removedIDs.contains($0.key) }
        favorites.subtract(removedIDs)
        positions = positions.filter { !removedIDs.contains($0.key) }
        progressSnapshots = progressSnapshots.filter { !removedIDs.contains($0.key) }
        UserDefaults.standard.set(Array(favorites), forKey: "favorites")
        UserDefaults.standard.set(positions, forKey: "positions")
        _ = prunePersonalVideos()
        if server.kind != .local {
            syncDeletedServers[server.id] = Date().timeIntervalSince1970
            persistSyncTombstones()
        }
        servers.removeAll { $0.id == server.id }; persist()
        if selectedID == server.id { showDemo() }
    }
    func select(_ id: UUID?) async {
        guard let id else { showDemo(); return }
        beginBrowsing(id)
        await loadIfNeeded()
    }
    /// Commit the destination synchronously. Its view owns the cancellable load.
    func beginBrowsing(_ id: UUID) {
        guard selectedID != id, !isSourceHidden(id), servers.contains(where: { $0.id == id }) else { return }
        SMBSourceProvider.cancelBrowsing()
        retainContents()
        selectedID = id; path = []; jellyPath = []; clearContents()
        UserDefaults.standard.set(id.uuidString, forKey: "selectedServer")
        restoreLocation(); restoreBrowseOptions()
    }
    func loadIfNeeded() async {
        guard selectedID != nil else { return }
        if loading { recordDirectoryEvent("scan-running");return }
        if scanStopped || error != nil || contentsKey == snapshotKey { recordDirectoryEvent("already-loaded");return }
        await restoreOrReload()
    }
    private func recordDirectoryEvent(_ event: String) {
#if DEBUG
        if let server=selectedServer,server.kind == .webDAV { DirectoryRequestQA.record(event,sourceID:server.id,videos:videos.count) }
#endif
    }
    func refreshDirectory() async {
        if let server = selectedServer, server.kind == .jellyfin {
            rotationQueue.invalidateFolderCovers(server)
            artworkRevision = UUID()
        }
        await reload()
    }

    func reload(directory: URL? = nil) async {
        guard selectedServer?.kind == .webDAV else { await performReload(directory:directory);return }
        directoryScanTask?.cancel()
        let task=Task { @MainActor in await self.performReload(directory:directory) }
        directoryScanTask=task
        await task.value
    }
    private func performReload(directory: URL? = nil) async {
        retainContents()
        SMBSourceProvider.cancelBrowsing()
        scannedVideoCount = 0; scanStopped = false
        guard let server = selectedServer else { showDemo(); return }
        let retainedNext = contentsKey == snapshotKey ? nextIndex : 0
        let retainedFolderNext = contentsKey == snapshotKey ? folderNextIndex : 0
        let rollback=snapshots[snapshotKey]
        if server.kind == .webDAV {
            snapshots=snapshots.filter { !$0.key.hasPrefix(server.id.uuidString+":") }
            snapshotOrder.removeAll { $0.hasPrefix(server.id.uuidString+":") }
        }
        contentsKey=nil
        let generation = UUID(); loadID = generation; loading = true; error = nil; loadingMore = false
        let parentID = jellyPath.last?.id
        // Folder tiles already represent descendants. Keep direct videos on
        // their own server cursor so a child can never displace a local file.
        let options = server.kind.isCatalogSource ? browseOptions.includingDescendants(false) : browseOptions
        let sort = folderSort
        defer { if generation == loadID { loading = false } }
        do {
            if server.kind.isCatalogSource {
                // Refresh legacy saved locations that predate collection-type persistence.
                if let first = jellyPath.first, first.collectionType == nil {
                    let roots = try await MediaClient.shared.browse(server: server, parentID: nil, sort: sort)
                    guard generation == loadID else { return }
                    if let updated = roots.folders.first(where: { $0.id == first.id }) {
                        jellyPath[0] = updated; saveLocation()
                    }
                }
                async let folderPage = MediaClient.shared.browse(server: server, parentID: parentID, sort: sort, foldersOnly: true)
                var preview: VideoPage?
                if let parentID, LibraryExperience(collectionType: jellyPath.first?.collectionType) == .home {
                    if options.sort.isFileSize {
                        let all = try await ScopedQueueCollector.pages(fetch: { start in
                            guard generation == self.loadID else { throw CancellationError() }
                            return try await MediaClient.shared.playbackVideos(server: server, parentID: parentID, start: start, options: options)
                        }, progress: { count in
                            if generation == self.loadID { self.scannedVideoCount = count }
                        })
                        preview = VideoPage(videos: options.sort.sorted(all), total: all.count, nextIndex: all.count)
                    } else {
                        preview = try await MediaClient.shared.playbackVideos(server: server, parentID: parentID, start: 0, options: options)
                    }
                } else { preview = nil }
                var page = try await folderPage
                while page.nextIndex < min(retainedFolderNext, 1200), page.nextIndex < page.total, parentID != nil {
                    let extra = try await MediaClient.shared.browse(server: server, parentID: parentID, start: page.nextIndex, sort: sort, foldersOnly: true)
                    guard extra.nextIndex > page.nextIndex else { break }
                    page = LibraryPage(folders: page.folders + extra.folders, videos: [], total: extra.total, nextIndex: extra.nextIndex)
                    try Task.checkCancellation()
                    guard generation == loadID else { return }
                }
                if var retained = preview, let parentID {
                    while retained.nextIndex < min(retainedNext, 1200), retained.nextIndex < retained.total {
                        let extra = try await MediaClient.shared.playbackVideos(server: server, parentID: parentID, start: retained.nextIndex, options: options)
                        guard extra.nextIndex > retained.nextIndex else { break }
                        retained = VideoPage(videos: retained.videos + extra.videos, total: extra.total, nextIndex: extra.nextIndex)
                        try Task.checkCancellation()
                        guard generation == loadID else { return }
                    }
                    preview = retained
                }
                guard generation == loadID else { return }
                folders = page.folders; folderTotal = page.total; folderNextIndex = page.nextIndex
                videos = preview?.videos ?? []; total = preview?.total ?? 0; nextIndex = preview?.nextIndex ?? 0; directories = []
            } else {
                var server = server
                if server.kind == .local {
                    let access = try LocalMediaStore.access(server)
                    let relatives = try path.map { try LocalMediaIdentity.relativePath(root: server.address, file: $0) }
                    if server.address != access.root {
                        server.address = access.root
                        path = try relatives.map { try LocalMediaIdentity.fileURL(root: access.root, relativePath: $0) }
                        if let index = servers.firstIndex(where: { $0.id == server.id }) { servers[index] = server; persist() }
                    }
                }
                let provider = try SourceProviders.directories(for: server.kind)
                let root = directory ?? path.last ?? server.address
                let entries = SidecarArtworkMatcher.attachArtwork(to: try await provider.entries(server: server, directory: directory ?? path.last).filter { DirectoryScope.contains(root:root,child:$0.url) })
                guard generation == loadID else { return }
                directories = entries.filter(\.isDirectory)
                var listings=[CachedDirectoryListing(directory:root,entries:entries,date:Date())]
                var previewCount = 0
                let descendants = try await ScopedQueueCollector.webDAV(root: root, recursive: options.includesDescendants, orderByPath: false, fetch: { url in
                    guard generation == self.loadID else { throw CancellationError() }
                    if url == root { return entries }
                    let child = SidecarArtworkMatcher.attachArtwork(to: try await provider.entries(server: server, directory: url).filter { DirectoryScope.contains(root:url,child:$0.url) })
                    listings.append(CachedDirectoryListing(directory:url,entries:child,date:Date()))
                    return child
                }, progress: { count in
                    if generation == self.loadID { self.scannedVideoCount = count }
                }, partial: { found in
                    guard generation == self.loadID else { throw CancellationError() }
                    // Bound cumulative preview work while progress continues per directory.
                    guard found.count >= previewCount * 2 else { return }
                    let preview = try await FileVideoIndex.prepare(found, server: server, sort: options.sort)
                    guard generation == self.loadID else { throw CancellationError() }
                    previewCount = preview.count
                    self.videos = preview
                    self.total = preview.count
                })
                guard generation == loadID else { return }
                let ordered = try await FileVideoIndex.prepare(descendants, server: server, sort: options.sort)
                guard generation == loadID else { return }
                videos = ordered
                total = videos.count
                if server.kind == .webDAV {
                    directoryScanDate=Date()
                    try? await directoryCache.store(DirectoryCacheIdentity(server),root:root,recursive:options.includesDescendants,listings:listings)
                    guard !Task.isCancelled,generation==loadID else { return }
                }
            }
            contentsKey = snapshotKey
            if server.kind != .webDAV { directoryScanDate = Date() }
            recordVisit()
            remember(videos)
            if server.kind == .webDAV { refreshArtworkAfterFileChange() }
            recordDirectoryEvent("scan-complete")
        } catch {
            if generation == loadID && !(error is CancellationError) {
                if let rollback { apply(rollback) ;contentsKey=snapshotKey }
                self.error = error.localizedDescription
            }
        }
    }
    func enter(_ directory: URL) async { retainContents(); path.append(directory); saveLocation(); restoreBrowseOptions(); clearContents(); await restoreOrReload() }
    func enter(_ folder: MediaFolder) async {
        retainContents(); jellyPath.append(folder); saveLocation(); restoreBrowseOptions(); clearContents(); await restoreOrReload()
    }
    func back() async {
        retainContents()
        if !jellyPath.isEmpty { jellyPath.removeLast() }
        else if !path.isEmpty { path.removeLast() }
        else { return }
        saveLocation(); restoreBrowseOptions(); clearContents(); await restoreOrReload()
    }
    func jump(to depth: Int) async {
        guard let server = selectedServer, depth >= 0,
              depth < (server.kind.isFileSource ? path.count : jellyPath.count) else { return }
        retainContents()
        if server.kind.isFileSource { path = Array(path.prefix(depth)) }
        else { jellyPath = Array(jellyPath.prefix(depth)) }
        saveLocation()
        restoreBrowseOptions()
        clearContents()
        await restoreOrReload()
    }
    private func saveLocation() {
        guard let id = selectedID else { return }
        if let server = selectedServer, server.kind == .local {
            if let relative = try? LocalMediaIdentity.relativePath(root: server.address, file: path.last ?? server.address) {
                UserDefaults.standard.set(relative, forKey: "localPath." + id.uuidString)
            }
            return
        }
        if let data = try? JSONEncoder().encode(jellyPath) { UserDefaults.standard.set(data, forKey: "jellyPath." + id.uuidString) }
        if let data = try? JSONEncoder().encode(path) { UserDefaults.standard.set(data, forKey: "davPath." + id.uuidString) }
    }
    private func restoreLocation() {
        guard let id = selectedID else { return }
        if let server = selectedServer, server.kind == .local {
            let relative = UserDefaults.standard.string(forKey: "localPath." + id.uuidString) ?? ""
            path = localAncestors(relative, root: server.address); jellyPath = []; return
        }
        if let data = UserDefaults.standard.data(forKey: "jellyPath." + id.uuidString) { jellyPath = (try? JSONDecoder().decode([MediaFolder].self, from: data)) ?? [] }
        if let data = UserDefaults.standard.data(forKey: "davPath." + id.uuidString) { path = (try? JSONDecoder().decode([URL].self, from: data)) ?? [] }
    }
#if DEBUG
    private(set) var pressureEvents = 0
#endif
    func releaseBrowsingCaches() {
#if DEBUG
        pressureEvents += 1
#endif
        snapshots.removeAll()
        snapshotOrder.removeAll()
        cachedLineup = nil
        // Keep current contents, pagination, episode order and local progress.
        let currentPrefix = scopeKey + ":"
        browserPositions = browserPositions.filter { $0.key.hasPrefix(currentPrefix) }
    }

    private func retainContents() {
        guard let key = contentsKey, !loading,!scanStopped,error==nil else { return }
        // Preserve pagination cursors with their complete loaded pages. Truncating
        // arrays independently of a raw server cursor can silently skip videos.
        guard videos.count <= 1200, folders.count <= 1200, directories.count <= 1200 else { snapshots[key] = nil; return }
        snapshots[key] = BrowseSnapshot(videos: videos, folders: folders, directories: directories,
                                        total: total, nextIndex: nextIndex, folderTotal: folderTotal, folderNextIndex: folderNextIndex,scanDate:directoryScanDate)
        snapshotOrder.removeAll { $0 == key }; snapshotOrder.append(key)
        while snapshotOrder.count > 8 { snapshots.removeValue(forKey: snapshotOrder.removeFirst()) }
    }
    private func restoreOrReload() async {
        if let snapshot = snapshots[snapshotKey] {
            loadID = UUID(); loading = false; loadingMore = false
            apply(snapshot);error=nil;scanStopped=false
            contentsKey = snapshotKey;recordVisit();recordDirectoryEvent("memory-hit");return
        }
        if let server=selectedServer,server.kind == .webDAV {
            let generation=UUID();loadID=generation
            let key=snapshotKey
            let cached=await directoryCache.scan(DirectoryCacheIdentity(server),directory:path.last ?? server.address,recursive:browseOptions.includesDescendants,requiresFileSize:browseOptions.sort.isFileSize)
            guard !Task.isCancelled,generation==loadID,key==snapshotKey else { return }
            if let cached, let result = try? await FileVideoIndex.prepare(cached.videos, server: server, sort: browseOptions.sort) {
                guard !Task.isCancelled, generation == loadID, key == snapshotKey else { return }
                videos = result
                directories=cached.directories;folders=[];total=videos.count;nextIndex=0;folderNextIndex=0;folderTotal=0
                directoryScanDate=cached.date;scannedVideoCount=videos.count;scanStopped=false;loading=false;loadingMore=false;error=nil;contentsKey=key
                recordVisit();recordDirectoryEvent("disk-hit");return
            }
            guard !Task.isCancelled, generation == loadID, key == snapshotKey else { return }
        }
        await reload()
    }
    private func apply(_ snapshot: BrowseSnapshot) {
        videos=snapshot.videos;folders=snapshot.folders;directories=snapshot.directories
        total=snapshot.total;nextIndex=snapshot.nextIndex;folderTotal=snapshot.folderTotal;folderNextIndex=snapshot.folderNextIndex;directoryScanDate=snapshot.scanDate
    }
    private func clearContents() { directoryScanTask?.cancel();directoryScanTask=nil;contentsKey = nil; loadID = UUID(); loading = false; scanStopped=false;directoryScanDate=nil;videos = []; folders = []; directories = []; total = 0; nextIndex = 0; folderNextIndex = 0; folderTotal = 0; error = nil }

    func more() async {
        guard !loading, !loadingMore, hasMore, let server = selectedServer, server.kind.isCatalogSource else { return }
        let generation = loadID
        let options = browseOptions.includingDescendants(false)
        loadingMore = true
        defer { if generation == loadID { loadingMore = false } }
        do {
            guard let parentID = jellyPath.last?.id else { return }
            let page = try await MediaClient.shared.playbackVideos(server: server, parentID: parentID, start: nextIndex, options: options)
            guard page.nextIndex > nextIndex else { throw MediaError.message("无法加载更多视频，请刷新后重试。") }
            guard generation == loadID else { return }
            let existing = Set(videos.map(\.id))
            videos += page.videos.filter { !existing.contains($0.id) }
            remember(page.videos)
            total = page.total; nextIndex = page.nextIndex
        } catch { if generation == loadID { self.error = error.localizedDescription } }
    }
    func moreFolders() async {
        guard !loading, !loadingMore, hasMoreFolders, let server = selectedServer else { return }
        let generation = loadID
        loadingMore = true
        defer { if generation == loadID { loadingMore = false } }
        do {
            let page = try await MediaClient.shared.browse(server: server, parentID: jellyPath.last?.id, start: folderNextIndex, sort: folderSort, foldersOnly: true)
            guard generation == loadID else { return }
            guard page.nextIndex > folderNextIndex else { throw MediaError.message("无法加载更多目录，请刷新后重试。") }
            let known = Set(folders.map(\.id))
            folders += page.folders.filter { !known.contains($0.id) }
            folderTotal = page.total; folderNextIndex = page.nextIndex
        } catch { if generation == loadID { self.error = error.localizedDescription } }
    }
    /// Collect the complete playback queue independently of preview pagination.
    func searchCandidates(for term: String, progress: (Int) -> Void) async throws -> [Video] {
        // A complete scan already represents this exact directory, recursion and sort.
        if selectedServer?.kind.isFileSource == true, contentsKey == snapshotKey,
           !loading, !scanStopped, error == nil, !hasMore {
            return videos
        }
        return try await collectPlaybackVideos(search: term, progress: progress)
    }

    /// A sequential server queue can start from the first page. File-size
    /// sorting and shuffle both need the complete result before playback.
    func subtreePreview() async throws -> VideoPage? {
        guard let server = selectedServer, server.kind.isCatalogSource,
              let parentID = jellyPath.last?.id, !browseOptions.sort.isFileSize else { return nil }
        return try await MediaClient.shared.playbackVideos(server: server, parentID: parentID, start: 0,
                                                         options: browseOptions.includingDescendants(true))
    }

    func collectPlaybackVideos(search: String = "", includingDescendants: Bool? = nil, firstPage: VideoPage? = nil,
                               progress: (Int) -> Void) async throws -> [Video] {
        guard let server = selectedServer else { return videos }
        let options = includingDescendants.map { browseOptions.includingDescendants($0) } ?? browseOptions
        let sameScope = options == browseOptions
        if server.kind.isFileSource, sameScope, contentsKey == snapshotKey, !loading, !scanStopped, error == nil {
            progress(videos.count)
            return videos
        }
        if server.kind == .webDAV {
            let key=snapshotKey
            if loading,let task=directoryScanTask { await task.value }
            try Task.checkCancellation()
            guard key==snapshotKey else { throw CancellationError() }
            if sameScope,contentsKey==key,!scanStopped,error == nil { progress(videos.count);return videos }
            if let cached=await directoryCache.scan(DirectoryCacheIdentity(server),directory:path.last ?? server.address,recursive:options.includesDescendants,requiresFileSize:options.sort.isFileSize) {
                let result = try await FileVideoIndex.prepare(cached.videos, server: server, sort: options.sort)
                guard key == snapshotKey else { throw CancellationError() }
                progress(result.count)
                return result
            }
        }
        if server.kind.isCatalogSource {
            guard let parentID = jellyPath.last?.id else { throw MediaError.message("请先选择一个媒体库或目录。") }
            let all = try await ScopedQueueCollector.pages(fetch: { start in
                if start == 0, let firstPage { return firstPage }
                return try await MediaClient.shared.playbackVideos(server: server, parentID: parentID, start: start, search: search, options: options)
            }, progress: progress)
            return options.sort.isFileSize ? options.sort.sorted(all) : all
        }
        let root = path.last ?? server.address
        let provider = try SourceProviders.directories(for: server.kind)
        let entries = try await ScopedQueueCollector.webDAV(root: root, recursive: options.includesDescendants, orderByPath: false, fetch: { directory in
            try await provider.entries(server: server, directory: directory)
        }, progress: progress)
        return try await FileVideoIndex.prepare(entries, server: server, sort: options.sort)
    }
    private func localAncestors(_ relative: String, root: URL) -> [URL] {
        let parts = relative.split(separator: "/")
        return parts.indices.compactMap { index in try? LocalMediaIdentity.fileURL(root: root, relativePath: parts.prefix(index + 1).joined(separator: "/")) }
    }
    func setBrowseOptions(_ options: BrowseOptions) async {
        guard options != browseOptions else { return }
        let onlySort=options.includesDescendants == browseOptions.includesDescendants
        let loaded=contentsKey==snapshotKey
        let wasFileSize=browseOptions.sort.isFileSize
        let owner=locationKey
        retainContents()
        browseOptions = options
        directoryPreferences[locationKey] = options
        persistDirectorySettings()
        var reuse = loaded && selectedServer?.kind.isFileSource == true && onlySort
        if reuse, loaded, options.sort.isFileSize, let server=selectedServer, server.kind == .webDAV {
            reuse = await directoryCache.scan(DirectoryCacheIdentity(server),directory:path.last ?? server.address,recursive:options.includesDescendants,requiresFileSize:true) != nil
            guard locationKey == owner, browseOptions == options else { return }
        }
        if reuse || (loaded && onlySort && wasFileSize && options.sort.isFileSize && !hasMore) {
            let generation = loadID
            guard let ordered = try? await FileVideoIndex.ordered(videos, by: options.sort),
                  generation == loadID, locationKey == owner, options == browseOptions else { return }
            videos = ordered
            contentsKey = snapshotKey
            return
        }
        clearContents()
        await restoreOrReload()
    }
    func setFolderSort(_ sort: FolderSort) async {
        guard sort != folderSort else { return }
        let loaded=contentsKey==snapshotKey
        folderSort = sort
        folderSortPreferences[locationKey] = sort
        persistDirectorySettings()
        if selectedServer?.kind == .webDAV { if loaded { contentsKey=snapshotKey };return }
        await reload()
    }
    private func restoreBrowseOptions() {
        browseOptions = directoryPreferences[locationKey] ?? BrowseOptions()
        folderSort = folderSortPreferences[locationKey] ?? .nameAscending
    }
    private func recordVisit() {
        guard let server = selectedServer, hasParent else { return }
        var local: String?
        if server.kind == .local {
            guard let url = path.last,
                  let relative = try? LocalMediaIdentity.relativePath(root: server.address, file: url) else { return }
            local = relative
        }
        let item = DirectoryBookmark(sourceID: server.id, name: currentDirectoryName, jellyPath: jellyPath,
                                     davPath: local == nil ? path : [], accountID: server.userID, localPath: local)
        if storedWatchPlaces.entries.first != item { storedWatchPlaces.visit(item, on: server) }
    }

    func forgetVisit(_ id: String) { storedWatchPlaces.forget(id) }

    // Set the destination in one step. The browser owns loading and cancellation.
    func beginVisit(_ item: DirectoryBookmark) -> Bool {
        guard !isSourceHidden(item.sourceID),
              let server = servers.first(where: { $0.id == item.sourceID }),
              WatchPlaces.accepts(item, server: server) else { return false }
        if server.kind == .local, let relative = item.localPath,
           (try? LocalMediaIdentity.fileURL(root: server.address, relativePath: relative)) == nil { return false }
        if selectedID == server.id && locationKey == item.id && error == nil {
            recordVisit()
            return true
        }
        selectLocation(item, server: server)
        clearContents()
        return true
    }

    private func selectLocation(_ item: DirectoryBookmark, server: MediaServer) {
        retainContents()
        selectedID = server.id
        jellyPath = server.kind.isCatalogSource ? item.jellyPath : []
        path = server.kind.isFileSource ? item.davPath : []
        if server.kind == .local { path = localAncestors(item.localPath ?? "", root: server.address) }
        UserDefaults.standard.set(server.id.uuidString, forKey: "selectedServer")
        saveLocation()
        restoreBrowseOptions()
    }

    func toggleDirectoryPin() {
        guard canPinDirectory, let sourceID = selectedID else { return }
        if isDirectoryPinned { bookmarks.removeAll { $0.id == locationKey } }
        else { bookmarks.append(DirectoryBookmark(sourceID: sourceID, name: currentDirectoryName, jellyPath: jellyPath, davPath: path, options: browseOptions, mode: PlaybackMode(rawValue: UserDefaults.standard.string(forKey: "playbackMode") ?? "") ?? .sequential, accountID: selectedServer?.userID,
            localPath: selectedServer?.kind == .local ? (try? LocalMediaIdentity.relativePath(root: selectedServer!.address, file: path.last ?? selectedServer!.address)) : nil)) }
        persistDirectorySettings()
    }
    func removeBookmark(_ bookmark: DirectoryBookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }; persistDirectorySettings()
    }
    func updateBookmark(_ bookmark: DirectoryBookmark) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        bookmarks[index] = bookmark; persistDirectorySettings()
    }
    func options(for bookmark: DirectoryBookmark) -> BrowseOptions {
        bookmark.options ?? directoryPreferences[bookmark.id] ?? BrowseOptions()
    }
    func openBookmark(_ bookmark: DirectoryBookmark) async -> Bool {
        guard !isSourceHidden(bookmark.sourceID) else {
            error = "此固定目录属于私密锁定来源，请先在媒体来源中解锁。"; return false
        }
        guard let server = servers.first(where: { $0.id == bookmark.sourceID }) else {
            error = "此固定目录的媒体来源已移除。"; return false
        }
        if (server.kind == .webDAV || server.kind == .smb) && !bookmark.davPath.allSatisfy({ DirectoryScope.contains(root: server.address, child: $0) }) {
            error = "固定目录超出了此来源的访问范围。"; return false
        }
        guard bookmark.accountID == nil || bookmark.accountID == server.userID else {
            error = "此常用目录属于之前的账号，请重新选择目录。"; return false
        }
        selectLocation(bookmark, server: server)
        if let options = bookmark.options { browseOptions = options; directoryPreferences[locationKey] = options }
        if let mode = bookmark.mode { UserDefaults.standard.set(mode.rawValue, forKey: "playbackMode") }
        persistDirectorySettings(); clearContents(); await restoreOrReload()
        return error == nil
    }
    private func persistDirectorySettings() {
        persist()
    }
    func toggleFavorite(_ video: Video) {
        if favorites.contains(video.id) {
            favorites.remove(video.id)
            syncRemovedFavorites[video.id] = Date().timeIntervalSince1970
        } else {
            favorites.insert(video.id)
            syncRemovedFavorites.removeValue(forKey: video.id)
        }
        persistSyncTombstones()
        personalVideos[video.id] = personalVideos[video.id]?.updatingMetadata(video) ?? PersonalVideo(video: video)
        persistPersonalVideos()
    }
    func savePosition(_ video: Video, time: Double) {
        guard time.isFinite, isAvailable(video) || video.offlineOnly == true else { return }
        positions[video.id] = max(0, time)
        progressSnapshots[video.id] = ProgressSnapshot(position: max(0, time), updatedAt: Date(), pending: video.remoteID != nil)
        var saved = PersonalVideo(video: video, lastPlayedAt: time > 1 ? Date() : personalVideos[video.id]?.lastPlayedAt)
        saved.video.resume = max(0, time)
        let wasInHistory = personalVideos[video.id]?.lastPlayedAt != nil
        personalVideos[video.id] = saved
        let removed: Set<String> = wasInHistory ? [] : prunePersonalVideos()
        checkpointProgress(video.id, removing: removed)
        if !CloudSyncService.shared.isApplyingRemote {
            markLocalMutation()
            CloudSyncService.shared.schedulePush(library: self)
        }
    }
    func resumePosition(_ video: Video) -> Double { positions[video.id] ?? video.resume }
    func rememberEpisodes(_ videos: [Video]) {
        let before = episodeCatalog
        let groups = Dictionary(grouping: videos.filter { ContinuousWatching.seriesKey($0) != nil }) { ContinuousWatching.seriesKey($0)! }
        for (key, values) in groups {
            episodeCatalog[key] = ContinuousWatching.ordered(values).map { PersonalVideo(video: $0).video }
        }
        let recent = personalVideos.values.sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }.compactMap { ContinuousWatching.seriesKey($0.video) }
        let keep = Array(groups.keys) + recent + episodeCatalog.keys.sorted()
        var seen = Set<String>()
        let keys = Set(keep.filter { seen.insert($0).inserted }.prefix(30))
        episodeCatalog = episodeCatalog.filter { keys.contains($0.key) }
        if before != episodeCatalog { persistEpisodes() }
    }
    private func persistEpisodes() {
        persist()
    }
    var continueWatching: [ContinueWatchingItem] {
        ContinuousWatching.items(records: personalVideos.values.filter { isAvailable($0.video) }, positions: positions, episodes: episodeCatalog)
            .map { item in var copy = item; copy.video = resolved(item.video); return copy }
    }
    func removeContinueWatching(_ item: ContinueWatchingItem) {
        for id in item.historyIDs { personalVideos[id]?.lastPlayedAt = nil }
        persistPersonalVideos()
    }
    func refreshContinueWatching(refresh: Bool = false) async {
        // Refresh visible resume positions in parallel with the episode catalog.
        // No network round trip is added to PlayerView.open or offline playback.
        let existing = continueWatching
        async let positionsRefresh: Void = refreshVisiblePositions(Array(existing.prefix(8)))
        var collected = [Video]()
        defer { if !collected.isEmpty { rememberEpisodes(collected.filter { isAvailable($0) }) } }
        for entry in existing where entry.video.seriesID != nil {
            guard !Task.isCancelled, let server = servers.first(where: { $0.id == entry.video.sourceID }),
                  let series = entry.video.seriesID else { continue }
            if let items = try? await MediaClient.shared.catalogItems(server: server, parentID: series, type: "Episode", refresh: refresh) {
                guard !Task.isCancelled, servers.contains(where: { $0.id == server.id }) else { return }
                collected += items.map { $0.video(server: server) }
            }
        }
        await positionsRefresh
    }

    private func refreshVisiblePositions(_ visible: [ContinueWatchingItem]) async {
        await withTaskGroup(of: Void.self) { group in
            for (index, item) in visible.enumerated() {
                if index >= 3 { await group.next() }
                let video = item.video
                guard !Task.isCancelled, let server = servers.first(where: { $0.id == video.sourceID }),
                      server.kind.isCatalogSource, video.remoteID != nil, video.offlineOnly != true else { continue }
                group.addTask { await self.mergeRemoteProgress(video, server: server) }
            }
        }
    }

    var recentVideos: [Video] {
        personalVideos.values.filter {
            $0.lastPlayedAt != nil && isAvailable($0.video) && WatchProgress.canResume(position: resumePosition($0.video), duration: $0.video.duration)
        }.sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }.map { resolved($0.video) }
    }
    var favoriteVideos: [Video] {
        personalVideos.values.filter { favorites.contains($0.id) && isAvailable($0.video) }
            .map { resolved($0.video) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    private func isAvailable(_ video: Video) -> Bool {
        if let id = video.streamLinkID { return StreamLinkStore.shared.links.contains { $0.id == id && $0.video.id == video.id } }
        if isSourceHidden(video.sourceID) { return false }
        return video.sourceID == nil || servers.contains { $0.id == video.sourceID }
    }
    func removeStreamLinkRecords(_ videoID: String) {
        personalVideos[videoID] = nil; favorites.remove(videoID); positions[videoID] = nil; progressSnapshots[videoID] = nil
        persist()
    }
    func watchVideo(_ video: Video) -> Video {
        guard video.artwork == nil else { return video }
        return resolved(video)
    }
    private func resolved(_ video: Video) -> Video {
        var result = video
        if let index = video.demoIndex { result.url = Bundle.main.url(forResource: "demo\(index)", withExtension: "mp4") }
        if let server = servers.first(where: { $0.id == video.sourceID }), let id = video.remoteID {
            result.artwork = ServerURL.endpoint(server.address, "Items/\(id)/Images/Primary", query: ["maxWidth": "700", "quality": "85"])
        }
        result.resume = resumePosition(video)
        return result
    }
    func remember(_ videos: [Video]) {
        var changed = false
        for video in videos {
            let old = personalVideos[video.id]
            guard favorites.contains(video.id) || old?.lastPlayedAt != nil else { continue }
            let updated = old?.updatingMetadata(video) ?? PersonalVideo(video: video)
            guard updated != old else { continue }
            personalVideos[video.id] = updated
            changed = true
        }
        if changed { persistPersonalVideos() }
    }
    func removeHistory(_ video: Video) {
        personalVideos[video.id]?.lastPlayedAt = nil
        // Keep playback progress: removing a history entry does not reset the server's position.
        if !favorites.contains(video.id) { personalVideos.removeValue(forKey: video.id) }
        persistPersonalVideos()
    }
    private func persistPersonalVideos() {
        _ = prunePersonalVideos()
        persist()
    }
    private func prunePersonalVideos() -> Set<String> {
        let oldIDs = Set(personalVideos.keys)
        if personalVideos.count <= 200 {
            personalVideos = personalVideos.filter { favorites.contains($0.key) || $0.value.lastPlayedAt != nil }
            return oldIDs.subtracting(personalVideos.keys)
        }
        let recentIDs = Set(personalVideos.values.filter { $0.lastPlayedAt != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }.prefix(200).map(\.id))
        personalVideos = personalVideos.filter { favorites.contains($0.key) || recentIDs.contains($0.key) }
        return oldIDs.subtracting(personalVideos.keys)
    }
}


extension LibraryStore {
    private func checkpointProgress(_ id: String, removing: Set<String> = []) {
        guard !storageBlocked, let progress = progressSnapshots[id] else { return }
        changes.record(id, progress: progress, history: personalVideos[id], removed: removing)
        checkpointSequence += 1
        let sequence = checkpointSequence, value = changes, file = snapshotStore.file
        checkpoint = Task { [weak self, changeWriter] in
            guard self?.checkpointSequence == sequence else { return }
            do { try await changeWriter.save(value, for: file, sequence: sequence) }
            catch {
                guard let self, self.checkpointSequence == sequence else { return }
                self.storageWriteFailed = true
                self.storageMessage = "最近的播放位置尚未保存，请检查设备存储空间。"
            }
        }
    }

    func flushProgress() async { await checkpoint?.value }

    func persistProgress() {
        persist()
    }
    func acknowledgeProgress(_ id: String, position: Double, capturedAt: Date) {
        guard var snapshot = progressSnapshots[id], snapshot.updatedAt <= capturedAt, abs(snapshot.position - position) < 1 else { return }
        guard snapshot.pending else { return }
        snapshot.pending = false; progressSnapshots[id] = snapshot
        checkpointProgress(id)
    }
    private func mergeRemoteProgress(_ video: Video, server: MediaServer) async {
        let before = progressSnapshots[video.id]
        let previousPosition = positions[video.id]
        guard let remote = try? await MediaClient.shared.freshProgress(video: video, server: server),
              !Task.isCancelled, servers.contains(server), progressSnapshots[video.id] == before,
              positions[video.id] == previousPosition, isAvailable(video),
              remote.PlaybackPositionTicks != nil || remote.Played == true else { return }
        let date = MediaTimestamp.parse(remote.LastPlayedDate)
        let position = remote.Played == true ? max(0, video.duration) : Double(remote.PlaybackPositionTicks ?? 0) / 10_000_000
        let merged = before?.resolved(serverPosition: position, serverLastPlayed: date) ?? position
        guard merged >= 0, merged != previousPosition else { return }
        positions[video.id] = merged
        progressSnapshots[video.id] = ProgressSnapshot(position: merged, updatedAt: date ?? Date(), pending: false)
        if var record = personalVideos[video.id] {
            record.video.resume = merged
            record.video.isWatched = remote.Played
            personalVideos[video.id] = record
        }
        checkpointProgress(video.id)
    }

    func reconnect(_ original: MediaServer, name: String, address: String, password: String, remembersPlayback: Bool? = nil, fileLibraryStyle: FileLibraryStyle? = nil, isPrivacyLocked: Bool? = nil) async throws {
        var candidate = original
        if original.kind.isFileSource, let remembersPlayback { candidate.remembersPlayback = remembersPlayback }
        if original.kind.isFileSource, let fileLibraryStyle { candidate.fileLibraryStyle = fileLibraryStyle }
        if let isPrivacyLocked { candidate.isPrivacyLocked = isPrivacyLocked ? true : nil }
        candidate.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? original.name : name
        candidate.address = try original.kind == .smb ? SMBLocation.parse(address: address) : ServerURL.parse(address)
        let secret: String
        if original.kind.isCatalogSource {
            let (token, userID) = try await MediaClient.shared.signIn(server: candidate, password: password)
            guard userID == original.userID else { throw MediaError.message("这个地址对应不同账号。请添加为新来源，避免混合观看记录。") }
            secret = token
        } else if original.kind == .smb {
            guard candidate.address == original.address else { throw MediaError.message("SMB 共享目录变更请添加为新来源。") }
            _ = try await SMBSourceProvider.entries(server: candidate, directory: nil, password: password); secret = password
        } else {
            guard candidate.address == original.address else { throw MediaError.message("WebDAV 路径变更请添加为新来源。") }
            _ = try await MediaClient.shared.webDAV(server: candidate, password: password); secret = password
        }
        try Task.checkCancellation()
        await directoryCache.remove(sourceID: original.id)
        try Task.checkCancellation()
        guard let index = servers.firstIndex(of: original) else { throw CancellationError() }
        let previous = Credentials.read(original.id)
        try Credentials.save(secret, for: original.id)
        servers[index] = candidate
        guard persist() else {
            servers[index] = original
            if let previous { try Credentials.save(previous, for: original.id) }
            else { Credentials.delete(original.id) }
            throw MediaError.message(storageMessage ?? "来源未能保存。")
        }
        if original.remembersPlayback == true, candidate.kind.isFileSource, candidate.remembersPlayback != true {
            storedWatchPlaces.removeSource(candidate.id)
        }
        snapshots = snapshots.filter { !$0.key.hasPrefix(original.id.uuidString + ":") }
        browserPositions = browserPositions.filter { !$0.key.hasPrefix(original.id.uuidString + ":") }
        await MediaCache.shared.clear(server: original); await ArtworkCache.shared.clear()
        if candidate.isPrivacyLocked == true && !PrivacyLockStore.shared.isUnlocked {
            enforcePrivacyLock()
        } else if selectedID == original.id {
            await reload()
        }
    }

    func markLocalMutation(at timestamp: TimeInterval = Date().timeIntervalSince1970) {
        lastLocalMutationAt = max(lastLocalMutationAt, timestamp)
        UserDefaults.standard.set(lastLocalMutationAt, forKey: "sync.lastLocalMutationAt.v1")
    }

    func persistSyncTombstones() {
        if let data = try? JSONEncoder().encode(syncDeletedServers) {
            UserDefaults.standard.set(data, forKey: "sync.deletedServers.v1")
        }
        if let data = try? JSONEncoder().encode(syncRemovedFavorites) {
            UserDefaults.standard.set(data, forKey: "sync.removedFavorites.v1")
        }
    }

    func applySyncedEnvelope(_ merged: CloudSyncEnvelope) {
        let localServers = servers.filter { $0.kind == .local }
        let localIDs = Set(localServers.map(\.id))
        let nextServers = localServers + merged.remoteServers.filter { $0.kind != .local }
        if servers != nextServers {
            servers = nextServers
        }
        syncDeletedServers = merged.deletedServerIDs
        syncRemovedFavorites = merged.removedFavorites
        persistSyncTombstones()

        let localOnlyFavorites = favorites.filter { id in localIDs.contains { id.hasPrefix($0.uuidString) } }
        favorites = merged.favorites.union(localOnlyFavorites)

        for (id, pos) in merged.positions {
            let remoteDate = merged.positionTimestamps[id].map { Date(timeIntervalSince1970: $0) }
            let existingSnapshot = progressSnapshots[id]
            let shouldAdopt: Bool
            if let remoteDate, let existingDate = existingSnapshot?.updatedAt {
                shouldAdopt = remoteDate >= existingDate
            } else if positions[id] == nil {
                shouldAdopt = true
            } else {
                shouldAdopt = pos > (positions[id] ?? 0)
            }
            if shouldAdopt {
                positions[id] = pos
                progressSnapshots[id] = ProgressSnapshot(
                    position: pos,
                    updatedAt: remoteDate ?? existingSnapshot?.updatedAt ?? Date(),
                    pending: existingSnapshot?.pending ?? false
                )
            }
        }

        let localBookmarks = bookmarks.filter { $0.localPath != nil || localIDs.contains($0.sourceID) }
        var seenBookmarkIDs = Set(localBookmarks.map(\.id))
        let remoteBookmarks = merged.bookmarks.filter { seenBookmarkIDs.insert($0.id).inserted }
        bookmarks = localBookmarks + remoteBookmarks

        if merged.updatedAt > lastLocalMutationAt {
            lastLocalMutationAt = merged.updatedAt
            UserDefaults.standard.set(lastLocalMutationAt, forKey: "sync.lastLocalMutationAt.v1")
        }

        if let selectedID, !servers.contains(where: { $0.id == selectedID }) {
            if let fallback = visibleServers.first {
                beginBrowsing(fallback.id)
                Task { await loadIfNeeded() }
            } else {
                showDemo()
            }
        }
        persist()
    }
}

// MARK: - iCloud KVS Cross-Device Sync & Encrypted Backup Service

@MainActor @Observable
final class CloudSyncService {
    static let shared = CloudSyncService()

    private(set) var lastSyncedAt: Date?
    private(set) var syncStatus: String = "尚未同步"
    private(set) var isSyncing = false
    @ObservationIgnored private(set) var isApplyingRemote = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private weak var observedLibrary: LibraryStore?
    @ObservationIgnored private let isDisabledForAutomatedTest: Bool

    var isEnabled: Bool {
        get {
            guard !isDisabledForAutomatedTest else { return false }
            if UserDefaults.standard.object(forKey: "icloudSyncEnabled") == nil { return true }
            return UserDefaults.standard.bool(forKey: "icloudSyncEnabled")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "icloudSyncEnabled")
            if newValue, let library = observedLibrary {
                Task { await syncNow(library: library) }
            }
        }
    }

    init() {
        #if DEBUG
        isDisabledForAutomatedTest = ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--glide-") })
        #else
        isDisabledForAutomatedTest = false
        #endif
        let savedTime = UserDefaults.standard.double(forKey: "sync.lastSyncedAt.v1")
        if savedTime > 0 {
            lastSyncedAt = Date(timeIntervalSince1970: savedTime)
            syncStatus = "已同步"
        }
    }

    func startObserving(library: LibraryStore) {
        observedLibrary = library
        guard !isDisabledForAutomatedTest else { return }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: NSUbiquitousKeyValueStore.default,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let library = self.observedLibrary, self.isEnabled else { return }
                    await self.syncNow(library: library)
                }
            }
        }
        guard isEnabled else { return }
        Task { await syncNow(library: library) }
    }

    func schedulePush(library: LibraryStore) {
        observedLibrary = library
        guard isEnabled, !isApplyingRemote else { return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.isEnabled else { return }
            await self.syncNow(library: library)
        }
    }

    func syncNow(library: LibraryStore) async {
        observedLibrary = library
        guard isEnabled, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let kvs = NSUbiquitousKeyValueStore.default
        kvs.synchronize()

        var remoteShards: [CloudSyncEnvelope.Shard: Data] = [:]
        for shard in CloudSyncEnvelope.Shard.allCases {
            if let data = kvs.data(forKey: shard.rawValue) {
                remoteShards[shard] = data
            }
        }
        let remote = CloudSyncEnvelope.decodeShards(remoteShards)
        let local = buildLocalEnvelope(library: library)
        let merged = CloudSyncEnvelope.merge(local: local, remote: remote)

        if !merged.isEmpty {
            applyMergedEnvelope(merged, into: library)
            do {
                let encoded = try merged.encodedShards()
                for (shard, data) in encoded {
                    kvs.set(data, forKey: shard.rawValue)
                }
                kvs.synchronize()
                let now = Date()
                lastSyncedAt = now
                UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "sync.lastSyncedAt.v1")
                syncStatus = "已同步"
            } catch {
                syncStatus = "同步未完成：" + error.localizedDescription
            }
        } else {
            let now = Date()
            lastSyncedAt = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "sync.lastSyncedAt.v1")
            syncStatus = "已同步（暂无云端记录）"
        }
    }

    func buildLocalEnvelope(library: LibraryStore) -> CloudSyncEnvelope {
        let localIDs = Set(library.servers.filter { $0.kind == .local }.map(\.id))
        let remoteServers = library.servers.filter { $0.kind != .local }.map { server -> MediaServer in
            var copy = server
            copy.localBookmark = nil
            return copy
        }
        let syncedFavorites = library.favorites.filter { id in
            !localIDs.contains { id.hasPrefix($0.uuidString) }
        }
        var syncedPositions: [String: Double] = [:]
        var syncedTimestamps: [String: TimeInterval] = [:]
        for (id, pos) in library.positions where pos.isFinite && pos >= 0 {
            if localIDs.contains(where: { id.hasPrefix($0.uuidString) }) { continue }
            syncedPositions[id] = pos
            if let ts = library.progressSnapshots[id]?.updatedAt.timeIntervalSince1970 {
                syncedTimestamps[id] = ts
            }
        }

        let publicLinks: [SyncedStreamLink] = StreamLinkStore.shared.links.compactMap { record in
            guard let payload = try? StreamLinkStore.shared.payload(record.id), payload.headers.isEmpty else { return nil }
            return SyncedStreamLink(id: record.id, name: record.name, url: payload.url, createdAt: record.createdAt)
        }

        let envelope = CloudSyncEnvelope(
            remoteServers: remoteServers,
            deletedServerIDs: library.syncDeletedServers,
            favorites: syncedFavorites,
            removedFavorites: library.syncRemovedFavorites,
            positions: syncedPositions,
            positionTimestamps: syncedTimestamps,
            bookmarks: library.bookmarks.filter { $0.localPath == nil && !localIDs.contains($0.sourceID) },
            channels: DiscoveryStore.shared.channels,
            timeScopes: DiscoveryStore.shared.timeScopes,
            moments: MomentStore.shared.moments,
            clips: ClipStore.shared.snapshot,
            streamLinks: publicLinks,
            updatedAt: library.lastLocalMutationAt
        )
        return envelope.sanitized()
    }

    private func applyMergedEnvelope(_ merged: CloudSyncEnvelope, into library: LibraryStore) {
        isApplyingRemote = true
        defer { isApplyingRemote = false }

        library.applySyncedEnvelope(merged)

        // Merge DiscoveryStore channels & timeScopes.
        for channel in merged.channels {
            try? DiscoveryStore.shared.save(channel)
        }
        if !merged.timeScopes.isEmpty {
            try? DiscoveryStore.shared.setTimeScopes(merged.timeScopes)
        }

        // Merge MomentStore.
        let existingMomentIDs = Set(MomentStore.shared.moments.map(\.id))
        for moment in merged.moments where !existingMomentIDs.contains(moment.id) {
            try? MomentStore.shared.save(moment)
        }

        // Merge ClipStore.
        if !merged.clips.clips.isEmpty || !merged.clips.collections.isEmpty {
            try? ClipStore.shared.change { snapshot in
                let existingClipIDs = Set(snapshot.clips.map(\.id))
                for clip in merged.clips.clips where !existingClipIDs.contains(clip.id) {
                    if snapshot.clips.count < 1000 {
                        snapshot.clips.append(clip)
                    }
                }
                let validClipIDs = Set(snapshot.clips.map(\.id))
                for collection in merged.clips.collections {
                    if let idx = snapshot.collections.firstIndex(where: { $0.id == collection.id }) {
                        var seen = Set(snapshot.collections[idx].clipIDs)
                        for cid in collection.clipIDs where validClipIDs.contains(cid) && seen.insert(cid).inserted && snapshot.collections[idx].clipIDs.count < 100 {
                            snapshot.collections[idx].clipIDs.append(cid)
                        }
                    } else if snapshot.collections.count < 100 {
                        var copy = collection
                        copy.clipIDs = Array(copy.clipIDs.filter { validClipIDs.contains($0) }.prefix(100))
                        snapshot.collections.append(copy)
                    }
                }
            }
        }

        // Merge public StreamLinks.
        let existingLinkURLs = Set(StreamLinkStore.shared.links.compactMap { record in
            (try? StreamLinkStore.shared.payload(record.id))?.url.absoluteString.lowercased()
        })
        for link in merged.streamLinks where !existingLinkURLs.contains(link.url.absoluteString.lowercased()) {
            if let payload = try? StreamLinkPayload.parse(link.url.absoluteString) {
                _ = try? StreamLinkStore.shared.save(name: link.name, payload: payload)
            }
        }
    }

    func exportBackup(library: LibraryStore, password: String, includeCredentials: Bool) throws -> Data {
        var envelope = buildLocalEnvelope(library: library)
        envelope.updatedAt = max(envelope.updatedAt, Date().timeIntervalSince1970)

        var credentials: [String: String]? = nil
        if includeCredentials {
            var map: [String: String] = [:]
            for server in envelope.remoteServers {
                if let secret = Credentials.read(server.id), !secret.isEmpty {
                    map[server.id.uuidString] = secret
                }
            }
            for link in StreamLinkStore.shared.links {
                if let secret = Credentials.read(link.id), !secret.isEmpty {
                    map[link.id.uuidString] = secret
                }
            }
            for keyID in [PlaybackPreferences.tmdbKeyCredentialID, PlaybackPreferences.assrtTokenCredentialID] {
                if let secret = Credentials.read(keyID), !secret.isEmpty {
                    map[keyID.uuidString] = secret
                }
            }
            if !map.isEmpty { credentials = map }
        }

        let payload = ZoetBackupArchive.Payload(
            createdAt: Date(),
            appVersion: PlaybackPreferences.appVersion,
            syncEnvelope: envelope,
            credentials: credentials
        )
        return try ZoetBackupArchive.encrypt(payload, password: password)
    }

    func importBackup(_ data: Data, into library: LibraryStore, password: String) async throws -> String {
        let payload = try ZoetBackupArchive.decrypt(data, password: password)

        if let creds = payload.credentials {
            for (key, secret) in creds {
                if let uuid = UUID(uuidString: key), !secret.isEmpty {
                    try? Credentials.save(secret, for: uuid)
                }
            }
        }

        let local = buildLocalEnvelope(library: library)
        let merged = CloudSyncEnvelope.merge(local: local, remote: payload.syncEnvelope)
        applyMergedEnvelope(merged, into: library)

        if isEnabled {
            schedulePush(library: library)
        }

        let serverCount = payload.syncEnvelope.remoteServers.count
        let channelCount = payload.syncEnvelope.channels.count
        let progressCount = payload.syncEnvelope.positions.count
        return "已恢复 \(serverCount) 个媒体来源、\(channelCount) 个频道与 \(progressCount) 条观看记录"
    }
}
