import SwiftUI

struct MomentPlayback: Identifiable { var id = UUID(); var video: Video; var moment: MediaMoment }

struct MomentLibraryView: View {
    var library: LibraryStore
    var store = MomentStore.shared
    var embedded = false
    @State private var query = ""
    @State private var clipDraft: MediaClip?
    @State private var editing: MediaMoment?
    @State private var playing: MomentPlayback?
    @State private var error: String?
    private var entries: [MediaMoment] {
        store.moments.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.video.title.localizedStandardContains(query) }
    }
    var body: some View {
        List {
            if let message = store.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            if entries.isEmpty {
                ContentUnavailableView(query.isEmpty ? "还没有时刻收藏" : "没有匹配的时刻", systemImage: "bookmark", description: Text("播放时打开“画面与时刻”，收藏当前位置。"))
                    .listRowBackground(Color.clear)
            }
            ForEach(entries) { moment in
                let server = library.servers.first(where: { moment.reference.matches($0) })
                let thumbShape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                Button {
                    ZoetHaptics.tap()
                    do { playing = MomentPlayback(video: try MomentResolver.resolve(moment, library: library), moment: moment) }
                    catch { self.error = error.localizedDescription }
                } label: {
                    HStack(spacing: 13) {
                        VideoArtwork(video: moment.video, server: server)
                            .frame(width: 96, height: 64)
                            .overlay(alignment: .bottomLeading) {
                                HStack(spacing: 3) {
                                    Image(systemName: "bookmark.fill")
                                        .font(.system(size: 9, weight: .bold))
                                    Text(moment.position.mediaTime)
                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                }
                                .foregroundStyle(ZoetTheme.champagne)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay { Capsule().fill(Color.black.opacity(0.45)) }
                                .overlay { Capsule().strokeBorder(ZoetTheme.champagne.opacity(0.45), lineWidth: 0.7) }
                                .padding(5)
                            }
                            .clipShape(thumbShape)
                            .overlay { thumbShape.strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.8) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(moment.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                            Text(moment.video.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text(sourceName(moment)).font(.caption2).foregroundStyle(ZoetTheme.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ZoetTheme.accent)
                            .frame(width: 34, height: 34)
                            .background(ZoetTheme.accent.opacity(0.14), in: Circle())
                            .overlay { Circle().strokeBorder(ZoetTheme.accent.opacity(0.26), lineWidth: 0.7) }
                    }.padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("moments.item." + moment.id.uuidString)
                    .contextMenu {
                        Button("保存为片段", systemImage: "scissors") { clipDraft = MediaClip(moment: moment, end: min(moment.duration, moment.position + 15)) }
                        Button("重命名", systemImage: "pencil") { editing = moment }
                        Button("删除时刻", systemImage: "trash", role: .destructive) { remove(moment) }
                    }
                    .swipeActions(edge: .trailing) { Button("保存为片段") { clipDraft = MediaClip(moment: moment, end: min(moment.duration, moment.position + 15)) }.tint(.blue); Button("删除", role: .destructive) { remove(moment) }; Button("重命名") { editing = moment }.tint(.blue) }
            }.onDelete { indices in indices.map { entries[$0] }.forEach(remove) }
        }
        .scrollContentBackground(embedded ? .hidden : .automatic)
        .background(embedded ? ZoetTheme.background : Color.clear)
        .listSectionSpacing(12)
        .contentMargins(.top, embedded ? 8 : 0, for: .scrollContent)
        .modifier(MomentLibraryChromeModifier(embedded: embedded, hasEntries: !entries.isEmpty))
            .searchable(text: $query, prompt: "搜索时刻名称或视频")
            .sheet(item: $clipDraft) { ClipEditorView(library: library, clip: $0) }
            .sheet(item: $editing) { moment in MomentEditorView(store: store, draft: moment) }
            .fullScreenCover(item: $playing) { selection in
                PlayerView(library: library, queue: PlaybackQueue(videos: [selection.video], mode: .sequential), scopeName: "时刻收藏",
                           initialTracks: TrackSelection(mediaSourceID: selection.moment.reference.mediaSourceID), initialResumeAt: selection.moment.position,
                           initialMoment: selection.moment, momentStore: store, returnLabel: "返回时刻收藏")
            }
            .alert("无法打开时刻", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("好") { error = nil } } message: { Text(error ?? "") }
    }
    private func sourceName(_ moment: MediaMoment) -> String {
        if moment.reference.kind == .demo { return "离线演示" }
        return library.servers.first(where: { moment.reference.matches($0) })?.name ?? "原来源不可用"
    }
    private func remove(_ moment: MediaMoment) { do { try store.remove(moment.id) } catch { self.error = error.localizedDescription } }
}

private struct MomentLibraryChromeModifier: ViewModifier {
    let embedded: Bool
    let hasEntries: Bool
    func body(content: Content) -> some View {
        if embedded { content }
        else {
            content
                .navigationTitle("时刻收藏")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { EditButton().disabled(!hasEntries) }
        }
    }
}
