import SwiftUI
import Observation

private struct RotationQueueEnvironmentKey: EnvironmentKey {
    static let defaultValue: RotationQueueStore? = nil
}
extension EnvironmentValues {
    var rotationQueue: RotationQueueStore? {
        get { self[RotationQueueEnvironmentKey.self] }
        set { self[RotationQueueEnvironmentKey.self] = newValue }
    }
}

struct VideoRotationStatus: View {
    var server: MediaServer?
    var itemID: String?
    @Environment(\.rotationQueue) private var store
    var body: some View {
        if let store, let server, server.kind == .jellyfin, let itemID {
            RotationStatusBadge(record: store.record(server: server, itemID: itemID))
        }
    }
}

struct RotationStatusBadge: View {
    var record: RotationItemRecord
    var body: some View {
        if let value = record.value {
            Label(value.title, systemImage: value.state == "completed" ? "checkmark.circle.fill" : "rotate.right")
                .font(.caption2.weight(.medium)).foregroundStyle(value.state == "needs_verification" || value.state == "failed" ? ZoetTheme.warning : .secondary)
                .lineLimit(1).accessibilityIdentifier("rotation.status." + value.itemId)
        }
    }
}

struct RotationStatusWatcher: ViewModifier {
    var store: RotationQueueStore
    var server: MediaServer?
    var ids: [String]
    @Environment(\.scenePhase) private var phase
    private struct Request: Equatable {
        let serverID: UUID?
        let ids: [String]
        let active: Bool
    }
    private var identity: Request { Request(serverID: server?.id, ids: ids, active: phase == .active) }
    func body(content: Content) -> some View {
        content.task(id: identity) {
            guard phase == .active, !ids.isEmpty, let server, server.kind == .jellyfin else { return }
            do { try await store.capability(server) } catch { return }
            // One bounded state request per page, rather than one request per tile.
            repeat {
                await store.refreshItems(server, ids: ids)
                let active = ids.contains { id in
                    guard let state = store.record(server: server, itemID: id).value?.state else { return false }
                    return ["queued", "running", "committing"].contains(state)
                }
                do { try await Task.sleep(for: .seconds(active ? 4 : 20)) } catch { return }
            } while !Task.isCancelled
        }
    }
}

struct RotationQueueView: View {
    var library: LibraryStore
    var server: MediaServer
    @Environment(\.scenePhase) private var phase
    @State private var error: String?
    @State private var confirmClearHistory = false
    private var clearableBatches: [RotationBatch] { library.rotationQueue.batches.filter { !$0.active } }
    var body: some View {
        List {
            Section {
                Text(server.name).font(.subheadline.weight(.medium))
                NavigationLink { MediaCleanupView(library: library, server: server) } label: {
                    Label("清理旋转备份", systemImage: "externaldrive.badge.checkmark")
                }
                Text("在服务器逐个处理大文件；离开页面或退出 Zoet 不会中断。暂停或取消只影响尚未开始的视频，当前文件会完成保存与校验。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let error = error ?? library.rotationQueue.error { Text(error).font(.footnote).foregroundStyle(ZoetTheme.warning) }
            if library.rotationQueue.batches.isEmpty && library.rotationQueue.available {
                ContentUnavailableView("暂无旋转任务", systemImage: "rectangle.stack", description: Text("在视频列表的更多菜单中选择“批量旋转”。"))
            }
            ForEach(library.rotationQueue.batches) { batch in
                let needsAttention = batch.needsVerification > 0 || batch.failed > 0 || batch.state == "paused"
                let dismissLabel = needsAttention ? "已处理 · 移除" : "删除记录"
                NavigationLink { RotationBatchDetail(library: library, server: server, initial: batch) } label: {
                    RotationBatchSummary(batch: batch)
                }
                .accessibilityIdentifier("rotation.batch." + batch.batchId.uuidString)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if !batch.active {
                        Button(dismissLabel, role: .destructive) {
                            dismissBatch(batch)
                        }
                    }
                }
                .contextMenu {
                    if !batch.active {
                        Button(dismissLabel, systemImage: needsAttention ? "checkmark.circle" : "trash", role: .destructive) {
                            dismissBatch(batch)
                        }
                    }
                }
            }
        }.navigationTitle("旋转任务").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !clearableBatches.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清理历史") { confirmClearHistory = true }
                            .accessibilityIdentifier("rotation.queue.clear")
                    }
                }
            }
            .alert("清理全部 \(clearableBatches.count) 条已结束的旋转记录？", isPresented: $confirmClearHistory) {
                Button("取消", role: .cancel) {}
                Button("清理历史记录", role: .destructive) {
                    let ids = Set(clearableBatches.map(\.batchId))
                    library.rotationQueue.dismissFinishedBatches(server)
                    WorkspaceTaskMonitor.shared.feed.removeInMemory(serverID: server.id, rotationBatchIDs: ids)
                }
            } message: {
                Text("进行中的旋转任务会保留。此操作仅清理任务记录，不会影响服务器上的原视频。")
            }
            .refreshable { await refresh() }
            .task(id: phase) {
                guard phase == .active else { return }
                repeat {
                    await refresh()
                    do { try await Task.sleep(for: .seconds(library.rotationQueue.batches.contains(where: \.active) ? 3 : 15)) } catch { return }
                } while !Task.isCancelled
            }
    }
    private func dismissBatch(_ batch: RotationBatch) {
        library.rotationQueue.dismissBatch(server, batch: batch)
        WorkspaceTaskMonitor.shared.feed.removeInMemory(serverID: server.id, rotationBatchIDs: [batch.batchId])
    }
    private func refresh() async {
        do { try await library.rotationQueue.reconcilePending(server); error = nil }
        catch { self.error = error.localizedDescription }
        await library.rotationQueue.refresh(server)
    }
}

