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
struct WorkspaceHeading: View {
    let title: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(title).font(GlideTheme.Typography.sectionTitle).lineLimit(2).accessibilityAddTraits(.isHeader)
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
                ShortcutLabel(tint: GlideTheme.accent, symbol: "play.rectangle.on.rectangle", title: "我的频道",
                              detail: store.channels.isEmpty ? "编排连续播放" : "\(store.channels.count) 个频道", stacked: stacked)
            }.accessibilityIdentifier("workspace.channels")
            NavigationLink { StreamLinksView(library: library) } label: {
                ShortcutLabel(tint: .orange, symbol: "link", title: "链接播放", detail: "网址或 STRM 文件", stacked: stacked)
            }.accessibilityIdentifier("workspace.links")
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

    var body: some View {
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            Image(systemName: symbol).font(.title3.weight(.medium))
                .foregroundStyle(tint).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 40, height: 40).background(tint.opacity(0.12), in: .circle)
            VStack(alignment: stacked ? .leading : .center, spacing: 5) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                if stacked { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            if stacked {
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, stacked ? 14 : 4).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: stacked ? 70 : 64)
        .background(GlideTheme.panel, in: .rect(cornerRadius: 17))
        .contentShape(.rect).accessibilityElement(children: .combine)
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
                    Button { select(server) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: server.kind.symbol).font(.body.weight(.medium)).foregroundStyle(GlideTheme.accent)
                                .frame(width: 32, height: 32).background(GlideTheme.accent.opacity(0.09), in: .rect(cornerRadius: 9))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(server.name).font(.subheadline.weight(.semibold)).lineLimit(3).truncationMode(.middle).layoutPriority(1)
                                Text(server.kind.title)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if library.selectedID == server.id {
                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(GlideTheme.accent)
                            } else {
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                            }
                        }.multilineTextAlignment(.leading).padding(.vertical, 9).frame(minHeight: 52).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityAddTraits(library.selectedID == server.id ? .isSelected : []).accessibilityIdentifier("workspace.source." + server.id.uuidString)
                    if server.id != library.servers.last?.id { Divider().padding(.leading, 41) }
                }
            }.padding(.horizontal, 10).background(GlideTheme.panel, in: .rect(cornerRadius: 14))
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
                    Text("媒体服务器与网络目录").font(GlideTheme.Typography.sectionTitle)
                    LazyVGrid(columns: [.init(.adaptive(minimum: typeSize.isAccessibilitySize ? 250 : 142), spacing: 12)], spacing: 12) {
                        ForEach(SourceKind.allCases.filter(\.requiresCredentials)) { kind in
                            Button { connect(kind) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: kind.symbol).foregroundStyle(GlideTheme.accent)
                                    Text(kind.title).font(.headline)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14).frame(minHeight: 64)
                                .background(GlideTheme.panel, in: .rect(cornerRadius: 16))
                                .contentShape(.rect)
                            }.buttonStyle(.plain).accessibilityIdentifier("welcome.connect." + kind.rawValue)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("本机与外接存储").font(GlideTheme.Typography.sectionTitle)
                    VStack(spacing: 0) {
                        Button { mounting = true } label: {
                            ShortcutLabel(tint: GlideTheme.accent, symbol: "folder.badge.plus", title: "添加文件夹", detail: "从原位置播放，不复制视频", stacked: true)
                        }.accessibilityIdentifier("welcome.folder")
                        Divider().padding(.leading, 60)
                        Button { importing = true } label: {
                            ShortcutLabel(tint: GlideTheme.accent, symbol: "square.and.arrow.down", title: "导入视频", detail: "将所选文件复制到 Glide", stacked: true)
                        }.accessibilityIdentifier("welcome.import")
                    }
                    .background(GlideTheme.panel, in: .rect(cornerRadius: 17)).buttonStyle(.plain)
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
                Text("更多播放方式").font(GlideTheme.Typography.sectionTitle)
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
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: "rectangle.stack.badge.plus").font(.title2).foregroundStyle(GlideTheme.mint)
                Spacer(minLength: wide ? 150 : 28)
                Text("连接你的片库").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("选一个来源，开始看自己的视频。").font(.subheadline).foregroundStyle(.white.opacity(0.84))
                Label("添加媒体来源", systemImage: "plus")
                    .font(.subheadline.bold()).padding(.horizontal, 17).frame(minHeight: 44)
                    .foregroundStyle(GlideTheme.ink).background(GlideTheme.mint, in: Capsule()).padding(.top, 7)
            }
            .padding(wide ? 30 : 22)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LandscapeArt(index: 0).overlay(
                    LinearGradient(colors: [GlideTheme.ink.opacity(0.02), GlideTheme.ink.opacity(0.9)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(.rect(cornerRadius: 26)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityIdentifier("workspace.connect")
    }
}
