import SwiftUI

/// Row and grid use the same identity, selection and preview rules.
struct LibraryVideoLabel: View {
    let video: Video
    let library: LibraryStore
    let selection: RotationInlineSelection
    let list: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    private var server: MediaServer? { library.servers.first { $0.id == video.sourceID } }
    private var favorite: Bool { library.favorites.contains(video.id) }

    var body: some View {
        Group {
            if list {
                HStack(alignment: .center, spacing: 14) {
                    artwork.frame(width: typeSize.isAccessibilitySize ? 88 : 115)
                    metadata.frame(maxWidth: .infinity, alignment: .leading)
                    if !selection.active && !typeSize.isAccessibilitySize {
                        Image(systemName: "play.fill").font(.subheadline).foregroundStyle(GlideTheme.accent)
                            .frame(width: 36, height: 36).background(GlideTheme.accent.opacity(0.10), in: Circle())
                    }
                }.padding(12).background(GlideTheme.panel, in: .rect(cornerRadius: 18))
            } else {
                VStack(alignment: .leading, spacing: 9) { artwork; metadata }
            }
        }
        .foregroundStyle(GlideTheme.text).contentShape(.rect)
    }

    private var artwork: some View {
        Group {
            if video.demoIndex != nil || list {
                VideoArtwork(video: video, contentMode: video.demoIndex == nil ? .fit : .fill, server: server)
                    .aspectRatio(1.42, contentMode: .fit)
            } else {
                // Mixed personal recordings keep the complete frame in a shorter, stable canvas.
                VideoArtwork(video: video, contentMode: .fit, server: server)
                    .aspectRatio(1, contentMode: .fit)
                    .background(GlideTheme.panel)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !list && video.duration > 0 {
                Text(video.duration.mediaTime).font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 4).background(.black.opacity(0.68), in: Capsule()).padding(8)
            }
        }
        .overlay(alignment: .topLeading) {
            if favorite && !typeSize.isAccessibilitySize {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(.white)
                    .padding(6).background(.black.opacity(0.50), in: Circle()).padding(7)
            }
        }
        .overlay(alignment: .topTrailing) { if selection.active { RotationSelectionMark(selected: selection.contains(video)) } }
        .clipShape(.rect(cornerRadius: 13))
    }

    private var metadata: some View {
        let identity = RecommendationMediaIdentity(video)
        let position = library.resumePosition(video)
        return VStack(alignment: .leading, spacing: 5) {
            Text(identity.title).font(GlideTheme.Typography.itemTitle).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            if let episode = identity.episode { Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            VideoRotationStatus(server: server, itemID: video.remoteID)
            if list && video.duration > 0 {
                Text("片长 " + video.duration.mediaTime).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if typeSize.isAccessibilitySize && favorite { Text("已收藏").font(.caption).foregroundStyle(.secondary) }
            if video.demoIndex == nil || list {
                Text(video.demoIndex == nil ? video.subtitle : "本地演示 · 无需网络")
                    .font(.caption).foregroundStyle(GlideTheme.muted).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            }
            if library.browseOptions.sort == .addedNewest || library.browseOptions.sort == .addedOldest {
                Text(video.addedAt?.formatted(date: .numeric, time: .omitted) ?? "无时间信息")
                    .font(.caption2).foregroundStyle(GlideTheme.muted)
            }
            if library.browseOptions.sort.isFileSize {
                Text(MediaFileSize.label(video.fileSize)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
            if position > 0 && video.duration > 0 {
                ProgressView(value: min(position, video.duration), total: video.duration).tint(GlideTheme.accent)
            }
        }
    }
}
