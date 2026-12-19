import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceSettingsButton:View {
    let action:()->Void
    var body:some View {
        Button(action:action) { Image(systemName:"gearshape").frame(width:44,height:44) }
            .accessibilityLabel("设置与媒体来源").accessibilityIdentifier("workspace.settings")
    }
}
struct WorkspaceSettingsSheet:View {
    let library:LibraryStore
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack { SettingsView(library:library).toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } } }
    }
}

struct WorkspaceTaskActivityPill: View {
    let library: LibraryStore
    let action: () -> Void
    @State private var downloads = DownloadStore.shared
    @State private var monitor = WorkspaceTaskMonitor.shared

    private var activeCount: Int {
        downloads.entries.lazy.filter(WorkspaceTaskMonitor.isActiveDownload).count
            + monitor.feed.rotations.lazy.filter { $0.batch.active }.count
            + monitor.feed.files.lazy.filter { $0.batch.active }.count
    }

    private var attentionCount: Int {
        downloads.entries.lazy.filter(WorkspaceTaskMonitor.needsAttentionDownload).count
            + monitor.feed.rotations.lazy.filter { $0.needsAttention }.count
            + monitor.feed.files.lazy.filter { $0.batch.attention }.count
    }

    @ViewBuilder var body: some View {
        let active = activeCount
        let attention = attentionCount
        if active + attention > 0 {
            let hasAttention = attention > 0
            let tint = hasAttention ? ZoetTheme.warning : ZoetTheme.accent
            let label = hasAttention ? "\(attention) 项需处理" : "\(active) 项进行中"
            let symbol = hasAttention ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath"
            Button {
                ZoetHaptics.tap()
                action()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(tint)
                .padding(.horizontal, 11)
                .frame(minHeight: 34)
                .background(tint.opacity(0.16), in: Capsule())
                .overlay { Capsule().strokeBorder(tint.opacity(0.32), lineWidth: 0.8) }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .zoetPressable(scale: 0.94, brighten: true)
            .accessibilityLabel(hasAttention ? "后台任务，\(attention) 项需处理" : "后台任务，\(active) 项进行中")
            .accessibilityIdentifier("workspace.taskPill")
        }
    }
}

struct WatchChannelsStrip: View {
    let library: LibraryStore
    let store: DiscoveryStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("我的频道")
                    .font(ZoetTheme.Typography.sectionTitle)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if !store.channels.isEmpty {
                    NavigationLink { WorkspaceChannelsView(library: library, store: store) } label: {
                        HStack(spacing: 4) {
                            Text("管理")
                            Image(systemName: "chevron.right").font(.caption2.bold())
                        }
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("workspace.channels")
                }
            }
            if store.channels.isEmpty {
                NavigationLink { WorkspaceChannelsView(library: library, store: store) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "tv")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ZoetTheme.accent)
                            .frame(width: 46, height: 46)
                            .background(
                                LinearGradient(colors: [ZoetTheme.accent.opacity(0.24), ZoetTheme.champagne.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: .rect(cornerRadius: 13, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(ZoetTheme.accent.opacity(0.3), lineWidth: 0.8)
                            }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("创建私人频道")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("把多个目录与剧集混排成专属电视台，打开接着看")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
                    .zoetGlassCard(radius: 20)
                    .contentShape(.rect)
                }
                .zoetPressable(scale: 0.98)
                .accessibilityIdentifier("workspace.channels")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(store.channels) { channel in
                            NavigationLink { PrivateChannelView(library: library, store: store, channelID: channel.id) } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(ZoetTheme.mint)
                                                .frame(width: 6, height: 6)
                                                .shadow(color: ZoetTheme.mint.opacity(0.7), radius: 3)
                                            Text("LIVE · 频道")
                                                .font(.caption2.weight(.bold))
                                                .tracking(0.3)
                                                .foregroundStyle(ZoetTheme.accent)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(ZoetTheme.accent.opacity(0.13), in: Capsule())
                                        .overlay { Capsule().strokeBorder(ZoetTheme.accent.opacity(0.28), lineWidth: 0.7) }
                                        Spacer(minLength: 0)
                                        Text("\(channel.scopes.count) 范围")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(ZoetTheme.elevated, in: Capsule())
                                    }
                                    Text(channel.name)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Spacer(minLength: 0)
                                    HStack(alignment: .center, spacing: 6) {
                                        let rules = [
                                            channel.unwatchedOnly ? "只播未看完" : nil,
                                            channel.avoidRecent ? "避开近期" : nil,
                                            "剧集按顺序"
                                        ].compactMap { $0 }.joined(separator: " · ")
                                        Text(rules)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(ZoetTheme.accent)
                                            .frame(width: 26, height: 26)
                                            .background(ZoetTheme.accent.opacity(0.14), in: Circle())
                                    }
                                }
                                .padding(15)
                                .frame(width: typeSize.isAccessibilitySize ? 264 : 216, alignment: .leading)
                                .frame(minHeight: 122, alignment: .topLeading)
                                .background {
                                    LinearGradient(
                                        colors: [ZoetTheme.accent.opacity(0.10), .clear],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    .clipShape(.rect(cornerRadius: 20, style: .continuous))
                                }
                                .zoetGlassCard(radius: 20)
                                .contentShape(.rect)
                            }
                            .zoetPressable(scale: 0.97)
                            .accessibilityIdentifier("watch.channel." + channel.id.uuidString)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

struct WatchDecisionSection: View {
    let library: LibraryStore
    let store: DiscoveryStore
    let wide: Bool
    let playMix: ([MediaClip]) -> Void
    @State private var clipStore = ClipStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let clips = clipStore.snapshot.clips
        let horizontal = wide && typeSize < .xxLarge
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 8) {
            Text("选片助手")
                .font(ZoetTheme.Typography.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            layout {
                NavigationLink { TimePickView(library: library, store: store) } label: {
                    ShortcutLabel(tint: .indigo, symbol: "timer", title: "按时间选片", detail: "按 20 / 45 / 90 分钟挑一部", stacked: true)
                }
                .zoetPressable(scale: 0.975)
                .accessibilityIdentifier("discovery.time.open")

                if !clips.isEmpty {
                    Button {
                        ZoetHaptics.tap()
                        let mix = HighlightMix.make(clips: clips, maxDuration: 180)
                        playMix(mix.isEmpty ? Array(clips.prefix(6)) : mix)
                    } label: {
                        ShortcutLabel(tint: ZoetTheme.champagne, symbol: "sparkles", title: "高光片段串播", detail: "随机串播 3 分钟精彩片段", stacked: true)
                    }
                    .zoetPressable(scale: 0.975)
                    .accessibilityIdentifier("discovery.mix.play")
                } else {
                    NavigationLink { ClipLibraryView(library: library) } label: {
                        ShortcutLabel(tint: ZoetTheme.champagne, symbol: "scissors", title: "高光片段串播", detail: "播放时收藏精彩片段，即可一键串播", stacked: true)
                    }
                    .zoetPressable(scale: 0.975)
                    .accessibilityIdentifier("discovery.mix.empty")
                }
            }
        }
    }
}
struct WorkspaceHeading: View {
    let title: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(title).font(ZoetTheme.Typography.sectionTitle).lineLimit(2).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Button(action: action) {
                HStack(spacing: 4) {
                    Text(actionTitle)
                    Image(systemName: "chevron.right").font(.caption2.bold())
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
    }
}

struct WatchShortcuts: View {
    let library: LibraryStore
    let store: DiscoveryStore
    let wide: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = wide || typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            NavigationLink { TimePickView(library: library, store: store) } label: {
                ShortcutLabel(tint: .indigo, symbol: "timer", title: "按时间选片", detail: "按剩余时间挑一部", stacked: stacked)
            }.accessibilityIdentifier("discovery.time.open")
            NavigationLink { WorkspaceChannelsView(library: library, store: store) } label: {
                ShortcutLabel(tint: ZoetTheme.accent, symbol: "play.rectangle.on.rectangle", title: "我的频道",
                              detail: store.channels.isEmpty ? "编排连续播放" : "\(store.channels.count) 个频道", stacked: stacked)
            }.accessibilityIdentifier("workspace.channels")
        }
        .buttonStyle(.plain)
    }
}

private struct ShortcutLabel: View {
    let tint: Color
    let symbol: String
    let title: String
    let detail: String
    let stacked: Bool
    var embedded = false

