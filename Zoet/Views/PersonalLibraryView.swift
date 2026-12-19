import SwiftUI

enum PersonalLibraryMode: String, CaseIterable, Identifiable {
    case clips = "片段集"
    case moments = "时刻"
    case favorites = "收藏"
    case history = "历史"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .clips: "scissors"
        case .moments: "bookmark.fill"
        case .favorites: "heart.fill"
        case .history: "clock.arrow.circlepath"
        }
    }
}

struct PersonalLibraryView: View {
    var library: LibraryStore
    var onPlay: (Video) -> Void
    var presentedAsSheet = true
    var externalMode: Binding<PersonalLibraryMode?>? = nil
    @Environment(\.dismiss) private var dismiss
    @Namespace private var modeNamespace
    @State private var mode: PersonalLibraryMode
    @State private var editMode = EditMode.inactive
    @State private var settingsOpen = false
    @State private var tasksOpen = false
    @Environment(\.dynamicTypeSize) private var typeSize

    init(
        library: LibraryStore,
        onPlay: @escaping (Video) -> Void,
        presentedAsSheet: Bool = true,
        startsWithFavorites: Bool = true,
        externalMode: Binding<PersonalLibraryMode?>? = nil
    ) {
        self.library = library
        self.onPlay = onPlay
        self.presentedAsSheet = presentedAsSheet
        self.externalMode = externalMode
        let initial: PersonalLibraryMode
        if !startsWithFavorites {
            initial = .history
        } else if presentedAsSheet {
            initial = .favorites
        } else if !ClipStore.shared.snapshot.clips.isEmpty {
            initial = .clips
        } else if !MomentStore.shared.moments.isEmpty && library.favoriteVideos.isEmpty {
            initial = .moments
        } else {
            initial = .favorites
        }
        _mode = State(initialValue: initial)
    }

    private var entries: [ContinueWatchingItem] {
        switch mode {
        case .favorites:
            return library.favoriteVideos.map { ContinueWatchingItem(id: $0.id, video: $0, historyIDs: [$0.id], lastPlayedAt: .distantPast) }
        case .history:
            return library.continueWatching
        case .clips, .moments:
            return []
        }
    }

    private var canEditCurrentMode: Bool {
        switch mode {
        case .clips: false
        case .moments: !MomentStore.shared.moments.filter { !isHidden($0) }.isEmpty
        case .favorites, .history: !entries.isEmpty
        }
    }

    private func isHidden(_ moment: MediaMoment) -> Bool {
        if library.isSourceHidden(moment.video.sourceID) { return true }
        guard !PrivacyLockStore.shared.isUnlocked else { return false }
        return library.servers.contains { $0.isPrivacyLocked == true && moment.reference.matches($0) }
    }

    private var hasHiddenClips: Bool {
        !PrivacyLockStore.shared.isUnlocked && ClipStore.shared.snapshot.clips.contains { isHidden($0.moment) }
    }

    private var hasHiddenMoments: Bool {
        !PrivacyLockStore.shared.isUnlocked && MomentStore.shared.moments.contains { isHidden($0) }
    }

    private func badgeCount(for item: PersonalLibraryMode) -> Int {
        switch item {
        case .clips:
            ClipStore.shared.snapshot.clips.lazy.filter { !isHidden($0.moment) }.count
        case .moments:
            MomentStore.shared.moments.lazy.filter { !isHidden($0) }.count
        case .favorites:
            library.favoriteVideos.count
        case .history:
            library.continueWatching.count
        }
    }

