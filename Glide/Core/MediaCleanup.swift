import Foundation

enum CleanupKind: String, Decodable, CaseIterable, Sendable {
    case rotation, trash
    var title: String { self == .rotation ? "旋转备份" : "回收视频" }
}

struct CleanupItem: Identifiable, Decodable, Equatable, Sendable {
    let id: String
    let kind: CleanupKind
    let title: String
    let fileCount: Int
    let bytes: Int64
    let version: String
    let createdAt: String?

    var request: CleanupRequest { CleanupRequest(id: id, version: version) }
}

struct CleanupRequest: Encodable, Sendable {
    let id: String
    let version: String
}

struct CleanupInventory: Decodable, Sendable {
    var items: [CleanupItem] = []
    var skipped = 0
    var next: String?
    var verifiedRotation: Bool?
    var requiresRotationUpdate: Bool { verifiedRotation == false }

    mutating func protectUnverifiedBackups() {
        guard verifiedRotation != true, items.contains(where: { $0.kind == .rotation }) else { return }
        items.removeAll { $0.kind == .rotation }
        verifiedRotation = false
    }

    mutating func append(_ page: Self) throws {
        guard page.skipped >= 0, skipped <= Int.max - page.skipped,
              page.next.map({ !$0.isEmpty && $0.utf8.count <= 128 && $0 > (next ?? "") }) ?? true else {
            throw MediaError.message("清理清单分页异常，请重新检查。")
        }
        if page.requiresRotationUpdate { verifiedRotation = false }
        skipped += page.skipped
        items.append(contentsOf: page.items)
        next = page.next
    }

    func checked() throws -> Self {
        guard skipped >= 0, Set(items.map(\.id)).count == items.count,
              items.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty && !$0.version.isEmpty &&
                  $0.fileCount > 0 && $0.fileCount <= 10_001 && $0.bytes >= 0 }) else {
            throw MediaError.message("清理清单无效，请刷新后重试。")
        }
        var total: Int64 = 0
        for item in items {
            guard total <= Int64.max - item.bytes else { throw MediaError.message("文件大小超出范围。") }
            total += item.bytes
        }
        return self
    }
}

struct CleanupSelection {
    private(set) var ids: Set<String> = []

    mutating func toggle(_ group: [CleanupItem]) {
        if group.allSatisfy({ ids.contains($0.id) }) { ids.subtract(group.map(\.id)) }
        else { ids.formUnion(group.map(\.id)) }
    }

    func selected(in items: [CleanupItem]) -> [CleanupItem] {
        items.filter { ids.contains($0.id) }
    }
}

struct CleanupBatchRequest: Encodable, Sendable {
    static let maximumItems = 10_000
    let requestId: UUID
    let items: [CleanupRequest]
}

struct CleanupServerJob: Decodable, Equatable, Sendable {
    let jobId: UUID
    let requestId: UUID
    let state: String
    let total: Int
    let processed: Int
    let removed: Int
    let removedBytes: Int64
    let errorCode: String?

    var active: Bool { ["queued", "running", "stopping"].contains(state) }
    var progressTitle: String {
        switch state {
        case "queued": "服务器已接收 \(total) 项，正在排队"
        case "stopping": "正在完成当前一组文件"
        default: "服务器清理中 · \(processed)/\(total) 项"
        }
    }
    var summary: String {
        let size = ByteCountFormatter.string(fromByteCount: removedBytes, countStyle: .file)
        var text = "已清理 \(removed) 项，共 \(size)。"
        if processed > removed { text += "有 \(processed - removed) 项未确认删除。" }
        if total > processed { text += "剩余 \(total - processed) 项未处理。" }
        if state == "cancelled" { text += "已停止后续清理。" }
        switch errorCode {
        case "permission_denied": text += "管理员权限已失效，任务已停止。"
        case "file_changed", "backup_invalid", "job_missing", "outside_library":
            text += "部分文件未通过核对，请重新检查。"
        case "write_denied": text += "请检查服务器目录的写入权限。"
        case .some: text += "请重新检查剩余文件。"
        case nil: break
        }
        return text
    }
    func checked(id: UUID? = nil, request: UUID? = nil, count: Int? = nil) throws -> Self {
        guard (id == nil || jobId == id), (request == nil || requestId == request),
              (count == nil || total == count), (1...CleanupBatchRequest.maximumItems).contains(total),
              processed >= 0, processed <= total,
              removed >= 0, removed <= processed, removedBytes >= 0,
              active || ["completed", "finished", "cancelled", "failed"].contains(state),
              state != "completed" || removed == total,
              state != "finished" || processed == total,
              !active || processed < total else {
            throw MediaError.message("服务器清理进度无效，请重新检查。")
        }
        return self
    }
}
