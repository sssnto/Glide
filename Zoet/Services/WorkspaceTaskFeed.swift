import Foundation
import Observation

/// Read-only cross-source polling. Each capability can fail independently.
/// An old request may not publish after a manual refresh or source change.
@MainActor @Observable
final class WorkspaceTaskFeed {
    private(set) var rotations: [WorkspaceRotationTask] = []
    private(set) var files: [WorkspaceFileTask] = []
    struct Status {
        var lastSuccess: Date?
        var failures: [String] = []
    }
    private(set) var status: [UUID: Status] = [:]
    private(set) var inFlight: [UUID: UUID] = [:]
    var hasFailures: Bool { status.values.contains { !$0.failures.isEmpty } }
    private var currentRequest: UUID?
    var refreshing: Bool { currentRequest != nil }

    func poll(library: LibraryStore) async {
        var first = true
        repeat {
            if first || !refreshing { await refresh(library: library) }
            first = false
            let busy = rotations.contains { $0.batch.active } || files.contains { $0.batch.active }
            do { try await Task.sleep(for: .seconds(busy ? 5 : 30)) }
            catch { return }
        } while !Task.isCancelled
    }

    func refresh(library: LibraryStore) async {
        let request = UUID()
        currentRequest = request
        defer { if currentRequest == request { currentRequest = nil } }
        let sources = library.servers.filter { $0.kind == .jellyfin }
        rotations.removeAll { !sources.contains($0.server) }
        files.removeAll { !sources.contains($0.server) }
        status = status.filter { id, _ in sources.contains { $0.id == id } }
        // Let a responsive server publish while a slow one is still connecting.
        await withTaskGroup(of: Void.self) { group in
            for (offset, server) in sources.enumerated() {
                if offset >= 3 { await group.next() }
                guard currentRequest == request, !Task.isCancelled else { group.cancelAll(); return }
                group.addTask { await self.refresh(server, request: request, library: library) }
            }
        }
    }

    func retry(_ server: MediaServer, library: LibraryStore) async {
        guard library.servers.contains(server), inFlight[server.id] == nil else { return }
        await refresh(server, request: nil, library: library)
    }

    private func refresh(_ server: MediaServer, request: UUID?, library: LibraryStore) async {
        guard request == nil || request == currentRequest else { return }
        let operation = UUID()
        inFlight[server.id] = operation
        defer { if inFlight[server.id] == operation { inFlight[server.id] = nil } }
        var canPublish: Bool {
            !Task.isCancelled && inFlight[server.id] == operation &&
            (request == nil || request == currentRequest) && library.servers.contains(server)
        }
        var result: [WorkspaceRotationTask] = []
        var failures: [String] = []
        var fileResult:[WorkspaceFileTask]=[]
        var seen = Set<UUID>()
        guard canPublish else { return }
        do {
            let capability:JellyfinRotationCapability=try await JellyfinRotationClient.request(server:server,path:"Capabilities")
            guard capability.protocolVersion == 1 else { throw JellyfinRotationFailure.code("protocol_unsupported") }
            guard capability.available else { throw JellyfinRotationFailure.code(capability.reason ?? "permission_denied") }
            if capability.supportsBatchRotation {
                let batches: [RotationBatch] = try await JellyfinRotationClient.request(server: server, path: "Batches")
                for batch in batches where seen.insert(batch.batchId).inserted {
                    result.append(WorkspaceRotationTask(server: server, batch: batch))
                }
            }
        } catch JellyfinRotationFailure.code("plugin_missing") {
            // File management has an independent capability endpoint.
        } catch {
            guard canPublish else { return }
            failures.append("旋转")
            // Keep the last known state when a source is temporarily unavailable.
            result.append(contentsOf:rotations.filter { $0.server.id == server.id && seen.insert($0.batch.batchId).inserted })
        }
        guard canPublish else { return }
        do {
            _ = try await FileManagementClient(server:server).capability()
            let batches = try await library.fileActions.list(server)
            fileResult.append(contentsOf:batches.map { WorkspaceFileTask(server:server,batch:$0) })
        } catch let failure as FileManagementFailure where ["plugin_missing","protocol_unsupported","file_management_disabled","permission_denied"].contains(failure.code) {
            // Older plugins and users without explicit file access have no file tasks.
        } catch {
            guard canPublish else { return }
            failures.append("文件整理")
            fileResult.append(contentsOf:files.filter { $0.server.id == server.id })
        }
        guard canPublish else { return }
        let visibleRotations = result.filter { !DismissedTasksStore.shared.isDismissed(rotation: $0.batch, server: $0.server) }
        let visibleFiles = fileResult.filter { !DismissedTasksStore.shared.isDismissed(fileBatch: $0.batch, server: $0.server) }
        rotations = (rotations.filter { $0.server.id != server.id } + visibleRotations).sorted { $0.batch.updatedAt > $1.batch.updatedAt }
        files = (files.filter { $0.server.id != server.id } + visibleFiles).sorted { $0.batch.updatedAt > $1.batch.updatedAt }
        let lastSuccess = failures.isEmpty ? Date() : status[server.id]?.lastSuccess
        status[server.id] = Status(lastSuccess: lastSuccess, failures: failures)
    }