struct RotationOutcome: View {
    let batch: RotationBatch

    var body: some View {
        if batch.needsVerification > 0 || batch.failed > 0 {
            Label(batch.needsVerification > 0 ? "需核对" : "有未完成项", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold()).foregroundStyle(ZoetTheme.warning)
        } else {
            Text(batch.stateTitle).font(.subheadline.weight(.semibold))
                .foregroundStyle(batch.active ? ZoetTheme.accent : .secondary)
        }
    }
}

private struct RotationBatchSummary: View {
    let batch: RotationBatch
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { RotationOutcome(batch: batch); Spacer(); Text("\(batch.total) 个视频").font(.subheadline).foregroundStyle(.secondary) }
            if batch.active {
                ProgressView(value: Double(batch.finishedCount), total: Double(max(1, batch.total)))
                    .accessibilityLabel("处理进度")
            }
            Text("已保存 \(batch.completed) · 剩余 \(batch.remaining) · 未完成 \(batch.failed)").font(.subheadline).monospacedDigit()
            if batch.cancelled > 0 || batch.needsVerification > 0 {
                Text("已取消 \(batch.cancelled) · 待核对 \(batch.needsVerification)").font(.caption).foregroundStyle(.secondary)
            }
            if let current = batch.current {
                Text(current.title).font(.caption).lineLimit(2)
                Text(stageTitle(current.stage) + " · \(current.progress)%").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 5)
    }
    private func stageTitle(_ stage: String?) -> String {
        switch stage {
        case "backing_up": "正在备份原片"
        case "cleaning_backup": "正在清理原片副本"
        case "preparing": "正在旋转"
        case "verifying": "正在校验"
        case "replacing": "正在保存"
        case "waiting_playback": "等待其他播放结束"
        default: "等待服务器处理"
        }
    }
}

