import SwiftUI

struct OfflineWorkspaceRoot: View {
    let library: LibraryStore
    @AppStorage("downloadLimitGB") private var downloadLimitGB = 20
    @State private var downloads = DownloadStore.shared
    @State private var monitor = WorkspaceTaskMonitor.shared
    @State private var trips = OfflineTripStore.shared
    @State private var creatingTrip = false
    @State private var settingsOpen = false
    @State private var selection: PlaySelection?
    @State private var message: String?

    private let groups = ["已下载", "进行中", "需处理"]
    private func group(_ entry: OfflineDownload) -> String {
        entry.state == "已完成" ? "已下载" : WorkspaceTaskMonitor.isActiveDownload(entry) ? "进行中" : "需处理"
    }

    var body: some View {
        let grouped = Dictionary(grouping: downloads.entries, by: group)
        let activeCount = monitor.activeCount
        let attentionCount = monitor.attentionCount
        let readyCount = (grouped["已下载"] ?? []).count
        let budgetBytes = max(Int64(1), Int64(downloadLimitGB)) * 1_000_000_000
        let usageRatio = min(1.0, max(0.0, Double(downloads.allocatedBytes) / Double(budgetBytes)))
        let jellyfinServers = library.servers.filter { $0.kind == .jellyfin }

        NavigationStack {
            List {
                if activeCount + attentionCount > 0 {
                    Section {
                        NavigationLink {
                            WorkspaceTaskRoot(library: library, embedded: true)
                        } label: {
                            let hasAttention = attentionCount > 0
                            let tint = hasAttention ? ZoetTheme.warning : ZoetTheme.accent
                            HStack(spacing: 12) {
                                ZoetSettingsIcon(hasAttention ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath", tint: tint)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("后台任务 · 进行中 \(activeCount) · 需处理 \(attentionCount)")
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                    Text("查看下载、旋转与服务器文件整理队列")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 4)
                        }
                        .listRowBackground(ZoetTheme.panel)
                        .accessibilityIdentifier("workspace.tasks.banner")
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("airplane.departure", tint: ZoetTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("随身离线舱")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(readyCount > 0 ? "已就绪 \(readyCount) 部离线影片，断网即看" : "按行程时长打包影片，离线安心看")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Text("\(readyCount) 部")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(ZoetTheme.accent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(ZoetTheme.accent.opacity(0.14), in: Capsule())
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            HStack(alignment: .firstTextBaseline) {
                                Label("设备存储", systemImage: "internaldrive")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                HStack(spacing: 4) {
                                    Text(downloads.allocatedBytes <= 0 ? "0 MB" : ByteCountFormatter.string(fromByteCount: downloads.allocatedBytes, countStyle: .file))
                                        .font(ZoetTheme.Typography.technical.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .accessibilityIdentifier("downloads.storage")
                                    Text("/ \(downloadLimitGB) GB")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            GeometryReader { bar in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(ZoetTheme.elevated)
                                    Capsule()
                                        .fill(
                                            usageRatio > 0.85
                                            ? LinearGradient(colors: [ZoetTheme.warning, .orange], startPoint: .leading, endPoint: .trailing)
                                            : LinearGradient(colors: [ZoetTheme.mint, ZoetTheme.champagne], startPoint: .leading, endPoint: .trailing)
                                        )
                                        .frame(width: downloads.allocatedBytes > 0 ? max(10, bar.size.width * usageRatio) : 0)
                                }
                            }
                            .frame(height: 6)
                        }

                        Button {
                            ZoetHaptics.tap()
                            creatingTrip = true
                        } label: {
                            Label("创建旅途行程包", systemImage: "suitcase.rolling.fill")
                                .font(.subheadline.weight(.bold))
                                .lineLimit(1)
                                .foregroundStyle(ZoetTheme.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .zoetCinemaGlassPill(prominent: true)
                        }
                        .zoetPressable(scale: 0.97)
                        .accessibilityIdentifier("trip.create")
                    }
                    .padding(16)
                    .background {
                        LinearGradient(
                            colors: [ZoetTheme.accent.opacity(0.12), ZoetTheme.champagne.opacity(0.06), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(.rect(cornerRadius: 22, style: .continuous))
                    }
                    .zoetGlassCard(radius: 22)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                if !trips.trips.isEmpty {
                    Section {
                        ForEach(trips.trips.sorted { $0.createdAt > $1.createdAt }) { trip in
                            NavigationLink { OfflineTripDetail(library: library, tripID: trip.id) } label: {
                                HStack(spacing: 12) {
                                    VStack(spacing: 3) {
                                        Image(systemName: "suitcase.rolling.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(ZoetTheme.champagne)
                                        Text(trip.targetSeconds.mediaTime)
                                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                                            .foregroundStyle(ZoetTheme.champagne)
                                    }
                                    .frame(width: 56, height: 50)
                                    .background(ZoetTheme.champagne.opacity(0.13), in: .rect(cornerRadius: 12, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(ZoetTheme.champagne.opacity(0.32), lineWidth: 0.8)
                                    }
                                    Rectangle()
                                        .fill(ZoetTheme.outline.opacity(0.45))
                                        .frame(width: 1, height: 34)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(trip.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text("旅途片单 · \(trip.videoIDs.count) 部影片 · 出发前可检核")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.vertical, 5)
                            }
                            .listRowBackground(ZoetTheme.panel)
                            .accessibilityIdentifier("trip.open." + trip.id.uuidString)
                        }
                    } header: { Text("随身行程包") } footer: { Text("按时间和容量准备片库，出发前确认离线可用。") }
                }

                if let message { Text(message).foregroundStyle(ZoetTheme.warning) }
                if let error = downloads.storageError ?? trips.message { Text(error).foregroundStyle(ZoetTheme.warning) }

                if downloads.entries.isEmpty {
                    ContentUnavailableView("还没有离线影片", systemImage: "arrow.down.circle", description: Text("创建行程包，或在片库中批量下载影片，断网也能随时观看。"))
                        .listRowBackground(Color.clear)
                }

                ForEach(groups, id: \.self) { title in
                    let entries = grouped[title] ?? []
                    if !entries.isEmpty {
                        Section(title) {
                            ForEach(entries) { entry in
                                OfflineDownloadRow(entry: entry, library: library, downloads: downloads, onPlay: { selection = $0 }, onError: { message = $0 })
                            }
                        }
                    }
                }

                Section("存储与服务器维护") {
                    CleanupShortcut(library: library)
                        .listRowBackground(ZoetTheme.panel)
                    NavigationLink {
                        WorkspaceTaskRoot(library: library, embedded: true)
                    } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("checklist", tint: .cyan)
                            Text("后台任务与队列记录").foregroundStyle(.primary)
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("workspace.allTasks")
                    ForEach(jellyfinServers) { server in
                        NavigationLink { FileActionHistoryView(library: library, server: server) } label: {
                            HStack(spacing: 12) {
                                ZoetSettingsIcon("folder.badge.gearshape", tint: .indigo)
                                Text("文件整理").foregroundStyle(.primary)
                                Spacer()
                                Text(server.name).font(.subheadline).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(ZoetTheme.panel)
                        .accessibilityIdentifier("workspace.files." + server.id.uuidString)
                        NavigationLink { RotationQueueView(library: library, server: server) } label: {
                            HStack(spacing: 12) {
                                ZoetSettingsIcon("rotate.right", tint: .orange)
                                Text("旋转队列").foregroundStyle(.primary)
                                Spacer()
                                Text(server.name).font(.subheadline).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(ZoetTheme.panel)
                        .accessibilityIdentifier("workspace.rotations." + server.id.uuidString)
                    }
                }

                Section {
                    DisclosureGroup("离线播放说明") {
                        Text("支持 MP4 / MOV / M4V / MKV 原文件，MKV 使用兼容播放。下载完成后可在行程包中进行出画面与资料检查；实际编码仍需设备支持。强制退出可能中断后台任务，重新打开可重试。")
                            .font(.footnote).foregroundStyle(ZoetTheme.muted)
                    }
                }.listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .background(ZoetTheme.background)
            .listSectionSpacing(12)
            .contentMargins(.top, 8, for: .scrollContent)
            .font(ZoetTheme.Typography.body)
            .navigationTitle("随身")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        WorkspaceTaskRoot(library: library, embedded: true)
                    } label: {
                        Label("后台任务", systemImage: "checklist")
                    }
                    .accessibilityIdentifier("workspace.tasks.open")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    WorkspaceSettingsButton { settingsOpen = true }
                }
            }
            .refreshable {
                await downloads.reconcile()
                await monitor.feed.refresh(library: library)
            }
            .task {
                await downloads.reconcile()
                await monitor.refreshIfNeeded(library: library)
            }
            .sheet(isPresented: $creatingTrip) { OfflineTripComposer(library: library) }
            .sheet(isPresented: $settingsOpen) { WorkspaceSettingsSheet(library: library) }
            .fullScreenCover(item: $selection) { item in
                PlayerView(library: library, queue: item.queue, scopeName: item.scopeName, cinematic: true)
            }
        }
    }
}

struct DownloadsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var library: LibraryStore
    @State private var downloads = DownloadStore.shared
    @State private var selection: PlaySelection?
    @State private var trips = OfflineTripStore.shared
    @State private var creatingTrip = false
    @State private var message: String?
    private let groups = ["已下载", "进行中", "需处理"]
    private func group(_ entry: OfflineDownload) -> String {
        entry.state == "已完成" ? "已下载" : ["准备资料", "等待下载", "下载中", "校验中"].contains(entry.state) ? "进行中" : "需处理"
    }
    var body: some View {
        let grouped = Dictionary(grouping: downloads.entries, by: group)
        List {
            Section {
                Button { creatingTrip = true } label: {
                    Label("创建行程包", systemImage: "suitcase.rolling")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }.accessibilityIdentifier("trip.create")
                ForEach(trips.trips.sorted { $0.createdAt > $1.createdAt }) { trip in
                    NavigationLink { OfflineTripDetail(library: library, tripID: trip.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(trip.name).font(.headline)
                            Text("\(trip.videoIDs.count) 个视频 · \(trip.targetSeconds.mediaTime) 行程").font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical, 4)
                    }.accessibilityIdentifier("trip.open." + trip.id.uuidString)
                }
            } header: { Text("随身片库") } footer: { Text("按时间和容量准备片库，出发前确认离线可用。") }
            if let message { Text(message).foregroundStyle(ZoetTheme.warning) }
            if let error = downloads.storageError ?? trips.message { Text(error).foregroundStyle(ZoetTheme.warning) }
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Label("设备存储", systemImage: "internaldrive").font(ZoetTheme.Typography.secondary)
                    Spacer()
                    Text(downloads.allocatedBytes <= 0 ? "0 MB" : ByteCountFormatter.string(fromByteCount: downloads.allocatedBytes, countStyle: .file))
                        .font(ZoetTheme.Typography.technical).foregroundStyle(ZoetTheme.muted).accessibilityIdentifier("downloads.storage")
                }
            }.listRowBackground(Color.clear)
            if downloads.entries.isEmpty {
                ContentUnavailableView("还没有离线影片", systemImage: "arrow.down.circle", description: Text("创建行程包，或打开电影、单集详情下载原文件。"))
                    .listRowBackground(Color.clear)
            }
            ForEach(groups, id: \.self) { title in
                let entries = grouped[title] ?? []
                if !entries.isEmpty {
                    Section(title) {
                        ForEach(entries) { entry in
                            OfflineDownloadRow(entry: entry, library: library, downloads: downloads, onPlay: { selection = $0 }, onError: { message = $0 })
                        }
                    }
                }
            }
            Section {
                DisclosureGroup("离线播放说明") { Text("支持 MP4 / MOV / M4V / MKV 原文件，MKV 使用兼容播放。下载完成后可在行程包中进行出画面与资料检查；实际编码仍需设备支持。强制退出可能中断后台任务，重新打开可重试。")
                    .font(.footnote).foregroundStyle(ZoetTheme.muted) }
            }.listRowBackground(Color.clear)
        }.scrollContentBackground(.hidden).background(ZoetTheme.background)
            .listSectionSpacing(12).font(ZoetTheme.Typography.body).navigationTitle("随身片库").navigationBarTitleDisplayMode(.inline).task { await downloads.reconcile() }
            .sheet(isPresented: $creatingTrip) { OfflineTripComposer(library: library) }
            .fullScreenCover(item: $selection) { item in
                PlayerView(library: library, queue: item.queue, scopeName: item.scopeName, cinematic: true)
            }
    }
}

private struct OfflineDownloadRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: OfflineDownload
    let library: LibraryStore
    let downloads: DownloadStore
    let onPlay: (PlaySelection) -> Void
    let onError: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            OfflineDownloadArtwork(entry: entry)
                .frame(width: typeSize.isAccessibilitySize ? 44 : 60, height: typeSize.isAccessibilitySize ? 64 : 84).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.video.title).font(ZoetTheme.Typography.itemTitle)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3).truncationMode(.middle)
                    .textSelection(.enabled)
                HStack {
                    Text(entry.state).font(.caption).foregroundStyle(ZoetTheme.accent)
                        .accessibilityIdentifier("download.state." + (entry.video.remoteID ?? entry.id))
                    Spacer()
                    if entry.state == "下载中" { Text(entry.progress, format: .percent.precision(.fractionLength(0))).font(.caption) }
                }
                let facts = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 6))
                facts {
                    if let bytes = entry.expectedBytes { Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) }
                    if entry.video.duration > 0 { Text(entry.video.duration.mediaTime) }
                }.font(ZoetTheme.Typography.caption).foregroundStyle(ZoetTheme.muted)
                if entry.state == "下载中" { ProgressView(value: entry.progress) }
                if ["等待下载", "下载中"].contains(entry.state) {
                    Button(entry.state == "等待下载" ? "暂停排队" : "暂停下载") { Task { await downloads.pause(entry.id) } }
                        .frame(minHeight: 44).accessibilityIdentifier("download.pause." + (entry.video.remoteID ?? entry.id))
                }
                if ["已暂停", "下载失败", "已中断", "文件已移除"].contains(entry.state) {
                    Button(entry.state == "已暂停" ? "继续下载" : "重试下载") { Task { await downloads.resume(entry.id, library: library) } }
                        .frame(minHeight: 44).accessibilityIdentifier("download.resume." + (entry.video.remoteID ?? entry.id))
                }
                if let message = entry.message { Text(message).font(.caption).foregroundStyle(ZoetTheme.warning) }
                if let url = downloads.localURL(videoID: entry.id) {
                    Button {
                        _ = url
                        do { onPlay(PlaySelection(queue: PlaybackQueue(videos: [try downloads.offlineVideo(entry.id)], mode: .sequential), scopeName: "离线播放")) }
                        catch { onError(error.localizedDescription) }
                    } label: { Label("离线播放", systemImage: "play.fill") }
                        .frame(minHeight: 44).accessibilityIdentifier("offline.play." + (entry.video.remoteID ?? entry.id))
                }
            }
        }.padding(.vertical, 4).font(ZoetTheme.Typography.secondary).buttonStyle(.borderless).listRowBackground(ZoetTheme.panel)
            .swipeActions {
                Button(["等待下载", "下载中"].contains(entry.state) ? "取消下载" : "删除", role: .destructive) { downloads.remove(entry.id) }
            }
    }
}

private struct OfflineDownloadArtwork: View {
    let entry: OfflineDownload
    var width: CGFloat = 84
    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale
    var body: some View {
        ZStack {
            ZoetTheme.background
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: "film").foregroundStyle(.secondary) }
        }.task(id: entry.filename + (entry.coverRevision?.uuidString ?? "")) {
            image = nil
            guard let data = await entry.coverData() else { return }
            let decoded = try? await ArtworkCache.shared.image(data: data, pixels: Int(width * displayScale))
            guard !Task.isCancelled else { return }
            image = decoded
        }
    }
}

// This child alone observes download progress. Only open a verified local copy,
// even when the originating source happens to be online again.
struct WatchOfflineShelf: View {
    let open: () -> Void
    let play: (Video) -> Void
    @State private var message: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let items = DownloadStore.shared.entries.lazy.filter { $0.state == "已完成" }.prefix(6)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                WorkspaceHeading(title: "离线播放", actionTitle: "全部下载", action: open)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(Array(items)) { item in
                            Button {
                                do {
                                    let video = try DownloadStore.shared.offlineVideo(item.id)
                                    message = nil
                                    play(video)
                                } catch { message = error.localizedDescription }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    OfflineDownloadArtwork(entry: item, width: 180)
                                        .frame(height: 108).frame(maxWidth: .infinity)
                                        .background(ZoetTheme.panel)
                                        .clipShape(.rect(cornerRadius: 14))
                                    Label(item.video.title, systemImage: "arrow.down.circle.fill")
                                        .font(.subheadline.weight(.medium)).lineLimit(2)
                                }.frame(width: typeSize.isAccessibilitySize ? 248 : 180, alignment: .leading)
                            }.buttonStyle(.plain).accessibilityIdentifier("watch.offline." + item.id)
                        }
                    }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}