    func dismissRotation(_ task: WorkspaceRotationTask, library: LibraryStore? = nil) {
        guard !task.batch.active else { return }
        DismissedTasksStore.shared.dismiss(rotation: task.batch, server: task.server)
        rotations.removeAll { $0.server.id == task.server.id && $0.batch.batchId == task.batch.batchId }
        library?.rotationQueue.removeFromMemory(server: task.server, batchIDs: [task.batch.batchId])
    }

    func dismissFileTask(_ task: WorkspaceFileTask) {
        guard !task.batch.active else { return }
        DismissedTasksStore.shared.dismiss(fileBatch: task.batch, server: task.server)
        files.removeAll { $0.server.id == task.server.id && $0.batch.id == task.batch.id }
    }

    func dismissBatch(
        rotations targetRotations: [WorkspaceRotationTask],
        files targetFiles: [WorkspaceFileTask],
        completedDownloads: [OfflineDownload] = [],
        library: LibraryStore? = nil
    ) {
        let clearableRotations = targetRotations.filter { !$0.batch.active }
        let clearableFiles = targetFiles.filter { !$0.batch.active }
        let clearableDownloads = completedDownloads.filter { $0.state == "已完成" }
        DismissedTasksStore.shared.dismissBatch(
            rotations: clearableRotations.map { ($0.server, $0.batch) },
            fileBatches: clearableFiles.map { ($0.server, $0.batch) },
            completedDownloads: clearableDownloads
        )
        if !clearableRotations.isEmpty {
            let removed = Set(clearableRotations.map(\.id))
            rotations.removeAll { removed.contains($0.id) }
            if let library {
                let byServer = Dictionary(grouping: clearableRotations, by: \.server.id)
                for (_, tasks) in byServer {
                    guard let server = tasks.first?.server else { continue }
                    library.rotationQueue.removeFromMemory(server: server, batchIDs: Set(tasks.map(\.batch.batchId)))
                }
            }
        }
        if !clearableFiles.isEmpty {
            let removed = Set(clearableFiles.map(\.id))
            files.removeAll { removed.contains($0.id) }
        }
    }

    func removeInMemory(serverID: UUID, rotationBatchIDs: Set<UUID> = [], fileBatchIDs: Set<UUID> = []) {
        if !rotationBatchIDs.isEmpty {
            rotations.removeAll { $0.server.id == serverID && rotationBatchIDs.contains($0.batch.batchId) }
        }
        if !fileBatchIDs.isEmpty {
            files.removeAll { $0.server.id == serverID && fileBatchIDs.contains($0.batch.id) }
        }
    }
}

struct WorkspaceRotationTask:Identifiable {
    let server:MediaServer
    let batch: RotationBatch
    var needsAttention: Bool { batch.failed > 0 || batch.needsVerification > 0 || batch.state == "paused" }
    var id: String { server.id.uuidString + batch.batchId.uuidString }
}
struct WorkspaceFileTask:Identifiable {
    let server:MediaServer
    let batch:FileActionBatch
    var id:String { server.id.uuidString+batch.id.uuidString }
}
