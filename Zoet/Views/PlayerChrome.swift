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
                            .listRowBackground(selected ? ZoetTheme.mint.opacity(0.12) : Color.clear)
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
                        }.frame(minHeight: 44).foregroundStyle(ZoetTheme.mint).textCase(nil)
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
        }.tint(ZoetTheme.mint).preferredColorScheme(.dark)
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

struct PlayerSpecBadgesRow: View {
    let badges: [MediaSpecBadge]
    var compact = false

    var body: some View {
        if !badges.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: compact ? 5 : 6) {
                    ForEach(badges) { badge in
                        Text(badge.title)
                            .font(.system(size: compact ? 9.5 : 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(badge.highlighted ? ZoetTheme.champagne : .white.opacity(0.90))
                            .padding(.horizontal, compact ? 6 : 7.5)
                            .padding(.vertical, compact ? 2 : 3)
                            .background {
                                if badge.highlighted {
                                    Capsule().fill(
                                        LinearGradient(
                                            colors: [ZoetTheme.champagne.opacity(0.26), ZoetTheme.champagne.opacity(0.11)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                } else {
                                    Capsule().fill(.ultraThinMaterial)
                                        .overlay(Capsule().fill(Color.black.opacity(0.28)))
                                }
                            }
                            .overlay {
                                Capsule().strokeBorder(
                                    badge.highlighted ? ZoetTheme.champagne.opacity(0.58) : Color.white.opacity(0.20),
                                    lineWidth: 0.7
                                )
                            }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("音画规格，" + badges.map(\.title).joined(separator: "，"))
            .accessibilityIdentifier("player.specBadges")
        }
    }
}

struct PlayerNowPlaying: View {
    let video: Video
    let episodeDetail: String?
    let next: Video?
    let openQueue: () -> Void
    var badges: [MediaSpecBadge] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let identity = RecommendationMediaIdentity(video)
            if let episodeDetail, !episodeDetail.isEmpty {
                Text(episodeDetail).font(.caption.weight(.medium)).lineLimit(1)
                    .foregroundStyle(ZoetTheme.mint).accessibilityIdentifier("player.queuePosition")
            }
            Text(identity.title)
                .font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(.white)
                .lineLimit(1).accessibilityIdentifier("player.identity.title")
            PlayerSpecBadgesRow(badges: badges)
            if let next {
                Button(action: openQueue) {
                    let upcoming = RecommendationMediaIdentity(next)
                    HStack(spacing: 6) {
                        Image(systemName: "text.line.first.and.arrowtriangle.forward").foregroundStyle(ZoetTheme.mint)
                        Text("接下来").foregroundStyle(ZoetTheme.mint)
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
    let playback: PlaybackController
    let allowSwitch: Bool
    let onSwitch: (PlaybackQuality) -> Void
    @State private var visible = false

    private var status: some View {
        HStack(spacing: 9) {
            ProgressView().tint(ZoetTheme.mint)
            Text(playback.currentState).font(.subheadline.weight(.medium))
                .accessibilityIdentifier("player.startup.stage")
            if let seconds = playback.diagnostic.totalStartupElapsedSeconds, seconds >= 2 {
                Text("\(Int(seconds)) 秒").monospacedDigit().font(.caption)
                    .foregroundStyle(.white.opacity(0.78)).accessibilityIdentifier("player.startup.elapsed")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .allowsHitTesting(false)
    }

    private func switchButton(_ quality: PlaybackQuality) -> some View {
        Button(quality == .hd720 ? "切至 720p" : "切至 1080p") { onSwitch(quality) }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ZoetTheme.mint)
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(ZoetTheme.mint.opacity(0.13), in: Capsule())
            .accessibilityIdentifier("player.startup.switch")
    }

    var body: some View {
        Group {
            if visible {
                Group {
                    if allowSwitch, let next = playback.startupFallback {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 0) { status; switchButton(next) }.fixedSize()
                            VStack(spacing: 0) { status; switchButton(next) }
                        }
                    } else { status }
                }
                .padding(4)
                .zoetCinemaGlassPill()
                .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
                .padding(.horizontal, 12)
            } else { Color.clear.frame(width: 1, height: 1) }
        }
        .task {
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            visible = true
        }
    }
}
