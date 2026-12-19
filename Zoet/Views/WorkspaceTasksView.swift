import Observation
import SwiftUI

@MainActor
@Observable
final class WorkspaceTaskMonitor {
    static let shared = WorkspaceTaskMonitor()
    let feed = WorkspaceTaskFeed()
    private var lastServerIDs: [UUID] = []

    static func isActiveDownload(_ entry: OfflineDownload) -> Bool {
        ["准备资料", "等待下载", "下载中", "校验中"].contains(entry.state)
    }

    static func needsAttentionDownload(_ entry: OfflineDownload) -> Bool {
        ["已暂停", "下载失败", "已中断", "文件已移除"].contains(entry.state)
    }

    var activeCount: Int {
        DownloadStore.shared.entries.lazy.filter(Self.isActiveDownload).count
            + feed.rotations.lazy.filter { $0.batch.active }.count
            + feed.files.lazy.filter { $0.batch.active }.count
    }

    var attentionCount: Int {
        DownloadStore.shared.entries.lazy.filter(Self.needsAttentionDownload).count
            + feed.rotations.lazy.filter { $0.needsAttention }.count
            + feed.files.lazy.filter { $0.batch.attention }.count
    }

    func refreshIfNeeded(library: LibraryStore) async {
        let jellyfinIDs = library.servers.filter { $0.kind == .jellyfin }.map(\.id)
        guard !jellyfinIDs.isEmpty else { return }
        if lastServerIDs != jellyfinIDs || (feed.rotations.isEmpty && feed.files.isEmpty && feed.status.isEmpty) {
            lastServerIDs = jellyfinIDs
            await feed.refresh(library: library)
        }
    }
}

enum WorkspaceDetail: Identifiable {
    case rotation(WorkspaceRotationTask)
    case files(WorkspaceFileTask)

    var id: String {
        switch self {
        case .rotation(let task): "rotation." + task.id
        case .files(let task): "files." + task.id
        }
    }

    var server: MediaServer {
        switch self {
        case .rotation(let task): task.server
        case .files(let task): task.server
        }
    }

    @ViewBuilder func view(_ library: LibraryStore, onDismissed: (() -> Void)? = nil) -> some View {
        switch self {
        case .rotation(let task): RotationBatchDetail(library: library, server: task.server, initial: task.batch, onDismissed: onDismissed)
        case .files(let task): FileActionDetailView(library: library, server: task.server, initial: task.batch, onDismissed: onDismissed)
        }
    }

    @MainActor func exists(in feed: WorkspaceTaskFeed) -> Bool {
        switch self {
        case .rotation(let task):
            feed.rotations.contains { $0.id == task.id }
        case .files(let task):
            feed.files.contains { $0.id == task.id }
        }
    }
}

struct WorkspaceTaskRoot: View {
    let library: LibraryStore
    var embedded = false
    var onDismiss: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var detail: WorkspaceDetail?
    @State private var monitor = WorkspaceTaskMonitor.shared

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 800 && sizeClass == .regular && !typeSize.isAccessibilitySize
            HStack(spacing: 0) {
                Group {
                    if embedded {
                        WorkspaceTasksView(library: library, inspect: wide ? { detail = $0 } : nil, selected: detail?.id, onDismiss: onDismiss)
                    } else {
                        NavigationStack {
                            WorkspaceTasksView(library: library, inspect: wide ? { detail = $0 } : nil, selected: detail?.id, onDismiss: onDismiss)
                        }
                    }
                }
                .frame(width: wide && detail != nil ? min(480, proxy.size.width * 0.48) : nil)
                if wide, let detail, library.servers.contains(detail.server), detail.exists(in: monitor.feed) {
                    Divider()
                    NavigationStack {
                        detail.view(library, onDismissed: { self.detail = nil })
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("收起详情") { self.detail = nil }
                                }
                            }
                    }.id(detail.id)
                }
            }
            .padding(.top, !embedded && wide && detail != nil ? WorkspaceTabInset.additionalTop(in: proxy) : 0)
            .onChange(of: wide) { _, expanded in if !expanded { detail = nil } }
            .onChange(of: library.servers) { _, servers in
                if let detail, !servers.contains(detail.server) { self.detail = nil }
            }
            .onChange(of: monitor.feed.rotations.map(\.id)) { _, _ in
                if let detail, !detail.exists(in: monitor.feed) { self.detail = nil }
            }
            .onChange(of: monitor.feed.files.map(\.id)) { _, _ in
                if let detail, !detail.exists(in: monitor.feed) { self.detail = nil }
            }
        }
    }
}

