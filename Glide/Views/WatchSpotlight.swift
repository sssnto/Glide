import SwiftUI

struct GlideWordmark: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "play.fill").font(.system(size: 15, weight: .black))
                .foregroundStyle(GlideTheme.accent).rotationEffect(.degrees(-12))
            Text("Glide").font(.system(.title3, design: .rounded, weight: .heavy)).tracking(-0.6)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Glide，观看")
    }
}

struct WatchStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let lineup: WatchLineup
    let lead: Video
    let resume: ContinueWatchingItem?
    let library: LibraryStore
    let wide: Bool
    let showQueue: (WatchLineup) -> Void
    let play: (Video, WatchLineup, Double) -> Void

    @State private var focus: String?

    private var current: Int {
        lineup.previewIndices.first { lineup.videos[$0].id == focus } ?? lineup.index
    }

    private func preview(_ index: Int) -> Video {
        index == lineup.index ? lead : library.watchVideo(lineup.videos[index])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if lineup.previewIndices.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(lineup.previewIndices, id: \.self) { index in
                            spotlight(index).containerRelativeFrame(.horizontal)
                                .accessibilityHidden(current != index).id(lineup.videos[index].id)
                        }
                    }.scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $focus)
                .clipShape(.rect(cornerRadius: 25))
            } else {
                spotlight(lineup.index)
            }
            if lineup.videos.count > 1 { previews }
        }
    }

    private func spotlight(_ index: Int) -> some View {
        let item = preview(index)
        let group = lineup.focusing(index)
        return WatchSpotlight(video: item, resume: index == lineup.index ? resume : nil, library: library,
                              wide: wide, loadCover: abs(index - current) <= 1,
                              showQueue: lineup.videos.count > 1 ? { showQueue(group) } : nil,
                              play: { play(item, group, $0) })
    }

    private var previews: some View {
        VStack(spacing: 9) {
            HStack {
                Text(lineup.scope == .series ? "选集" : "队列预览").font(.headline)
                Text("\(current + 1) / \(lineup.videos.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button { showQueue(lineup.focusing(current)) } label: {
                    Label("播放队列", systemImage: "list.bullet").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44).contentShape(.rect)
                }.accessibilityLabel("播放队列")
            }
            if lineup.previewIndices.count > 1 {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 11) {
                            ForEach(lineup.previewIndices, id: \.self) { index in
                                let video = preview(index)
                                WatchPreviewTile(video: video, library: library, selected: current == index) {
                                    withAnimation(reduceMotion ? nil : .snappy) { focus = video.id }
                                }.id(video.id)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: focus) { _, id in
                        if let id { withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(id) } }
                    }
                }
            }
        }
    }
}

