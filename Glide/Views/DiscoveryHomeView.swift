import SwiftUI

struct DiscoveryPlayback: Identifiable {
    var id = UUID()
    var videos: [Video]
    var title: String
    var resumeAt: Double?
    var channelID: UUID?
    var startID: String?
    var loadMore: (() async throws -> [Video])?
    var fromWatch = false
}

struct DiscoveryPlayer: View {
    var library: LibraryStore
    var selection: DiscoveryPlayback
    var store: DiscoveryStore
    var onQueueFinished: (() -> Void)? = nil
    var body: some View {
        PlayerView(library: library, queue: PlaybackQueue(videos: selection.videos, mode: .sequential, startID: selection.startID), scopeName: selection.title,
                   initialResumeAt: selection.resumeAt, loadFullQueue: selection.loadMore, channelMode: selection.channelID != nil,
                   onFirstFrame: { video in
                       if let channel = selection.channelID { store.recordStart(channelID: channel, videoID: video.id) }
                   }, onQueueFinished: onQueueFinished, returnLabel: selection.channelID != nil ? "返回频道" : (selection.fromWatch || selection.title == "继续观看") ? "返回观看" : selection.title == "观看历史" ? "返回观看历史":"返回选片")
    }
}

struct DiscoveryHomeView: View {
    let library: LibraryStore
    let openLibrary: () -> Void
    var store = DiscoveryStore.shared

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var playing: DiscoveryPlayback?
    @State private var pendingPlayback: DiscoveryPlayback?
    @State private var sheet: Sheet?
    @State private var visitFailed = false
    private enum Sheet: Identifiable {
        case sources, history, settings, downloads, lineup(WatchLineup), connect(SourceKind)
        var id: String {
            switch self {
            case .sources: "sources"
            case .history: "history"
            case .settings: "settings"
            case .downloads: "downloads"
            case .lineup: "lineup"
            case .connect(let kind): kind.rawValue
            }
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let wide = geometry.size.width >= 740 && !typeSize.isAccessibilitySize
                let feed = WatchWorkspace(history: library.continueWatching, current: library.videos)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        if library.servers.isEmpty && feed.resume == nil {
                            WatchWelcome(library: library, store: store, wide: wide, open: openLibrary,
                                connect: { sheet = .connect($0) }, manage: { sheet = .sources },
                                demo: { if let first = library.videos.first { play(first, resume: nil) } })
                            offline
                        } else {
                            connected(feed, wide: wide)
                        }
                        if let message = store.message ?? library.storageMessage {
                            Label(message, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, wide ? 32 : 18)
                    .padding(.top, wide && library.servers.isEmpty && feed.resume == nil ? max(14, (geometry.size.height - 550) * 0.35) : 14)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 1140).frame(maxWidth: .infinity)
                }
                .refreshable { await library.refreshContinueWatching(refresh: true) }
            }
            .background(GlideTheme.background)
            .navigationTitle("观看").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { GlideWordmark() }
                ToolbarItem(placement: .topBarLeading) {
                    Button { sheet = .history } label: { Label("观看历史", systemImage: "clock.arrow.circlepath") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { UnifiedLibraryView(library: library, openDirectory: browse) } label: {
                        Label("跨来源搜索", systemImage: "magnifyingglass")
                    }.accessibilityIdentifier("unified.open")
                }
                ToolbarItem(placement: .topBarTrailing) { WorkspaceSettingsButton { sheet = .settings } }
            }
            .task { await library.refreshContinueWatching() }
            .alert("无法打开最近目录", isPresented: $visitFailed) {
                Button("知道了", role: .cancel) {}
            } message: { Text("来源或访问权限已改变，请从片库重新选择目录。") }
            .sheet(item: $sheet, onDismiss: finishSheet) { destination in
                switch destination {
                case .settings: WorkspaceSettingsSheet(library: library)
                case .downloads:
                    NavigationStack {
                        DownloadsView(library: library)
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } }
                    }
                case .lineup(let queue):
                    WatchQueueSheet(lineup: queue, library: library) { video in
                        pendingPlayback = selection(video, queue: queue, start: startPosition(video))
                        sheet = nil
                    }
                case .connect(let kind): AddSourceView(library: library, initialKind: kind)
                case .sources: SourcesView(library: library, onBrowse: browse)
                case .history:
                    PersonalLibraryView(library: library, onPlay: { video in
                        pendingPlayback = DiscoveryPlayback(videos: [video], title: "观看历史", resumeAt: library.resumePosition(video))
                        sheet = nil
                    }, startsWithFavorites: false)
                }
            }
            .fullScreenCover(item: $playing) { selection in
                DiscoveryPlayer(library: library, selection: selection, store: store)
            }
        }
    }

    private func finishSheet() {
        guard let pendingPlayback else { return }
        self.pendingPlayback = nil
        playing = pendingPlayback
    }

    @ViewBuilder private func connected(_ feed: WatchWorkspace, wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 26)) : AnyLayout(VStackLayout(spacing: 18))
        layout {
            if wide {
                VStack(alignment: .leading, spacing: 18) {
                    WatchSources(library: library, manage: { sheet = .sources }, select: browse)
                    places(stacked: true)
                    WatchShortcuts(library: library, store: store, wide: true)
                }.frame(width: 232)
            }
            VStack(alignment: .leading, spacing: 18) {
                if let error = library.error, let selected = library.selectedServer {
                    WatchReloadNotice(name: selected.name, error: error, date: library.directoryScanDate,
                        reload: { Task { await library.refreshDirectory() } }, downloads: { sheet = .downloads })
                }
                if let video = feed.lead {
                    let queue = library.lineup(for: video)
                    let start = feed.resume?.finished == true ? 0 : startPosition(video)
                    WatchSpotlight(video: video, resume: feed.resume, library: library, wide: wide,
                        showQueue: queue.videos.count > 1 ? { sheet = .lineup(queue) } : nil,
                        restart: { playing = selection(video, queue: queue, start: 0) },
                        action: { playing = selection(video, queue: queue, start: start) })
                    if !wide { WatchShortcuts(library: library, store: store, wide: false) }
                    if library.error != nil { offline }
                    if !queue.following.isEmpty {
                        WatchNext(lineup: queue, library: library, showAll: { sheet = .lineup(queue) }) { next in
                            playing = selection(next, queue: queue, start: startPosition(next))
                        }
                    } else if !feed.shelf.isEmpty {
                        WatchShelf(title: library.selectedID == nil ? "演示短片" : library.currentDirectoryName,
                                   videos: feed.shelf, library: library, actionTitle: "查看片库", open: openLibrary, play: play)
                    }
                } else {
                    WatchLibraryCover(name: library.hasParent ? library.currentDirectoryName : library.selectedServer?.name ?? "片库",
                                      action: openLibrary)
                    if library.error != nil { offline }
                    if let server = library.selectedServer, !library.folders.isEmpty {
                        WatchFolderStrip(library: library, server: server, openLibrary: openLibrary)
                    }
                }
                if !wide { places(stacked: false) }
                if library.error == nil { offline }
                if !feed.upNext.isEmpty {
                    WatchShelf(title: "继续观看", videos: feed.upNext.map(\.video), library: library,
                               actionTitle: "观看历史", open: { sheet = .history }, history: feed.upNext, play: play)
                }
                if !wide {
                    WatchSources(library: library, manage: { sheet = .sources }, select: browse)
                    if feed.lead == nil { WatchShortcuts(library: library, store: store, wide: false) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var offline: some View {
        WatchOfflineShelf(open: { sheet = .downloads }) { video in
            playing = DiscoveryPlayback(videos: [video], title: "离线播放", fromWatch: true)
        }
    }

    private func places(stacked: Bool) -> some View {
        WatchPlacesView(library: library, stacked: stacked, openLibrary: openLibrary) { place in
            guard library.beginVisit(place) else { visitFailed = true; return }
            openLibrary()
        }
    }

    private func startPosition(_ video: Video) -> Double {
        let position = library.resumePosition(video)
        return WatchProgress.canResume(position: position, duration: video.duration) ? position : 0
    }

    private func play(_ video: Video, resume: ContinueWatchingItem?) {
        playing = selection(video, queue: library.lineup(for: video), start: resume?.finished == true ? 0 : startPosition(video))
    }

    private func selection(_ video: Video, queue: WatchLineup, start: Double) -> DiscoveryPlayback {
        let scope = library.scopeKey
        let loader: (() async throws -> [Video])? = queue.scope == .directory && library.hasMore ? {
            guard scope == library.scopeKey else { throw CancellationError() }
            let videos = try await library.collectPlaybackVideos { _ in }
            try Task.checkCancellation()
            guard scope == library.scopeKey else { throw CancellationError() }
            return videos
        } : nil
        let title = queue.scope == .directory ? library.currentDirectoryName : video.seriesTitle ?? "继续观看"
        return DiscoveryPlayback(videos: queue.videos, title: title, resumeAt: start,
            startID: video.id, loadMore: loader, fromWatch: true)
    }

    private func browse(_ server: MediaServer?) {
        if let server { library.beginBrowsing(server.id) }
        else { library.showDemo() }
        openLibrary()
    }
}

struct WorkspaceChannelsView:View {
    let library:LibraryStore
    let store:DiscoveryStore
    @State private var editing:PrivateChannel?
    var body:some View {
        List {
            if store.channels.isEmpty {
                ContentUnavailableView("创建你的频道",systemImage:"play.rectangle.on.rectangle",description:Text("把电影、剧集和目录编排在一起，打开就能接着看。"))
            }
            ForEach(store.channels) { channel in
                NavigationLink { PrivateChannelView(library:library,store:store,channelID:channel.id) } label: {
                    VStack(alignment:.leading,spacing:5) {
                        Text(channel.name).font(.subheadline.weight(.semibold))
                        Text("\(channel.scopes.count) 个内容范围 · 剧集按顺序").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,6)
                }.accessibilityIdentifier("discovery.channel."+channel.id.uuidString)
            }
        }.navigationTitle("我的频道").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.primaryAction) { Button { editing=PrivateChannel(name:"我的频道",scopes:[DiscoveryResolver.current(library)]) } label: { Label("新建频道",systemImage:"plus") }.accessibilityIdentifier("discovery.channel.create") } }
            .sheet(item:$editing) { draft in ChannelEditorView(library:library,store:store,draft:draft) }
    }
}

struct DiscoveryVideoRow: View {
    var video: Video
    var library: LibraryStore
    var detail: String
    var showsWorkIdentity = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var identity: RecommendationMediaIdentity { RecommendationMediaIdentity(video) }
    var body: some View {
        HStack(alignment: showsWorkIdentity ? .top : .center, spacing: 12) {
            VideoArtwork(video: video, server: library.servers.first { $0.id == video.sourceID })
                .frame(width: showsWorkIdentity ? 60 : 48, height: showsWorkIdentity ? 90 : 68).clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(showsWorkIdentity ? identity.title : video.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                if showsWorkIdentity, let episode = identity.episode {
                    Text(episode).font(.caption).foregroundStyle(.primary).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                }
                if showsWorkIdentity, let facts = identity.facts { Text(facts).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let server = library.servers.first(where: { $0.id == video.sourceID }) {
                    Text(showsWorkIdentity ? "来源 · " + server.name : server.name).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3).contentShape(Rectangle())
    }
}

struct ChannelEditorView: View {
    var library: LibraryStore
    var store: DiscoveryStore
    @State var draft: PrivateChannel
    var onSaved: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    private enum Sheet: String, Identifiable { case scopes; var id: String { rawValue } }
    @State private var sheet: Sheet?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("频道名称") { TextField("例如：下饭喜剧台", text: $draft.name).accessibilityIdentifier("discovery.channel.name") }
                Section {
                    ForEach(draft.scopes) { scope in Label(scope.name, systemImage: "rectangle.stack") }
                        .onDelete { draft.scopes.remove(atOffsets: $0) }
                    Button("选择内容范围", systemImage: "plus") { sheet = .scopes }.accessibilityIdentifier("discovery.channel.scopes")
                } header: { Text("内容 · \(draft.scopes.count) 个范围") } footer: { Text("可以混合多个来源。向左滑动可移除范围，同一视频会自动去重。") }
                Section {
                    Toggle("只播未看完的内容", isOn: $draft.unwatchedOnly).accessibilityIdentifier("discovery.channel.unwatched")
                    Toggle("避开最近七天开播的内容", isOn: $draft.avoidRecent).accessibilityIdentifier("discovery.channel.recent")
                    Label("剧集内部按季集顺序", systemImage: "list.number").foregroundStyle(.secondary)
                } header: { Text("编排规则") } footer: { Text("多个剧集和目录轮流播放；未看完的剧集继续上次，不会为避开重复而跳集。频道有明确结束，不自动循环。开播去重记录仅保存在本机，可在频道内清除。") }
                if let error { Section { Text(error).foregroundStyle(.red) } }
            }.navigationTitle("编辑频道").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            do { try store.save(draft); onSaved?(); dismiss() } catch { self.error = error.localizedDescription }
                        }.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.scopes.isEmpty).accessibilityIdentifier("discovery.channel.save")
                    }
                }
                .sheet(item: $sheet) { _ in DiscoveryScopePicker(library: library, selected: draft.scopes) { draft.scopes = $0 } }
        }
    }
}

