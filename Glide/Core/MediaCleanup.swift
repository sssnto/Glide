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
