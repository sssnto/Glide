import Foundation

/// One selection across search results and pages. The order in review is also the submit order.
struct MediaBatchSelection {
    static let rotationLimit = 1_000
    static let fileLimit = 500

    private var ids: Set<String> = []
    private(set) var videos: [Video] = []
    var count: Int { videos.count }
    var isEmpty: Bool { videos.isEmpty }

    static func eligible(_ video: Video) -> Bool {
        video.remoteID?.isEmpty == false && video.offlineOnly != true && video.streamLinkID == nil
    }

    var supportsFiles: Bool {
        !isEmpty && count <= Self.fileLimit && videos.allSatisfy { $0.mediaType == "Video" }
    }

    var totalSize: Int64? {
        guard !isEmpty else { return nil }
        var total: Int64 = 0
        for video in videos {
            guard let size = MediaFileSize.valid(video.fileSize) else { return nil }
            let (sum, overflow) = total.addingReportingOverflow(size)
            guard !overflow else { return nil }
            total = sum
        }
        return total
    }

    func contains(_ video: Video) -> Bool { ids.contains(video.id) }

    mutating func remove(_ video: Video) {
        if ids.remove(video.id) != nil { videos.removeAll { $0.id == video.id } }
    }

    // Validate all additions before mutating. An oversized page must not select a partial batch.
    mutating func add(_ candidates: [Video]) throws {
        var added: Set<String> = []
        var additions: [Video] = []
        for video in candidates where Self.eligible(video) && !contains(video) && added.insert(video.id).inserted {
            guard count + additions.count < Self.rotationLimit else {
                throw MediaError.message("每批最多旋转 1,000 个视频，请缩小筛选范围后再选择。")
            }
            additions.append(video)
        }
        ids.formUnion(added)
        videos.append(contentsOf: additions)
    }
}

extension FileActionInspection {
    /// A count match alone cannot detect stale, duplicated or substituted server entries.
    static func ordered(_ checks: [Self], for videos: [Video]) throws -> [Self] {
        var byID: [String: Self] = [:]
        for check in checks { byID[check.itemId.lowercased()] = check }
        let mismatch = MediaError.message("服务器返回的文件与所选视频不一致，请重新核对。")
        guard !videos.isEmpty, videos.count == checks.count, byID.count == checks.count else { throw mismatch }
        return try videos.map { video in
            guard let id = video.remoteID?.lowercased(), !id.isEmpty,
                  let check = byID.removeValue(forKey: id) else { throw mismatch }
            return check
        }
    }
}
