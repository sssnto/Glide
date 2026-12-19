import XCTest
@testable import ZoetCore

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

    func testDismissedTaskLedgerIgnoresActiveAndTracksFinishedAndAttentionBatches() throws {
        func makeRotation(
            id: UUID,
            state: String,
            completed: Int = 2,
            failed: Int = 0,
            remaining: Int = 0,
            needsVerification: Int = 0
        ) -> RotationBatch {
            RotationBatch(
                batchId: id,
                requestId: UUID(),
                quarterTurns: 1,
                state: state,
                total: completed + failed + remaining + needsVerification,
                completed: completed,
                failed: failed,
                remaining: remaining,
                cancelled: 0,
                needsVerification: needsVerification,
                updatedAt: "2026-12-19T00:00:00Z",
                current: nil,
                items: nil
            )
        }
        func makeFileBatch(
            id: UUID,
            state: String,
            completed: Int = 1,
            failed: Int = 0,
            remaining: Int = 0,
            needsVerification: Int = 0,
            refreshPending: Bool = false
        ) -> FileActionBatch {
            FileActionBatch(
                batchId: id,
                requestId: UUID(),
                operation: .move,
                destinationName: "影库",
                state: state,
                updatedAt: "2026-12-19T00:00:00Z",
                total: completed + failed + remaining + needsVerification,
                completed: completed,
                failed: failed,
                remaining: remaining,
                cancelled: 0,
                needsVerification: needsVerification,
                canRestore: false,
                refreshPending: refreshPending,
                items: []
            )
        }

        var ledger = DismissedTaskLedger()
        let scopeA = "server-a"
        let scopeB = "server-b"

        // 1. Active rotation/file batches must never be dismissed.
        for activeState in ["queued", "running", "pausing", "cancelling"] {
            let activeRotation = makeRotation(id: UUID(), state: activeState, completed: 1, remaining: 2)
            ledger.dismiss(rotation: activeRotation, scope: scopeA)
            XCTAssertFalse(ledger.isDismissed(rotation: activeRotation, scope: scopeA))
        }
        for activeState in ["queued", "running"] {
            let activeFile = makeFileBatch(id: UUID(), state: activeState, completed: 0, remaining: 2)
            ledger.dismiss(fileBatch: activeFile, scope: scopeA)
            XCTAssertFalse(ledger.isDismissed(fileBatch: activeFile, scope: scopeA))
        }

        // 2. Non-active attention & completed batches are dismissed per server scope.
        let failedRotationID = UUID()
        let failedRotation = makeRotation(id: failedRotationID, state: "failed", completed: 1, failed: 2)
        let verifyRotation = makeRotation(id: UUID(), state: "needs_verification", completed: 1, needsVerification: 1)
        let pausedRotation = makeRotation(id: UUID(), state: "paused", completed: 1, remaining: 1)
        let completedRotation = makeRotation(id: UUID(), state: "completed", completed: 3)

        for batch in [failedRotation, verifyRotation, pausedRotation, completedRotation] {
            ledger.dismiss(rotation: batch, scope: scopeA)
            XCTAssertTrue(ledger.isDismissed(rotation: batch, scope: scopeA))
            XCTAssertFalse(ledger.isDismissed(rotation: batch, scope: scopeB))
        }

        let fileBatchID = UUID()
        let verifyFileBatch = makeFileBatch(id: fileBatchID, state: "needs_verification", completed: 1, needsVerification: 1, refreshPending: true)
        let completedFileBatch = makeFileBatch(id: UUID(), state: "completed", completed: 2)
        for batch in [verifyFileBatch, completedFileBatch] {
            ledger.dismiss(fileBatch: batch, scope: scopeA)
            XCTAssertTrue(ledger.isDismissed(fileBatch: batch, scope: scopeA))
            XCTAssertFalse(ledger.isDismissed(fileBatch: batch, scope: scopeB))
        }

        // 3. Changing server state or counts resurfaces the batch automatically.
        let retriedRotation = makeRotation(id: failedRotationID, state: "failed", completed: 2, failed: 1)
        XCTAssertFalse(ledger.isDismissed(rotation: retriedRotation, scope: scopeA))
        let resumedRotation = makeRotation(id: failedRotationID, state: "running", completed: 1, failed: 0, remaining: 2)
        XCTAssertFalse(ledger.isDismissed(rotation: resumedRotation, scope: scopeA))

        let updatedFileBatch = makeFileBatch(id: fileBatchID, state: "needs_verification", completed: 1, needsVerification: 1, refreshPending: false)
        XCTAssertFalse(ledger.isDismissed(fileBatch: updatedFileBatch, scope: scopeA))

        // 4. Download logs only hide completed items and restore cleanly.
        ledger.dismissCompletedDownloadLog(id: "dl-1", state: "下载中")
        XCTAssertFalse(ledger.isDismissedDownloadLog(id: "dl-1", state: "下载中"))
        XCTAssertFalse(ledger.isDismissedDownloadLog(id: "dl-1", state: "已完成"))

        ledger.dismissCompletedDownloadLog(id: "dl-1", state: "已完成")
        XCTAssertTrue(ledger.isDismissedDownloadLog(id: "dl-1", state: "已完成"))
        XCTAssertFalse(ledger.isDismissedDownloadLog(id: "dl-1", state: "下载中"))
        XCTAssertFalse(ledger.isDismissedDownloadLog(id: "dl-1", state: "下载失败"))

        ledger.restoreDownloadLog(id: "dl-1")
        XCTAssertFalse(ledger.isDismissedDownloadLog(id: "dl-1", state: "已完成"))

        // 5. Codable JSON round-trip preserves all fields.
        ledger.dismissCompletedDownloadLog(id: "dl-2", state: "已完成")
        let encoded = try JSONEncoder().encode(ledger)
        let decoded = try JSONDecoder().decode(DismissedTaskLedger.self, from: encoded)
        XCTAssertEqual(decoded, ledger)
    }
}