    var body: some View {
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        let content = layout {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 44, height: 44)
                .background(
                    LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 12, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(tint.opacity(0.32), lineWidth: 0.8)
                }
            VStack(alignment: stacked ? .leading : .center, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                if stacked { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
            if stacked {
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, stacked ? 15 : 6).padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: stacked ? 74 : 68)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)

        if embedded {
            content
        } else {
            content
                .background {
                    LinearGradient(
                        colors: [tint.opacity(0.11), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(.rect(cornerRadius: 20, style: .continuous))
                }
                .zoetGlassCard(radius: 20)
        }
    }
}

struct WatchSources: View {
    let library: LibraryStore
    let manage: () -> Void
    let select: (MediaServer?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WorkspaceHeading(title: "媒体来源", actionTitle: "管理", action: manage)
            VStack(spacing: 0) {
                if library.servers.isEmpty {
                    Button("连接媒体来源", systemImage: "plus", action: manage).frame(maxWidth: .infinity, minHeight: 54)
                }
                ForEach(library.servers) { server in
                    Button {
                        ZoetHaptics.tap()
                        select(server)
                    } label: {
                        HStack(spacing: 10) {
                            ZoetSettingsIcon(server.kind.symbol, tint: ZoetTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(server.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(3).truncationMode(.middle).layoutPriority(1)
                                Text(server.kind.title)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if library.selectedID == server.id {
                                Image(systemName: "checkmark.circle.fill").font(.subheadline).foregroundStyle(ZoetTheme.accent)
                            } else {
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                            }
                        }.multilineTextAlignment(.leading).padding(.vertical, 9).frame(minHeight: 52).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityAddTraits(library.selectedID == server.id ? .isSelected : []).accessibilityIdentifier("workspace.source." + server.id.uuidString)
                    if server.id != library.servers.last?.id { Divider().padding(.leading, 42) }
                }
            }
            .padding(.horizontal, 12)
            .zoetGlassCard(radius: 16, shadow: false)
        }
    }
}

struct WatchWelcome: View {
    let library: LibraryStore
    let store: DiscoveryStore
    let wide: Bool
    let open: () -> Void
    let connect: (SourceKind) -> Void
    let manage: () -> Void
    let demo: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var mounting = false
    @State private var importing = false
    @State private var working = false
    @State private var message: String?

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 26)) : AnyLayout(VStackLayout(spacing: 22))
        layout {
            VStack(alignment: .leading, spacing: 18) {
                ConnectLibraryBanner(wide: wide, action: manage)
                if wide { tools }
            }.frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("媒体服务器与网络目录").font(ZoetTheme.Typography.sectionTitle)
                    LazyVGrid(columns: [.init(.adaptive(minimum: typeSize.isAccessibilitySize ? 250 : 142), spacing: 12)], spacing: 12) {
                        ForEach(SourceKind.allCases.filter(\.requiresCredentials)) { kind in
                            Button {
                                ZoetHaptics.tap()
                                connect(kind)
                            } label: {
                                HStack(spacing: 10) {
                                    ZoetSettingsIcon(kind.symbol, tint: ZoetTheme.accent)
                                    Text(kind.title).font(.headline).foregroundStyle(.primary)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14).frame(minHeight: 66)
                                .zoetGlassCard(radius: 18)
                                .contentShape(.rect)
                            }.zoetPressable(scale: 0.97).accessibilityIdentifier("welcome.connect." + kind.rawValue)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("本机与外接存储").font(ZoetTheme.Typography.sectionTitle)
                    VStack(spacing: 0) {
                        Button {
                            ZoetHaptics.tap()
                            mounting = true
                        } label: {
                            ShortcutLabel(tint: ZoetTheme.accent, symbol: "folder.badge.plus", title: "添加文件夹", detail: "从原位置播放，不复制视频", stacked: true, embedded: true)
                        }.accessibilityIdentifier("welcome.folder")
                        Divider().padding(.leading, 66)
                        Button {
                            ZoetHaptics.tap()
                            importing = true
                        } label: {
                            ShortcutLabel(tint: ZoetTheme.accent, symbol: "square.and.arrow.down", title: "导入视频", detail: "将所选文件复制到 Zoet", stacked: true, embedded: true)
                        }.accessibilityIdentifier("welcome.import")
                    }
                    .zoetGlassCard(radius: 20)
                    .buttonStyle(.plain)
                    if working { ProgressView("正在添加视频…") }
                    if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
                if !wide { tools }
            }.frame(maxWidth: wide ? 356 : .infinity, alignment: .leading)
        }
        .disabled(working)
        .fileImporter(isPresented: $mounting, allowedContentTypes: [.folder]) { result in
            load { try await library.mountLocalDirectory(try result.get()) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .video], allowsMultipleSelection: true) { result in
            load { _ = try await library.importLocalVideos(try result.get()) }
        }
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("更多播放方式").font(ZoetTheme.Typography.sectionTitle)
                Spacer()
                Button(action: demo) { Label("试播演示", systemImage: "play.circle").font(.subheadline.weight(.medium)).frame(minHeight: 44) }
                    .accessibilityIdentifier("welcome.demo")
            }
            WatchShortcuts(library: library, store: store, wide: false)
        }
    }

