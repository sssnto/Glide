import SwiftUI

struct PlaySelection: Identifiable {
    var id = UUID()
    var queue: PlaybackQueue
    var scopeName: String
    var initialResumeAt: Double? = nil
    var loadFullQueue: (() async throws -> [Video])? = nil
    var forceCinematic = false
}

enum LibrarySheet: String, Identifiable {
    case sources, help, personal, pins, downloads, settings, links, unified, rotationQueue, fileActions, photos
    var id: String { rawValue }
}

struct LibraryView: View {
    var library: LibraryStore
    // Only the tab host knows whether an iPad tab strip overlaps this column.
    var compactTabInset: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.librarySidebar) private var sidebar
    @Environment(\.openURL) private var openURL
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
    private var isCinemaFileMode: Bool {
        library.selectedServer?.kind.isFileSource == true && library.selectedServer?.effectiveFileStyle == .cinema && !selecting
    }
    private var browsingFolders: Bool { !isLibraryRoot && hasChildren && !usesFilters && !selecting && !isCinemaFileMode }
    private var needsResults: Bool {
        usesFilters || (hasChildren && selecting && library.browseOptions.includesDescendants)
    }
    private var projectsFiles: Bool {
        !library.directories.isEmpty && library.browseOptions.includesDescendants && !isCinemaFileMode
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
                            Image(systemName: "rectangle.split.2x1").foregroundStyle(ZoetTheme.champagne)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(anglePick.first == nil ? "选择左侧视频" : "再选一个视频放在右侧").font(.subheadline.bold())
                                Text(anglePick.first.map { "A · " + $0.title } ?? "两个视角将共用一条进度条")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if anglePick.first != nil {
                                Button("重选") { ZoetHaptics.tap(); self.anglePick = AnglePick() }.frame(minHeight: 44)
                            }
                        }
                        .padding(.horizontal, 18).frame(minHeight: 64)
                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous))
                        .background(ZoetTheme.elevated.opacity(0.62), in: .rect(cornerRadius: 24, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(ZoetTheme.glassBorder, lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
                        .padding(.horizontal, 12).padding(.bottom, 6)
                    }
                }
        }
        .fullScreenCover(item: $angles) { DualAnglePlayer(pair: $0) }
    }
    private var canPickAngles: Bool {
        !isLibraryRoot && library.selectedServer?.kind != .smb && (!filtered.isEmpty || hasChildren)
    }
    private var canOrganize: Bool {
        !isLibraryRoot && library.selectedID != nil && (!filtered.isEmpty || hasChildren)
            && (library.selectedServer?.kind == .jellyfin || canPickAngles || library.selectedServer?.kind == .emby)
    }
    private func closeSearch() {
        searchFocused = false
        search = ""
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            searchExpanded = false
        }
    }

    private func sourceSymbol(for kind: SourceKind?) -> String {
        switch kind {
        case .jellyfin, .emby: "play.tv"
        case .webDAV: "globe"
        case .smb: "server.rack"
        case .local: "folder"
        case nil: "externaldrive"
        }
    }

    private var moreMenu: some View {
        Menu {
            if library.canPinDirectory {
                Button(library.isDirectoryPinned ? "取消固定此目录" : "固定此目录",
                       systemImage: library.isDirectoryPinned ? "pin.slash" : "pin") {
                    library.toggleDirectoryPin()
                }.accessibilityIdentifier("directory.pin")
            }
            Button { sheet = .pins } label: { Label("固定目录", systemImage: "pin") }
                .accessibilityIdentifier("pins.open")
            MediaDensityPicker().pickerStyle(.menu)
            Button { sheet = .unified } label: { Label("跨来源搜索", systemImage: "magnifyingglass") }
            Button { sheet = .photos } label: { Label("系统相册视频", systemImage: "photo.on.rectangle.angled") }
                .accessibilityIdentifier("library.photos")
            Button("刷新当前范围", systemImage: "arrow.clockwise") {
                Task { await library.refreshDirectory() }
            }.disabled(library.loading).accessibilityIdentifier("directory.refresh")
            if library.selectedServer?.kind == .webDAV, let date = library.directoryScanDate {
                Text("上次扫描：" + date.formatted(date: .abbreviated, time: .shortened))
                    .accessibilityIdentifier("directory.cached")
            }
            if sidebar != nil || library.hasParent {
                Divider()
                Button("媒体来源", systemImage: "externaldrive") { sheet = .sources }
                    .accessibilityIdentifier("sources.open")
            }
        } label: {
            Image(systemName: "ellipsis").frame(width: 38, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("更多").accessibilityIdentifier("library.more")
    }

    private var directoryHeader: some View {
        HStack(spacing: 2) {
            if searchExpanded && !isLibraryRoot {
                searchBox.padding(.leading, 6)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                Button("取消", action: closeSearch).frame(minWidth: 54, minHeight: 44)
                    .accessibilityIdentifier("library.search.cancel")
            } else {
                if sidebar != nil {
                    LibrarySidebarButton()
                    LibraryTrail(library: library, detail: headerDetail)
                } else if !library.hasParent {
                    Button {
                        ZoetHaptics.tap()
                        sheet = .sources
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: sourceSymbol(for: library.selectedServer?.kind))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ZoetTheme.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(library.selectedServer?.name ?? "媒体来源")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ZoetTheme.text)
                                    .lineLimit(1)
                                if !headerDetail.isEmpty {
                                    Text(headerDetail)
                                        .font(.caption2)
                                        .foregroundStyle(ZoetTheme.muted)
                                        .lineLimit(1)
                                }
                            }
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(ZoetTheme.muted)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .frame(minHeight: 36)
                        .background(ZoetTheme.panel, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .zoetPressable(scale: 0.96)
                    .accessibilityLabel("媒体来源").accessibilityIdentifier("sources.open")
                    .accessibilityValue(library.selectedServer?.name ?? "未连接")
                } else {
                    LibraryTrail(library: library, detail: headerDetail)
                }
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    if !isLibraryRoot && library.selectedID != nil {
                        Button {
                            ZoetHaptics.tap()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                searchExpanded = true
                            }
                            searchFocused = true
                        } label: {
                            Image(systemName: "magnifyingglass").frame(width: 38, height: 44).contentShape(.rect)
                        }.accessibilityLabel("搜索视频").accessibilityIdentifier("library.search.open")
                    }
                    if anglePick != nil {
                        Button("取消") { ZoetHaptics.tap(); anglePick = nil }
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 48, minHeight: 44)
                            .accessibilityIdentifier("angles.cancel")
                    } else if rotationInline.active {
                        Button("取消选择") { ZoetHaptics.tap(); rotationInline.end() }
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .frame(minHeight: 44).padding(.horizontal, 6)
                            .accessibilityIdentifier("rotation.inline.cancel")
                    } else {
                        if canOrganize {
                            Button {
                                ZoetHaptics.tap()
                                rotationInline.begin()
                            } label: {
                                Text("整理")
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 10).frame(height: 30)
                                    .background(ZoetTheme.accent.opacity(0.14), in: Capsule())
                                    .frame(minHeight: 44)
                            }
                            .zoetPressable(scale: 0.96)
                            .accessibilityLabel("整理视频：多选双视角播放、离线下载、移动、删除或旋转")
                            .accessibilityIdentifier("rotation.inline.begin")
                        }
                        moreMenu
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: searchExpanded)
        .buttonStyle(.plain).foregroundStyle(ZoetTheme.accent)
        .font(.body.weight(.medium)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(ZoetTheme.background)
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
            let inlineFilters = geometry.size.width >= 480 && dynamicTypeSize <= .xLarge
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
                            }.padding().frame(maxWidth: .infinity, alignment: .leading).background(ZoetTheme.panel, in: RoundedRectangle(cornerRadius: 16))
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
                                Text("本层视频").font(ZoetTheme.Typography.sectionTitle)
                                    .accessibilityIdentifier("directory.directVideos")
                            } else if !inlineFilters { videoHeading }
                            if filtering && filtered.isEmpty {
                                ProgressView("正在搜索当前范围…已读取 \(searchedCount) 个视频")
                                    .font(.caption).frame(maxWidth: .infinity).padding(24).accessibilityIdentifier("search.loading")
                            } else if needsResults && failedKey == filterKey && filtered.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text(searchError ?? "搜索失败，请重试。").font(.subheadline)
                                    Button("重试搜索") { filterAttempt += 1 }
                                }.padding().background(ZoetTheme.panel, in: RoundedRectangle(cornerRadius: 16))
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
                            } else if isCinemaFileMode, let server = library.selectedServer {
                                let works = FileCinemaWork.group(filtered)
                                AdaptiveMediaGrid(kind: .poster, rowSpacing: 16) {
                                    ForEach(works) { work in
                                        NavigationLink {
                                            FileCinemaWorkDetailView(work: work, library: library, server: server) { queue, title, resume in
                                                selection = PlaySelection(queue: queue, scopeName: title, initialResumeAt: resume, forceCinematic: true)
                                            }
                                        } label: {
                                            FileCinemaPosterCard(work: work, library: library, server: server)
                                        }
                                        .zoetPressable(scale: 0.965)
                                        .id("work:" + work.id)
                                        .accessibilityIdentifier("cinema.work." + work.id)
                                    }
                                }.scrollTargetLayout()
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
            .background(ZoetTheme.background.ignoresSafeArea())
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
                Button("删除 Zoet 内的副本", role: .destructive) {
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
            case .photos: NavigationStack { PhotosVideoBrowserView(library: library).toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } } } }
            }
        }
        .fullScreenCover(item: $selection) { selection in
            PlayerView(library: library, queue: selection.queue, scopeName: selection.scopeName,
                       cinematic: selection.forceCinematic || ["Movie", "Episode"].contains(selection.queue.current?.mediaType ?? ""),
                       initialResumeAt: selection.initialResumeAt, loadFullQueue: selection.loadFullQueue)
        }
    }
    private var searchBox: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(ZoetTheme.muted)
            TextField(library.selectedID == nil ? "搜索演示短片" : library.browseOptions.includesDescendants ? "搜索当前目录及子目录" : "搜索当前层的视频", text: $search)
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .focused($searchFocused).onSubmit { searchFocused = false }.accessibilityIdentifier("library.search")
            if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel("清除搜索") }
        }.font(ZoetTheme.Typography.body).padding(.horizontal, 12).frame(minHeight: 44)
            .background(ZoetTheme.panel.opacity(0.92), in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.7)
            }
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
                    ProgressView().tint(ZoetTheme.accent)
                    Text("正在收集目录下的视频").font(.headline)
                    Text("已找到 \(preparedCount) 个视频").font(.caption).foregroundStyle(ZoetTheme.muted)
                    Button("取消") { cancelPreparation() }.padding(8)
                }.padding(30).background(ZoetTheme.panel, in: RoundedRectangle(cornerRadius: 22))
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
        HStack(spacing: 8) {
            Button {
                ZoetHaptics.tap()
                startPlayback(playSubtree: true)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: playbackMode == .random ? "shuffle" : "play.fill")
                    Text("播放全部").fontWeight(.semibold)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .font(.subheadline).foregroundStyle(ZoetTheme.onAccent)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .background(ZoetTheme.accent, in: Capsule())
                .shadow(color: ZoetTheme.accent.opacity(0.24), radius: 8, y: 3)
                .frame(minHeight: 44).contentShape(.rect)
            }
            .zoetPressable(scale: 0.96)
            .disabled(preparing || library.loading)
            .accessibilityHint("包括本层及所有子目录的视频")
            .accessibilityIdentifier("directory.play")

            if !dynamicTypeSize.isAccessibilitySize {
                Button {
                    ZoetHaptics.tap()
                    playbackMode = playbackMode == .random ? .sequential : .random
                    startPlayback(playSubtree: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "shuffle").font(.caption.weight(.semibold))
                        Text("随机").font(.subheadline.weight(.medium))
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(ZoetTheme.text)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(ZoetTheme.panel, in: Capsule())
                    .overlay(Capsule().strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.6))
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .zoetPressable(scale: 0.96)
                .disabled(preparing || library.loading)
                .accessibilityLabel("随机播放目录及子目录")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
    private var folderToolbarActions: some View {
        HStack(spacing: 2) {
            if !isLibraryRoot { fileStyleToggleButton }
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
                    .frame(width: 38, height: 44)
            }
            .accessibilityLabel("目录排序：" + library.folderSort.title)
            .accessibilityIdentifier("folders.sort")
        }
        .fixedSize(horizontal: true, vertical: false)
    }
    @ViewBuilder private var folderSection: some View {
        if let server = library.selectedServer, isLibraryRoot || !library.folders.isEmpty || !library.directories.isEmpty {
            let orderedFolders = orderedFolderKey == folderPresentationKey ? self.orderedFolders : []
            VStack(alignment: .leading, spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        if isLibraryRoot {
                            Text("\(max(library.folderTotal, library.folders.count)) 个媒体库")
                                .font(.subheadline).foregroundStyle(.secondary)
                                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        } else {
                            playSubtreeButton
                        }
                        Spacer(minLength: 6)
                        folderToolbarActions
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if isLibraryRoot {
                            Text("\(max(library.folderTotal, library.folders.count)) 个媒体库")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            playSubtreeButton
                        }
                        folderToolbarActions.frame(maxWidth: .infinity, alignment: .trailing)
                    }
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
                Text(term.isEmpty ? quickFilter.heading : "搜索结果").font(ZoetTheme.Typography.sectionTitle)
                Text(headingDetail)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }.frame(maxWidth:.infinity,alignment:.leading).accessibilityIdentifier("videos.heading")
            videoActions
        }
    }

    @ViewBuilder private var fileStyleToggleButton: some View {
        if let server = library.selectedServer, server.kind.isFileSource {
            let next: FileLibraryStyle = server.effectiveFileStyle == .cinema ? .personal : .cinema
            Button {
                library.setFileLibraryStyle(next, for: server.id)
            } label: {
                Image(systemName: server.effectiveFileStyle == .cinema ? "folder" : "film.stack")
                    .frame(width: 38, height: 44)
            }
            .accessibilityLabel(server.effectiveFileStyle == .cinema ? "切换为个人目录视图" : "切换为影视海报墙视图")
            .accessibilityIdentifier("library.fileStyle.toggle")
        }
    }

    private var videoActions: some View {
        HStack(spacing: dynamicTypeSize.isAccessibilitySize ? 16 : 2) {
            fileStyleToggleButton
            if !dynamicTypeSize.isAccessibilitySize && !isCinemaFileMode {
                Button { prefersList.toggle() } label: {
                    Image(systemName: list ? "square.grid.2x2" : "list.bullet").frame(width: 38, height: 44)
                }.accessibilityLabel(list ? "切换到网格" : "切换到列表").accessibilityIdentifier("library.layout")
            }
            browseOptionsBar
            if !rotationInline.active && anglePick == nil { playDirectoryButton }
        }.fixedSize(horizontal: true, vertical: false).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var playDirectoryButton: some View {
        Button {
            ZoetHaptics.tap()
            startPlayback()
        } label: {
            Image(systemName: playbackMode == .random ? "shuffle" : "play.fill")
                .font(.subheadline.weight(.semibold)).frame(width: 52, height: 40)
                .foregroundStyle(ZoetTheme.onAccent)
                .background(ZoetTheme.accent, in: Capsule())
                .shadow(color: ZoetTheme.accent.opacity(0.28), radius: 8, y: 3)
                .frame(minHeight: 44)
        }.zoetPressable(scale: 0.95)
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
        } label: { Image(systemName: usesFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease").frame(width:38,height:44) }
            .accessibilityLabel("筛选、排序与播放顺序")
            .accessibilityValue(library.browseOptions.scopeTitle + "，" + library.browseOptions.sort.title + "，" + playbackMode.title)
            .accessibilityIdentifier("library.sort")
    }
    @ViewBuilder private var pinnedSection: some View {
        let eligible = library.bookmarks.filter { $0.sourceID == library.selectedID && LibraryExperience(collectionType: $0.jellyPath.first?.collectionType) == .home }
        if (isLibraryRoot || library.selectedServer?.kind.isFileSource == true && library.path.isEmpty) && !eligible.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("固定目录").font(ZoetTheme.Typography.sectionTitle)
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
                                    Text(library.servers.first { $0.id == bookmark.sourceID }?.name ?? "来源已移除").font(.caption).foregroundStyle(ZoetTheme.muted).lineLimit(1)
                                }.padding(14).background(ZoetTheme.panel, in: RoundedRectangle(cornerRadius: 14))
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
        return Button {
            ZoetHaptics.tap()
            selectVideo(video)
        } label: {
            LibraryVideoLabel(video: video, library: library, selection: rotationInline, list: list)
                .overlay(alignment: .topTrailing) {
                    if anglePick != nil { RotationSelectionMark(selected: selected) }
                }
        }.zoetPressable(scale: 0.97).accessibilityIdentifier("video." + (video.remoteID ?? video.id))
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
                let lookupTitle = video.seriesTitle ?? FileCinemaWork.metadata(for: video).cleanTitle
                if !lookupTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Menu("观影标记", systemImage: "star.bubble") {
                        if let url = ExternalMediaLookup.doubanURL(title: lookupTitle) {
                            Button("豆瓣电影搜索 / 标记", systemImage: "safari") { openURL(url) }
                        }
                        if let url = ExternalMediaLookup.traktURL(title: lookupTitle) {
                            Button("Trakt 检索", systemImage: "tv") { openURL(url) }
                        }
                        if let url = ExternalMediaLookup.imdbURL(title: lookupTitle) {
                            Button("IMDb 检索", systemImage: "film") { openURL(url) }
                        }
                    }
                }
                if anglePick == nil && library.canDeleteImportedVideo(video) {
                    Button("删除导入的视频", systemImage: "trash", role: .destructive) { deletingImportedVideo = video }
                }
            }
    }
}

