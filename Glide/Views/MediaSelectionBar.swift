import SwiftUI

struct MediaSelectionBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let selection: RotationInlineSelection
    let loaded: [Video]
    let server: MediaServer?
    let confirmRotation: () -> Void
    let files: (FileOperation) -> Void

    @State private var reviewing = false

    private var showFiles: Bool {
        server?.kind == .jellyfin &&
            (selection.selected.videos.contains { $0.mediaType == "Video" } || loaded.contains { $0.mediaType == "Video" })
    }

    var body: some View {
        VStack(spacing: 4) {
            adaptiveRow {
                Button { reviewing = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("已选 \(selection.selected.count) 个").monospacedDigit()
                        Image(systemName: "chevron.up").font(.caption.bold())
                    }.font(.subheadline.bold()).frame(minHeight: 44)
                }
                .disabled(selection.selected.isEmpty)
                .accessibilityHint("查看清单并移除不需要的视频")
                .accessibilityIdentifier("rotation.inline.review")
                Spacer(minLength: 8)
                Button("全选已加载") { selection.selectLoaded(loaded) }
                    .frame(minHeight: 44).disabled(loaded.isEmpty)
                    .accessibilityLabel("全选已加载的 \(loaded.count) 个视频")
                    .accessibilityIdentifier("rotation.inline.selectAll")
                Button("取消") { selection.end() }.frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("rotation.inline.cancelBottom")
            }
            adaptiveRow {
                Menu {
                    Picker("旋转方向", selection: Binding(get: { selection.turns }, set: { selection.turns = $0 })) {
                        Label("顺时针 90°", systemImage: "rotate.right").tag(1)
                        Label("旋转 180°", systemImage: "arrow.triangle.2.circlepath").tag(2)
                        Label("逆时针 90°", systemImage: "rotate.left").tag(3)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: selection.turns == 3 ? "rotate.left" : "rotate.right")
                        Text(selection.turns == 2 ? "180°" : "90°").monospacedDigit()
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .fontWeight(.semibold).fixedSize().frame(minHeight: 44)
                }
                .accessibilityLabel("旋转方向")
                .accessibilityValue(selection.turns == 3 ? "逆时针 90°" : selection.turns == 2 ? "旋转 180°" : "顺时针 90°")
                .accessibilityIdentifier("rotation.inline.direction")
                Button(selection.submitting ? "提交中" : "旋转并保存", action: confirmRotation)
                    .font(.subheadline.weight(.semibold)).buttonStyle(.borderedProminent).fixedSize()
                    .frame(minHeight: 44).disabled(selection.selected.isEmpty || server == nil)
                    .accessibilityIdentifier("rotation.batch.submit")
                if showFiles {
                    Spacer(minLength: 4)
                    Group {
                        Button { files(.move) } label: { Label("移动", systemImage: "folder").frame(minWidth: 44, minHeight: 44) }
                            .accessibilityIdentifier("files.move")
                        Button(role: .destructive) { files(.trash) } label: {
                            Label("删除", systemImage: "trash").frame(minWidth: 44, minHeight: 44)
                        }.accessibilityIdentifier("files.trash")
                    }
                    .labelStyle(.iconOnly)
                    .disabled(!selection.selected.supportsFiles)
                }
            }
            if selection.selected.count > MediaBatchSelection.fileLimit {
                Text("移动和删除每批最多 500 个，请点已选清单调整。").font(.caption).foregroundStyle(.secondary)
            } else if showFiles && !selection.selected.isEmpty && !selection.selected.supportsFiles {
                Text("仅家庭视频支持移动和删除。").font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline).padding(.horizontal, 14).padding(.vertical, 6).background(.bar)
        .sheet(isPresented: $reviewing) {
            MediaSelectionReview(selection: selection, server: server)
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder private func adaptiveRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if typeSize.isAccessibilitySize {
            ScrollView(.horizontal) { HStack(spacing: 16, content: content) }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8, content: content)
                ScrollView(.horizontal) { HStack(spacing: 12, content: content) }
            }
        }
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