struct RotationBatchDetail: View {
    var library: LibraryStore
    var server: MediaServer
    var initial: RotationBatch
    var onDismissed: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var batch: RotationBatch?
    @State private var error: String?
    @State private var changing = false
    @State private var confirmAction: String?
    private var current: RotationBatch { batch ?? initial }
    var body: some View {
        List {
            Section { RotationBatchSummary(batch: current) }
            Section {
                if ["queued", "running"].contains(current.state) { Button("暂停后续任务", systemImage: "pause") { Task { await change("pause") } } }
                if current.state == "paused" { Button("继续队列", systemImage: "play") { Task { await change("resume") } } }
                if current.remaining > 0 { Button("取消尚未开始的任务", systemImage: "xmark.circle", role: .destructive) { confirmAction = "cancel" } }
                if current.failed > 0 && current.remaining == 0 && current.needsVerification == 0 {
                    Button("重试未完成的视频", systemImage: "arrow.clockwise") { confirmAction = "retry" }
                }
                if current.needsVerification > 0 {
                    Text("有文件的保存结果尚需核对。队列已暂停，请先在服务器核对原文件与备份；不要重复旋转这些视频。")
                        .font(.footnote).foregroundStyle(ZoetTheme.warning)
                }
                if !current.active {
                    Button(
                        current.needsVerification > 0 || current.failed > 0 ? "已手动处理 · 移除此任务记录" : "移除此任务记录",
                        systemImage: "trash",
                        role: .destructive
                    ) {
                        library.rotationQueue.dismissBatch(server, batch: current)
                        WorkspaceTaskMonitor.shared.feed.removeInMemory(serverID: server.id, rotationBatchIDs: [current.batchId])
                        onDismissed?()
                        dismiss()
                    }
                    .accessibilityIdentifier("rotation.batch.dismiss")
                }
                if let error { Text(error).foregroundStyle(ZoetTheme.warning).font(.footnote) }
            }.disabled(changing)
            Section("视频") {
                ForEach(current.items ?? []) { stored in
                    let entry = current.current?.itemId == stored.itemId ? current.current! : stored
                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.title).font(.subheadline).lineLimit(2)
                        HStack {
                            Text(entry.stateTitle)
                            if entry.state == "running" { Text("\(entry.progress)%").monospacedDigit() }
                        }.font(.caption).foregroundStyle(entry.state == "failed" || entry.state == "needs_verification" ? ZoetTheme.warning : .secondary)
                        if let message = entry.failureDescription { Text(message).font(.caption).foregroundStyle(.secondary) }
                        if let code = entry.formatErrorCode {
                            Text("错误码 \(code)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary).textSelection(.enabled)
                                .accessibilityIdentifier("rotation.failure.code")
                        }
                    }.padding(.vertical, 3)
                }
            }
        }.navigationTitle("旋转任务详情").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog(confirmAction == "retry" ? "重试未完成的视频？" : "取消尚未开始的任务？", isPresented: Binding(get: { confirmAction != nil }, set: { if !$0 { confirmAction = nil } }), titleVisibility: .visible) {
                Button(confirmAction == "retry" ? "重试未完成的视频" : "取消后续任务", role: .destructive) {
                    let action = confirmAction ?? "cancel"; confirmAction = nil; Task { await change(action) }
                }
            } message: { Text("已保存的视频不会重复处理；正在保存的视频会完成当前操作。") }
            .refreshable { await refresh() }
            .task(id: phase) {
                guard phase == .active else { return }
                repeat {
                    await refresh()
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                } while !Task.isCancelled
            }
    }
    private func refresh() async {
        do {
            let prior = current
            let brief = try await library.rotationQueue.detail(server, id: initial.batchId, includeItems: false)
            let result: RotationBatch
            if prior.items == nil || prior.countsKey != brief.countsKey {
                result = try await library.rotationQueue.detail(server, id: initial.batchId)
                let old = Dictionary((prior.items ?? []).map { ($0.itemId, $0.state) }, uniquingKeysWith: { _, last in last })
                let changed = (result.items ?? []).filter { old[$0.itemId] != $0.state }.map(\.itemId)
                await library.rotationQueue.refreshItems(server, ids: changed)
            } else { result = brief.carryingItems(prior.items) }
            if batch != result { batch = result }
            error = nil
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
    private func change(_ action: String) async {
        changing = true
        do { batch = try await library.rotationQueue.change(server, batch: initial.batchId, action: action); error = nil }
        catch { self.error = error.localizedDescription }
        changing = false
    }
}

/// Selection stays in the owning media grid; no second list or eager library scan.
@MainActor @Observable final class RotationInlineSelection {
    private(set) var active = false
    private(set) var selected = MediaBatchSelection()
    var turns = 1 {
        didSet { if turns != oldValue { requestID = UUID() } }
    }
    var submitting = false
    var error: String?
    private(set) var requestID = UUID()

    func begin(_ video: Video? = nil) {
        guard !submitting else { return }
        active = true
        clear()
        turns = 1
        if let video { selectLoaded([video]) }
    }

    func end() {
        guard !submitting else { return }
        clear()
        active = false
    }

    func contains(_ video: Video) -> Bool { selected.contains(video) }

    func toggle(_ video: Video) {
        guard active, !submitting else { return }
        if selected.contains(video) {
            selected.remove(video)
            requestID = UUID()
        } else { selectLoaded([video]) }
    }

    func selectLoaded(_ videos: [Video]) {
        guard active, !submitting else { return }
        let before = selected.count
        do {
            try selected.add(videos)
            if before != selected.count { requestID = UUID() }
        } catch { self.error = error.localizedDescription }
    }

    func clear() {
        guard !submitting else { return }
        selected = MediaBatchSelection()
        error = nil
        requestID = UUID()
    }
}

struct RotationSelectionMark: View {
    let selected:Bool
    var body: some View {
        Circle()
            .fill(selected ? ZoetTheme.accent : Color.black.opacity(0.42))
            .frame(width: 26, height: 26)
            .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
            .overlay {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(ZoetTheme.onAccent)
                }
            }
            .shadow(color: .black.opacity(0.24), radius: 2, y: 1)
            .padding(8).accessibilityHidden(true).allowsHitTesting(false)
    }
}

