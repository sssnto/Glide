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

    func purge(_ item: CleanupItem) async throws {
        if let webDAV {
            guard Credentials.read(server.id) != nil else { throw MediaError.message("请先重新登录 WebDAV。") }
            try await webDAV.purgeBackup(item)
            return
        }
        let result: CleanupItem = try await JellyfinRotationClient.request(
            server: server, path: "Cleanup", method: "POST", body: JSONEncoder().encode(item.request)
        )
        guard result.id == item.id, result.version == item.version else {
            throw MediaError.message("未能确认服务器结果，请重新检查。")
        }
    }

    static func message(_ error: Error) -> String {
        guard case JellyfinRotationFailure.code(let code) = error else { return error.localizedDescription }
        switch code {
        case "plugin_missing", "plugin_update_required": return "请在 Jellyfin 安装或升级 Glide 视频工具至 1.3.1 或更高版本，重启服务器后再试。"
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
    func stopAfterCurrentItem() { stopping = true }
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
        guard progress == nil else { return }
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
            let data = try await MediaCleanupService(server: server).preview { count in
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
        var removed: Int64 = 0
        var count = 0
        var reason: String?
        stopping = false
        for (index, item) in confirmed.enumerated() {
            if stopping || Task.isCancelled { reason = "已停止后续清理。"; break }
            progress = "正在清理 \(index + 1)/\(confirmed.count) · \(item.title)"
            do {
                try await service.purge(item)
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
