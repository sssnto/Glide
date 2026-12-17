import SwiftUI

@main
struct GlideApp: App {
    @UIApplicationDelegateAdaptor(GlideAppDelegate.self) private var appDelegate
    @State private var library = LibraryStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appAppearance") private var appearance = GlideAppearance.system.rawValue
    var body: some Scene {
        WindowGroup {
            root
                .environment(\.webDAVArtworkRevision,library.artworkRevision)
                .environment(\.rotationQueue,library.rotationQueue)
                .preferredColorScheme((GlideAppearance(rawValue: appearance) ?? .system).colorScheme)
                .tint(GlideTheme.accent)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    library.releaseBrowsingCaches()
                    Task {
                        await ArtworkCache.shared.clear()
                        await MediaCache.shared.discardMemory()
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .background else { return }
                    let task = UIApplication.shared.beginBackgroundTask(withName: "Glide.Progress")
                    Task { @MainActor in
                        await library.flushProgress()
                        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
                    }
                }
                #if DEBUG
                .onAppear {
                    if ProcessInfo.processInfo.arguments.contains("--glide-ui-audit") || Bundle.main.bundleIdentifier == "com.songpeng.glide.rotationqa" { UIApplication.shared.isIdleTimerDisabled = true }
                }
                .task {
                    if ProcessInfo.processInfo.arguments.contains("--glide-v2-preview"),Bundle.main.bundleIdentifier == "com.songpeng.glide.v2preview" {
                        library.showDemo()
                        if let video=library.videos.first { library.savePosition(video,time:4) }
                        if let video=library.videos.dropFirst().first,!library.favorites.contains(video.id) { library.toggleFavorite(video) }
                    }
                    if ProcessInfo.processInfo.arguments.contains("--glide-link-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-discovery-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-map-fixture") || ProcessInfo.processInfo.arguments.contains("--glide-trip-fixture") { library.showDemo() }
                    if ProcessInfo.processInfo.arguments.contains("--glide-trip-fixture"), ProcessInfo.processInfo.arguments.contains("--glide-trip-reset-demo-progress") {
                        for index in 0..<3 { library.positions.removeValue(forKey: "demo-\(index)") }
                    }
                    if ProcessInfo.processInfo.arguments.contains("--glide-dual-subtitle-fixture") {
                        do { try await DualSubtitleFixtures.prepare(library) }
                        catch { library.error = "双字幕验证准备失败：" + error.localizedDescription }
                    } else if ProcessInfo.processInfo.arguments.contains("--glide-subtitle-smb-fixture") {
                        do { try await SubtitleFixtures.prepareSMB(library) }
                        catch { library.error = "SMB 字幕验证准备失败：" + error.localizedDescription }
                    } else if ProcessInfo.processInfo.arguments.contains("--glide-subtitle-fixture") {
                        do { try await SubtitleFixtures.prepare(library) }
                        catch { library.error = "字幕验证准备失败：" + error.localizedDescription }
                    } else if ProcessInfo.processInfo.arguments.contains("--glide-smb-fixture") {
                        do { try await library.prepareSMBFixture() }
                        catch { library.error = "SMB 验证准备失败：" + error.localizedDescription }
                    } else if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-fixture") {
                        do { try await library.prepareJellyfinFixture() }
                        catch { library.error = "服务器验证准备失败：" + error.localizedDescription }
                    } else if ProcessInfo.processInfo.arguments.contains("--glide-format-fixtures") {
                        do { try await library.prepareFormatFixtures() }
                        catch { library.error = "格式验证准备失败：" + error.localizedDescription }
                    } else if ProcessInfo.processInfo.arguments.contains("--glide-local-fixture") {
                        do { try await library.prepareLocalFixture() }
                        catch { library.error = "本地验证准备失败：" + error.localizedDescription }
                    }
                }
                #endif
        }
    }
    @ViewBuilder private var root: some View {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--glide-v3-soak"), Bundle.main.bundleIdentifier == "com.songpeng.glide.v2preview" {
            PlaybackPressureFixture(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-v3-queue-fixture"), Bundle.main.bundleIdentifier == "com.songpeng.glide.v2preview" {
            QueueExpansionFixture(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-grid-layout-fixture"), Bundle.main.bundleIdentifier == "com.songpeng.glide.compatibilityqa" {
            if #available(iOS 18, *) { GridLayoutQAView() }
        } else if ProcessInfo.processInfo.arguments.contains("--glide-login-investigation"), Bundle.main.bundleIdentifier == "com.songpeng.glide.compatibilityqa" {
            JellyfinLoginQAView(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-file-size-fixture"), Bundle.main.bundleIdentifier == "com.songpeng.glide.compatibilityqa" {
            FileManagementQAView(library: library, folderName:"size-sort")
        } else if ProcessInfo.processInfo.arguments.contains("--glide-file-management-fixture"), Bundle.main.bundleIdentifier == "com.songpeng.glide.compatibilityqa" {
            FileManagementQAView(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-rotation-recovery-probe") || ProcessInfo.processInfo.arguments.contains("--glide-nas-rotation-acceptance") || ProcessInfo.processInfo.arguments.contains("--glide-nas-batch-rotation-acceptance") || ProcessInfo.processInfo.arguments.contains("--glide-nas-batch-readonly") {
            JellyfinRotationRecoveryProbe(library:library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-rotation-fixture") {
            JellyfinRotationQAView(library:library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-webdav-artwork-probe") || ProcessInfo.processInfo.arguments.contains("--glide-webdav-artwork-investigate") {
            WebDAVArtworkQAProbe(library:library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-webdav-playback-probe") || ProcessInfo.processInfo.arguments.contains("--glide-webdav-playback-investigate") {
            WebDAVPlaybackQAProbe(library:library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-webdav-presentation-fixture") {
            WebDAVPresentationQAView(library:library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-directory-cache-probe") || ProcessInfo.processInfo.arguments.contains("--glide-directory-cache-live-probe") {
            DirectoryCacheQAProbe(library:library,live:ProcessInfo.processInfo.arguments.contains("--glide-directory-cache-live-probe"))
        } else if ProcessInfo.processInfo.arguments.contains("--glide-rotation-qa") || Bundle.main.bundleIdentifier == "com.songpeng.glide.rotationqa" {
            VideoRotationEditor(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-zoom-probe") {
            VideoZoomQAProbe()
        } else if ProcessInfo.processInfo.arguments.contains("--glide-duo-fixture") {
            DuoQAView(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-clip-fixture") {
            ClipQAView(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-unified-fixture") {
            UnifiedLibraryQAView(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-trip-fixture"), ProcessInfo.processInfo.arguments.contains("--glide-trip-probe") {
            OfflineTripQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-map-probe") {
            VideoNavigationQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-discovery-probe") {
            DiscoveryQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-jellyfin-investigation") || ProcessInfo.processInfo.arguments.contains("--glide-rotation-playback-probe") {
            JellyfinPlaybackQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-subtitle-study-probe") {
            SubtitleStudyQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-dual-subtitle-probe") {
            DualSubtitleQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-emby-probe") {
            EmbyQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-link-skip-probe") {
            LinkSkipQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-subtitle-probe") {
            SubtitleQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-smb-probe") {
            SMBQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-angle-fixture"), Bundle.main.bundleIdentifier == "com.songpeng.glide.v2preview" {
            DualAngleFixture(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-feed-warmup-ui") {
            FeedWarmupUIFixture(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-feed-warmup-probe") {
            FeedWarmupQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-network-buffer-probe") {
            NetworkBufferQAProbe(library: library)
        } else if ProcessInfo.processInfo.arguments.contains("--glide-compatibility-probe") {
            CompatibilityQAProbe(library: library)
        } else { AdaptiveLibraryRoot(library: library) }
#else
        AdaptiveLibraryRoot(library: library)
#endif
    }
}

#if DEBUG
extension LibraryStore {
    func prepareSMBFixture() async throws {
        let address = try SMBLocation.parse(address: UserDefaults.standard.string(forKey: "glideSMBFixtureAddress") ?? "127.0.0.1:1445", share: "media")
        if let fixture = servers.first(where: { $0.name == "SMB UI Playback Fixture" && $0.address == address }) {
            try Credentials.save("glide150-fixture", for: fixture.id)
            UserDefaults.standard.removeObject(forKey: "davPath." + fixture.id.uuidString)
            await select(fixture.id)
        } else { try await add(name: "SMB UI Playback Fixture", kind: .smb, address: address.absoluteString, username: "glide", password: "glide150-fixture") }
    }
    /// The project's loopback-only synthetic server, using production authentication and storage.
    func prepareJellyfinFixture() async throws {
        let port = UserDefaults.standard.bool(forKey: "glideSubtitleSwitchFixture") ? 8793 : 8768
        let address = "http://127.0.0.1:\(port)/mock/jellyfin"
        let fixture = servers.first { $0.name == "Glide Recovery Fixture" && $0.address.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == address }
        if let fixture {
            // Reinstalling an unsigned simulator build can retain its snapshot
            // without retaining Keychain entries. Reauthenticate this fixed
            // local fixture rather than reusing an unusable test credential.
            let (token, _) = try await MediaClient.shared.signIn(server: fixture, password: "demo")
            try Credentials.save(token, for: fixture.id)
            // The synthetic server changes its catalog between recovery scenarios.
            await MediaCache.shared.clear(server: fixture, preservingRotationCovers:
                ProcessInfo.processInfo.arguments.contains("--glide-keep-cover-cache"))
            if ProcessInfo.processInfo.arguments.contains("--glide-subtitle-reset") {
                try SubtitleSource.store.remove(sourceID: fixture.id)
            }
            let key = "glide.learnedVideoConversion.v1"
            var learned = UserDefaults.standard.dictionary(forKey: key) ?? [:]
            for sample in ["broken", "buffer4k"] { learned.removeValue(forKey: fixture.id.uuidString + sample) }
            UserDefaults.standard.set(learned, forKey: key)
            // Prove that the explicit "from beginning" request wins over saved progress.
            positions[fixture.id.uuidString + "buffered"] = 30
            await select(fixture.id)
        }
        else { try await add(name: "Glide Recovery Fixture", kind: .jellyfin, address: address, username: "demo", password: "demo") }
    }
    /// Fixed synthetic QA directory in the simulator sandbox; no external path argument.
    func prepareFormatFixtures() async throws {
        UIApplication.shared.isIdleTimerDisabled = true
        UserDefaults.standard.set("sequential", forKey: "playbackMode")
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FormatFixtures")
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("manifest.json").path) else {
            throw MediaError.message("请先生成并安装合成验证样例。")
        }
        if let existing = servers.first(where: { $0.name == "FormatFixtures" }) {
            UserDefaults.standard.removeObject(forKey: "localPath." + existing.id.uuidString)
            await select(existing.id)
        } else { try await mountLocalDirectory(root) }
    }
    /// Only bundled demos in an isolated simulator fixture; never touches user-selected files.
    func prepareLocalFixture() async throws {
        UserDefaults.standard.set("sequential", forKey: "playbackMode")
        if let existing = servers.first(where: { $0.name == "本地验证目录" }) {
            favorites = favorites.filter { !$0.hasPrefix(existing.id.uuidString + ":local:") }
            guard persist() else { throw MediaError.message("无法重置验证目录的收藏状态。") }
            if let imported = servers.first(where: { $0.kind == .local && $0.localBookmark == nil }),
               !FileManager.default.fileExists(atPath: LocalMediaStore.managedDirectory(imported.id).appendingPathComponent("demo0 (2).mp4").path) {
                _ = try await importLocalVideos([Bundle.main.url(forResource: "demo0", withExtension: "mp4")!])
            }
            UserDefaults.standard.removeObject(forKey: "localPath." + existing.id.uuidString)
            await select(existing.id); return
        }
        let manager = FileManager.default
        let root = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LocalFixture/本地验证目录")
        try manager.createDirectory(at: root.appendingPathComponent("子目录"), withIntermediateDirectories: true)
        let first = Bundle.main.url(forResource: "demo0", withExtension: "mp4")!
        let second = Bundle.main.url(forResource: "demo1", withExtension: "mp4")!
        for (source, name) in [(first, "本地片段.mp4"), (second, "子目录/第二片段.mp4")] {
            let target = root.appendingPathComponent(name)
            if !manager.fileExists(atPath: target.path) { try manager.copyItem(at: source, to: target) }
        }
        _ = try await importLocalVideos([first, second])
        _ = try await importLocalVideos([first]) // Exercise collision-safe names through the production path.
        // A rejected selection must not publish the valid first file of the same batch.
        let invalid = root.appendingPathComponent("notes.txt")
        try Data("fixture".utf8).write(to: invalid)
        do {
            _ = try await importLocalVideos([second, invalid])
            throw MediaError.message("混合导入未被拒绝。")
        } catch let error as MediaError {
            if error.localizedDescription == "混合导入未被拒绝。" { throw error }
        }
        try await mountLocalDirectory(root)
    }
}
#endif

#if DEBUG
/// Only available to the demo bundle. Use packaged clips for both the
/// directory preview and the full response, with a repeatable first failure.
private struct QueueExpansionFixture: View {
    let library: LibraryStore
    @State private var failedOnce = false

    var body: some View {
        if let first = library.videos.first, first.demoIndex == 0 {
            PlayerView(library: library, queue: PlaybackQueue(videos: [first], mode: .sequential), loadFullQueue: {
                guard failedOnce else {
                    failedOnce = true
                    throw MediaError.message("演示目录首次载入失败")
                }
                return [first] + (2...30).map { index in
                    var item = first
                    item.id = "fixture-\(index)"
                    item.title = "演示视频 \(index)"
                    return item
                }
            })
        } else {
            ProgressView().task { library.showDemo() }
        }
    }
}
#endif

#if DEBUG
/// Isolated player exercise. Actual playback, natural completion and the app's
/// memory warning handler are used without timers driving player navigation.
private struct PlaybackPressureFixture: View {
    let library: LibraryStore
    @State private var videos: [Video] = []

    var body: some View {
        Group {
            if videos.isEmpty { ProgressView() }
            else {
                PlayerView(library: library, queue: PlaybackQueue(videos: videos, mode: .sequential), scopeName: "连续播放验证")
            }
        }
        .task {
            library.showDemo()
            guard !library.videos.isEmpty else { return }
            let run = UUID().uuidString
            videos = (1...12).map { n in
                var video = library.videos[(n - 1) % library.videos.count]
                video.id = run + "-\(n)"
                video.title = "连续测试 \(n)"
                video.resume = 0
                return video
            }
            for _ in 0..<14 {
                do { try await Task.sleep(for: .seconds(9)) } catch { return }
                NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: UIApplication.shared)
            }
        }
    }
}
#endif
