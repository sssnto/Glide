import SwiftUI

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
            if let message { Text(message).foregroundStyle(GlideTheme.warning) }
            if let error = downloads.storageError ?? trips.message { Text(error).foregroundStyle(GlideTheme.warning) }
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Label("设备存储", systemImage: "internaldrive").font(GlideTheme.Typography.secondary)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: downloads.allocatedBytes, countStyle: .file))
                        .font(GlideTheme.Typography.technical).foregroundStyle(GlideTheme.muted).accessibilityIdentifier("downloads.storage")
                }
            }.listRowBackground(Color.clear)
            if downloads.entries.isEmpty {
                ContentUnavailableView("还没有离线影片", systemImage: "arrow.down.circle", description: Text("创建行程包，或打开电影、单集详情下载原文件。"))
                    .listRowBackground(Color.clear)
            }
            ForEach(groups, id: \.self) { title in
                let entries = grouped[title] ?? []
                if !entries.isEmpty {
                    Section(title) { ForEach(entries) { entry in downloadRow(entry) } }
                }
            }
            Section {
                DisclosureGroup("离线播放说明") { Text("支持 MP4 / MOV / M4V / MKV 原文件，MKV 使用兼容播放。下载完成后可在行程包中进行出画面与资料检查；实际编码仍需设备支持。强制退出可能中断后台任务，重新打开可重试。")
                    .font(.footnote).foregroundStyle(GlideTheme.muted) }
            }.listRowBackground(Color.clear)
        }.scrollContentBackground(.hidden).background(GlideTheme.background)
            .listSectionSpacing(12).font(GlideTheme.Typography.body).navigationTitle("随身片库").navigationBarTitleDisplayMode(.inline).task { await downloads.reconcile() }
            .sheet(isPresented: $creatingTrip) { OfflineTripComposer(library: library) }
            .fullScreenCover(item: $selection) { item in
                PlayerView(library: library, queue: item.queue, scopeName: item.scopeName, cinematic: true)
            }
    }
    private func downloadRow(_ entry: OfflineDownload) -> some View {
        HStack(alignment: .top, spacing: 12) {
            OfflineDownloadArtwork(entry: entry)
                .frame(width: typeSize.isAccessibilitySize ? 44 : 60, height: typeSize.isAccessibilitySize ? 64 : 84).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.video.title).font(GlideTheme.Typography.itemTitle)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3).truncationMode(.middle)
                    .textSelection(.enabled)
                HStack {
                    Text(entry.state).font(.caption).foregroundStyle(GlideTheme.accent)
                        .accessibilityIdentifier("download.state." + (entry.video.remoteID ?? entry.id))
                    Spacer()
                    if entry.state == "下载中" { Text(entry.progress, format: .percent.precision(.fractionLength(0))).font(.caption) }
                }
                let facts = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(spacing: 6))
                facts {
                    if let bytes = entry.expectedBytes { Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) }
                    if entry.video.duration > 0 { Text(entry.video.duration.mediaTime) }
                }.font(GlideTheme.Typography.caption).foregroundStyle(GlideTheme.muted)
                if entry.state == "下载中" { ProgressView(value: entry.progress) }
                if ["等待下载", "下载中"].contains(entry.state) {
                    Button(entry.state == "等待下载" ? "暂停排队" : "暂停下载") { Task { await downloads.pause(entry.id) } }
                        .frame(minHeight: 44).accessibilityIdentifier("download.pause." + (entry.video.remoteID ?? entry.id))
                }
                if ["已暂停", "下载失败", "已中断", "文件已移除"].contains(entry.state) {
                    Button(entry.state == "已暂停" ? "继续下载" : "重试下载") { Task { await downloads.resume(entry.id, library: library) } }
                        .frame(minHeight: 44).accessibilityIdentifier("download.resume." + (entry.video.remoteID ?? entry.id))
                }
                if let message = entry.message { Text(message).font(.caption).foregroundStyle(GlideTheme.warning) }
                if let url = downloads.localURL(videoID: entry.id) {
                    Button {
                        _ = url
                        do { selection = PlaySelection(queue: PlaybackQueue(videos: [try downloads.offlineVideo(entry.id)], mode: .sequential), scopeName: "离线播放") }
                        catch { message = error.localizedDescription }
                    } label: { Label("离线播放", systemImage: "play.fill") }
                        .frame(minHeight: 44).accessibilityIdentifier("offline.play." + (entry.video.remoteID ?? entry.id))
                }
            }
        }.padding(.vertical, 4).font(GlideTheme.Typography.secondary).buttonStyle(.borderless).listRowBackground(GlideTheme.panel)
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
            GlideTheme.background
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
                                        .background(GlideTheme.panel)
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
