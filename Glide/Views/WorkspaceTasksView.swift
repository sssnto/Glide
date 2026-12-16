import SwiftUI

/// A cross-source, read-only overview. Mutating queue actions stay in the existing detail flow.
struct WorkspaceTasksView:View {
    let library:LibraryStore
    @State private var downloads=DownloadStore.shared
    @State private var feed = WorkspaceTaskFeed()
    @State private var filter=WorkspaceTaskFilter.active
    @State private var visible=false
    @State private var settingsOpen=false
    @Environment(\.scenePhase) private var phase
    private struct PollKey: Equatable {
        let active: Bool
        let servers: [MediaServer]
    }

    var body:some View {
        let sources = library.servers.filter { $0.kind == .jellyfin }
        let downloadsSnapshot = downloads.entries
        let rotationTasks = feed.rotations.filter { filter.includes(active: $0.batch.active, attention: $0.needsAttention) }
        let fileTasks = feed.files.filter { filter.includes(active: $0.batch.active, attention: $0.batch.attention) }
        let downloadTasks = downloadsSnapshot.filter { filter.includes(active: Self.isActive($0), attention: Self.needsAttention($0)) }
        let activeCount = downloadsSnapshot.lazy.filter(Self.isActive).count + feed.rotations.lazy.filter { $0.batch.active }.count + feed.files.lazy.filter { $0.batch.active }.count
        let attentionCount = downloadsSnapshot.lazy.filter(Self.needsAttention).count + feed.rotations.lazy.filter { $0.needsAttention }.count + feed.files.lazy.filter { $0.batch.attention }.count

        List {
            Section {
                HStack(spacing: 12) {
                    metric(.active, value: activeCount, symbol: "arrow.triangle.2.circlepath")
                    metric(.attention, value: attentionCount, symbol: "exclamationmark.circle")
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                NavigationLink { DownloadsView(library:library) } label: {
                    Label {
                        VStack(alignment:.leading,spacing:3) {
                            Text("离线片库").font(.subheadline.weight(.semibold))
                            Text("已下载的视频、随身行程和空间管理").font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical,4)
                    } icon: { Image(systemName:"arrow.down.circle") }
                }.accessibilityIdentifier("workspace.offline")
            }
            if !sources.isEmpty {
                Section("文件整理") {
                    ForEach(sources) { server in
                        NavigationLink { FileActionHistoryView(library: library, server: server) } label: {
                            Label("移动、删除与还原 · " + server.name, systemImage: "folder.badge.gearshape")
                        }.accessibilityIdentifier("workspace.files." + server.id.uuidString)
                    }
                }
            }
            Section {
                Picker("任务筛选",selection:$filter) {
                    ForEach(WorkspaceTaskFilter.allCases) { value in Text(value.rawValue).tag(value) }
                }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top:4,leading:0,bottom:4,trailing:0))
            }
            if downloadTasks.isEmpty && rotationTasks.isEmpty && fileTasks.isEmpty && !feed.refreshing {
                Section {
                    ContentUnavailableView(filter == .active ? "当前没有进行中的任务":filter == .attention ? "当前没有待处理任务":"还没有任务",systemImage:filter == .attention ? "checkmark.circle":"tray",description:Text("下载、服务器旋转和文件整理任务会集中显示在这里。"))
                }.listRowBackground(Color.clear)
            }
            if !downloadTasks.isEmpty {
                Section("下载 · \(downloadTasks.count)") {
                    ForEach(downloadTasks) { entry in
                        NavigationLink { DownloadsView(library:library) } label: { WorkspaceDownloadRow(entry:entry,library:library) }
                            .accessibilityIdentifier("workspace.download."+entry.id)
                    }
                }
            }
            if !rotationTasks.isEmpty {
                Section("服务器旋转 · \(rotationTasks.count)") {
                    ForEach(rotationTasks) { task in
                        NavigationLink { RotationBatchDetail(library:library,server:task.server,initial:task.batch) } label: {
                            WorkspaceRotationRow(task:task)
                        }.accessibilityIdentifier("workspace.rotation."+task.batch.batchId.uuidString)
                    }
                }
            }
            if !fileTasks.isEmpty {
                Section("服务器文件整理 · \(fileTasks.count)") {
                    ForEach(fileTasks) { task in
                        NavigationLink { FileActionDetailView(library:library,server:task.server,initial:task.batch) } label: {
                            VStack(alignment:.leading,spacing:4) {
                                Text(task.server.name).font(.caption).foregroundStyle(.secondary)
                                FileActionSummary(batch:task.batch)
                            }
                        }.accessibilityIdentifier("workspace.fileBatch."+task.batch.id.uuidString)
                    }
                }
            }
            if !feed.errors.isEmpty {
                Section("连接状态") { ForEach(Array(feed.errors.enumerated()), id: \.offset) { _, message in Text(message).font(.footnote).foregroundStyle(.secondary) } }
            }
            if let message=downloads.storageError { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
        }.scrollContentBackground(.hidden).background(GlideTheme.background).navigationTitle("任务").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { WorkspaceSettingsButton { settingsOpen=true } } }
            .overlay(alignment:.bottom) { if feed.refreshing && feed.rotations.isEmpty && feed.files.isEmpty { ProgressView().padding(12).background(.regularMaterial,in:Capsule()).padding() } }
            .sheet(isPresented:$settingsOpen) { WorkspaceSettingsSheet(library:library) }
            .refreshable { await downloads.reconcile(); await feed.refresh(library: library) }
            .task { await downloads.reconcile() }
            .onAppear { visible = true }.onDisappear { visible = false }
            .task(id: PollKey(active: visible && phase == .active, servers: sources)) {
                guard visible, phase == .active else { return }
                await feed.poll(library: library)
            }
    }

    private func metric(_ target: WorkspaceTaskFilter, value: Int, symbol: String) -> some View {
        let color = target == .attention && value > 0 ? Color.orange : GlideTheme.accent
        return Button { filter = target } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(value, format: .number).font(.system(.title, design: .rounded).bold()).monospacedDigit()
                    Spacer(minLength: 0)
                    Image(systemName: symbol).foregroundStyle(color)
                }
                Text(target.rawValue).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(GlideTheme.panel, in: .rect(cornerRadius: 18))
            .overlay { if filter == target { RoundedRectangle(cornerRadius: 18).strokeBorder(color, lineWidth: 2) } }
        }
        .buttonStyle(.plain).accessibilityIdentifier("tasks.metric." + target.rawValue)
        .accessibilityAddTraits(filter == target ? .isSelected : [])
    }

    private static func isActive(_ entry:OfflineDownload)->Bool { ["准备资料","等待下载","下载中","校验中"].contains(entry.state) }
    private static func needsAttention(_ entry:OfflineDownload)->Bool { ["已暂停","下载失败","已中断","文件已移除"].contains(entry.state) }
}
private enum WorkspaceTaskFilter:String,CaseIterable,Identifiable {
    case active="进行中",attention="需处理",all="全部"
    var id:String { rawValue }
    func includes(active:Bool,attention:Bool)->Bool { self == .all || (self == .active && active) || (self == .attention && attention) }
}
private struct WorkspaceDownloadRow:View {
    let entry:OfflineDownload
    let library:LibraryStore
    var body:some View {
        HStack(spacing:12) {
            VideoArtwork(video:entry.video,server:library.servers.first { $0.id == entry.serverID }).frame(width:48,height:68).clipShape(.rect(cornerRadius:7))
            VStack(alignment:.leading,spacing:5) {
                Text(RecommendationMediaIdentity(entry.video).title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if let episode=RecommendationMediaIdentity(entry.video).episode { Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                HStack { Text(entry.state);Spacer();Text(entry.progress,format:.percent.precision(.fractionLength(0))).monospacedDigit() }.font(.caption).foregroundStyle(.secondary)
                ProgressView(value:max(0,min(1,entry.progress)))
                if let message=entry.message { Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
        }.padding(.vertical,4).accessibilityElement(children:.combine)
    }
}
private struct WorkspaceRotationRow:View {
    let task:WorkspaceRotationTask
    var body:some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:"rotate.right").font(.title3).foregroundStyle(.tint).frame(width:44,height:44).background(GlideTheme.accent.opacity(0.08),in:.rect(cornerRadius:10))
            VStack(alignment:.leading,spacing:6) {
                HStack { Text("批量旋转").font(.subheadline.weight(.semibold));Spacer();Text(task.batch.stateTitle).font(.caption).foregroundStyle(.secondary) }
                Text(task.server.name).font(.caption).foregroundStyle(.secondary)
                ProgressView(value:Double(task.batch.finishedCount),total:Double(max(1,task.batch.total)))
                Text("已保存 \(task.batch.completed) · 待处理 \(task.batch.remaining) · 共 \(task.batch.total) 个").font(.caption).foregroundStyle(.secondary)
                if let item=task.batch.current { Text(item.title).font(.caption).lineLimit(1) }
                if task.batch.needsVerification>0 || task.batch.failed>0 { Text("需核对 \(task.batch.needsVerification) · 未完成 \(task.batch.failed)").font(.caption).foregroundStyle(.orange) }
            }
        }.padding(.vertical,5).accessibilityElement(children:.combine)
    }
}
