import SwiftUI

struct MediaSelectionBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let selection: RotationInlineSelection
    let loaded: [Video]
    let server: MediaServer?
    let confirmRotation: () -> Void
    let files: (FileOperation) -> Void
    var onPair: ((DualAnglePair) -> Void)? = nil

    @State private var reviewing = false
    @State private var fitsSingleRow = false
    @State private var downloading = false
    @State private var downloadStatus: String?

    private var isJellyfin: Bool { server?.kind == .jellyfin }
    private var canDownload: Bool {
        server?.kind.isCatalogSource == true && !selection.selected.isEmpty
    }
    private var showFiles: Bool {
        isJellyfin &&
            (selection.selected.videos.contains { $0.mediaType == "Video" } || loaded.contains { $0.mediaType == "Video" })
    }
    private var hasSecondaryActions: Bool {
        isJellyfin || canDownload
    }

    var body: some View {
        let minimumRowWidth: CGFloat = showFiles ? (pair == nil ? 680 : 800) : (isJellyfin ? 580 : 480)
        VStack(spacing: 4) {
            let layout = fitsSingleRow && typeSize < .xxLarge
                ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 2))
            if typeSize.isAccessibilitySize {
                HStack {
                    reviewButton
                    Spacer(minLength: 6)
                    Menu {
                        selectAllButton
                        if isJellyfin { directionPicker }
                        if showFiles { fileButtons }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel("批量整理操作")
                }
                pairButton
                if canDownload { downloadButton }
                if isJellyfin { submitButton }
            } else {
                layout {
                    selectionSummary
                    if hasSecondaryActions { actions }
                }
            }
            if let downloadStatus {
                Text(downloadStatus).font(.caption).foregroundStyle(.secondary)
            } else if !isJellyfin && selection.selected.count == 1 && onPair != nil && server?.kind != .smb {
                Text("再勾选 1 个视频即可开启左右双视角同步播放").font(.caption).foregroundStyle(.secondary)
            } else if isJellyfin && selection.selected.count > MediaBatchSelection.fileLimit {
                Text("移动和删除每批最多 500 个，请点已选清单调整。").font(.caption).foregroundStyle(.secondary)
            } else if showFiles && !selection.selected.isEmpty && !selection.selected.supportsFiles {
                Text("仅家庭视频支持移动和删除。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous))
        .background(ZoetTheme.elevated.opacity(0.62), in: .rect(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(ZoetTheme.glassBorder, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .padding(.horizontal, 12).padding(.bottom, 6)
        .onGeometryChange(for: Bool.self) { $0.size.width >= minimumRowWidth } action: { fitsSingleRow = $0 }
        .onChange(of: selection.selected.count) { _, _ in
            if !downloading { downloadStatus = nil }
        }
        .sheet(isPresented: $reviewing) {
            MediaSelectionReview(selection: selection, server: server)
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
    }

    private var selectionSummary: some View {
        adaptiveRow {
            reviewButton
            pairButton
            selectAllButton
        }
    }

    private var pair: DualAnglePair? {
        guard onPair != nil else { return nil }
        return DualAnglePair(selection.selected.videos, server: server)
    }

    @ViewBuilder private var pairButton: some View {
        if let pair, let onPair {
            Button {
                ZoetHaptics.tap()
                onPair(pair)
            } label: {
                Label("双视角", systemImage: "rectangle.split.2x1")
                    .font(.subheadline.weight(.bold)).fixedSize()
                    .foregroundStyle(ZoetTheme.champagne)
                    .padding(.horizontal, 14).frame(minHeight: 38)
                    .background(
                        LinearGradient(
                            colors: [ZoetTheme.champagne.opacity(0.26), ZoetTheme.accent.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(ZoetTheme.champagne.opacity(0.55), lineWidth: 0.9))
                    .frame(minHeight: 44)
            }
            .zoetPressable(scale: 0.96)
            .accessibilityHint("按选择顺序左右同步播放")
            .accessibilityIdentifier("angles.play")
        }
    }

    private var downloadButton: some View {
        Button(action: enqueueDownloads) {
            Label(downloading ? "加入中…" : "离线下载", systemImage: "arrow.down.circle")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .disabled(downloading || !selection.selected.videos.contains { $0.remoteID != nil })
        .accessibilityIdentifier("selection.download")
    }

    private func enqueueDownloads() {
        guard let server, server.kind.isCatalogSource, !downloading else { return }
        let remoteIDs = selection.selected.videos.compactMap(\.remoteID)
        guard !remoteIDs.isEmpty else {
            downloadStatus = "所选视频不支持离线下载。"
            return
        }
        downloading = true
        downloadStatus = "正在加入随身下载队列…"
        Task {
            var added = 0
            var failed = 0
            for remoteID in remoteIDs {
                do {
                    let detail = try await MediaClient.shared.catalogDetail(server: server, id: remoteID)
                    _ = try await DownloadStore.shared.enqueue(item: detail, server: server, sourceID: detail.MediaSources?.first?.Id)
                    added += 1
                } catch {
                    failed += 1
                }
            }
            downloading = false
            if failed == 0 {
                downloadStatus = "已将 \(added) 个视频加入随身下载队列。"
            } else if added > 0 {
                downloadStatus = "已加入 \(added) 个下载，\(failed) 个未能读取资料。"
            } else {
                downloadStatus = "未能加入下载队列，请检查网络连接。"
            }
        }
    }

    private var reviewButton: some View {
        Button { reviewing = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                Text("已选 \(selection.selected.count) 个").monospacedDigit()
                Image(systemName: "chevron.up").font(.caption.bold())
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .font(.subheadline.bold()).frame(minHeight: 44)
        }
        .disabled(selection.selected.isEmpty)
        .accessibilityHint("查看清单并移除不需要的视频")
        .accessibilityIdentifier("rotation.inline.review")
    }

    private var selectAllButton: some View {
        Button("全选已加载") { selection.selectLoaded(loaded) }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 44).disabled(loaded.isEmpty)
            .accessibilityLabel("全选已加载的 \(loaded.count) 个视频")
            .accessibilityIdentifier("rotation.inline.selectAll")
    }

    private var directionPicker: some View {
        Picker("旋转方向", selection: Binding(get: { selection.turns }, set: { selection.turns = $0 })) {
            Label("顺时针 90°", systemImage: "rotate.right").tag(1)
            Label("旋转 180°", systemImage: "arrow.triangle.2.circlepath").tag(2)
            Label("逆时针 90°", systemImage: "rotate.left").tag(3)
        }
    }

    private var fileButtons: some View {
        Group {
            Button { files(.move) } label: { Label("移动", systemImage: "folder").frame(minWidth: 44, minHeight: 44) }
                .accessibilityIdentifier("files.move")
            Button(role: .destructive) { files(.trash) } label: {
                Label("删除", systemImage: "trash").frame(minWidth: 44, minHeight: 44)
            }.accessibilityIdentifier("files.trash")
        }
        .disabled(!selection.selected.supportsFiles)
    }

    private var angle: String {
        selection.turns == 3 ? "逆时针 90°" : selection.turns == 2 ? "旋转 180°" : "顺时针 90°"
    }

    private var submitButton: some View {
        Button(selection.submitting ? "提交中" : typeSize.isAccessibilitySize ? "\(angle) 并保存" : "旋转并保存") {
            ZoetHaptics.tap()
            confirmRotation()
        }
        .font(.subheadline.weight(.semibold)).buttonStyle(.borderedProminent)
        .foregroundStyle(ZoetTheme.onAccent).fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        .frame(minHeight: 44).disabled(selection.selected.isEmpty || server == nil)
        .accessibilityIdentifier("rotation.batch.submit")
    }

    private var actions: some View {
        adaptiveRow {
            if canDownload { downloadButton }
            if isJellyfin {
                Menu {
                    directionPicker
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: selection.turns == 3 ? "rotate.left" : "rotate.right")
                        Text(selection.turns == 2 ? "180°" : "90°").monospacedDigit()
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .fontWeight(.semibold).fixedSize().frame(minHeight: 44)
                }
                .accessibilityLabel("旋转方向")
                .accessibilityValue(angle)
                .accessibilityIdentifier("rotation.inline.direction")
                submitButton
                if showFiles { fileButtons.labelStyle(.iconOnly) }
            }
        }
    }

    private func adaptiveRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12, content: content)
            VStack(spacing: 2, content: content)
        }.frame(maxWidth: .infinity)
    }
}

private struct MediaSelectionReview: View {
    @Environment(\.dismiss) private var dismiss
    let selection: RotationInlineSelection
    let server: MediaServer?

    var body: some View {
        let batch = selection.selected
        NavigationStack {
            List {
                Section {
                    ForEach(batch.videos) { video in
                        HStack(spacing: 12) {
                            VideoArtwork(video: video, server: server)
                                .frame(width: 76, height: 54).clipShape(.rect(cornerRadius: 9)).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(video.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                                Text(MediaFileSize.label(video.fileSize)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Button {
                                selection.toggle(video)
                                if selection.selected.isEmpty { dismiss() }
                            } label: {
                                Image(systemName: "minus.circle").frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("移出清单，" + video.title)
                            .accessibilityIdentifier("selection.remove." + (video.remoteID ?? video.id))
                        }
                    }
                } header: {
                    if let size = batch.totalSize { Text("合计 " + MediaFileSize.label(size)) }
                } footer: {
                    Text("清单包含被当前筛选隐藏的视频。移出清单不会删除文件。")
                }
            }
            .navigationTitle("已选 \(batch.count) 个视频")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("清空") { selection.clear(); dismiss() }.accessibilityIdentifier("selection.clear")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("selection.done")
                }
            }
        }
    }
}
