import SwiftUI

/// The sheet follows the live order. Selecting by ID also works when the
/// directory finishes loading or an episode ends while the sheet is open.
struct PlayerQueueSheet: View {
    let queue: PlaybackQueue
    let library: LibraryStore
    let expansion: QueueExpansion
    let allowsShuffle: Bool
    let onRetry: () -> Void
    let onMode: (PlaybackMode) -> Void
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [Video] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return queue.ordered }
        return queue.ordered.filter { $0.title.localizedStandardContains(term) || $0.seriesTitle?.localizedStandardContains(term) == true }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                let videos = results
                List {
                    Section {
                        ForEach(videos) { video in
                            let selected = video.id == queue.current?.id
                            WatchQueueRow(video: video, library: library, current: selected, identifierPrefix: "player.queue.") {
                                onSelect(video.id)
                            }
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .listRowBackground(selected ? GlideTheme.mint.opacity(0.12) : Color.clear)
                            .listRowSeparator(.hidden)
                        }
                        if videos.isEmpty { ContentUnavailableView.search(text: query) }
                    } header: {
                        HStack {
                            Button {
                                query = ""
                                if let id = queue.current?.id { scroll.scrollTo(id, anchor: .center) }
                            } label: {
                                Label("第 \(queue.index + 1) / \(queue.ordered.count) 项", systemImage: "waveform")
                                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                            .accessibilityLabel("定位当前视频")
                            Spacer()
                            if allowsShuffle {
                                Button {
                                    onMode(queue.mode == .sequential ? .random : .sequential)
                                } label: {
                                    Label(queue.mode.title, systemImage: queue.mode.symbol).font(.subheadline)
                                }.accessibilityIdentifier("player.queue.mode")
                            }
                        }.frame(minHeight: 44).foregroundStyle(GlideTheme.mint).textCase(nil)
                    } footer: {
                        if expansion.phase == .failed { Button("加载剩余视频失败，点此重试", action: onRetry) }
                        else if expansion.pending { Label("正在加载剩余视频", systemImage: "ellipsis") }
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    if queue.index > 1, let id = queue.current?.id { scroll.scrollTo(id, anchor: .center) }
                }
                .onChange(of: query) { _, term in
                    if term.isEmpty, let id = queue.current?.id { scroll.scrollTo(id, anchor: .center) }
                }
            }
            .modifier(QueueSearch(enabled: queue.ordered.count > 12, query: $query))
            .navigationTitle("播放队列").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("player.queue.close")
                }
            }
        }.tint(GlideTheme.mint).preferredColorScheme(.dark)
    }
}

private struct QueueSearch: ViewModifier {
    let enabled: Bool
    @Binding var query: String
    func body(content: Content) -> some View {
        if enabled { content.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索队列中的视频") }
        else { content }
    }
}

struct PlayerNowPlaying: View {
    let video: Video
    let episodeDetail: String?
    let next: Video?
    let openQueue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let identity = RecommendationMediaIdentity(video)
            if let episodeDetail, !episodeDetail.isEmpty {
                Text(episodeDetail).font(.caption.weight(.medium)).lineLimit(1)
                    .foregroundStyle(GlideTheme.mint).accessibilityIdentifier("player.queuePosition")
            }
            Text(identity.title)
                .font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(.white)
                .lineLimit(1).accessibilityIdentifier("player.identity.title")
            if let next {
                Button(action: openQueue) {
                    let upcoming = RecommendationMediaIdentity(next)
                    HStack(spacing: 6) {
                        Image(systemName: "text.line.first.and.arrowtriangle.forward").foregroundStyle(GlideTheme.mint)
                        Text("接下来").foregroundStyle(GlideTheme.mint)
                        Text(upcoming.episode ?? upcoming.title).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.88))
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .padding(.bottom, -9)
                .buttonStyle(.plain).accessibilityIdentifier("player.upNext")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
    }
}

/// Short switches should never flash a progress indicator over the artwork.
struct PlayerLoadingIndicator: View {
    @State private var visible = false
    var body: some View {
        Group {
            if visible {
                HStack(spacing: 10) {
                    ProgressView().tint(GlideTheme.mint)
                    Text("正在准备画面…").font(.subheadline.weight(.medium)).foregroundStyle(.white)
                }
                .padding(.horizontal, 18).padding(.vertical, 14).background(.black.opacity(0.72), in: .capsule)
            } else { Color.clear.frame(width: 1, height: 1) }
        }
        .allowsHitTesting(false)
        .task {
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            visible = true
        }
    }
}