    @ViewBuilder private var modeSwitcher: some View {
        if typeSize.isAccessibilitySize {
            Picker("珍藏", selection: $mode) {
                ForEach(PersonalLibraryMode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("personal.mode")
        } else {
            HStack(spacing: 4) {
                ForEach(PersonalLibraryMode.allCases) { item in
                    let selected = mode == item
                    let count = badgeCount(for: item)
                    Button {
                        guard mode != item else { return }
                        ZoetHaptics.select()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            mode = item
                        }
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 4) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(item.rawValue)
                                    .font(.caption.weight(selected ? .bold : .semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(selected ? ZoetTheme.onAccent.opacity(0.85) : ZoetTheme.muted)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            HStack(spacing: 3) {
                                Text(item.rawValue)
                                    .font(.caption.weight(selected ? .bold : .semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(selected ? ZoetTheme.onAccent.opacity(0.85) : ZoetTheme.muted)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            Text(item.rawValue)
                                .font(.caption.weight(selected ? .bold : .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 4)
                        .foregroundStyle(selected ? ZoetTheme.onAccent : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 36)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [ZoetTheme.accent, ZoetTheme.accent.opacity(0.84)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay { Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8) }
                                    .shadow(color: ZoetTheme.accent.opacity(0.26), radius: 8, y: 3)
                                    .matchedGeometryEffect(id: "personal.mode.activePill", in: modeNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityValue(count > 0 ? "\(count) 项" : "")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .zoetGlassCard(radius: 22, shadow: false)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("personal.mode")
        }
    }

    var body: some View {
        let entries = self.entries
        return NavigationStack {
            VStack(spacing: 0) {
                modeSwitcher
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .background(ZoetTheme.background)

                Group {
                    switch mode {
                    case .clips:
                        if hasHiddenClips {
                            PrivacyFilteredClipsList(library: library, isHidden: isHidden)
                        } else {
                            ClipLibraryView(library: library, embedded: true)
                        }
                    case .moments:
                        if hasHiddenMoments {
                            PrivacyFilteredMomentsList(library: library, isHidden: isHidden)
                                .environment(\.editMode, $editMode)
                        } else {
                            MomentLibraryView(library: library, embedded: true)
                                .environment(\.editMode, $editMode)
                        }
                    case .favorites, .history:
                        videoList(entries: entries)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(ZoetTheme.background)
            .font(ZoetTheme.Typography.body)
            .navigationTitle(presentedAsSheet && mode == .history ? "观看历史" : "珍藏")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: mode) {
                if mode == .history { await library.refreshContinueWatching() }
                if !presentedAsSheet { await WorkspaceTaskMonitor.shared.refreshIfNeeded(library: library) }
            }
            .onAppear {
                if let requested = externalMode?.wrappedValue {
                    mode = requested
                    externalMode?.wrappedValue = nil
                }
            }
            .onChange(of: externalMode?.wrappedValue) { _, requested in
                guard let requested else { return }
                mode = requested
                externalMode?.wrappedValue = nil
            }
            .onChange(of: mode) { _, _ in editMode = .inactive }
            .toolbar {
                if !presentedAsSheet {
                    ToolbarItem(placement: .topBarLeading) {
                        WorkspaceTaskActivityPill(library: library) { tasksOpen = true }
                    }
                }
                if mode != .clips && (canEditCurrentMode || editMode.isEditing) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editMode.isEditing ? "完成" : "编辑") {
                            withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                        }
                    }
                }
                if presentedAsSheet {
                    ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                } else {
                    ToolbarItem(placement: .topBarTrailing) { WorkspaceSettingsButton { settingsOpen = true } }
                }
            }
        }
        .sheet(isPresented: $settingsOpen) { WorkspaceSettingsSheet(library: library) }
        .sheet(isPresented: $tasksOpen) { WorkspaceTaskRoot(library: library, onDismiss: { tasksOpen = false }) }
        .tint(ZoetTheme.accent)
    }

    private func videoList(entries: [ContinueWatchingItem]) -> some View {
        let isFavorites = mode == .favorites
        return List {
            if entries.isEmpty {
                ContentUnavailableView(
                    isFavorites ? "还没有收藏" : "还没有观看记录",
                    systemImage: isFavorites ? "heart" : "play.circle",
                    description: Text(isFavorites ? "播放时点亮爱心，或长按封面收藏。" : "电影和节目会在这里继续观看；家庭刷看不保存历史。")
                )
                .listRowBackground(Color.clear)
            }
            ForEach(entries) { entry in
                let position = library.resumePosition(entry.video)
                let identity = RecommendationMediaIdentity(entry.video)
                let thumbShape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                let ratio: Double? = {
                    guard !isFavorites, !entry.finished, position > 1, entry.video.duration > 0, entry.video.duration.isFinite else { return nil }
                    return min(1, max(0.03, position / entry.video.duration))
                }()
                Button {
                    ZoetHaptics.tap()
                    onPlay(entry.video)
                    if presentedAsSheet { dismiss() }
                } label: {
                    HStack(spacing: 13) {
                        VideoArtwork(video: cover(entry, isFavorites: isFavorites), contentMode: .fill, server: library.servers.first { $0.id == entry.video.sourceID })
                            .frame(width: typeSize.isAccessibilitySize ? 60 : 88, height: 64)
                            .background(ZoetTheme.elevated)
                            .overlay(alignment: .bottom) {
                                if let ratio {
                                    ZStack(alignment: .bottom) {
                                        LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                                            .frame(height: 16)
                                        GeometryReader { bar in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(Color.white.opacity(0.28))
                                                Capsule()
                                                    .fill(LinearGradient(colors: [ZoetTheme.mint, ZoetTheme.champagne], startPoint: .leading, endPoint: .trailing))
                                                    .frame(width: max(6, bar.size.width * ratio))
                                            }
                                        }
                                        .frame(height: 3)
                                        .padding(.horizontal, 6)
                                        .padding(.bottom, 5)
                                    }
                                }
                            }
                            .clipShape(thumbShape)
                            .overlay { thumbShape.strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.8) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(identity.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            if let episode = identity.episode { Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                            HStack(spacing: 6) {
                                Text(sourceName(entry.video))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ZoetTheme.muted)
                                if !isFavorites {
                                    Text("·").font(.caption2).foregroundStyle(.tertiary)
                                    Text(entry.finished ? "已看完" : position > 1 ? "看到 " + position.mediaTime : "下一集")
                                        .font(.caption2.weight(.medium).monospacedDigit())
                                        .foregroundStyle(ZoetTheme.accent)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill").font(.caption.weight(.bold)).foregroundStyle(ZoetTheme.accent)
                            .frame(width: 34, height: 34)
                            .background(ZoetTheme.accent.opacity(0.14), in: Circle())
                            .overlay { Circle().strokeBorder(ZoetTheme.accent.opacity(0.26), lineWidth: 0.7) }
                    }.padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("personal.video." + (entry.video.remoteID ?? entry.video.id))
                    .listRowBackground(ZoetTheme.panel)
                    .contextMenu {
                        if let series = entry.video.seriesID, let server = library.servers.first(where: { $0.id == entry.video.sourceID }) {
                            NavigationLink("查看节目与全部集数") { CatalogDetailView(library: library, server: server, initial: CatalogItem(Id: series, Name: entry.title, Type: "Series")) }
                        }
                        Button(isFavorites ? "取消收藏" : "删除播放记录", role: .destructive) { remove(entry, isFavorites: isFavorites) }
                    }
                    .swipeActions {
                        Button(isFavorites ? "取消收藏" : "移除记录", role: .destructive) { remove(entry, isFavorites: isFavorites) }
                    }
            }.onDelete { indices in indices.compactMap { entries.indices.contains($0) ? entries[$0] : nil }.forEach { remove($0, isFavorites: isFavorites) } }
        }
        .listSectionSpacing(10)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.editMode, $editMode)
        .scrollContentBackground(.hidden)
        .background(ZoetTheme.background)
        .refreshable { await library.refreshContinueWatching(refresh: true) }
    }

    private func remove(_ entry: ContinueWatchingItem, isFavorites: Bool) {
        if isFavorites { library.toggleFavorite(entry.video) } else { library.removeContinueWatching(entry) }
    }

    private func cover(_ entry: ContinueWatchingItem, isFavorites: Bool) -> Video {
        var video = entry.video
        if !isFavorites, let series = video.seriesID, let server = library.servers.first(where: { $0.id == video.sourceID }) {
            video.artwork = ServerURL.endpoint(server.address, "Items/\(series)/Images/Primary", query: ["maxWidth": "320"])
        }
        return video
    }

    private func sourceName(_ video: Video) -> String {
        video.streamLinkID != nil ? "链接播放" : library.servers.first { $0.id == video.sourceID }?.name ?? "离线演示"
    }
}

private struct PrivacyFilteredClipsList: View {
    var library: LibraryStore
    var isHidden: (MediaMoment) -> Bool
    var store = ClipStore.shared
    @State private var playing: ClipPlaybackSelection?

    var body: some View {
        let visibleClips = store.snapshot.clips.filter { !isHidden($0.moment) }
        List {
            Section {
                Label("已隐藏私密来源的精彩片段，可在「媒体来源」中解锁查看。", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if visibleClips.isEmpty {
                ContentUnavailableView("暂无公开片段", systemImage: "scissors", description: Text("解锁私密来源后可查看对应片段。"))
                    .listRowBackground(Color.clear)
            } else {
                Section("全部片段") {
                    ForEach(visibleClips) { clip in
                        Button { playing = ClipPlaybackSelection(clips: [clip]) } label: {
                            ClipRow(clip: clip, library: library)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("clips.item." + clip.id.uuidString)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ZoetTheme.background)
        .listSectionSpacing(12)
        .contentMargins(.top, 8, for: .scrollContent)
        .fullScreenCover(item: $playing) { ClipPlaybackView(library: library, store: store, selection: $0) }
    }
}

private struct PrivacyFilteredMomentsList: View {
    var library: LibraryStore
    var isHidden: (MediaMoment) -> Bool
    var store = MomentStore.shared
    @State private var playing: MomentPlayback?
    @State private var error: String?

    var body: some View {
        let visibleMoments = store.moments.filter { !isHidden($0) }
        List {
            Section {
                Label("已隐藏私密来源的时刻书签，可在「媒体来源」中解锁查看。", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if visibleMoments.isEmpty {
                ContentUnavailableView("暂无公开时刻", systemImage: "bookmark", description: Text("解锁私密来源后可查看对应时刻。"))
                    .listRowBackground(Color.clear)
            } else {
                ForEach(visibleMoments) { moment in
                    Button {
                        do { playing = MomentPlayback(video: try MomentResolver.resolve(moment, library: library), moment: moment) }
                        catch { self.error = error.localizedDescription }
                    } label: {
                        HStack(spacing: 14) {
                            VStack(spacing: 5) {
                                Image(systemName: "bookmark.fill").font(.title3)
                                Text(moment.position.mediaTime).font(.caption).monospacedDigit()
                            }
                            .foregroundStyle(ZoetTheme.accent)
                            .frame(width: 70, height: 64)
                            .background(ZoetTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(moment.name).font(.headline).lineLimit(2)
                                Text(moment.video.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "play.fill").foregroundStyle(ZoetTheme.accent)
                        }
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("moments.item." + moment.id.uuidString)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ZoetTheme.background)
        .listSectionSpacing(12)
        .contentMargins(.top, 8, for: .scrollContent)
        .fullScreenCover(item: $playing) { selection in
            PlayerView(library: library, queue: PlaybackQueue(videos: [selection.video], mode: .sequential), scopeName: "时刻收藏",
                       initialTracks: TrackSelection(mediaSourceID: selection.moment.reference.mediaSourceID), initialResumeAt: selection.moment.position,
                       initialMoment: selection.moment, momentStore: store, returnLabel: "返回时刻收藏")
        }
        .alert("无法打开时刻", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }
}