private struct WatchPreviewTile: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let video: Video
    let library: LibraryStore
    let selected: Bool
    let select: () -> Void

    var body: some View {
        let identity = RecommendationMediaIdentity(video)
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                VideoArtwork(video: video, server: library.servers.first { $0.id == video.sourceID })
                    .aspectRatio(1.75, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(alignment: .bottomTrailing) {
                        if video.duration > 0, video.duration.isFinite {
                            Text(video.duration.mediaTime).font(.caption2.monospacedDigit().bold()).foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 3)
                                .background(.black.opacity(0.65), in: .rect(cornerRadius: 5)).padding(5)
                        }
                    }
                    .padding(4)
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? GlideTheme.accent : .clear, lineWidth: 2.5) }
                Text(identity.episode ?? identity.title).lineLimit(2).font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? GlideTheme.accent : .primary).padding(.horizontal, 4)
            }
            .containerRelativeFrame(.horizontal) { width, _ in
                typeSize.isAccessibilitySize ? width * 0.68 : min(210, max(94, (width - 22) / 3))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("预览，" + (identity.episode ?? identity.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("watch.preview." + video.id)
    }
}

private struct WatchSpotlight: View {
    let video: Video
    let resume: ContinueWatchingItem?
    let library: LibraryStore
    let wide: Bool
    @Environment(\.verticalSizeClass) private var verticalClass
    let loadCover: Bool
    let showQueue: (() -> Void)?
    let play: (Double) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    private var server: MediaServer? { library.servers.first { $0.id == video.sourceID } }
    private var position: Double {
        let value = library.resumePosition(video)
        return resume?.finished != true && WatchProgress.canResume(position: value, duration: video.duration) ? value : 0
    }
    private var source: String {
        server?.name ?? (video.demoIndex != nil ? "本地演示" : video.streamLinkID != nil ? "链接播放" : "我的片库")
    }
    private var playTitle: String {
        if position > 0 { return "从 " + position.mediaTime + " 继续" }
        if resume?.finished == true { return "重新观看" }
        return video.mediaType == "Episode" && resume != nil ? "播放下一集" : "立即播放"
    }
    private var timeLabel: String {
        guard video.duration.isFinite, video.duration > 0 else { return "" }
        return position > 0 ? "还剩 " + max(0, video.duration - position).mediaTime : video.duration.mediaTime
    }
    private var isFavorite: Bool { library.favorites.contains(video.id) }

    var body: some View {
        let identity = RecommendationMediaIdentity(video)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Label(source, systemImage: server?.kind.symbol ?? "play.rectangle")
                    .font(.caption.weight(.semibold)).lineLimit(2)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.42), in: .capsule)
                Spacer(minLength: 0)
                Button { library.toggleFavorite(video) } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.body.weight(.semibold)).frame(width: 44, height: 44)
                        .foregroundStyle(isFavorite ? GlideTheme.mint : .white)
                        .background(.black.opacity(0.36), in: .circle)
                }
                .accessibilityLabel(isFavorite ? "取消收藏" : "收藏视频")
                .accessibilityIdentifier("watch.favorite")
            }
            Spacer(minLength: verticalClass == .compact ? 8 : (wide ? 48 : 22))
            Button { play(position) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(identity.title)
                        .font(.system(wide ? .largeTitle : .title, design: .rounded, weight: .bold))
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    if let episode = identity.episode { Text(episode).font(.subheadline).lineLimit(2) }
                    if position > 0, video.duration.isFinite, video.duration > 0 {
                        ProgressView(value: min(position, video.duration), total: video.duration)
                            .tint(GlideTheme.mint).environment(\.colorScheme, .dark).accessibilityHidden(true)
                    }
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Label(playTitle, systemImage: "play.fill")
                            .font(.subheadline.bold()).monospacedDigit()
                            .foregroundStyle(GlideTheme.ink)
                            .padding(.horizontal, 17).padding(.vertical, 11).frame(minHeight: 44)
                            .background(GlideTheme.mint, in: .capsule)
                        if !timeLabel.isEmpty {
                            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                            Text(timeLabel).font(.footnote.weight(.medium)).monospacedDigit()
                        }
                    }.padding(.top, 6)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .accessibilityLabel([identity.title, identity.episode, playTitle, timeLabel].compactMap { $0 }.joined(separator: "，"))
            .accessibilityIdentifier((resume == nil ? "workspace.featured." : "workspace.resume.") + video.id)
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .padding(wide ? 20 : 16)
        .frame(minHeight: verticalClass == .compact ? 188 : (wide ? 294 : 230))
        .fixedSize(horizontal: false, vertical: true)
        .background {
            // Keep the layout stable while limiting large artwork requests to adjacent pages.
            Group {
                if loadCover { VideoArtwork(video: video, server: server) }
                else { GlideTheme.ink }
            }
                .accessibilityHidden(true)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.10), location: 0),
                        .init(color: .black.opacity(0.05), location: 0.22),
                        .init(color: GlideTheme.ink.opacity(0.80), location: 0.65),
                        .init(color: GlideTheme.ink.opacity(0.98), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
                .contentShape(.rect).onTapGesture { play(position) }
        }
        .clipShape(.rect(cornerRadius: 25))
        .contextMenu {
            if position > 0 { Button("从头播放", systemImage: "gobackward") { play(0) } }
            if let showQueue { Button("查看播放队列", systemImage: "list.bullet", action: showQueue) }
            Button(isFavorite ? "取消收藏" : "收藏视频", systemImage: "heart") { library.toggleFavorite(video) }
            if let resume {
                Button("从继续观看中移除", systemImage: "minus.circle") { library.removeContinueWatching(resume) }
            }
        }
    }
}

