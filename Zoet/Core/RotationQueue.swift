import Foundation

struct RotationBatchItem: Codable, Equatable, Sendable {
    let itemId: String
    var mediaSourceId: String? = nil
    let title: String
}
struct RotationBatchRequest: Codable, Equatable, Sendable {
    let requestId: UUID
    let quarterTurns: Int
    let items: [RotationBatchItem]
    var deleteOriginalAfterSuccess: Bool? = nil
}
struct RotationBatchEntry: Codable, Hashable, Identifiable, Sendable {
    let itemId: String
    let mediaSourceId: String?
    let title: String
    let state: String
    let jobId: UUID?
    let errorCode: String?
    let stage: String?
    let progress: Int
    var failureCode: String? = nil
    var id: String { itemId }
    var stateTitle: String { RotationBatch.stateTitle(state) }
    private var containerIssue: RotationContainerIssue? {
        errorCode == "invalid_container" ? RotationContainerIssue(failureCode) : nil
    }
    var failureDescription: String? {
        if let containerIssue { return containerIssue.reason + "原文件已保留。" }
        return errorCode.map { JellyfinRotationFailure.code($0).localizedDescription }
    }
    // Only expose known, path-free identifiers from the server.
    var formatErrorCode: String? {
        if let containerIssue { return "invalid_container · " + containerIssue.code }
        guard let errorCode, ["unsupported_format", "invalid_container", "multiple_video_tracks", "unsupported_matrix"].contains(errorCode) else { return nil }
        return errorCode
    }
}
struct RotationBatch: Codable, Hashable, Identifiable, Sendable {
    let batchId: UUID
    let requestId: UUID
    let quarterTurns: Int
    let state: String
    let total: Int
    let completed: Int
    let failed: Int
    let remaining: Int
    let cancelled: Int
    let needsVerification: Int
    let updatedAt: String
    let current: RotationBatchEntry?
    let items: [RotationBatchEntry]?
    var id: UUID { batchId }
    var countsKey: String { "\(completed):\(failed):\(remaining):\(cancelled):\(needsVerification):\(state)" }
    func carryingItems(_ items: [RotationBatchEntry]?) -> Self {
        Self(batchId: batchId, requestId: requestId, quarterTurns: quarterTurns, state: state, total: total, completed: completed, failed: failed, remaining: remaining, cancelled: cancelled, needsVerification: needsVerification, updatedAt: updatedAt, current: current, items: items)
    }
    var active: Bool { ["queued", "running", "pausing", "cancelling"].contains(state) }
    var stateTitle: String { Self.stateTitle(state) }
    var finishedCount: Int { completed + failed + cancelled + needsVerification }
    static func stateTitle(_ state: String) -> String {
        switch state {
        case "queued": "排队中"
        case "running": "处理中"
        case "pausing": "当前文件完成后暂停"
        case "cancelling": "当前文件完成后取消"
        case "paused": "已暂停"
        case "completed": "已保存"
        case "finished": "处理结束"
        case "failed": "未完成"
        case "cancelled": "已取消"
        case "needs_verification": "需要核对"
        default: "等待更新"
        }
    }
}
struct FolderPreviewCandidate: Equatable, Sendable {
    let id: String
    let tag: String?
}

struct FolderRotationCover: Codable, Equatable, Sendable {
    let folderId: String
    let itemId: String
    let revision: String

    var valid: Bool {
        !itemId.isEmpty && itemId.utf8.count <= 64 &&
            itemId.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 } &&
            revision.utf8.count == 64 && revision.allSatisfy(\.isHexDigit)
    }

    func previewURL(on server: MediaServer) -> URL? {
        guard server.kind == .jellyfin, valid else { return nil }
        return ServerURL.endpoint(server.address, "GlideToolkit/Items/\(itemId)/RotationPreview",
                                  query: ["revision": revision])
    }
}

enum FolderCoverSource: Equatable {
    case checking, legacy, indexed(FolderRotationCover?)
}

struct RotationItemState: Codable, Equatable, Sendable {
    let itemId: String
    let mediaSourceId: String
    let state: String
    let stage: String
    let progress: Int
    let errorCode: String?
    let revision: String?
    let restored: Bool
    let jobId: UUID?
    let previewMediaSourceId: String?

