import SwiftUI

struct MediaCleanupView: View {
    let library: LibraryStore
    @State private var serverID: UUID?
    private var model: CleanupModel { library.cleanup }
    @State private var confirmation: Confirmation?
    private struct Confirmation: Identifiable {
        let id = UUID()
        let server: MediaServer
        let items: [CleanupItem]
    }

    init(library: LibraryStore, server: MediaServer? = nil) {
        self.library = library
        _serverID = State(initialValue: library.cleanup.activeServerID ?? server?.id)
    }

    private var sources: [MediaServer] { library.servers.filter { $0.kind == .jellyfin || $0.kind == .webDAV } }
    private var source: MediaServer? { sources.first { $0.id == serverID } ?? sources.first }

    var body: some View {
        Group {
            if let server = source {
                content(server)
                    .task(id: server) { await model.scan(server, preserveResult: model.lastServerID == server.id) }
                    .refreshable { if !model.busy { await model.scan(server) } }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("重新检查", systemImage: "arrow.clockwise") { Task { await model.scan(server) } }
                                .disabled(model.busy)
                        }
                    }
            } else {
                ContentUnavailableView("未连接媒体来源", systemImage: "externaldrive.badge.questionmark",
                    description: Text("请先在设置的「媒体来源」中添加 Jellyfin 或 WebDAV。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ZoetTheme.background)
            }
        }
        .navigationTitle("空间清理").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .alert(item: $confirmation) { value in
            let items = value.items
            return Alert(title: Text("永久删除 \(selectionSummary(items))？"),
                message: Text("\(value.server.name) · \(cleanupSize(items))\n\(consequences(items))清理后无法撤销。"),
                primaryButton: .destructive(Text("永久删除")) {
                    guard value.server == source else { return }
                    Task { await model.purge(items, on: value.server) }
                }, secondaryButton: .cancel(Text("取消")))
        }
    }

    private func selectionSummary(_ items: [CleanupItem]) -> String {
        let count = items.reduce(0) { $0 + $1.fileCount }
        let category = items.allSatisfy { $0.kind == .rotation } ? "备份" :
            items.allSatisfy { $0.kind == .trash } ? "回收视频" : ""
        return "\(items.count) 项\(category)，共 \(count) 个文件"
    }

    private func consequences(_ items: [CleanupItem]) -> String {
        var text = ""
        if items.contains(where: { $0.kind == .rotation }) { text += "保留当前视频，删除所选旋转前的原片备份。" }
        if items.contains(where: { $0.kind == .trash }) { text += "所选回收视频和随附字幕将被永久删除。" }
        return text
    }

