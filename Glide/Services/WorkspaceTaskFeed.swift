import Foundation
import Observation

/// Read-only cross-source polling. Each capability can fail independently.
/// An old request may not publish after a manual refresh or source change.
@MainActor @Observable
final class WorkspaceTaskFeed {
    private(set) var rotations: [WorkspaceRotationTask] = []
    private(set) var files: [WorkspaceFileTask] = []
    private(set) var errors: [String] = []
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
        errors = []
        // Let a responsive server publish while a slow one is still connecting.
        await withTaskGroup(of: Void.self) { group in
            for (offset, server) in sources.enumerated() {
                if offset >= 3 { await group.next() }
                guard currentRequest == request, !Task.isCancelled else { group.cancelAll(); return }
                group.addTask { await self.refresh(server, request: request, library: library) }
            }
        }
    }

    private func refresh(_ server: MediaServer, request: UUID, library: LibraryStore) async {
        var result: [WorkspaceRotationTask] = []
        var failures: [String] = []
        var fileResult:[WorkspaceFileTask]=[]
        var seen = Set<UUID>()
        guard !Task.isCancelled, currentRequest == request else { return }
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
            guard !Task.isCancelled, currentRequest == request else { return }
            failures.append(server.name+"：暂时无法更新旋转任务，下拉可重试。")
            // Keep the last known state when a source is temporarily unavailable.
            result.append(contentsOf:rotations.filter { $0.server.id == server.id && seen.insert($0.batch.batchId).inserted })
        }
        guard !Task.isCancelled, currentRequest == request else { return }
        do {
            _ = try await FileManagementClient(server:server).capability()
            let batches = try await library.fileActions.list(server)
            fileResult.append(contentsOf:batches.map { WorkspaceFileTask(server:server,batch:$0) })
        } catch let failure as FileManagementFailure where ["plugin_missing","protocol_unsupported","file_management_disabled","permission_denied"].contains(failure.code) {
            // Older plugins and users without explicit file access have no file tasks.
        } catch {
            guard !Task.isCancelled, currentRequest == request else { return }
            failures.append(server.name+"：暂时无法更新文件整理任务，下拉可重试。")
            fileResult.append(contentsOf:files.filter { $0.server.id == server.id })
        }
        guard !Task.isCancelled, currentRequest == request, library.servers.contains(server) else { return }
        rotations = (rotations.filter { $0.server.id != server.id } + result).sorted { $0.batch.updatedAt > $1.batch.updatedAt }
        files = (files.filter { $0.server.id != server.id } + fileResult).sorted { $0.batch.updatedAt > $1.batch.updatedAt }
        errors += failures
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
