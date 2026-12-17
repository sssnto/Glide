import Foundation
import Observation

struct MediaCleanupService {
    let server: MediaServer
    private let webDAV: RemoteVideoRotation?

    init(server: MediaServer) {
        self.server = server
        webDAV = server.kind == .webDAV ? RemoteVideoRotation(
            sourceID: server.id, root: server.address, authorization: MediaClient.shared.basic(server: server),
            journalDirectory: RemoteVideoRotation.transactions
        ) : nil
    }

    func preview(progress: @MainActor (Int) -> Void) async throws -> CleanupInventory {
        if let webDAV { return try await webDAV.cleanupInventory() }
        var result = CleanupInventory()
        repeat {
            try Task.checkCancellation()
            var query = ["limit": "200"]
            if let cursor = result.next { query["after"] = cursor }
            var page: CleanupInventory = try await JellyfinRotationClient.request(server: server, path: "Cleanup", query: query)
            page.protectUnverifiedBackups()
            try result.append(page)
            await progress(result.items.count)
        } while result.next != nil
        return try result.checked()
    }

    func purgeWebDAV(_ item: CleanupItem) async throws {
        guard let webDAV, Credentials.read(server.id) != nil else { throw MediaError.message("请先重新登录 WebDAV。") }
        try await webDAV.purgeBackup(item)
    }

    func recent() async throws -> [CleanupServerJob]? {
        do {
            let jobs: [CleanupServerJob] = try await JellyfinRotationClient.request(server: server, path: "Cleanup/Jobs")
            return try jobs.map { try $0.checked() }
        } catch JellyfinRotationFailure.code("plugin_missing") { return nil }
    }

    func submit(_ confirmed: [CleanupItem]) async throws -> CleanupServerJob {
        let request = CleanupBatchRequest(requestId: UUID(), items: confirmed.map(\.request))
        let body = try JSONEncoder().encode(request)
        do {
            let job: CleanupServerJob = try await JellyfinRotationClient.request(
                server: server, path: "Cleanup/Jobs", method: "POST", body: body)
            return try job.checked(request: request.requestId, count: confirmed.count)
        } catch {
            // A dropped POST response must not submit a second destructive job.
            if let jobs = try? await recent(), let job = jobs.first(where: { $0.requestId == request.requestId }) {
                return try job.checked(request: request.requestId, count: confirmed.count)
            }
            throw error
        }
    }

    func status(_ job: CleanupServerJob, stop: Bool = false) async throws -> CleanupServerJob {
        let result: CleanupServerJob = try await JellyfinRotationClient.request(
            server: server, path: "Cleanup/Jobs/\(job.jobId.uuidString)" + (stop ? "/Stop" : ""), method: stop ? "POST" : "GET")
        return try result.checked(id: job.jobId, request: job.requestId, count: job.total)
    }

    static func message(_ error: Error) -> String {
        guard case JellyfinRotationFailure.code(let code) = error else { return error.localizedDescription }
        switch code {
        case "plugin_missing", "plugin_update_required": return "请在 Jellyfin 安装或升级 Glide 视频工具至 1.4.0 或更高版本，重启服务器后再试。"
        case "permission_denied": return "只有 Jellyfin 管理员能清理服务器上的备份。请切换到管理员账号。"
        case "file_busy": return "服务器正在处理其他任务，请在任务结束后重试。"
        case "backup_invalid", "file_changed", "job_missing": return "文件或任务已变化，请重新检查后再选择。"
        case "platform_unsupported": return "当前服务器平台暂不支持空间清理。"
        default: return FileManagementFailure.message(code)
        }
    }
}