    private func content(_ server: MediaServer) -> some View {
        let items = model.inventory.items
        let selected = model.selection.selected(in: items)
        return List {
            Section {
                if sources.count > 1 {
                    Picker("媒体来源", selection: Binding(get: { server.id }, set: { serverID = $0 })) {
                        ForEach(sources) { Text($0.name).tag($0.id) }
                    }.disabled(model.progress != nil && model.job == nil)
                } else {
                    Label(server.name, systemImage: server.kind.symbol).font(.subheadline.weight(.semibold))
                }
            } footer: {
                Text(server.kind == .jellyfin
                     ? "此清单包含所有用户的 Zoet 备份和回收文件。提交后由服务器后台清理，可以退出应用。"
                     : "仅检查本机记录的旋转备份。旧备份清理时需临时下载并校验。")
            }
            if let result = model.result {
                Section { Text(result).font(.subheadline).accessibilityIdentifier("cleanup.result") }
            }
            if model.requiresUpgrade {
                Label("后台清理需要 Glide 视频工具 1.4.0 或更高版本。请升级插件并重启 Jellyfin，当前清单仅供查看。", systemImage: "arrow.up.circle")
                    .font(.subheadline)
            }
            if let job = model.job {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("服务器后台清理", systemImage: "externaldrive")
                            .font(.headline)
                        ProgressView(value: Double(job.processed), total: Double(job.total)).tint(ZoetTheme.accent)
                        Text("已清理 \(job.removed) 项 · \(ByteCountFormatter.string(fromByteCount: job.removedBytes, countStyle: .file))")
                            .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        if let error = model.error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    }
                } footer: { Text("可以离开此页，稍后回来查看结果。停止后续清理时，服务器会先完成当前一组。") }
            } else if model.loading {
                Section { HStack(spacing: 12) { ProgressView(); Text(model.checkedCount == 0 ? "正在核对隐藏文件…" : "已核对 \(model.checkedCount) 项…").font(.subheadline) } }
            } else if let error = model.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle").font(.subheadline)
                    Button("重新检查") { Task { await model.scan(server) } }
                }
            } else if !items.isEmpty {
                Section {
                    CleanupOverview(items: items)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                ForEach(CleanupKind.allCases, id: \.self) { kind in
                    let group = items.filter { $0.kind == kind }.sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
                    if !group.isEmpty { section(group, kind: kind) }
                }
            } else if model.progress == nil {
                ContentUnavailableView("没有可清理的文件", systemImage: "checkmark.circle",
                    description: Text("这里只显示已核对的备份和回收文件。"))
                    .listRowBackground(Color.clear)
            }
            if model.inventory.requiresRotationUpdate && !model.requiresUpgrade {
                Label("已保护无法核对的旋转备份。请升级 Glide 视频工具到 1.4.0 或更高版本并重启 Jellyfin。", systemImage: "shield.lefthalf.filled")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if model.inventory.skipped > 0 {
                Text("另有 \(model.inventory.skipped) 项无法核对，已跳过。").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .listSectionSpacing(14).scrollContentBackground(.hidden).background(ZoetTheme.background)
        .safeAreaInset(edge: .bottom) {
            if let progress = model.progress {
                HStack(spacing: 14) {
                    ProgressView()
                    Text(progress).font(.subheadline).lineLimit(2)
                    Spacer()
                    if server.kind == .webDAV || model.job != nil {
                        Button(model.stopping ? "正在停止" : "停止后续") { model.stopAfterCurrentItem() }
                            .disabled(model.stopping).accessibilityIdentifier("cleanup.stop")
                    }
                }
                    .padding().frame(maxWidth: .infinity).background(.regularMaterial)
            } else if !items.isEmpty && !model.requiresUpgrade {
                let overLimit = server.kind == .jellyfin && selected.count > CleanupBatchRequest.maximumItems
                Button {
                    confirmation = Confirmation(server: server, items: selected)
                } label: {
                    Text(overLimit ? "一次最多清理 10,000 项，请减少选择" :
                         selected.isEmpty ? "请选择要清理的项目" : "清理 \(selectionSummary(selected)) · \(cleanupSize(selected))")
                        .font(.subheadline.bold()).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent).tint(.red).disabled(selected.isEmpty || overLimit)
                .accessibilityIdentifier("cleanup.review")
                .padding(.horizontal, 20).padding(.vertical, 10).background(.regularMaterial)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ZoetTheme.background)
    }

    private func section(_ items: [CleanupItem], kind: CleanupKind) -> some View {
        let all = items.allSatisfy { model.selection.ids.contains($0.id) }
        return Section {
            ForEach(items) { item in
                let checked = model.selection.ids.contains(item.id)
                Button { model.selection.toggle([item]) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(checked ? ZoetTheme.accent : Color.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Text(detail(item)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Text(cleanupSize([item])).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }.padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(model.progress != nil || model.requiresUpgrade)
                .accessibilityIdentifier("cleanup.item." + item.id)
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        } header: {
            HStack {
                Label(kind.title + " · \(items.count)", systemImage: kind == .rotation ? "rotate.right" : "trash")
                Spacer()
                Button(all ? "取消全选" : "全选") { model.selection.toggle(items) }
                    .disabled(model.progress != nil || model.requiresUpgrade).frame(minHeight: 44)
                    .accessibilityIdentifier("cleanup.all." + kind.rawValue)
            }
        } footer: {
            Text(kind == .rotation ? "保留当前视频。清理后无法从这些备份还原旋转前的版本。" : "视频和一起移入回收目录的字幕会同时删除。")
        }
    }

    private func detail(_ item: CleanupItem) -> String {
        let files = item.kind == .trash && item.fileCount > 1 ? "含 \(item.fileCount - 1) 个字幕" : "\(item.fileCount) 个文件"
        guard let stamp = item.createdAt else { return files }
        let date = (try? Date(stamp, strategy: .iso8601.time(includingFractionalSeconds: true))) ?? (try? Date(stamp, strategy: .iso8601))
        guard let date else { return files }
        return date.formatted(date: .numeric, time: .shortened) + " · " + files
    }
}

private func cleanupSize(_ items: [CleanupItem]) -> String {
    ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.bytes }, countStyle: .file)
}

private struct CleanupOverview: View {
    let items: [CleanupItem]
    var body: some View {
        let backups = items.filter { $0.kind == .rotation }
        let trash = items.filter { $0.kind == .trash }
        let fraction = Double(backups.reduce(0) { $0 + $1.bytes }) / Double(max(1, items.reduce(0) { $0 + $1.bytes }))
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("预计可释放").font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "externaldrive.fill").font(.title2)
            }.foregroundStyle(.white.opacity(0.82))
            Text(cleanupSize(items)).font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.orange)
                    Rectangle().fill(Color.mint).frame(width: proxy.size.width * fraction)
                }.clipShape(Capsule())
            }.frame(height: 9).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { legend(backups, trash) }
                VStack(alignment: .leading, spacing: 6) { legend(backups, trash) }
            }
        }
        .padding(20).foregroundStyle(.white)
        .background(cleanupGradient, in: RoundedRectangle(cornerRadius: 22))
    }

    @ViewBuilder private func legend(_ backups: [CleanupItem], _ trash: [CleanupItem]) -> some View {
        if !backups.isEmpty { key("旋转备份 " + cleanupSize(backups), color: .mint) }
        if !trash.isEmpty { key("回收视频 " + cleanupSize(trash), color: .orange) }
    }
    private func key(_ label: String, color: Color) -> some View {
        HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); Text(label).font(.caption.weight(.medium)) }
    }
}

var cleanupGradient: LinearGradient {
    LinearGradient(colors: [Color(red: 0.07, green: 0.15, blue: 0.26), Color(red: 0.05, green: 0.31, blue: 0.35)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct CleanupShortcut: View {
    let library: LibraryStore
    var body: some View {
        NavigationLink { MediaCleanupView(library: library) } label: {
            HStack(spacing: 12) {
                ZoetSettingsIcon("externaldrive.badge.checkmark", tint: ZoetTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("空间清理")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(library.cleanup.progress ?? library.cleanup.result ?? "管理服务器上的旋转备份和回收视频")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, 3)
        }
        .accessibilityIdentifier("workspace.cleanup")
        .listRowBackground(ZoetTheme.panel)
    }
}
