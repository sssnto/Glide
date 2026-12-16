import SwiftUI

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
        let stacked = wide || typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            NavigationLink { TimePickView(library: library, store: store) } label: {
                ShortcutLabel(symbol: "timer", title: "按时间选片", detail: "按剩余时间挑一部", stacked: stacked)
            }.accessibilityIdentifier("discovery.time.open")
            NavigationLink { WorkspaceChannelsView(library: library, store: store) } label: {
                ShortcutLabel(symbol: "play.rectangle.on.rectangle", title: "我的频道",
                              detail: store.channels.isEmpty ? "编排连续播放" : "\(store.channels.count) 个频道", stacked: stacked)
            }.accessibilityIdentifier("workspace.channels")
            NavigationLink { StreamLinksView(library: library) } label: {
                ShortcutLabel(symbol: "link", title: "链接播放", detail: "网址或 STRM 文件", stacked: stacked)
            }.accessibilityIdentifier("workspace.links")
        }.buttonStyle(.plain)
    }
}

private struct ShortcutLabel: View {
    let symbol: String
    let title: String
    let detail: String
    let stacked: Bool

    var body: some View {
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            Image(systemName: symbol).font(.title3.weight(.medium))
                .foregroundStyle(GlideTheme.accent).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 32, height: 26)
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
        .frame(maxWidth: .infinity, minHeight: stacked ? 77 : 82)
        .background(GlideTheme.panel, in: .rect(cornerRadius: 17))
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}

struct WatchConnect: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 42, height: 42)
                    .foregroundStyle(GlideTheme.onAccent).background(GlideTheme.accent, in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    Text("连接你的片库").font(.headline)
                    Text("本地视频、Jellyfin、Emby、SMB 或 WebDAV").font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(GlideTheme.accent)
            }.padding(16).background(GlideTheme.accent.opacity(0.09), in: .rect(cornerRadius: 18)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityIdentifier("workspace.connect")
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
                ForEach(library.servers) { server in
                    Button { select(server) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: server.kind.symbol).font(.title3).foregroundStyle(GlideTheme.accent)
                                .frame(width: 44, height: 44).background(GlideTheme.accent.opacity(0.09), in: .rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(server.name).font(.headline).lineLimit(2)
                                Text(server.kind.title).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if library.selectedID == server.id { Text("当前").font(.caption.bold()).foregroundStyle(GlideTheme.accent) }
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                        }.padding(.vertical, 12).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityIdentifier("workspace.source." + server.id.uuidString)
                    if server.id != library.servers.last?.id { Divider().padding(.leading, 58) }
                }
            }.padding(.horizontal, 14).background(GlideTheme.panel, in: .rect(cornerRadius: 18))
        }
    }
}