struct WatchLibraryCover: View {
    let name: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "rectangle.stack.fill").font(.title).foregroundStyle(GlideTheme.mint)
                Spacer(minLength: 36)
                Text(name).font(.title.bold()).lineLimit(2)
                Label("打开片库", systemImage: "arrow.right").font(.subheadline.bold())
            }
            .foregroundStyle(.white).padding(22).frame(maxWidth: .infinity, minHeight: 220, alignment: .leading)
            .background {
                LandscapeArt(index: 2).overlay(GlideTheme.ink.opacity(0.42))
            }.clipShape(.rect(cornerRadius: 24))
        }.fixedSize(horizontal: false, vertical: true).buttonStyle(.plain).accessibilityIdentifier("workspace.browse")
    }
}

struct WatchShelf: View {
    let title: String
    let videos: [Video]
    let library: LibraryStore
    let actionTitle: String
    let open: () -> Void
    var history: [ContinueWatchingItem] = []
    let play: (Video, ContinueWatchingItem?) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WorkspaceHeading(title: title, actionTitle: actionTitle, action: open)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(videos) { video in
                        let resume = history.first { $0.video.id == video.id }
                        let server = library.servers.first { $0.id == video.sourceID }
                        let identity = RecommendationMediaIdentity(video)
                        Button { play(video, resume) } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                VideoArtwork(video: video, server: server)
                                    .aspectRatio(1.6, contentMode: .fit)
                                    .accessibilityHidden(true)
                                    .overlay(alignment: .bottomTrailing) {
                                        if video.duration > 0, !typeSize.isAccessibilitySize {
                                            Text(video.duration.mediaTime).font(.caption2.weight(.semibold)).monospacedDigit()
                                                .padding(.horizontal, 7).padding(.vertical, 4).foregroundStyle(.white)
                                                .background(.black.opacity(0.68), in: Capsule()).padding(8)
                                        }
                                    }
                                    .clipShape(.rect(cornerRadius: 14))
                                Text(identity.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                if let episode = identity.episode { Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                if let resume {
                                    Text(resume.finished ? "重新观看" : video.resume > 0 ? "看到 " + video.resume.mediaTime : "下一集")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .containerRelativeFrame(.horizontal) { width, _ in
                                if typeSize.isAccessibilitySize { return min(300, width * 0.85) }
                                return min(264, max(148, (width - 12) / (width >= 700 ? 3 : 2)))
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier((resume == nil ? "workspace.featured." : "workspace.resume.") + video.id)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(.viewAligned)
        }
    }
}

struct WatchQueueRow: View {
    let video: Video
    let library: LibraryStore
    let current: Bool
    var identifierPrefix = "watch.queue."
    let select: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let identity = RecommendationMediaIdentity(video)
        Button(action: select) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    VideoArtwork(video: video, server: library.servers.first { $0.id == video.sourceID })
                        .frame(width: 100, height: 62).clipShape(.rect(cornerRadius: 11)).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(identity.episode ?? identity.title).font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    let time = video.duration > 0 ? video.duration.mediaTime : ""
                    let detail = current ? "当前视频" : (identity.episode != nil ? identity.title : video.subtitle)
                    let caption = [detail, time].filter { !$0.isEmpty }.joined(separator: "  ·  ")
                    if !caption.isEmpty {
                        Text(caption).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: current ? "waveform" : "play.fill")
                    .font(.footnote).foregroundStyle(GlideTheme.accent)
                    .frame(width: 34, height: 34)
                    .background(GlideTheme.accent.opacity(0.10), in: .circle)
            }
            .padding(.vertical, 6).frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityIdentifier(identifierPrefix + video.id)
    }
}

struct WatchQueueSheet: View {
    let lineup: WatchLineup
    let library: LibraryStore
    let pick: (Video) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    Section {
                        ForEach(lineup.videos) { video in
                            WatchQueueRow(video: library.watchVideo(video), library: library,
                                          current: video.id == lineup.videos[lineup.index].id) { pick(video) }
                        }
                    } header: {
                        let name = lineup.scope == .series ? "剧集" : library.currentDirectoryName
                        Text(name + " · 第 \(lineup.index + 1) / \(lineup.videos.count) 项")
                    } footer: {
                        if lineup.scope == .directory && library.hasMore {
                            Text("这里显示已载入的视频，播放后会继续载入本目录。")
                        }
                    }
                }
                .onAppear {
                    if lineup.index > 1 { proxy.scrollTo(lineup.videos[lineup.index].id, anchor: .center) }
                }
            }
            .navigationTitle("播放队列").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