/// A cross-source, read-only overview. Mutating queue actions stay in the existing detail flow.
struct WorkspaceTasksView:View {
    let library:LibraryStore
    var inspect: ((WorkspaceDetail) -> Void)?
    var selected: String?
    var onDismiss: (() -> Void)? = nil
    @State private var downloads = DownloadStore.shared
    @State private var monitor = WorkspaceTaskMonitor.shared
    @State private var dismissed = DismissedTasksStore.shared
    private var feed: WorkspaceTaskFeed { monitor.feed }
    @State private var filter=WorkspaceTaskFilter.active
    @State private var didApplyInitialScope = false
    @State private var confirmClear: ClearAction?
    @State private var visible=false
    @State private var settingsOpen=false
    @Environment(\.scenePhase) private var phase
    private enum ClearAction: Identifiable {
        case attention, history
        var id: String { self == .attention ? "attention" : "history" }
    }
    private struct PollKey: Equatable {
        let active: Bool
        let servers: [MediaServer]
    }

    var body:some View {
        let sources = library.servers.filter { $0.kind == .jellyfin }
        let downloadsSnapshot = downloads.entries.filter { !dismissed.isDismissedDownloadLog($0) }
        let rotationTasks = feed.rotations.filter { filter.includes(active: $0.batch.active, attention: $0.needsAttention) }
        let fileTasks = feed.files.filter { filter.includes(active: $0.batch.active, attention: $0.batch.attention) }
        let downloadTasks = downloadsSnapshot.filter { filter.includes(active: Self.isActive($0), attention: Self.needsAttention($0)) }
        let activeCount = downloadsSnapshot.lazy.filter(Self.isActive).count + feed.rotations.lazy.filter { $0.batch.active }.count + feed.files.lazy.filter { $0.batch.active }.count
        let attentionCount = downloadsSnapshot.lazy.filter(Self.needsAttention).count + feed.rotations.lazy.filter { $0.needsAttention }.count + feed.files.lazy.filter { $0.batch.attention }.count

        let attentionDownloads = downloadsSnapshot.filter(Self.needsAttention)
        let attentionRotations = feed.rotations.filter { $0.needsAttention && !$0.batch.active }
        let attentionFiles = feed.files.filter { $0.batch.attention && !$0.batch.active }
        let clearableAttentionTotal = attentionDownloads.count + attentionRotations.count + attentionFiles.count

        let completedDownloads = downloadsSnapshot.filter { $0.state == "已完成" }
        let finishedRotations = feed.rotations.filter { !$0.batch.active }
        let finishedFiles = feed.files.filter { !$0.batch.active }
        let clearableHistoryTotal = completedDownloads.count + attentionDownloads.count + finishedRotations.count + finishedFiles.count

        List {
            Section {
                TaskScopePicker(selection: $filter, active: activeCount, attention: attentionCount,
                                total: downloadsSnapshot.count + feed.rotations.count + feed.files.count)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                if filter == .attention && clearableAttentionTotal > 0 {
                    Button {
                        ZoetHaptics.tap()
                        confirmClear = .attention
                    } label: {
                        HStack(spacing: 10) {
                            ZoetSettingsIcon("checkmark.circle.fill", tint: ZoetTheme.warning)
                            Text("全部标为已处理并清理（\(clearableAttentionTotal)）")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ZoetTheme.warning)
                        }
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("tasks.clear.attention")
                } else if filter == .all && clearableHistoryTotal > 0 {
                    Button(role: .destructive) {
                        ZoetHaptics.tap()
                        confirmClear = .history
                    } label: {
                        HStack(spacing: 10) {
                            ZoetSettingsIcon("trash.fill", tint: .red)
                            Text("清理全部历史任务（\(clearableHistoryTotal)）")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("tasks.clear.history")
                }
                ForEach(sources) { server in
                    if let status = feed.status[server.id], !status.failures.isEmpty {
                        HStack {
                            Label(server.name + " 的" + status.failures.joined(separator: "、") + "任务暂未更新",
                                  systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(.secondary)
                            Spacer()
                            Button("重试") { Task { await feed.retry(server, library: library) } }
                                .buttonStyle(.bordered).disabled(feed.inFlight[server.id] != nil)
                                .accessibilityIdentifier("tasks.retry." + server.id.uuidString)
                        }
                    }
                }
            }
            if downloadTasks.isEmpty && rotationTasks.isEmpty && fileTasks.isEmpty && !feed.refreshing && !feed.hasFailures {
                Section {
                    ContentUnavailableView(filter == .active ? "当前没有进行中的任务":filter == .attention ? "当前没有待处理任务":"还没有任务",systemImage:filter == .attention ? "checkmark.circle":"tray",description:Text("下载、服务器旋转和文件整理任务会集中显示在这里。"))
                }.listRowBackground(Color.clear)
            }
            if !downloadTasks.isEmpty {
                Section("下载 · \(downloadTasks.count)") {
                    ForEach(downloadTasks) { entry in
                        NavigationLink { DownloadsView(library:library) } label: { WorkspaceDownloadRow(entry:entry,library:library) }
                            .listRowBackground(ZoetTheme.panel)
                            .accessibilityIdentifier("workspace.download."+entry.id)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if !Self.isActive(entry) {
                                    if entry.state == "已完成" {
                                        Button("移除记录") { dismissed.dismissCompletedDownloadLog(entry) }
                                            .tint(.secondary)
                                    } else {
                                        Button("删除任务", role: .destructive) { downloads.remove(entry.id) }
                                    }
                                }
                            }
                            .contextMenu {
                                if !Self.isActive(entry) {
                                    if entry.state == "已完成" {
                                        Button("移除记录", systemImage: "eye.slash") { dismissed.dismissCompletedDownloadLog(entry) }
                                    } else {
                                        Button("删除任务", systemImage: "trash", role: .destructive) { downloads.remove(entry.id) }
                                    }
                                }
                            }
                    }
                }
            }
            if !rotationTasks.isEmpty {
                Section("服务器旋转 · \(rotationTasks.count)") {
                    ForEach(rotationTasks) { task in
                        let dismissLabel = task.needsAttention ? "已处理 · 移除" : "删除记录"
                        taskLink(.rotation(task)) {
                            WorkspaceRotationRow(task:task)
                        }
                        .accessibilityIdentifier("workspace.rotation."+task.batch.batchId.uuidString)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !task.batch.active {
                                Button(dismissLabel, role: .destructive) {
                                    feed.dismissRotation(task, library: library)
                                }
                                .accessibilityIdentifier("tasks.dismiss.rotation." + task.batch.batchId.uuidString)
                            }
                        }
                        .contextMenu {
                            if !task.batch.active {
                                Button(dismissLabel, systemImage: task.needsAttention ? "checkmark.circle" : "trash", role: .destructive) {
                                    feed.dismissRotation(task, library: library)
                                }
                            }
                        }
                    }
                }
            }
            if !fileTasks.isEmpty {
                Section("服务器文件整理 · \(fileTasks.count)") {
                    ForEach(fileTasks) { task in
                        let dismissLabel = task.batch.attention ? "已处理 · 移除" : "删除记录"
                        taskLink(.files(task)) {
                            VStack(alignment:.leading,spacing:4) {
                                Text(task.server.name).font(.caption).foregroundStyle(.secondary)
                                FileActionSummary(batch:task.batch)
                            }
                        }
                        .accessibilityIdentifier("workspace.fileBatch."+task.batch.id.uuidString)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !task.batch.active {
                                Button(dismissLabel, role: .destructive) {
                                    feed.dismissFileTask(task)
                                }
                                .accessibilityIdentifier("tasks.dismiss.files." + task.batch.id.uuidString)
                            }
                        }
                        .contextMenu {
                            if !task.batch.active {
                                Button(dismissLabel, systemImage: task.batch.attention ? "checkmark.circle" : "trash", role: .destructive) {
                                    feed.dismissFileTask(task)
                                }
                            }
                        }
                    }
                }
            }
            Section("管理") {
                CleanupShortcut(library: library)
                    .listRowBackground(ZoetTheme.panel)
                NavigationLink { DownloadsView(library: library) } label: {
                    HStack(spacing: 12) {
                        ZoetSettingsIcon("arrow.down.circle.fill", tint: ZoetTheme.accent)
                        Text("离线片库").foregroundStyle(.primary)
                    }
                }
                .listRowBackground(ZoetTheme.panel)
                .accessibilityIdentifier("workspace.offline")
                ForEach(sources) { server in
                    NavigationLink { FileActionHistoryView(library: library, server: server) } label: {
                        HStack(spacing: 12) {
                            ZoetSettingsIcon("folder.badge.gearshape", tint: .indigo)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("文件整理").foregroundStyle(.primary)
                                if let date = feed.status[server.id]?.lastSuccess {
                                    Text("上次更新 " + date.formatted(date: .omitted, time: .standard))
                                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                            Spacer()
                            Text(server.name).font(.subheadline).lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(ZoetTheme.panel)
                    .accessibilityIdentifier("workspace.files." + server.id.uuidString)
                }
            }
            if let message=downloads.storageError { Section { Text(message).font(.footnote).foregroundStyle(.secondary) } }
        }.listSectionSpacing(12).contentMargins(.top, 8, for: .scrollContent).scrollContentBackground(.hidden).background(ZoetTheme.background).navigationTitle("任务").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onDismiss {
                    ToolbarItem(placement: .confirmationAction) { Button("完成", action: onDismiss) }
                } else {
                    ToolbarItem(placement: .topBarTrailing) { WorkspaceSettingsButton { settingsOpen = true } }
                }
            }
            .overlay(alignment:.bottom) { if feed.refreshing && feed.rotations.isEmpty && feed.files.isEmpty { ProgressView().padding(12).background(.regularMaterial,in:Capsule()).padding() } }
            .sheet(isPresented:$settingsOpen) { WorkspaceSettingsSheet(library:library) }
            .alert(
                confirmClear == .attention
                    ? "将 \(clearableAttentionTotal) 项待处理任务标为已处理并清理？"
                    : "清理全部 \(clearableHistoryTotal) 条历史任务记录？",
                isPresented: Binding(get: { confirmClear != nil }, set: { if !$0 { confirmClear = nil } })
            ) {
                Button("取消", role: .cancel) { confirmClear = nil }
                if confirmClear == .attention {
                    Button("全部标为已处理并清理", role: .destructive) {
                        for entry in attentionDownloads { downloads.remove(entry.id) }
                        feed.dismissBatch(rotations: attentionRotations, files: attentionFiles, completedDownloads: [], library: library)
                        confirmClear = nil
                    }
                } else if confirmClear == .history {
                    Button("清理全部历史任务", role: .destructive) {
                        for entry in attentionDownloads { downloads.remove(entry.id) }
                        feed.dismissBatch(rotations: finishedRotations, files: finishedFiles, completedDownloads: completedDownloads, library: library)
                        confirmClear = nil
                    }
                }
            } message: {
                if confirmClear == .attention {
                    Text("已手动核对或无需继续处理的任务将从列表中移除，不再提示待处理。服务器上的原视频与『随身』中已下载的离线影片不会受影响。")
                } else {
                    Text("进行中的任务会保留。此操作仅清理任务记录，不会删除服务器上的视频，也不会删除『随身』中已下载的离线影片。")
                }
            }
            .refreshable { await downloads.reconcile(); await feed.refresh(library: library) }
            .task { await downloads.reconcile() }
            .onAppear {
                visible = true
                if !didApplyInitialScope {
                    didApplyInitialScope = true
                    if monitor.activeCount == 0 && monitor.attentionCount > 0 {
                        filter = .attention
                    }
                }
            }.onDisappear { visible = false }
            .task(id: PollKey(active: visible && phase == .active, servers: sources)) {
                guard visible, phase == .active else { return }
                await feed.poll(library: library)
            }
    }

    @ViewBuilder private func taskLink<Label: View>(_ item: WorkspaceDetail, @ViewBuilder label: () -> Label) -> some View {
        if let inspect {
            Button { inspect(item) } label: {
                HStack { label(); Spacer(minLength: 2); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
                    .contentShape(.rect)
            }.buttonStyle(.plain)
                .listRowBackground(selected == item.id ? ZoetTheme.accent.opacity(0.13) : ZoetTheme.panel)
        } else {
            NavigationLink { item.view(library) } label: { label() }
                .listRowBackground(ZoetTheme.panel)
        }
    }

    private static func isActive(_ entry: OfflineDownload) -> Bool { WorkspaceTaskMonitor.isActiveDownload(entry) }
    private static func needsAttention(_ entry: OfflineDownload) -> Bool { WorkspaceTaskMonitor.needsAttentionDownload(entry) }
}
private struct TaskScopePicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var selection: WorkspaceTaskFilter
    let active: Int
    let attention: Int
    let total: Int

    private func count(_ scope: WorkspaceTaskFilter) -> Int {
        switch scope {
        case .active: active
        case .attention: attention
        case .all: total
        }
    }

    var body: some View {
        let picker = Picker("任务筛选", selection: $selection) {
            ForEach(WorkspaceTaskFilter.allCases) { scope in
                Text("\(scope.rawValue) \(count(scope))").tag(scope)
                    .accessibilityLabel(scope.rawValue).accessibilityValue("\(count(scope))")
            }
        }.accessibilityIdentifier("tasks.scope")
        if typeSize.isAccessibilitySize {
            picker.pickerStyle(.menu).frame(minHeight: 44)
        } else {
            picker.pickerStyle(.segmented)
        }
    }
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
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        HStack(spacing:12) {
            VideoArtwork(video:entry.video,server:library.servers.first { $0.id == entry.serverID })
                .frame(width:52,height:70)
                .clipShape(shape)
                .overlay { shape.strokeBorder(ZoetTheme.glassBorder, lineWidth: 0.7) }
            VStack(alignment:.leading,spacing:5) {
                Text(RecommendationMediaIdentity(entry.video).title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if let episode=RecommendationMediaIdentity(entry.video).episode { Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                HStack { Text(entry.state);Spacer();Text(entry.progress,format:.percent.precision(.fractionLength(0))).monospacedDigit() }.font(.caption).foregroundStyle(.secondary)
                ProgressView(value:max(0,min(1,entry.progress))).tint(ZoetTheme.accent)
                if let message=entry.message { Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
        }.padding(.vertical,4).accessibilityElement(children:.combine)
    }
}
private struct WorkspaceRotationRow:View {
    let task:WorkspaceRotationTask
    var body:some View {
        let tint: Color = task.needsAttention ? ZoetTheme.warning : (task.batch.active ? ZoetTheme.accent : .orange)
        HStack(alignment:.top,spacing:12) {
            Image(systemName:"rotate.right").font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                .frame(width:42,height:42)
                .background(
                    LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: 11, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(tint.opacity(0.3), lineWidth: 0.8)
                }
            VStack(alignment:.leading,spacing:6) {
                HStack { Text("批量旋转").font(.subheadline.weight(.semibold));Spacer();RotationOutcome(batch: task.batch) }
                Text(task.server.name).font(.caption).foregroundStyle(.secondary)
                if task.batch.active {
                    ProgressView(value: Double(task.batch.finishedCount), total: Double(max(1, task.batch.total)))
                        .tint(ZoetTheme.accent)
                        .accessibilityLabel("处理进度")
                }
                Text("已保存 \(task.batch.completed) · 待处理 \(task.batch.remaining) · 共 \(task.batch.total) 个").font(.caption).foregroundStyle(.secondary)
                if let item=task.batch.current { Text(item.title).font(.caption).lineLimit(1) }
                if task.batch.needsVerification>0 || task.batch.failed>0 { Text("需核对 \(task.batch.needsVerification) · 未完成 \(task.batch.failed)").font(.caption).foregroundStyle(ZoetTheme.warning) }
            }
        }.padding(.vertical,5).accessibilityElement(children:.combine)
    }
}