#Preview { LibraryView(library: LibraryStore()).preferredColorScheme(.dark) }

// MARK: - File-Source Cinema Poster Wall & Detail

private struct FileCinemaPosterCard: View {
    let work: FileCinemaWork
    let library: LibraryStore
    let server: MediaServer
    @Environment(\.openURL) private var openURL
    @State private var store = FilePosterMetadataStore.shared

    private var cached: FilePosterMetadataStore.CachedWorkMetadata? {
        store.metadata(for: work.id)
    }

    private var displayTitle: String {
        cached?.title ?? work.title
    }

    private var displayYear: Int? {
        cached?.year ?? work.year
    }

    private var progressFraction: Double? {
        for video in work.videos {
            let pos = library.resumePosition(video)
            if pos > 1, video.duration > 0, video.duration.isFinite {
                return min(1, max(0, pos / video.duration))
            }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay {
                    FileCinemaPosterImage(work: work, server: server, posterURL: cached?.posterURL)
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.68)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 54)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topTrailing) {
                    if let badge = work.badges.first {
                        let isPremium = ["4K", "DV", "HDR", "HDR10", "REMUX"].contains { badge.uppercased().contains($0) }
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(isPremium ? ZoetTheme.champagne : .white)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .background(Color.black.opacity(0.45), in: Capsule())
                            .overlay(Capsule().strokeBorder((isPremium ? ZoetTheme.champagne : Color.white).opacity(0.38), lineWidth: 0.6))
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if work.kind == .series {
                        Text("共 \(work.videos.count) 集")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .background(Color.black.opacity(0.42), in: Capsule())
                            .padding(.leading, 6)
                            .padding(.bottom, progressFraction == nil ? 6 : 12)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let rating = cached?.rating {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill").font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(ZoetTheme.champagne)
                            Text(String(format: "%.1f", rating))
                                .font(.caption2.weight(.bold)).monospacedDigit()
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 6.5).padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .overlay(Capsule().strokeBorder(ZoetTheme.champagne.opacity(0.35), lineWidth: 0.6))
                        .padding(.trailing, 6)
                        .padding(.bottom, progressFraction == nil ? 6 : 12)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let progressFraction {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.24))
                                Capsule().fill(ZoetTheme.mint)
                                    .frame(width: max(4, proxy.size.width * CGFloat(progressFraction)))
                                    .shadow(color: ZoetTheme.mint.opacity(0.6), radius: 3)
                            }
                        }
                        .frame(height: 3)
                        .padding(.horizontal, 7)
                        .padding(.bottom, 6)
                    }
                }
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.24), radius: 10, y: 5)
            Text(displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
            let subtitle = [
                displayYear.map(String.init),
                cached?.rating.map { String(format: "★ %.1f", $0) },
                work.kind == .series ? nil : (work.videos.count > 1 ? "\(work.videos.count) 个版本" : nil)
            ].compactMap { $0 }.joined(separator: " · ")
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .task(id: work.id) {
            await store.loadIfNeeded(work: work, server: server)
        }
    }
}