private struct RotationBatchReceipt:Identifiable {
    let server:MediaServer
    let batch:RotationBatch
    var id:UUID { batch.batchId }
}
struct RotationInlineControls: ViewModifier {
    var library:LibraryStore
    var server:MediaServer?
    var selection:RotationInlineSelection
    var loaded:[Video]
    var onPair: ((DualAnglePair) -> Void)? = nil
    @State private var confirming=false
    @State private var receipt:RotationBatchReceipt?
    @State private var fileOperation: FileOperationPresentation?
    func body(content:Content)->some View {
        content.disabled(selection.submitting)
            .safeAreaInset(edge:.bottom,spacing:0) {
                if selection.active {
                    MediaSelectionBar(selection: selection, loaded: loaded, server: server,
                                      confirmRotation: { confirming = true }, files: presentFiles, onPair: onPair)
                        .disabled(selection.submitting)
                }
            }
            .toolbar(selection.active ? .hidden:.visible,for:.tabBar)
            .preference(key: LibrarySelectionActiveKey.self, value: selection.active)
            .confirmationDialog("将选中的 \(selection.selected.count) 个视频旋转并保存？",isPresented:$confirming,titleVisibility:.visible) {
                Button("在服务器旋转并保存",role:.destructive) { Task { await submit() } }
            } message: { Text("服务器将逐个替换视频。插件 1.4.0 起，每个视频校验成功后会删除本次原片副本，无法从该备份还原。已保存过的视频仍会再旋转。退出 Zoet 后队列继续执行。") }
            .alert("无法加入旋转队列",isPresented:Binding(get:{selection.error != nil},set:{if !$0 {selection.error=nil}})) {
                Button("知道了") { selection.error=nil }
            } message: { Text(selection.error ?? "") }
            .sheet(item: $fileOperation) { value in
                if let server {
                    FileOperationComposer(library: library, server: server, operation: value.operation, videos: value.videos,
                                          onSubmitted: { selection.end() })
                }
            }
            .sheet(item:$receipt) { value in
                NavigationStack {
                    RotationBatchDetail(library:library,server:value.server,initial:value.batch,onDismissed:{ receipt=nil })
                        .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { receipt=nil } } }
                }
            }
    }
    @MainActor private func presentFiles(_ operation: FileOperation) {
        guard server?.kind == .jellyfin, selection.selected.supportsFiles else { return }
        fileOperation = FileOperationPresentation(operation: operation, videos: selection.selected.videos)
    }
    @MainActor private func submit() async {
        guard let server,!selection.submitting,!selection.selected.isEmpty else { return }
        let videos=selection.selected.videos,turns=selection.turns,requestID=selection.requestID
        selection.submitting=true;selection.error=nil
        do {
            let result=try await library.rotationQueue.submit(server,videos:videos,turns:turns,requestID:requestID)
            selection.submitting=false;selection.end();receipt=RotationBatchReceipt(server:server,batch:result)
        } catch { selection.submitting=false;selection.error=error.localizedDescription }
    }
}