    // Only the primary version may supply a directory or grid thumbnail.
    // An in-progress job may still expose the last committed revision.
    func previewRevision(for id: String) -> String? {
        func normalized(_ value: String) -> String {
            value.replacingOccurrences(of: "-", with: "").lowercased()
        }
        guard let revision, !revision.isEmpty, normalized(itemId) == normalized(id),
              normalized(previewMediaSourceId ?? mediaSourceId) == normalized(id) else { return nil }
        return revision
    }
    var title: String {
        switch state {
        case "queued": return "等待旋转"
        case "running", "committing": return "正在旋转"
        case "needs_verification": return "方向待核对"
        case "failed", "recovery_failed": return "旋转未完成"
        default:
            let alternate = mediaSourceId.replacingOccurrences(of: "-", with: "").lowercased() != itemId.replacingOccurrences(of: "-", with: "").lowercased()
            return restored ? (alternate ? "版本方向已还原" : "方向已还原") : (alternate ? "版本方向已保存" : "方向已保存")
        }
    }
}

extension JellyfinRotationCapability {
    var supportsBatchRotation: Bool {
        let parts = pluginVersion.split(separator: ".").compactMap { Int($0) }
        guard supportsSafePublication, parts.count >= 3 else { return false }
        return parts[0] > 1 || (parts[0] == 1 && parts[1] >= 1)
    }
}

struct DismissedTaskLedger: Codable, Equatable, Sendable {
    static let maxEntries = 5_000
    var rotations: [String: String] = [:]
    var fileActions: [String: String] = [:]
    var downloadLogs: Set<String> = []

    static func key(scope: String, batchId: UUID) -> String {
        "\(scope):\(batchId.uuidString.lowercased())"
    }

    static func fileSignature(_ batch: FileActionBatch) -> String {
        "\(batch.completed):\(batch.failed):\(batch.remaining):\(batch.cancelled):\(batch.needsVerification):\(batch.refreshPending ? 1 : 0):\(batch.state)"
    }

    func isDismissed(rotation batch: RotationBatch, scope: String) -> Bool {
        guard !batch.active else { return false }
        return rotations[Self.key(scope: scope, batchId: batch.batchId)] == batch.countsKey
    }

    func isDismissed(fileBatch batch: FileActionBatch, scope: String) -> Bool {
        guard !batch.active else { return false }
        return fileActions[Self.key(scope: scope, batchId: batch.batchId)] == Self.fileSignature(batch)
    }

    func isDismissedDownloadLog(id: String, state: String) -> Bool {
        state == "已完成" && downloadLogs.contains(id)
    }

    mutating func dismiss(rotation batch: RotationBatch, scope: String) {
        guard !batch.active else { return }
        rotations[Self.key(scope: scope, batchId: batch.batchId)] = batch.countsKey
        trimIfNeeded()
    }

    mutating func dismiss(fileBatch batch: FileActionBatch, scope: String) {
        guard !batch.active else { return }
        fileActions[Self.key(scope: scope, batchId: batch.batchId)] = Self.fileSignature(batch)
        trimIfNeeded()
    }

    mutating func dismissCompletedDownloadLog(id: String, state: String) {
        guard state == "已完成" else { return }
        downloadLogs.insert(id)
        trimIfNeeded()
    }

    mutating func restoreDownloadLog(id: String) {
        downloadLogs.remove(id)
    }

    private mutating func trimIfNeeded() {
        if rotations.count > Self.maxEntries {
            let overflow = rotations.count - Self.maxEntries
            for key in rotations.keys.sorted().prefix(overflow) { rotations.removeValue(forKey: key) }
        }
        if fileActions.count > Self.maxEntries {
            let overflow = fileActions.count - Self.maxEntries
            for key in fileActions.keys.sorted().prefix(overflow) { fileActions.removeValue(forKey: key) }
        }
        if downloadLogs.count > Self.maxEntries {
            let overflow = downloadLogs.count - Self.maxEntries
            for id in downloadLogs.sorted().prefix(overflow) { downloadLogs.remove(id) }
        }
    }
}
