import XCTest
@testable import GlideCore

final class RotationQueueTests: XCTestCase {
    func testHistoricalCoverEligibilityAndRevision() throws {
        var folder = MediaFolder(id: "nested", name: "合辑", primaryImageTag: "old")
        XCTAssertTrue(folder.checksRotationCover)
        folder.isLocked = true
        XCTAssertFalse(folder.checksRotationCover)
        folder.isLocked = nil
        folder.isLibrary = true
        XCTAssertFalse(folder.checksRotationCover)
        folder.primaryImageTag = nil
        XCTAssertTrue(folder.checksRotationCover)
        folder.collectionType = "movies"
        XCTAssertFalse(folder.checksRotationCover)
        folder.collectionType = "tvshows"
        XCTAssertFalse(folder.checksRotationCover)
        let old = try JSONDecoder().decode(MediaFolder.self, from: Data(#"{"id":"old","name":"旧目录","isLibrary":false,"primaryImageTag":"x"}"#.utf8))
        XCTAssertTrue(old.checksRotationCover)
        let digest = String(repeating: "b", count: 64)
        XCTAssertTrue(FolderRotationCover(folderId: "folder", itemId: UUID().uuidString, revision: digest).valid)
        XCTAssertFalse(FolderRotationCover(folderId: "folder", itemId: "../other", revision: digest).valid)
        XCTAssertFalse(FolderRotationCover(folderId: "folder", itemId: "id", revision: "partial").valid)
    }

    func testFolderArtworkTracksCommittedPrimaryRevisionIncludingRestore() {
        func image(_ version: String?, source: String = "ab01", restored: Bool = false) -> String? {
            RotationItemState(itemId: "ab-01", mediaSourceId: "other", state: "completed", stage: "completed",
                progress: 100, errorCode: nil, revision: version, restored: restored, jobId: nil,
                previewMediaSourceId: source).previewRevision(for: "AB01")
        }
        XCTAssertNil(image(nil))
        XCTAssertNil(image("rotated", source: "different"))
        XCTAssertEqual(image("rotated"), "rotated")
        XCTAssertEqual(image("restored", restored: true), "restored")
    }

    func testBatchGatePreservesSingleSaveCompatibility() throws {
        let decoder = JSONDecoder()
        func capability(_ version: String) throws -> JellyfinRotationCapability {
            try decoder.decode(JellyfinRotationCapability.self, from: Data("{\"protocolVersion\":1,\"pluginVersion\":\"\(version)\",\"available\":true}".utf8))
        }
        XCTAssertTrue(try capability("1.0.3").supportsSafePublication)
        XCTAssertFalse(try capability("1.0.3").supportsBatchRotation)
        XCTAssertTrue(try capability("1.1.0").supportsBatchRotation)
        XCTAssertFalse(try capability("1.1.0-preview").supportsBatchRotation)
    }
    @MainActor func testBatchCollectionRejectsOversizedScopeBeforeLoadingRemainingPages() async throws {
        var requests: [Int] = []
        do {
            _ = try await ScopedQueueCollector.pages(limit: 1000, fetch: { start in
                requests.append(start)
                return VideoPage(videos: [], total: 1001, nextIndex: 200)
            }, progress: { _ in XCTFail("Oversized scope must not publish partial selection") })
            XCTFail("Expected limit rejection")
        } catch { XCTAssertTrue(error.localizedDescription.contains("1,000")) }
        XCTAssertEqual(requests, [0])
    }
    func testQueueSnapshotDecodesUncertainAndCancelledCountsWithoutTreatingThemAsSaved() throws {
        let json = """
        {"batchId":"00000000-0000-0000-0000-000000000001","requestId":"00000000-0000-0000-0000-000000000002","quarterTurns":1,"state":"needs_verification","total":10,"completed":3,"failed":1,"remaining":2,"cancelled":3,"needsVerification":1,"updatedAt":"2026-11-11T00:00:00Z","current":null,"items":null}
        """
        let batch = try JSONDecoder().decode(RotationBatch.self, from: Data(json.utf8))
        XCTAssertEqual(batch.completed, 3)
        XCTAssertEqual(batch.finishedCount + batch.remaining, batch.total)
        XCTAssertFalse(batch.active)
        XCTAssertEqual(batch.stateTitle, "需要核对")
    }
    func testFormatFailuresGiveDistinctReasonsAndOnlyExposeKnownCodes() {
        func entry(_ code: String) -> RotationBatchEntry {
            RotationBatchEntry(itemId: "1", mediaSourceId: nil, title: "video", state: "failed",
                               jobId: nil, errorCode: code, stage: nil, progress: 0)
        }
        let cases = ["unsupported_format": "MP4", "invalid_container": "封装结构",
                     "multiple_video_tracks": "多条视频轨", "unsupported_matrix": "方向矩阵"]
        for (code, hint) in cases {
            XCTAssertEqual(entry(code).formatErrorCode, code)
            XCTAssertTrue(JellyfinRotationFailure.code(code).localizedDescription.contains(hint))
        }
        XCTAssertNil(entry("/private/video.mp4?token=secret").formatErrorCode)
    }

    func testContainerFailureDetailsAreOptionalBoundedAndPathFree() throws {
        let json = #"{"itemId":"1","title":"example","state":"failed","errorCode":"invalid_container","progress":0,"failureCode":"trak.bounds"}"#
        var entry = try JSONDecoder().decode(RotationBatchEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.formatErrorCode, "invalid_container · trak.bounds")
        XCTAssertTrue(entry.failureDescription?.contains("轨道中有数据块超出边界") == true)
        XCTAssertEqual(JellyfinRotationFailure.server("invalid_container", failureCode: "root.no_moov").primaryCode, "invalid_container")
        XCTAssertTrue(JellyfinRotationFailure.server("invalid_container", failureCode: "root.no_moov").localizedDescription.contains("影片头"))
        for value in [nil, "trak.bounds.", "root.secret", "file.bounds", "/private/video.mp4?token=secret"] {
            entry.failureCode = value
            XCTAssertEqual(entry.formatErrorCode, "invalid_container")
            XCTAssertEqual(entry.failureDescription, JellyfinRotationFailure.code("invalid_container").localizedDescription)
        }
        XCTAssertEqual(JellyfinRotationFailure.server("uncertain_commit", failureCode: "trak.bounds").primaryCode, "uncertain_commit")
    }

    func testStableSubmissionIdentitySurvivesPersistence() throws {
        let request = RotationBatchRequest(requestId: UUID(), quarterTurns: 3, items: [RotationBatchItem(itemId: UUID().uuidString, title: "原创短片")])
        let persisted = try JSONEncoder().encode(request)
        XCTAssertEqual(try JSONDecoder().decode(RotationBatchRequest.self, from: persisted), request)
        let text = String(decoding: persisted, as: UTF8.self)
        XCTAssertFalse(text.contains("token")); XCTAssertFalse(text.contains("/media/")); XCTAssertFalse(text.contains("password"))
    }
}