struct PrivateChannelView: View {
    var library: LibraryStore
    var store: DiscoveryStore
    var channelID: UUID
    private var channel: PrivateChannel? { store.channels.first { $0.id == channelID } }
    @State private var editing: PrivateChannel?
    @State private var playing: DiscoveryPlayback?
    @State private var queue: [Video] = []
    @State private var loading = true
    @State private var count = 0
    @State private var error: String?
    @State private var revision = UUID()
    var body: some View {
        List {
            if let channel {
                Section {
                    Button { playing = DiscoveryPlayback(videos: queue, title: channel.name, channelID: channel.id) } label: {
                        Label("开始播放 · \(queue.count) 条", systemImage: "play.fill").font(.headline).padding(.vertical, 6)
                    }.disabled(loading || queue.isEmpty).accessibilityIdentifier("discovery.channel.play")
                    Text(channel.scopes.map(\.name).joined(separator: "、")).font(.subheadline).foregroundStyle(.secondary)
                    Text((channel.unwatchedOnly ? "只播未看完 · " : "") + (channel.avoidRecent ? "避开最近七天 · " : "") + "剧集按顺序").font(.caption).foregroundStyle(.secondary)
                }
                if loading { ProgressView("正在准备 · 已读取 \(count) 条").accessibilityIdentifier("discovery.loading") }
                if let error { Section { Text(error).foregroundStyle(.secondary); Button("重新准备") { revision = UUID() } } }
                if !loading && queue.isEmpty && error == nil {
                    ContentUnavailableView("暂时没有可播放内容", systemImage: "tv", description: Text("可调整内容范围或编排规则；最近播过的内容可能已被排除。"))
                }
                Section("本次编排") {
                    ForEach(Array(queue.enumerated()), id: \.element.id) { index, video in
                        DiscoveryVideoRow(video: video, library: library, detail: "\(index + 1) · " + (video.seriesTitle ?? (video.duration > 0 ? video.duration.mediaTime : "片长未知")))
                            .accessibilityIdentifier("discovery.queue.\(index)")
                    }
                }
            }
        }.navigationTitle(channel?.name ?? "频道已移除").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("编辑频道", systemImage: "pencil") { editing = channel }.accessibilityIdentifier("discovery.channel.edit")
                    Button("重新准备", systemImage: "arrow.clockwise") { revision = UUID() }
                    Button("清除开播去重记录") {
                        guard var value = channel else { return }; value.lastStarted = [:]
                        do { try store.save(value); revision = UUID() } catch { self.error = error.localizedDescription }
                    }
                } label: { Image(systemName: "ellipsis.circle") }.accessibilityIdentifier("discovery.channel.more")
            } }
            .task(id: revision) {
                guard let channel else { loading = false; return }
                loading = true; queue = []; error = nil; count = 0
                do {
                    let batches = try await DiscoveryResolver.batches(channel.scopes, library: library) { count = $0 }
                    try Task.checkCancellation()
                    queue = ChannelPlanner.queue(batches, channel: channel, positions: [:]); loading = false
                } catch { if !Task.isCancelled { self.error = error.localizedDescription; loading = false } }
            }
            .sheet(item: $editing) { draft in ChannelEditorView(library: library, store: store, draft: draft) { revision = UUID() } }
            .fullScreenCover(item: $playing, onDismiss: { revision = UUID() }) { selection in DiscoveryPlayer(library: library, selection: selection, store: store) }
    }
}
