import SwiftUI

struct PlaySelection: Identifiable {
    var id = UUID()
    var queue: PlaybackQueue
    var scopeName: String
    var initialResumeAt: Double? = nil
    var loadFullQueue: (() async throws -> [Video])? = nil
}

enum LibrarySheet: String, Identifiable {
    case sources, help, personal, pins, downloads, settings, links, unified, rotationQueue, fileActions
    var id: String { rawValue }
}

struct LibraryView: View {
    var library: LibraryStore
    // Only the tab host knows whether an iPad tab strip overlaps this column.
    var compactTabInset: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.librarySidebar) private var sidebar
    @State private var rotationInline = RotationInlineSelection()
    private struct AnglePick { var first: Video? }
    @State private var anglePick: AnglePick?
    @State private var angles: DualAnglePair?
    @State private var sheet: LibrarySheet?
    @State private var selection: PlaySelection?
    @State private var search = ""
    @State private var searchExpanded = false
    @FocusState private var searchFocused: Bool
    @State private var quickFilter: LibraryFilter = .all
    private var favoritesOnly: Bool { quickFilter == .favorites }
    @AppStorage("library.listView") private var prefersList = false
    private var list: Bool { prefersList || dynamicTypeSize.isAccessibilitySize }
    @AppStorage("playbackMode") private var playbackMode: PlaybackMode = .sequential
    @State private var directFiles: [Video] = []
    @State private var directFilesKey = ""
    @State private var preparing = false
    @State private var preparedCount = 0
    @State private var preparationID: UUID?
    @State private var preparationTask: Task<Void, Never>?
    @State private var queueError: String?
    @State private var deletingImportedVideo: Video?
    @State private var deletionError: String?
    @State private var resultVideos: [Video] = []
    @State private var resultKey: LibraryQuery.Request?
    @State private var resultOwner: LibraryQuery?
    @State private var failedKey: LibraryQuery.Request?
    @State private var searchError: String?
    @State private var searchedCount = 0
    @State private var filterAttempt = 0
    @State private var pendingPersonalVideo: Video?
    @State private var pendingBookmark: DirectoryBookmark?
    @State private var visibleID: String?
    @State private var orderedFolders: [MediaFolder] = []
    @State private var orderedDirectories: [DAVEntry] = []
    @State private var orderedFolderKey = ""
    private var folderPresentationKey: String {
        library.scopeKey + ":" + library.contentRevision.uuidString + ":" + library.folderSort.rawValue + ":\(library.folders.count):\(library.directories.count)"
    }
    private var positionKey: String { library.scopeKey + ":" + term + ":" + quickFilter.rawValue }
    private func restorePosition() { visibleID = library.browserPositions[positionKey] }

    private var term: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var usesFilters: Bool { !term.isEmpty || quickFilter != .all }
    private var hasChildren: Bool { !library.folders.isEmpty || !library.directories.isEmpty }
    private var selecting: Bool { rotationInline.active || anglePick != nil }
    private var browsingFolders: Bool { !isLibraryRoot && hasChildren && !usesFilters && !selecting }
    private var needsResults: Bool {
        usesFilters || (hasChildren && selecting && library.browseOptions.includesDescendants)
    }
    private var projectsFiles: Bool {
        !library.directories.isEmpty && library.browseOptions.includesDescendants
    }
    private var fileKey: String {
        library.scopeKey + ":" + library.contentRevision.uuidString + ":\(library.videos.count)"
    }
    private var resultScope: LibraryQuery {
        LibraryQuery(scope: library.scopeKey, term: term, favorites: favoritesOnly ? library.favorites : nil,
                     positions: quickFilter == .inProgress ? library.positions : nil)
    }
    private var filterKey: LibraryQuery.Request {
        .init(query: resultScope, revision: library.contentRevision, loading: library.loading,
              showingVideos: needsResults, attempt: filterAttempt)
    }
    private var filtering: Bool { needsResults && !isLibraryRoot && resultKey != filterKey && failedKey != filterKey }

    private var filtered: [Video] {
        if needsResults { return resultOwner == resultScope ? resultVideos : [] }
        if projectsFiles { return fileKey == directFilesKey ? directFiles : [] }
        return library.videos
    }
    var body: some View {
        Group {
            if let server = library.selectedServer, server.kind.isCatalogSource,
               let folder = library.jellyPath.first, LibraryExperience(collectionType: folder.collectionType) != .home {
                CatalogView(library: library, server: server, folder: folder)
            } else { homeBody }
        }
        .modifier(RotationStatusWatcher(store: library.rotationQueue, server: library.selectedServer, ids: library.rotationIDs))
        .onChange(of: library.locationKey) { _, _ in
            rotationInline.end()
            anglePick = nil
            closeSearch(); quickFilter = .all; restorePosition()
        }
        #if DEBUG
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("--glide-ui-audit"), ProcessInfo.processInfo.arguments.contains("--glide-ui-audit-sources") { sheet = .sources }
        }
        #endif
    }
    private var homeBody: some View {
        NavigationStack {
            homeContent
                .toolbar(.hidden, for: .navigationBar)
                .modifier(RotationInlineControls(library: library, server: library.selectedServer, selection: rotationInline,
                                                 loaded: filtered, onPair: { pair in
                    rotationInline.end()
                    angles = pair
                }))
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let anglePick {
                        HStack(spacing: 12) {
                            Image(systemName: "rectangle.split.2x1").foregroundStyle(GlideTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(anglePick.first == nil ? "选择左侧视频" : "再选一个视频放在右侧").font(.subheadline.bold())
                                Text(anglePick.first.map { "A · " + $0.title } ?? "两个视角将共用一条进度条")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if anglePick.first != nil {
                                Button("重选") { self.anglePick = AnglePick() }.frame(minHeight: 44)
                            }
                        }.padding(.horizontal, 18).frame(minHeight: 66).background(.bar)
                    }
                }
        }
        .fullScreenCover(item: $angles) { DualAnglePlayer(pair: $0) }
    }
    private var canPickAngles: Bool {
        !isLibraryRoot && library.selectedServer?.kind != .smb && (!filtered.isEmpty || hasChildren)
    }
    private var angleButton: some View {
        Button("双视角播放", systemImage: "rectangle.split.2x1") { anglePick = AnglePick() }
            .accessibilityIdentifier("angles.begin")
    }
    private func closeSearch() {
        searchFocused = false
        search = ""
        searchExpanded = false
    }

    private var moreMenu: some View {
        Menu {
            if canPickAngles && library.selectedServer?.kind == .jellyfin { angleButton }
            if library.selectedServer?.kind == .jellyfin {
                if !library.jellyPath.isEmpty { Button("批量旋转", systemImage: "checkmark.circle") { rotationInline.begin() }.accessibilityIdentifier("rotation.batch.open") }
                if !library.jellyPath.isEmpty { Button("批量移动或删除", systemImage: "checkmark.circle") { rotationInline.begin() }.accessibilityIdentifier("files.batch.open") }
                Button("文件整理任务", systemImage: "folder.badge.gearshape") { sheet = .fileActions }
                Button("旋转任务", systemImage: "list.bullet.rectangle") { sheet = .rotationQueue }
                Divider()
            }
            if sidebar != nil || library.hasParent {
                Button("媒体来源", systemImage: "externaldrive") { sheet = .sources }
                    .accessibilityIdentifier("sources.open")
            }
            MediaDensityPicker().pickerStyle(.menu)
            Button { sheet = .unified } label: { Label("跨来源搜索", systemImage: "magnifyingglass") }
            Button { sheet = .links } label: { Label("链接与 STRM", systemImage: "link") }.accessibilityIdentifier("links.open")
            Button { sheet = .pins } label: { Label("固定目录", systemImage: "pin") }.accessibilityIdentifier("pins.open")
            if library.canPinDirectory {
                Button(library.isDirectoryPinned ? "取消固定此目录":"固定此目录",systemImage:library.isDirectoryPinned ? "pin.slash":"pin") { library.toggleDirectoryPin() }.accessibilityIdentifier("directory.pin")
            }
            Button("刷新当前范围",systemImage:"arrow.clockwise") { Task { await library.refreshDirectory() } }.disabled(library.loading).accessibilityIdentifier("directory.refresh")
            if library.selectedServer?.kind == .webDAV,let date=library.directoryScanDate {
                Text("上次扫描："+date.formatted(date:.abbreviated,time:.shortened)).accessibilityIdentifier("directory.cached")
            }
            Divider()
            Button("设置与媒体来源",systemImage:"gearshape") { sheet = .settings }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("更多").accessibilityIdentifier("library.more")
    }

    private var directoryHeader: some View {
        HStack(spacing: 0) {
            if searchExpanded && !isLibraryRoot {
                searchBox.padding(.leading, 8)
                Button("取消", action: closeSearch).frame(minWidth: 54, minHeight: 44)
                    .accessibilityIdentifier("library.search.cancel")
            } else {
                if sidebar != nil {
                    LibrarySidebarButton()
                } else if !library.hasParent {
                    Button { sheet = .sources } label: {
                        Image(systemName: "externaldrive").frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .accessibilityLabel("媒体来源").accessibilityIdentifier("sources.open")
                    .accessibilityValue(library.selectedServer?.name ?? "未连接")
                }
                LibraryTrail(library: library, detail: headerDetail)
                Spacer(minLength: 4)
                if !isLibraryRoot && library.selectedID != nil {
                    Button { searchExpanded = true; searchFocused = true } label: {
                        Image(systemName: "magnifyingglass").frame(width: 44, height: 44).contentShape(.rect)
                    }.accessibilityLabel("搜索视频").accessibilityIdentifier("library.search.open")
                }
                if anglePick != nil {
                    Button("取消") { anglePick = nil }.frame(minWidth: 54, minHeight: 44)
                        .accessibilityIdentifier("angles.cancel")
                } else if rotationInline.active {
                    Button("取消选择") { rotationInline.end() }.frame(minHeight: 44).padding(.horizontal, 6)
                        .accessibilityIdentifier("rotation.inline.cancel")
                } else {
                    if !isLibraryRoot && library.selectedServer?.kind == .jellyfin {
                        Button("选择") { rotationInline.begin() }.frame(minWidth: 48, minHeight: 44)
                            .accessibilityLabel("选择视频以双视角播放、移动、删除或旋转")
                            .accessibilityIdentifier("rotation.inline.begin")
                    } else if canPickAngles {
                        Button { anglePick = AnglePick() } label: {
                            Image(systemName: "rectangle.split.2x1").frame(width: 44, height: 44)
                        }.accessibilityLabel("双视角播放").accessibilityIdentifier("angles.begin")
                    }
                    moreMenu
                }
            }
        }
        .buttonStyle(.plain).foregroundStyle(GlideTheme.accent)
        .font(.body.weight(.medium)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 8).padding(.vertical, 4)
    }

    private var headerDetail: String {
        if isLibraryRoot || library.selectedID == nil || dynamicTypeSize.isAccessibilitySize { return "" }
        if browsingFolders {
            let count = max(library.folderTotal, library.folders.count) + library.directories.count
            return "\(count) 个目录"
        }
        if library.loading && library.videos.isEmpty { return "" }
        return headingDetail
    }

    private var homeContent: some View {
        GeometryReader { geometry in
            let nested = library.selectedID != nil && !isLibraryRoot
            let inlineFilters = geometry.size.width >= 330 && dynamicTypeSize <= .xLarge
            VStack(spacing: 0) {
                directoryHeader
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !isLibraryRoot && !browsingFolders {
                            let layout = geometry.size.width >= 650 && dynamicTypeSize < .xxLarge
                                ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            layout {
                                if !nested { searchBox }
                                HStack(spacing: 4) {
                                    LibraryFilters(selection: $quickFilter, compact: inlineFilters && geometry.size.width < 800)
                                    if inlineFilters { videoActions }
                                }
                                if inlineFilters && !nested && usesFilters {
                                    Text(headingDetail).font(.caption).foregroundStyle(.secondary)
                                        .accessibilityIdentifier("videos.heading")
                                }
                            }
                        }
                        if !selecting && !usesFilters { pinnedSection }
                        if isLibraryRoot || browsingFolders { folderSection }
                        if let error = library.error {
                            VStack(alignment: .leading, spacing: 12) {
                                Label(error, systemImage: "wifi.exclamationmark").font(.subheadline)
                                if let date = library.directoryScanDate {
                                    Text("上次读取 " + date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Button("看已下载", systemImage: "arrow.down.circle") { sheet = .downloads }
                                    .accessibilityIdentifier("library.offline")
                                HStack(spacing: 12) {
                                    Button("重新加载") { Task { await library.reload() } }.buttonStyle(.bordered)
                                    Button("管理媒体源") { sheet = .sources }.buttonStyle(.borderedProminent)
                                }
                            }.padding().frame(maxWidth: .infinity, alignment: .leading).background(GlideTheme.panel, in: RoundedRectangle(cornerRadius: 16))
                        }
                        if library.loading && library.selectedServer?.kind.isFileSource == true {
                            HStack {
                                ProgressView()
                                Text("已找到 \(library.scannedVideoCount) 个视频").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button("停止扫描") { library.cancelDirectoryScan() }.font(.caption).frame(minHeight: 44)
                                    .accessibilityIdentifier("directory.cancelScan")
                            }
                        } else if library.scanStopped {
                            Text("扫描已停止，已保留当前结果。下拉刷新可重新扫描。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if !isLibraryRoot && (!browsingFolders || !filtered.isEmpty || library.hasMore) {
                            if browsingFolders {
                                Text("本层视频").font(GlideTheme.Typography.sectionTitle)
                                    .accessibilityIdentifier("directory.directVideos")
                            } else if !inlineFilters { videoHeading }
                            if filtering && filtered.isEmpty {
                                ProgressView("正在搜索当前范围…已读取 \(searchedCount) 个视频")
                                    .font(.caption).frame(maxWidth: .infinity).padding(24).accessibilityIdentifier("search.loading")
                            } else if needsResults && failedKey == filterKey && filtered.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(searchError ?? "搜索失败，请重试。").font(.subheadline)
                                    Button("重试搜索") { filterAttempt += 1 }
                                }.padding().background(GlideTheme.panel, in: RoundedRectangle(cornerRadius: 16))
                            } else if library.loading && filtered.isEmpty { ProgressView(library.browseOptions.sort.isFileSize ? "正在按文件大小排序 · 已读取 \(library.scannedVideoCount) 个" : "正在读取媒体库…").frame(maxWidth: .infinity).padding(30) }
                            else if filtered.isEmpty && library.error == nil {
                                ContentUnavailableView {
                                    Label(!term.isEmpty ? "没有匹配的视频" : quickFilter.emptyTitle,
                                          systemImage: favoritesOnly ? "heart" : "film")
                                } description: {
                                    Text(usesFilters ? "试试其他关键词，或清除当前筛选。" : "检查媒体库权限，或换一个文件夹。")
                                } actions: {
                                    if usesFilters {
                                        Button("清除筛选") { quickFilter = .all; search = "" }
                                            .accessibilityIdentifier("library.clearFilters")
                                    } else {
                                        Button("管理媒体来源") { sheet = .sources }
                                    }
                                }
                            } else {
                                AdaptiveMediaGrid(kind: .video,
                                                  rowSpacing: list ? 8 : 14, singleColumn: list) {
                                    ForEach(filtered) { video in
                                        videoCard(video).id("video:" + video.id)
                                            .task { if !needsResults && video.id == library.videos.last?.id { await library.more() } }
                                    }
                                }.scrollTargetLayout()
                            }
                            if library.loading && !filtered.isEmpty { ProgressView("正在更新…").font(.caption).frame(maxWidth: .infinity) }
                            if !filtered.isEmpty && needsResults && failedKey == filterKey {
                                Text(searchError ?? "更新失败，已保留原结果。").font(.caption).foregroundStyle(.orange)
                                Button("重试搜索") { filterAttempt += 1 }
                            }
                            if library.hasMore && !needsResults {
                                Button("加载更多视频（\(library.nextIndex) / \(library.total)）") { Task { await library.more() } }.frame(maxWidth: .infinity)
                            }

                        } else if isLibraryRoot && library.folders.isEmpty && library.error == nil {
                            if library.loading {
                                ProgressView("正在读取媒体库…").frame(maxWidth: .infinity).padding(30)
                            } else {
                                ContentUnavailableView("没有可用的媒体库", systemImage: "square.stack.3d.up", description: Text("检查服务器中的媒体库配置和当前账号的访问权限。"))
                            }
                        }
                    }.padding(.horizontal, 16).padding(.bottom, 24)
                        .frame(maxWidth: 1100)
                        .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollPosition(id: $visibleID, anchor: .top)
                .onChange(of: visibleID) { _, id in
                    if let id, id.hasPrefix("video:") || id.hasPrefix("folder:"), library.browserPositions[positionKey] != id {
                        library.browserPositions[positionKey] = id
                    }
                }
                .refreshable {
                    let anchor = visibleID
                    await library.refreshDirectory()
                    visibleID = anchor
                }
                .onAppear { restorePosition() }
                .id(library.locationKey)
            }
            .padding(.top, compactTabInset)
            .background(GlideTheme.background.ignoresSafeArea())
        }
        .task(id: projectsFiles ? fileKey : nil) {
            guard projectsFiles, let root = library.path.last ?? library.selectedServer?.address else {
                directFiles = []; directFilesKey = ""
                return
            }
            let key = fileKey
            guard let direct = try? await FileVideoIndex.directChildren(library.videos, in: root),
                  !Task.isCancelled, key == fileKey else { return }
            directFiles = direct
            directFilesKey = key
        }
        .task(id: library.selectedID) { await library.loadIfNeeded(); restorePosition() }
        .task(id: filterKey) { await searchCurrentScope() }
        .task(id: folderPresentationKey) {
            // Sort when contents change, not for every visible scroll anchor.
            orderedFolders = library.folderSort.sorted(library.folders)
            orderedDirectories = library.folderSort.sorted(library.directories)
            orderedFolderKey = folderPresentationKey
        }
        .onChange(of: library.scopeKey) { _, _ in cancelPreparation(); queueError = nil }
        .onChange(of: library.browseOptions) { _, _ in visibleID = nil }
        .onChange(of: resultScope) { _, _ in
            cancelPreparation()
            queueError = nil
            visibleID = nil
        }
        .onChange(of: quickFilter) { _, _ in searchFocused = false }
        .onDisappear { cancelPreparation() }
        .overlay { preparationOverlay }
        .alert("无法准备播放队列", isPresented: Binding(get: { queueError != nil }, set: { if !$0 { queueError = nil } })) { Button("知道了") { queueError = nil } } message: { Text(queueError ?? "") }
        .confirmationDialog("删除导入的视频？", isPresented: Binding(get: { deletingImportedVideo != nil }, set: { if !$0 { deletingImportedVideo = nil } }), titleVisibility: .visible) {
            if let video = deletingImportedVideo {
                Button("删除 Glide 内的副本", role: .destructive) {
                    deletingImportedVideo = nil
                    Task { do { try await library.deleteImportedVideo(video) } catch { deletionError = error.localizedDescription } }
                }
            }
            Button("取消", role: .cancel) { deletingImportedVideo = nil }
        } message: { Text("同时移除此视频的本机收藏与记录。原始文件保留在导入前的位置。") }
        .alert("无法删除视频", isPresented: Binding(get: { deletionError != nil }, set: { if !$0 { deletionError = nil } })) {
            Button("知道了") { deletionError = nil }
        } message: { Text(deletionError ?? "") }
        .sheet(item: $sheet, onDismiss: {
            if let bookmark = pendingBookmark {
                pendingBookmark = nil
                Task { await library.openBookmark(bookmark) }
            } else if let video = pendingPersonalVideo {
                pendingPersonalVideo = nil
                selection = PlaySelection(queue: PlaybackQueue(videos: [video], mode: .sequential), scopeName: "个人片库")
            }
        }) { destination in
            switch destination {
            case .fileActions:
                if let server = library.selectedServer {
                    NavigationStack { FileActionHistoryView(library: library, server: server).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } } }
                }
            case .rotationQueue:
                if let server = library.selectedServer {
                    NavigationStack { RotationQueueView(library: library, server: server).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } } }
                }
            case .unified: NavigationStack { UnifiedLibraryView(library: library, openDirectory: { server in
                sheet = nil
                library.beginBrowsing(server.id)
                Task { await library.loadIfNeeded() }
            }).toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { sheet = nil } } } }
            case .links: NavigationStack { StreamLinksView(library: library).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } } }
            case .sources: SourcesView(library: library)
            case .downloads: NavigationStack { DownloadsView(library: library).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } } }
            case .settings: NavigationStack { SettingsView(library: library).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } } }
            case .help: GestureHelpView()
            case .personal: PersonalLibraryView(library: library) { pendingPersonalVideo = $0 }
            case .pins: PinnedDirectoriesView(library: library) { pendingBookmark = $0 }
            }
        }
        .fullScreenCover(item: $selection) { selection in
            PlayerView(library: library, queue: selection.queue, scopeName: selection.scopeName, cinematic: ["Movie", "Episode"].contains(selection.queue.current?.mediaType ?? ""), loadFullQueue: selection.loadFullQueue)
        }
    }
    private var searchBox: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(GlideTheme.muted)
            TextField(library.selectedID == nil ? "搜索演示短片" : library.browseOptions.includesDescendants ? "搜索当前目录及子目录" : "搜索当前层的视频", text: $search)
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .focused($searchFocused).onSubmit { searchFocused = false }.accessibilityIdentifier("library.search")
            if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("清除搜索") }
        }.font(GlideTheme.Typography.body).padding(.horizontal, 12).frame(minHeight: 44)
            .background(GlideTheme.panel, in: RoundedRectangle(cornerRadius: 10))
    }
    private func searchCurrentScope() async {
        let key = filterKey, query = term
        guard needsResults, !isLibraryRoot, !library.loading, resultKey != key else { return }
        searchedCount = 0; searchError = nil
        do {
            if !query.isEmpty { try await Task.sleep(for: .milliseconds(250)) }
            let all = try await library.searchCandidates(for: query) { count in
                if key == filterKey { searchedCount = count }
            }
            let matches = try await key.query.matches(all)
            try Task.checkCancellation()
            guard key == filterKey else { return }
            resultVideos = matches
            library.remember(resultVideos)
            resultKey = key; resultOwner = resultScope; failedKey = nil
        } catch {
            guard !Task.isCancelled, key == filterKey else { return }
            searchError = error.localizedDescription; failedKey = key
        }
    }
    private var isLibraryRoot: Bool { library.selectedServer?.kind.isCatalogSource == true && library.jellyPath.isEmpty }
    @ViewBuilder private var preparationOverlay: some View {
        if preparing {
            ZStack {
                Color.black.opacity(0.7).ignoresSafeArea()
                VStack(spacing: 18) {
                    ProgressView().tint(GlideTheme.accent)
                    Text("正在收集目录下的视频").font(.headline)
                    Text("已找到 \(preparedCount) 个视频").font(.caption).foregroundStyle(GlideTheme.muted)
                    Button("取消") { cancelPreparation() }.padding(8)
                }.padding(30).background(GlideTheme.panel, in: RoundedRectangle(cornerRadius: 22))
            }
        }
    }
    private func cancelPreparation() {
        preparationTask?.cancel(); preparationTask = nil; preparationID = nil; preparing = false
    }
    private func playPage(_ page: VideoPage, mode: PlaybackMode, startID: String? = nil, recursive: Bool) {
        let scope = library.scopeKey
        let loader: (() async throws -> [Video])? = page.nextIndex < page.total ? {
            guard library.scopeKey == scope else { throw CancellationError() }
            let all = try await library.collectPlaybackVideos(includingDescendants: recursive, firstPage: page) { _ in }
            try Task.checkCancellation()
            guard library.scopeKey == scope else { throw CancellationError() }
            return all
        } : nil
        selection = PlaySelection(queue: PlaybackQueue(videos: page.videos, mode: mode, startID: startID),
                                  scopeName: library.currentDirectoryName, loadFullQueue: loader)
    }

    private func startPlayback(selected: Video? = nil, playSubtree: Bool = false) {
        cancelPreparation()
        let id = UUID(), scope = library.scopeKey, name = library.currentDirectoryName, mode = playbackMode
        let filter = resultScope
        if needsResults && resultKey == filterKey {
            guard !resultVideos.isEmpty else { return }
            selection = PlaySelection(queue: PlaybackQueue(videos: resultVideos, mode: mode, startID: selected?.id), scopeName: name)
            return
        }
        if !playSubtree, !needsResults, mode == .sequential || !library.hasMore, !filtered.isEmpty {
            let page = VideoPage(videos: filtered, total: library.hasMore ? library.total : filtered.count,
                                 nextIndex: library.hasMore ? library.nextIndex : filtered.count)
            playPage(page, mode: mode, startID: selected?.id, recursive: false)
            return
        }
        let recursive = playSubtree || (needsResults && library.browseOptions.includesDescendants)
        preparing = true; preparedCount = 0; preparationID = id; queueError = nil
        preparationTask = Task {
            defer { if preparationID == id { preparing = false; preparationTask = nil; preparationID = nil } }
            do {
                if playSubtree, mode == .sequential, let page = try await library.subtreePreview() {
                    try Task.checkCancellation()
                    guard preparationID == id, scope == library.scopeKey else { return }
                    if !page.videos.isEmpty {
                        playPage(page, mode: mode, recursive: true)
                        return
                    }
                    if page.nextIndex >= page.total { throw MediaError.message("当前目录及子目录中没有可播放的视频。") }
                }
                var videos = try await library.collectPlaybackVideos(search: filter.term, includingDescendants: recursive) { count in
                    if preparationID == id { preparedCount = count }
                }
                try Task.checkCancellation()
                guard preparationID == id, scope == library.scopeKey else { return }
                if filter.enabled { videos = try await filter.matches(videos) }
                guard !Task.isCancelled, preparationID == id, scope == library.scopeKey else { return }
                guard !videos.isEmpty else { throw MediaError.message("当前范围中没有符合条件的视频。") }
                selection = PlaySelection(queue: PlaybackQueue(videos: videos, mode: mode, startID: selected?.id), scopeName: name)
            } catch {
                if !Task.isCancelled, preparationID == id { queueError = error.localizedDescription }
            }
        }
    }
    private var playSubtreeButton: some View {
        Button { startPlayback(playSubtree: true) } label: {
            HStack(spacing: 7) {
                Image(systemName: playbackMode == .random ? "shuffle" : "play.fill")
                Text("播放全部").fontWeight(.semibold)
            }
            .font(.subheadline).foregroundStyle(GlideTheme.onAccent)
            .padding(.horizontal, 16).frame(minHeight: 36)
            .background(GlideTheme.accent, in: Capsule())
            .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(preparing || library.loading)
        .accessibilityHint("包括本层及所有子目录的视频")
        .accessibilityIdentifier("directory.play")
    }
    @ViewBuilder private var folderSection: some View {
        if let server = library.selectedServer, isLibraryRoot || !library.folders.isEmpty || !library.directories.isEmpty {
            let orderedFolders = orderedFolderKey == folderPresentationKey ? self.orderedFolders : []
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    if isLibraryRoot {
                        Text("\(max(library.folderTotal, library.folders.count)) 个媒体库")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        playSubtreeButton
                        if !dynamicTypeSize.isAccessibilitySize {
                            Text("含子目录").font(.caption).foregroundStyle(GlideTheme.muted)
                                .lineLimit(1).padding(.leading, 4)
                        }
                    }
                    Spacer(minLength: 0)
                    if !isLibraryRoot { browseOptionsBar }
                    Menu {
                        ForEach(FolderSort.allCases) { sort in
                            Button {
                                Task { await library.setFolderSort(sort) }
                            } label: {
                                Label(sort.title, systemImage: library.folderSort == sort ? "checkmark" : "arrow.up.arrow.down")
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("目录排序：" + library.folderSort.title)
                    .accessibilityIdentifier("folders.sort")
                }
                AdaptiveMediaGrid(kind: .folder, rowSpacing: 14) {
                    ForEach(orderedFolders) { folder in
                        LibraryFolderTile(title: folder.name, server: server, folder: folder, isLibrary: isLibraryRoot) {
                            Task { await library.enter(folder) }
                        }
                            .accessibilityIdentifier("folder." + folder.id).id("folder:" + folder.id)
                            .task { if folder.id == orderedFolders.last?.id && library.hasMoreFolders { await library.moreFolders() } }
                    }
                    ForEach(orderedFolderKey == folderPresentationKey ? orderedDirectories : []) { entry in
                        LibraryFolderTile(title: entry.name, server: server, directory: entry, artworkRevision:library.artworkRevision) {
                            Task { await library.enter(entry.url) }
                        }
                            .accessibilityIdentifier("folder." + entry.id).id("folder:" + entry.id)
                    }
                }.scrollTargetLayout()
            }
        }
        if library.hasMoreFolders { Button("加载更多目录") { Task { await library.moreFolders() } }.font(.subheadline) }
    }
    private var headingDetail: String {
        if rotationInline.active {
            return rotationInline.selected.isEmpty ? "点选视频，长按可预览" : "点下方已选清单可复核"
        }
        if usesFilters { return "\(filtered.count) 个结果" }
        return "\(needsResults || library.selectedID == nil ? filtered.count : library.total) 个视频"
    }
    private var videoHeading: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            VStack(alignment:.leading,spacing:4) {
                Text(term.isEmpty ? quickFilter.heading : "搜索结果").font(GlideTheme.Typography.sectionTitle)
                Text(headingDetail)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth:.infinity,alignment:.leading).accessibilityIdentifier("videos.heading")
            videoActions
        }
    }

    private var videoActions: some View {
        HStack(spacing: dynamicTypeSize.isAccessibilitySize ? 20 : 2) {
            if !dynamicTypeSize.isAccessibilitySize {
                Button { prefersList.toggle() } label: {
                    Image(systemName: list ? "square.grid.2x2" : "list.bullet").frame(width: 44, height: 44)
                }.accessibilityLabel(list ? "切换到网格" : "切换到列表").accessibilityIdentifier("library.layout")
            }
            browseOptionsBar
            if !rotationInline.active && anglePick == nil { playDirectoryButton }
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var playDirectoryButton: some View {
        Button { startPlayback() } label: {
            Image(systemName: playbackMode == .random ? "shuffle" : "play.fill")
                .font(.subheadline.weight(.semibold)).frame(width: 52, height: 44)
                .foregroundStyle(GlideTheme.onAccent).background(GlideTheme.accent, in: Capsule())
        }.buttonStyle(.plain)
            .opacity(library.loading || filtering || filtered.isEmpty ? 0.45 : 1)
            .accessibilityLabel(usesFilters ? "播放搜索结果":library.selectedID == nil ? "播放演示":"播放全部视频")
            .disabled(library.loading || filtering || filtered.isEmpty)
            .accessibilityIdentifier(library.selectedID == nil ? "demo.play":"directory.play")
    }
    private var browseOptionsBar: some View {
        Menu {
            if library.selectedID != nil {
                Picker("搜索和筛选范围",selection:Binding(get:{library.browseOptions.includesDescendants},set:{ recursive in
                    var options=library.browseOptions;options.includesDescendants=recursive
                    Task { await library.setBrowseOptions(options) }
                })) { Text("包含子目录").tag(true);Text("仅当前层").tag(false) }.accessibilityIdentifier("library.scope")
                Picker("视频排序",selection:Binding(get:{library.browseOptions.sort},set:{ sort in
                    var options=library.browseOptions;options.sort=sort
                    Task { await library.setBrowseOptions(options) }
                })) { ForEach(VideoSort.allCases) { sort in Label(sort.title,systemImage:sort.symbol).tag(sort) } }.accessibilityIdentifier("library.videoSort")
            }
            Toggle("只看收藏", isOn: Binding(get: { favoritesOnly }, set: { quickFilter = $0 ? .favorites : .all }))
            Picker("播放顺序",selection:$playbackMode) {
                ForEach(PlaybackMode.allCases) { mode in Label(mode.title,systemImage:mode.symbol).tag(mode) }
            }.accessibilityIdentifier("queue.mode")
        } label: { Image(systemName: usesFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease").frame(width:44,height:44) }
            .accessibilityLabel("筛选、排序与播放顺序")
            .accessibilityValue(library.browseOptions.scopeTitle + "，" + library.browseOptions.sort.title + "，" + playbackMode.title)
            .accessibilityIdentifier("library.sort")
    }
    @ViewBuilder private var pinnedSection: some View {
        let eligible = library.bookmarks.filter { $0.sourceID == library.selectedID && LibraryExperience(collectionType: $0.jellyPath.first?.collectionType) == .home }
        if (isLibraryRoot || library.selectedServer?.kind.isFileSource == true && library.path.isEmpty) && !eligible.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("固定目录").font(GlideTheme.Typography.sectionTitle)
                    Spacer()
                    Button("管理") { sheet = .pins }.font(.caption).frame(minHeight: 44)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(eligible) { bookmark in
                            HStack(spacing: 8) {
                            Button { Task { await library.openBookmark(bookmark) } } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label(bookmark.name, systemImage: "pin.fill").font(.subheadline).lineLimit(1)
                                    Text(library.servers.first { $0.id == bookmark.sourceID }?.name ?? "来源已移除").font(.caption).foregroundStyle(GlideTheme.muted).lineLimit(1)
                                }.padding(14).background(GlideTheme.panel, in: RoundedRectangle(cornerRadius: 14))
                            }.buttonStyle(.plain).accessibilityIdentifier("quickPin." + bookmark.id)
                            Button { Task {
                                guard await library.openBookmark(bookmark) else { return }
                                startPlayback()
                            } } label: { Image(systemName: "play.fill").frame(width: 44, height: 44) }
                                .accessibilityLabel("刷看 " + bookmark.name).accessibilityIdentifier("quickPin.play." + bookmark.id)
                            }
                        }
                    }
                }
            }
        }
    }
    private func selectVideo(_ video: Video) {
        if let anglePick {
            if let first = anglePick.first, first.id != video.id {
                guard let pair = DualAnglePair([first, video], server: library.selectedServer) else { return }
                self.anglePick = nil
                angles = pair
            } else {
                self.anglePick = AnglePick(first: anglePick.first == nil ? video : nil)
            }
        } else if rotationInline.active { rotationInline.toggle(video) }
        else { startPlayback(selected: video) }
    }
    private func videoCard(_ video: Video) -> some View {
        let selected = anglePick?.first?.id == video.id || rotationInline.contains(video)
        let eligible = DualAnglePair.accepts(video, server: library.selectedServer)
        return Button { selectVideo(video) } label: {
            LibraryVideoLabel(video: video, library: library, selection: rotationInline, list: list)
                .overlay(alignment: .topTrailing) {
                    if anglePick != nil { RotationSelectionMark(selected: selected) }
                }
        }.buttonStyle(.plain).accessibilityIdentifier("video." + (video.remoteID ?? video.id))
            .disabled(anglePick != nil && !eligible)
            .accessibilityValue(rotationInline.active || anglePick != nil ? (selected ? "已选择":"未选择"):"")
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityHint(anglePick != nil ? "选择双视角视频" : rotationInline.active ? "点按勾选或取消此视频":"点按播放")
            .contextMenu {
                if rotationInline.active { Button("预览视频",systemImage:"play") { startPlayback(selected:video) } }
                if anglePick == nil && !rotationInline.active && eligible {
                    Button("双视角播放", systemImage: "rectangle.split.2x1") { anglePick = AnglePick(first: video) }
                        .accessibilityIdentifier("angles.fromVideo")
                }
                if library.selectedServer?.kind == .jellyfin && !rotationInline.active && anglePick == nil {
                    Button("旋转并保存", systemImage: "rotate.right") { rotationInline.begin(video) }
                }
                Button(library.favorites.contains(video.id) ? "取消收藏" : "收藏视频", systemImage: library.favorites.contains(video.id) ? "heart.slash" : "heart") { library.toggleFavorite(video) }
                if anglePick == nil && library.canDeleteImportedVideo(video) {
                    Button("删除导入的视频", systemImage: "trash", role: .destructive) { deletingImportedVideo = video }
                }
            }
    }
}

#Preview { LibraryView(library: LibraryStore()).preferredColorScheme(.dark) }