    private func load(_ operation: @escaping @MainActor () async throws -> Void) {
        working = true
        message = nil
        Task {
            defer { working = false }
            do { try await operation(); open() }
            catch { message = error.localizedDescription }
        }
    }
}

private struct ConnectLibraryBanner: View {
    let wide: Bool
    let action: () -> Void
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        Button {
            ZoetHaptics.tap()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(ZoetTheme.mint)
                    .frame(width: 48, height: 48)
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: 14, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.9) }
                Spacer(minLength: wide ? 140 : 28)
                Text("连接你的片库").font(ZoetTheme.Typography.heroTitle)
                Text("选一个来源，开始看自己的视频。").font(.subheadline).foregroundStyle(.white.opacity(0.84))
                Label("添加媒体来源", systemImage: "plus")
                    .font(.subheadline.bold()).padding(.horizontal, 19).frame(minHeight: 44)
                    .foregroundStyle(ZoetTheme.ink)
                    .zoetCinemaGlassPill(prominent: true)
                    .padding(.top, 7)
            }
            .padding(wide ? 30 : 22)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LandscapeArt(index: 0).overlay(
                    LinearGradient(colors: [ZoetTheme.ink.opacity(0.06), ZoetTheme.ink.opacity(0.92)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(ZoetTheme.glassBorder, lineWidth: 1) }
            .shadow(color: .black.opacity(0.30), radius: 22, y: 10)
            .contentShape(.rect)
        }
        .zoetPressable(scale: 0.98)
        .accessibilityIdentifier("workspace.connect")
    }
}