struct WatchPlacesView: View {
    let library: LibraryStore
    let stacked: Bool
    let openLibrary: (() -> Void)?
    let open: (DirectoryBookmark) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let entries = library.watchPlaces.entries
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                if let openLibrary {
                    WorkspaceHeading(title: "最近目录", actionTitle: "片库", action: openLibrary)
                } else {
                    Text("最近目录").font(GlideTheme.Typography.sectionTitle).accessibilityAddTraits(.isHeader)
                }
                if stacked || typeSize.isAccessibilitySize {
                    VStack(spacing: 4) { tiles(entries) }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) { tiles(entries) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func tiles(_ entries: [DirectoryBookmark]) -> some View {
        ForEach(entries) { place in
            if let source = library.servers.first(where: { $0.id == place.sourceID }) {
                Button { open(place) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.fill").foregroundStyle(GlideTheme.accent).font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(place.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(source.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, stacked ? 10 : 12).padding(.vertical, 8)
                    .frame(width: stacked || typeSize.isAccessibilitySize ? nil : 186, alignment: .leading)
                    .frame(maxWidth: .infinity, minHeight: stacked ? 54 : 60, alignment: .leading)
                    .background(GlideTheme.panel, in: .rect(cornerRadius: 12)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("watch.recent." + place.name)
                .contextMenu {
                    Button("从最近目录移除", systemImage: "minus.circle") { library.forgetVisit(place.id) }
                }
            }
        }
    }
}

struct WatchReloadNotice: View {
    let name: String
    let error: String
    let date: Date?
    let reload: () -> Void
    let downloads: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(name + " 暂未更新", systemImage: "wifi.exclamationmark").font(.headline)
            Text(error).font(.footnote).foregroundStyle(.secondary)
            if let date {
                Text("上次读取 " + date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { actions }
                VStack(alignment: .leading) { actions }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(GlideTheme.panel, in: .rect(cornerRadius: 18))
    }

    @ViewBuilder private var actions: some View {
        Button("重试连接", systemImage: "arrow.clockwise", action: reload)
            .buttonStyle(.bordered).accessibilityIdentifier("watch.retry")
        Button("看已下载", systemImage: "arrow.down.circle", action: downloads)
            .accessibilityIdentifier("watch.downloads")
    }
}

struct WatchFolderStrip: View {
    let library: LibraryStore
    let server: MediaServer
    let openLibrary: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WorkspaceHeading(title: library.hasParent ? "子目录" : "媒体库", actionTitle: "查看全部", action: openLibrary)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(library.folders.prefix(8)) { folder in
                        LibraryFolderTile(title: folder.name, server: server, folder: folder, isLibrary: !library.hasParent) {
                            let place = DirectoryBookmark(sourceID: server.id, name: folder.name,
                                jellyPath: library.jellyPath + [folder], davPath: [], accountID: server.userID)
                            guard library.beginVisit(place) else { return }
                            openLibrary()
                        }
                        .frame(width: typeSize.isAccessibilitySize ? 270 : 130)
                        .accessibilityIdentifier("watch.folder." + folder.id)
                    }
                }
            }
        }
    }
}
