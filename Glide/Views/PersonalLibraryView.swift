import SwiftUI

struct PersonalLibraryView: View {
    var library: LibraryStore
    var onPlay: (Video) -> Void
    var presentedAsSheet = true
    @Environment(\.dismiss) private var dismiss
    @State private var favorites: Bool
    @State private var editMode=EditMode.inactive
    @State private var settingsOpen=false
    @Environment(\.dynamicTypeSize) private var typeSize
    init(library: LibraryStore, onPlay: @escaping (Video) -> Void, presentedAsSheet: Bool = true, startsWithFavorites: Bool = true) {
        self.library = library
        self.onPlay = onPlay
        self.presentedAsSheet = presentedAsSheet
        _favorites = State(initialValue: startsWithFavorites)
    }

    private var entries: [ContinueWatchingItem] {
        if favorites {
            return library.favoriteVideos.map { ContinueWatchingItem(id: $0.id, video: $0, historyIDs: [$0.id], lastPlayedAt: .distantPast) }
        }
        return library.continueWatching
    }
    var body: some View {
        let entries = self.entries
        return NavigationStack {
            List {
                Section {
                    Picker("个人片库", selection: $favorites) {
                        Text("继续观看").tag(false)
                        Text("收藏视频").tag(true)
                    }.pickerStyle(.segmented).accessibilityIdentifier("personal.mode")
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if entries.isEmpty {
                    ContentUnavailableView(favorites ? "还没有收藏" : "还没有观看记录", systemImage: favorites ? "heart" : "play.circle", description: Text(favorites ? "播放时点亮爱心，或长按封面收藏。" : "电影和节目会在这里继续观看；家庭刷看不保存历史。"))
                        .listRowBackground(Color.clear)
                }
                ForEach(entries) { entry in
                    let position = library.resumePosition(entry.video)
                    let identity = RecommendationMediaIdentity(entry.video)
                    Button { onPlay(entry.video); if presentedAsSheet { dismiss() } } label: {
                        HStack(spacing: 12) {
                            VideoArtwork(video: cover(entry), contentMode: .fit, server: library.servers.first { $0.id == entry.video.sourceID })
                                .frame(width: typeSize.isAccessibilitySize ? 56 : 78, height: 72)
                                .background(GlideTheme.background).clipShape(.rect(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(identity.title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                if let episode=identity.episode { Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                Text(sourceName(entry.video)).font(.caption).foregroundStyle(GlideTheme.muted)
                                if !favorites {
                                    Text(entry.finished ? "已看完 · 从头观看" : position > 1 ? "已观看 " + position.mediaTime : "下一集")
                                        .font(.caption).foregroundStyle(GlideTheme.muted)
                                    if !entry.finished, entry.video.duration > 0 { ProgressView(value: min(position, entry.video.duration), total: entry.video.duration).tint(GlideTheme.accent) }
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "play.fill").font(.subheadline).foregroundStyle(GlideTheme.accent).frame(width: 40, height: 40).background(GlideTheme.accent.opacity(0.1), in: Circle())
                        }.padding(.vertical, 2).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("personal.video." + (entry.video.remoteID ?? entry.video.id))
                        .listRowBackground(GlideTheme.panel)
                        .contextMenu {
                            if let series = entry.video.seriesID, let server = library.servers.first(where: { $0.id == entry.video.sourceID }) {
                                NavigationLink("查看节目与全部集数") { CatalogDetailView(library: library, server: server, initial: CatalogItem(Id: series, Name: entry.title, Type: "Series")) }
                            }
                            Button(favorites ? "取消收藏" : "删除播放记录", role: .destructive) { remove(entry) }
                        }
                        .swipeActions { Button(favorites ? "取消收藏" : "移除记录", role: .destructive) { remove(entry) } }
                }.onDelete { indices in indices.compactMap { entries.indices.contains($0) ? entries[$0] : nil }.forEach(remove) }

                Section("整理收藏") {
                    NavigationLink { ClipLibraryView(library: library) } label: {
                        Label("精彩片段集", systemImage: "scissors").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityIdentifier("personal.clips")
                    NavigationLink { MomentLibraryView(library: library) } label: {
                        Label("时刻收藏", systemImage: "bookmark")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityIdentifier("personal.moments")
                    NavigationLink { DownloadsView(library:library) } label: { Label("离线片库",systemImage:"arrow.down.circle") }
                }

            }.listSectionSpacing(10).contentMargins(.top, 8, for: .scrollContent)
                .environment(\.editMode,$editMode).scrollContentBackground(.hidden).background(GlideTheme.background)
                .font(GlideTheme.Typography.body).navigationTitle(presentedAsSheet && !favorites ? "观看历史" : "收藏").navigationBarTitleDisplayMode(.inline)
                .task(id: favorites) { if !favorites { await library.refreshContinueWatching() } }
                .onChange(of: favorites) { _, _ in editMode = .inactive }
                .refreshable { await library.refreshContinueWatching(refresh: true) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button(editMode.isEditing ? "完成":"编辑") { withAnimation { editMode=editMode.isEditing ? .inactive:.active } }.disabled(entries.isEmpty) }
                    if presentedAsSheet { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
                    else { ToolbarItem(placement:.topBarTrailing) { WorkspaceSettingsButton { settingsOpen=true } } }
                }
        }.sheet(isPresented:$settingsOpen) { WorkspaceSettingsSheet(library:library) }.tint(GlideTheme.accent)
    }
    private func remove(_ entry: ContinueWatchingItem) {
        if favorites { library.toggleFavorite(entry.video) } else { library.removeContinueWatching(entry) }
    }
    private func cover(_ entry: ContinueWatchingItem) -> Video {
        var video = entry.video
        if !favorites, let series = video.seriesID, let server = library.servers.first(where: { $0.id == video.sourceID }) {
            video.artwork = ServerURL.endpoint(server.address, "Items/\(series)/Images/Primary", query: ["maxWidth": "320"])
        }
        return video
    }
    private func sourceName(_ video: Video) -> String { video.streamLinkID != nil ? "链接播放" : library.servers.first { $0.id == video.sourceID }?.name ?? "离线演示" }
}