@MainActor @Observable
final class CleanupModel {
    private(set) var inventory = CleanupInventory()
    private(set) var loading = false
    private(set) var checkedCount = 0
    private(set) var stopping = false
    private(set) var job: CleanupServerJob?
    private(set) var requiresUpgrade = false
    @ObservationIgnored private var monitor: Task<Void, Never>?
    func stopAfterCurrentItem() {
        guard !stopping, let server = source else { return }
        if server.kind == .webDAV { stopping = true; return }
        guard let job, job.active else { return }
        stopping = true
        let token = revision
        Task {
            do {
                let status = try await MediaCleanupService(server: server).status(job, stop: true)
                guard revision == token, self.job?.jobId == job.jobId else { return }
                follow(status, server: server)
            } catch {
                guard revision == token, self.job?.jobId == job.jobId else { return }
                stopping = false
                self.error = "停止请求未确认，任务可能仍在运行。" + MediaCleanupService.message(error)
            }
        }
    }
    // Only status reads depend on the app. Leaving the sheet, losing network
    // access, or relaunching Glide never cancels accepted server work.
    private func follow(_ status: CleanupServerJob, server: MediaServer) {
        monitor?.cancel()
        error = nil
        selection = CleanupSelection()
        inventory = CleanupInventory()
        let token = revision
        job = status
        progress = status.progressTitle
        stopping = status.state == "stopping"
        monitor = Task { [weak self] in
            let service = MediaCleanupService(server: server)
            var latest = status
            do {
                while latest.active {
                    try await Task.sleep(for: .seconds(2))
                    latest = try await service.status(latest)
                    guard let self, !Task.isCancelled, revision == token else { return }
                    job = latest
                    progress = latest.progressTitle
                    if latest.state == "stopping" { stopping = true }
                }
                guard let self, !Task.isCancelled, revision == token else { return }
                progress = nil; stopping = false; job = nil
                result = latest.summary
                await scan(server, preserveResult: true)
            } catch {
                guard let self, !Task.isCancelled, revision == token else { return }
                progress = nil; stopping = false; job = nil
                self.error = "暂时无法查询清理进度，服务器任务可能仍在运行。请重新检查。" + MediaCleanupService.message(error)
            }
        }
    }
    private(set) var progress: String?
    private(set) var error: String?
    private(set) var result: String?
    var selection = CleanupSelection()
    private var source: MediaServer?
    private var revision = UUID()
    var lastServerID: UUID? { source?.id }
    var activeServerID: UUID? { progress == nil ? nil : lastServerID }
    var busy: Bool { loading || progress != nil }

    func scan(_ server: MediaServer, preserveResult: Bool = false) async {
        guard progress == nil || (job != nil && source != server) else { return }
        if source != server { monitor?.cancel(); job = nil; progress = nil; stopping = false; result = nil }
        requiresUpgrade = false
        let token = UUID()
        revision = token
        source = server
        selection = CleanupSelection()
        inventory = CleanupInventory()
        loading = true
        checkedCount = 0
        error = nil
        if !preserveResult { result = nil }
        defer { if revision == token { loading = false } }
        do {
            let service = MediaCleanupService(server: server)
            if server.kind == .jellyfin {
                let jobs = try await service.recent()
                guard revision == token, !Task.isCancelled else { return }
                requiresUpgrade = jobs == nil
                if let active = jobs?.first(where: { $0.active }) {
                    result = nil
                    follow(active, server: server)
                    return
                }
                if let latest = jobs?.first { result = latest.summary }
            }
            let data = try await service.preview { count in
                if self.revision == token { self.checkedCount = count }
            }
            guard revision == token, !Task.isCancelled else { return }
            inventory = data
        } catch {
            if revision == token && !Task.isCancelled { self.error = MediaCleanupService.message(error) }
        }
    }

    func purge(_ confirmed: [CleanupItem], on server: MediaServer) async {
        guard !busy, source == server, !confirmed.isEmpty,
              confirmed == selection.selected(in: inventory.items) else { return }
        let service = MediaCleanupService(server: server)
        if server.kind == .jellyfin {
            guard !requiresUpgrade, confirmed.count <= CleanupBatchRequest.maximumItems else { return }
            result = nil
            error = nil
            progress = "正在提交清理任务…"
            do {
                let status = try await service.submit(confirmed)
                follow(status, server: server)
            } catch {
                progress = nil
                selection = CleanupSelection()
                inventory = CleanupInventory()
                self.error = "未能确认提交结果，请重新检查服务器任务。" + MediaCleanupService.message(error)
            }
            return
        }
        var removed: Int64 = 0
        var count = 0
        var reason: String?
        stopping = false
        for (index, item) in confirmed.enumerated() {
            if stopping || Task.isCancelled { reason = "已停止后续清理。"; break }
            progress = "正在清理 \(index + 1)/\(confirmed.count) · \(item.title)"
            do {
                try await service.purgeWebDAV(item)
                count += 1
                removed += item.bytes
            } catch {
                reason = MediaCleanupService.message(error)
                // Stop if a request failed. A lost response may already have committed on the server.
                break
            }
        }
        progress = nil
        stopping = false
        let size = ByteCountFormatter.string(fromByteCount: removed, countStyle: .file)
        result = "已清理 \(count) 项，共 \(size)。" + (reason.map { "清理已停止，剩余项目请重新核对。\($0)" } ?? "")
        await scan(server, preserveResult: true)
    }
}