private struct FileCinemaPosterImage: View {
    let work: FileCinemaWork
    let server: MediaServer
    let posterURL: URL?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [ZoetTheme.panel, ZoetTheme.ink.opacity(0.92)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let posterURL {
                AsyncImage(url: posterURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallbackPoster
                    }
                }
            } else if work.artworkVideo.artwork != nil || !DirectoryScope.isSTRM(work.artworkVideo.url ?? URL(fileURLWithPath: "/")) {
                VideoArtwork(video: work.artworkVideo, server: server)
            } else {
                fallbackPoster
            }
        }
        .clipped()
    }

    private var fallbackPoster: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: work.kind == .series ? "tv" : "film")
                .font(.title2)
                .foregroundStyle(ZoetTheme.mint.opacity(0.85))
            Spacer(minLength: 0)
            Text(work.title)
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(3)
            if let year = work.year {
                Text(String(year))
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct FileCinemaWorkDetailView: View {
    let work: FileCinemaWork
    let library: LibraryStore
    let server: MediaServer
    let onPlay: (PlaybackQueue, String, Double?) -> Void

    @Environment(\.openURL) private var openURL
    @State private var store = FilePosterMetadataStore.shared
    @State private var selectedVersionID: String?
    @State private var matchingOpen = false

    private var cached: FilePosterMetadataStore.CachedWorkMetadata? {
        store.metadata(for: work.id)
    }

    private var displayTitle: String {
        cached?.title ?? work.title
    }

    private var resumeTarget: (video: Video, position: Double) {
        if work.kind == .movie {
            let chosen = selectedVersionID.flatMap { id in work.videos.first { $0.id == id } } ?? work.videos[0]
            let pos = library.resumePosition(chosen)
            return (chosen, WatchProgress.canResume(position: pos, duration: chosen.duration) ? pos : 0)
        }
        // For series: resume the first unfinished episode with progress, or next after latest watched, or episode 1.
        for video in work.videos {
            let pos = library.resumePosition(video)
            if WatchProgress.canResume(position: pos, duration: video.duration) {
                return (video, pos)
            }
        }
        if let lastFinishedIndex = work.videos.lastIndex(where: { video in
            let pos = library.resumePosition(video)
            return video.duration > 0 && pos >= video.duration * 0.9
        }), lastFinishedIndex + 1 < work.videos.count {
            return (work.videos[lastFinishedIndex + 1], 0)
        }
        return (work.videos[0], 0)
    }

    private var seasons: [(season: Int, episodes: [(video: Video, meta: MediaFilenameMetadata)])] {
        let grouped = Dictionary(grouping: work.videos.map { ($0, FileCinemaWork.metadata(for: $0)) }) { pair in
            pair.0.seasonNumber ?? pair.1.season ?? 1
        }
        return grouped.keys.sorted().map { season in
            (season, grouped[season] ?? [])
        }
    }

    var body: some View {
        let target = resumeTarget
        List {
            Section {
                ZStack(alignment: .topLeading) {
                    FileCinemaPosterImage(work: work, server: server, posterURL: cached?.posterURL)
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .blur(radius: 36)
                        .opacity(0.24)
                        .clipped()
                        .allowsHitTesting(false)
                    HStack(alignment: .top, spacing: 16) {
                        FileCinemaPosterImage(work: work, server: server, posterURL: cached?.posterURL)
                            .frame(width: 112, height: 168)
                            .clipShape(.rect(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.9)
                            }
                            .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(displayTitle)
                                .font(.title3.weight(.bold))
                            HStack(spacing: 8) {
                                if let year = cached?.year ?? work.year {
                                    Text(String(year)).font(.subheadline).foregroundStyle(.secondary)
                                }
                                if let rating = cached?.rating {
                                    HStack(spacing: 3) {
                                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(ZoetTheme.champagne)
                                        Text(String(format: "%.1f", rating)).font(.subheadline.weight(.semibold)).monospacedDigit()
                                    }
                                }
                                let countText = work.kind == .series ? "共 \(work.videos.count) 集" : (work.videos.count > 1 ? "\(work.videos.count) 个版本" : nil)
                                if let countText {
                                    Text(countText).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            if !work.badges.isEmpty {
                                HStack(spacing: 6) {
                                    ForEach(work.badges.prefix(4), id: \.self) { badge in
                                        let isPremium = ["4K", "DV", "HDR", "HDR10", "REMUX"].contains { badge.uppercased().contains($0) }
                                        Text(badge)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(isPremium ? ZoetTheme.champagne : ZoetTheme.accent)
                                            .padding(.horizontal, 7.5)
                                            .padding(.vertical, 3)
                                            .background((isPremium ? ZoetTheme.champagne : ZoetTheme.accent).opacity(0.15), in: Capsule())
                                            .overlay(Capsule().strokeBorder((isPremium ? ZoetTheme.champagne : ZoetTheme.accent).opacity(0.42), lineWidth: 0.6))
                                    }
                                }
                            }
                            if let genres = cached?.genres, !genres.isEmpty {
                                Text(genres.joined(separator: " / "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Button {
                                ZoetHaptics.tap()
                                playVideo(target.video, resume: target.position)
                            } label: {
                                let label: String = {
                                    if target.position > 1 { return "继续播放 · " + target.position.mediaTime }
                                    if work.kind == .series {
                                        let meta = FileCinemaWork.metadata(for: target.video)
                                        if let ep = target.video.episodeNumber ?? meta.episode {
                                            return "播放第 \(ep) 集"
                                        }
                                    }
                                    return "立即播放"
                                }()
                                Label(label, systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ZoetTheme.onAccent)
                                    .padding(.horizontal, 18)
                                    .frame(minHeight: 44)
                                    .background(ZoetTheme.accent, in: Capsule())
                                    .shadow(color: ZoetTheme.accent.opacity(0.32), radius: 10, y: 4)
                            }
                            .zoetPressable(scale: 0.96)
                            .padding(.top, 4)
                            .accessibilityIdentifier("cinema.detail.play")
                        }
                    }
                    .padding(.vertical, 6)
                }

                if let overview = cached?.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if work.kind == .movie && work.videos.count > 1 {
                Section("选择版本") {
                    ForEach(work.videos) { video in
                        let meta = FileCinemaWork.metadata(for: video)
                        let selected = (selectedVersionID ?? work.videos[0].id) == video.id
                        Button {
                            selectedVersionID = video.id
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(video.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                                    Text(([MediaFileSize.label(video.fileSize)] + meta.badges).joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? ZoetTheme.accent : .secondary)
                            }.padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if work.kind == .series {
                ForEach(seasons, id: \.season) { group in
                    Section("第 \(group.season) 季 · \(group.episodes.count) 集") {
                        ForEach(group.episodes, id: \.video.id) { entry in
                            let pos = library.resumePosition(entry.video)
                            let epNum = entry.video.episodeNumber ?? entry.meta.episode
                            Button {
                                playVideo(entry.video, resume: WatchProgress.canResume(position: pos, duration: entry.video.duration) ? pos : 0)
                            } label: {
                                HStack(spacing: 12) {
                                    Text(epNum.map { String(format: "%02d", $0) } ?? "—")
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(ZoetTheme.accent)
                                        .frame(width: 34)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.video.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        let detail = [
                                            pos > 1 ? "看到 " + pos.mediaTime : nil,
                                            entry.video.fileSize.map { MediaFileSize.label($0) },
                                            entry.meta.badges.first
                                        ].compactMap { $0 }.joined(separator: " · ")
                                        if !detail.isEmpty {
                                            Text(detail).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                        .font(.caption)
                                        .foregroundStyle(ZoetTheme.accent)
                                }
                                .padding(.vertical, 3)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Section("海报与资料") {
                Button {
                    matchingOpen = true
                } label: {
                    Label("匹配海报与资料…", systemImage: "sparkles.rectangle.stack")
                }
                .accessibilityIdentifier("cinema.detail.match")
                if cached != nil {
                    Button("清除已匹配的海报缓存", role: .destructive) {
                        store.clear(workID: work.id)
                    }
                }
            }

            Section {
                if let url = ExternalMediaLookup.doubanURL(title: displayTitle) {
                    Button { openURL(url) } label: {
                        Label("豆瓣电影搜索 / 标记", systemImage: "safari")
                    }
                    .accessibilityIdentifier("cinema.detail.douban")
                }
                if let url = ExternalMediaLookup.traktURL(title: displayTitle) {
                    Button { openURL(url) } label: {
                        Label("Trakt 检索", systemImage: "tv")
                    }
                    .accessibilityIdentifier("cinema.detail.trakt")
                }
                if let url = ExternalMediaLookup.imdbURL(title: displayTitle) {
                    Button { openURL(url) } label: {
                        Label("IMDb 检索", systemImage: "film")
                    }
                    .accessibilityIdentifier("cinema.detail.imdb")
                }
            } header: {
                Text("观影社区与标记")
            } footer: {
                Text("在系统浏览器中直接检索影片与记录观影进度，零第三方 SDK 追踪。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(ZoetTheme.background)
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: work.id) {
            await store.loadIfNeeded(work: work, server: server)
        }
        .sheet(isPresented: $matchingOpen) {
            FilePosterMatchSheet(work: work, initialQuery: displayTitle)
        }
    }

    private func playVideo(_ video: Video, resume: Double) {
        let queue = PlaybackQueue(videos: work.videos, mode: .sequential, startID: video.id)
        onPlay(queue, displayTitle, resume > 0 ? resume : nil)
    }
}

private struct FilePosterMatchSheet: View {
    let work: FileCinemaWork
    @State private var query: String
    @State private var results: [FilePosterMetadataStore.CachedWorkMetadata] = []
    @State private var searching = false
    @State private var error: String?
    @Environment(\.openURL) private var openURL
    @State private var store = FilePosterMetadataStore.shared
    @Environment(\.dismiss) private var dismiss

    init(work: FileCinemaWork, initialQuery: String) {
        self.work = work
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        NavigationStack {
            List {
                if !store.hasTMDBKey {
                    Section {
                        ContentUnavailableView(
                            "尚未配置 TMDB API Key",
                            systemImage: "key.fill",
                            description: Text("Zoet 默认 100% 离线解析本地文件名与 NFO。若需要在线匹配中文海报与简介，请先在「设置 → 元数据与字幕」中填入你自己的 TMDB API Key 或 Read Access Token。")
                        )
                    }
                } else {
                    Section {
                        HStack {
                            TextField("输入片名或原名搜索", text: $query)
                                .submitLabel(.search)
                                .onSubmit { runSearch() }
                            Button("搜索") { runSearch() }
                                .disabled(searching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    if searching {
                        Section { ProgressView("正在从 TMDB 检索…") }
                    }
                    if let error {
                        Section { Text(error).font(.footnote).foregroundStyle(ZoetTheme.warning) }
                    }
                    if !results.isEmpty {
                        Section("选择匹配结果") {
                            ForEach(results) { item in
                                Button {
                                    store.save(item, for: work.id)
                                    dismiss()
                                } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        if let posterURL = item.posterURL {
                                            AsyncImage(url: posterURL) { phase in
                                                if case .success(let image) = phase {
                                                    image.resizable().scaledToFill()
                                                } else {
                                                    Color.secondary.opacity(0.15)
                                                }
                                            }
                                            .frame(width: 54, height: 81)
                                            .clipShape(.rect(cornerRadius: 7))
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.title).font(.headline).foregroundStyle(.primary)
                                            let meta = [item.year.map(String.init), item.rating.map { String(format: "★ %.1f", $0) }].compactMap { $0 }.joined(separator: " · ")
                                            if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(.secondary) }
                                            if let overview = item.overview {
                                                Text(overview).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                            }
                                        }
                                    }.padding(.vertical, 4)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("匹配海报与资料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear {
                if store.hasTMDBKey { runSearch() }
            }
        }
    }

    private func runSearch() {
        guard store.hasTMDBKey else { return }
        searching = true
        error = nil
        Task {
            defer { searching = false }
            do {
                results = try await store.searchTMDB(query: query, kind: work.kind)
                if results.isEmpty { error = "未找到匹配作品，可尝试简化片名或使用英文原名。" }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
