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

struct WatchSpotlight: View {
    let video: Video
    let resume: ContinueWatchingItem?
    let library: LibraryStore
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    private var server: MediaServer? { library.servers.first { $0.id == video.sourceID } }
    private var position: Double { resume?.finished == true ? 0 : max(0, library.resumePosition(video)) }
    private var status: String {
        if let resume {
            return resume.finished ? "重新观看" : position > 0 ? "继续观看" : "下一集"
        }
        return video.demoIndex != nil ? "试播演示" : "当前片库"
    }
    private var timing: String {
        let elapsed = position > 0 ? position.mediaTime : ""
        guard video.duration > 0 else { return elapsed }
        return elapsed.isEmpty ? video.duration.mediaTime : elapsed + " / " + video.duration.mediaTime
    }

    var body: some View {
        let identity = RecommendationMediaIdentity(video)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Text(status).font(.caption.bold()).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(.black.opacity(0.50), in: Capsule())
                Spacer(minLength: 46)
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(identity.title).font(.system(.title, design: .rounded, weight: .bold))
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        if let episode = identity.episode { Text(episode).font(.subheadline).lineLimit(2) }
                        let facts = [server?.name ?? (video.demoIndex != nil ? "本地演示" : video.streamLinkID != nil ? "链接播放" : ""), timing]
                        Text(facts.filter { !$0.isEmpty }.joined(separator: "  ·  "))
                            .font(.subheadline).monospacedDigit().foregroundStyle(.white.opacity(0.90))
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "play.fill").font(.title3.bold()).padding(.leading, 3)
                        .frame(width: 52, height: 52).foregroundStyle(GlideTheme.ink)
                        .background(.white, in: Circle()).accessibilityHidden(true)
                }
                if position > 0, video.duration > 0 {
                    ProgressView(value: min(position, video.duration), total: video.duration)
                        .tint(GlideTheme.mint).environment(\.colorScheme, .dark).padding(.top, 5)
                        .accessibilityHidden(true)
                }
            }
            .padding(20).foregroundStyle(.white)
            .frame(minHeight: 224, idealHeight: typeSize.isAccessibilitySize ? nil : 252, alignment: .bottomLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                VideoArtwork(video: video, server: server).accessibilityHidden(true)
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.06), location: 0),
                            .init(color: .clear, location: 0.28),
                            .init(color: GlideTheme.ink.opacity(0.93), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
            }
            .clipShape(.rect(cornerRadius: 24))
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier((resume == nil ? "workspace.featured." : "workspace.resume.") + video.id)
        .accessibilityHint("点按播放")
        .contextMenu {
            Button(library.favorites.contains(video.id) ? "取消收藏" : "收藏视频", systemImage: "heart") {
                library.toggleFavorite(video)
            }
            if let resume {
                Button("从继续观看中移除", systemImage: "minus.circle", role: .destructive) {
                    library.removeContinueWatching(resume)
                }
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
        }.buttonStyle(.plain).accessibilityIdentifier("workspace.browse")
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
