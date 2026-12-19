import AppIntents
import Observation
import SwiftUI

@MainActor
@Observable
final class DeepLinkRouter {
    static let shared = DeepLinkRouter()
    var pendingLink: ZoetDeepLink?

    func open(_ link: ZoetDeepLink) {
        pendingLink = link
    }

    func consume() -> ZoetDeepLink? {
        let link = pendingLink
        pendingLink = nil
        return link
    }
}

@main
struct ZoetApp: App {
    @UIApplicationDelegateAdaptor(ZoetAppDelegate.self) private var appDelegate
    @State private var library = LibraryStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appAppearance") private var appearance = ZoetAppearance.system.rawValue
    @AppStorage("privacyBackgroundBlur") private var privacyBackgroundBlur = true
    @AppStorage("privacyAutoLockOnBackground") private var privacyAutoLock = true

    init() {
        Self.configureNavigationBarAppearance()
    }

    private static func configureNavigationBarAppearance() {
        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        scrollEdge.backgroundColor = .clear
        scrollEdge.shadowColor = .clear

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithTransparentBackground()
        scrolled.backgroundEffect = UIBlurEffect(style: .systemThinMaterial)
        scrolled.backgroundColor = UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 0.027, green: 0.035, blue: 0.055, alpha: 0.90)
            }
            return UIColor(red: 0.957, green: 0.961, blue: 0.973, alpha: 0.90)
        }
        scrolled.shadowColor = UIColor.separator.withAlphaComponent(0.12)

        let appearance = UINavigationBar.appearance()
        appearance.scrollEdgeAppearance = scrollEdge
        appearance.compactScrollEdgeAppearance = scrollEdge
        appearance.standardAppearance = scrolled
        appearance.compactAppearance = scrolled
    }
    private var shouldShowPrivacyShield: Bool {
        guard scenePhase != .active && privacyBackgroundBlur else { return false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--glide-") }) { return false }
        #endif
        return library.hasPrivacyLockedSources || UserDefaults.standard.bool(forKey: "privacyBackgroundBlurAlways")
    }
    var body: some Scene {
        WindowGroup {
            ZoetDeepLinkHost(library: library) {
                root
            }
                .environment(\.webDAVArtworkRevision,library.artworkRevision)
                .environment(\.rotationQueue,library.rotationQueue)
                .preferredColorScheme((ZoetAppearance(rawValue: appearance) ?? .system).colorScheme)
                .tint(ZoetTheme.accent)
                .overlay {
                    if shouldShowPrivacyShield {
                        ZStack {
                            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                            VStack(spacing: 12) {
                                ZoetWordmark()
                                Text("已开启隐私保护")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .transition(.opacity)
                        .accessibilityIdentifier("privacy.shield")
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    library.releaseBrowsingCaches()
                    Task {
                        await ArtworkCache.shared.clear()
                        await MediaCache.shared.discardMemory()
                    }
                }
                .task {
                    CloudSyncService.shared.startObserving(library: library)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await CloudSyncService.shared.syncNow(library: library) }
                        return
                    }
                    guard phase == .background else { return }
                    if privacyAutoLock && library.hasPrivacyLockedSources && PrivacyLockStore.shared.isUnlocked {
                        PrivacyLockStore.shared.lock()
                        library.enforcePrivacyLock()
                    }
                    let task = UIApplication.shared.beginBackgroundTask(withName: "Zoet.Progress")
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

private struct DeepLinkPlayback: Identifiable {
    let id = UUID()
    let queue: PlaybackQueue
    let scopeName: String
    let cinematic: Bool
    let resumeAt: Double?
    let channelMode: Bool
    let channelID: UUID?
}

private struct ZoetDeepLinkHost<Content: View>: View {
    let library: LibraryStore
    @ViewBuilder let content: () -> Content
    @SceneStorage("glide.selectedSection") private var selectedSection = AppSection.home.rawValue
    @State private var router = DeepLinkRouter.shared
    @State private var playback: DeepLinkPlayback?
    @State private var alertMessage: String?

    var body: some View {
        content()
            .onOpenURL { url in
                if let link = ZoetDeepLink.parse(url) {
                    router.open(link)
                }
            }
            .task {
                if let link = router.consume() {
                    await handle(link)
                }
            }
            .onChange(of: router.pendingLink) { _, next in
                guard next != nil, let link = router.consume() else { return }
                Task { await handle(link) }
            }
            .fullScreenCover(item: $playback) { item in
                PlayerView(
                    library: library,
                    queue: item.queue,
                    scopeName: item.scopeName,
                    cinematic: item.cinematic,
                    initialResumeAt: item.resumeAt,
                    channelMode: item.channelMode,
                    onFirstFrame: item.channelID.map { id in
                        { video in DiscoveryStore.shared.recordStart(channelID: id, videoID: video.id) }
                    },
                    returnLabel: "返回"
                )
            }
            .alert("无法执行快捷操作", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("知道了") { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
    }

    @MainActor
    private func handle(_ link: ZoetDeepLink) async {
        switch link {
        case .tab(let section):
            selectedSection = section.primaryDestination.rawValue

        case .play(let url, let title):
            let store = StreamLinkStore.shared
            let existing = store.links.first { item in
                (try? store.payload(item.id).url) == url
            }
            let saved: SavedStreamLink
            if let existing {
                saved = existing
            } else {
                let fallbackName = url.deletingPathExtension().lastPathComponent
                let displayName = title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                    ?? (fallbackName.isEmpty || fallbackName == "/" ? (url.host ?? "外部视频链接") : fallbackName)
                do {
                    saved = try store.save(name: displayName, payload: StreamLinkPayload(url: url, headers: [:]))
                } catch {
                    alertMessage = error.localizedDescription
                    return
                }
            }
            let video = saved.video
            let pos = library.resumePosition(video)
            let resume = WatchProgress.canResume(position: pos, duration: video.duration) ? pos : nil
            playback = DeepLinkPlayback(
                queue: PlaybackQueue(videos: [video], mode: .sequential, startID: video.id),
                scopeName: saved.name,
                cinematic: true,
                resumeAt: resume,
                channelMode: false,
                channelID: nil
            )

        case .resume:
            let recentPersonal = library.personalVideos.values
                .filter { !library.isSourceHidden($0.video.sourceID) }
                .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
                .first?.video
            let candidate: Video? = library.continueWatching.first?.video ?? recentPersonal ?? library.videos.first
            guard let video = candidate else {
                alertMessage = "暂时没有可继续观看的视频。"
                return
            }
            let lineup = library.lineup(for: video)
            let videos = lineup.videos.isEmpty ? [video] : lineup.videos
            let pos = library.resumePosition(video)
            let resume = WatchProgress.canResume(position: pos, duration: video.duration) ? pos : nil
            playback = DeepLinkPlayback(
                queue: PlaybackQueue(videos: videos, mode: .sequential, startID: video.id),
                scopeName: video.seriesTitle ?? "继续观看",
                cinematic: ["Movie", "Episode"].contains(video.mediaType ?? ""),
                resumeAt: resume,
                channelMode: false,
                channelID: nil
            )

        case .channel(let requestedName):
            let channels = DiscoveryStore.shared.channels.filter { channel in
                channel.scopes.isEmpty || !channel.scopes.allSatisfy { library.isSourceHidden($0.sourceID) }
            }
            let target: PrivateChannel?
            if let requestedName, !requestedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let query = requestedName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                target = channels.first { $0.name.lowercased() == query }
                    ?? channels.first { $0.name.lowercased().contains(query) }
            } else {
                target = channels.first
            }
            guard let channel = target else {
                alertMessage = requestedName == nil ? "你还没有创建私人频道。" : "未找到名为“\(requestedName!)”的私人频道。"
                return
            }
            do {
                let batches = try await DiscoveryResolver.batches(channel.scopes, library: library) { _ in }
                let queueVideos = ChannelPlanner.queue(batches, channel: channel, positions: [:])
                guard !queueVideos.isEmpty else {
                    alertMessage = "频道“\(channel.name)”当前没有可播放内容。"
                    return
                }
                playback = DeepLinkPlayback(
                    queue: PlaybackQueue(videos: queueVideos, mode: .sequential, startID: queueVideos.first?.id),
                    scopeName: channel.name,
                    cinematic: false,
                    resumeAt: nil,
                    channelMode: true,
                    channelID: channel.id
                )
            } catch {
                alertMessage = "准备频道失败：" + error.localizedDescription
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Apple Shortcuts (AppIntents)

struct ZoetResumePlaybackIntent: AppIntent {
    static let title: LocalizedStringResource = "继续观看上次影片"
    static let description = IntentDescription("打开 Zoet 并立即续播最近观看的影片。")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        DeepLinkRouter.shared.open(.resume)
        return .result()
    }
}

struct ZoetPlayURLIntent: AppIntent {
    static let title: LocalizedStringResource = "用 Zoet 播放视频直链"
    static let description = IntentDescription("使用 Zoet 直接播放指定的 HTTP/HTTPS 视频链接。")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "视频链接")
    var url: URL

    @Parameter(title: "片名（可选）")
    var videoTitle: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        let parsed = try StreamLinkPayload.parse(url.absoluteString)
        DeepLinkRouter.shared.open(.play(url: parsed.url, title: videoTitle))
        return .result()
    }
}

struct ZoetStartChannelIntent: AppIntent {
    static let title: LocalizedStringResource = "开启 Zoet 私人频道"
    static let description = IntentDescription("打开 Zoet 并直接播放指定的私人频道。")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "频道名称（可选）")
    var channelName: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        DeepLinkRouter.shared.open(.channel(name: channelName))
        return .result()
    }
}

struct ZoetShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ZoetResumePlaybackIntent(),
            phrases: [
                "用 \(.applicationName) 继续观看",
                "在 \(.applicationName) 继续看上次影片"
            ],
            shortTitle: "继续观看",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: ZoetPlayURLIntent(),
            phrases: [
                "用 \(.applicationName) 播放视频链接"
            ],
            shortTitle: "播放视频直链",
            systemImageName: "link"
        )
        AppShortcut(
            intent: ZoetStartChannelIntent(),
            phrases: [
                "开启 \(.applicationName) 私人频道",
                "打开 \(.applicationName) 频道"
            ],
            shortTitle: "开启私人频道",
            systemImageName: "tv"
        )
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
