import Foundation
import Testing
@testable import GlideCore

struct MediaCleanupTests {
    private let backup = CleanupItem(id: "backup", kind: .rotation, title: "A", fileCount: 2, bytes: 2048, version: "1", createdAt: nil)
    private let trash = CleanupItem(id: "trash", kind: .trash, title: "B", fileCount: 1, bytes: 1024, version: "2", createdAt: nil)

    @Test func selectionIsExplicitAndScopedToOneGroup() {
        var selection = CleanupSelection()
        let items = [backup, trash]
        #expect(selection.selected(in: items).isEmpty)
        selection.toggle([backup])
        #expect(selection.selected(in: items) == [backup])
        selection.toggle([trash])
        selection.toggle([backup])
        #expect(selection.selected(in: items) == [trash])
    }

    @Test func oneRequestContainsOnlyConfirmedVersionsAndRequestID() throws {
        let batch = CleanupBatchRequest(requestId: UUID(), items: [backup.request, trash.request])
        let data = try JSONEncoder().encode(batch)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(body.keys) == ["requestId", "items"])
        #expect(body["requestId"] as? String == batch.requestId.uuidString)
        #expect(body["items"] as? [[String: String]] == [["id": "backup", "version": "1"], ["id": "trash", "version": "2"]])
    }

    @Test func validatesProgressAndSeparatesSkippedFromUnprocessed() throws {
        let job = UUID(), request = UUID()
        func status(_ state: String, removed: Int = 1) -> CleanupServerJob {
            CleanupServerJob(jobId: job, requestId: request, state: state, total: 5, processed: 3,
                             removed: removed, removedBytes: 100, errorCode: nil)
        }
        let active = try status("running").checked(id: job, request: request, count: 5)
        #expect(active.active)
        #expect(throws: (any Error).self) { try active.checked(id: UUID()) }
        #expect(throws: (any Error).self) { try active.checked(request: UUID()) }
        #expect(throws: (any Error).self) { try active.checked(count: 6) }
        #expect(throws: (any Error).self) { try status("completed").checked() }
        #expect(throws: (any Error).self) { try status("running", removed: 4).checked() }
        let stopped = try status("cancelled").checked()
        #expect(!stopped.active)
        #expect(stopped.summary.contains("2 项未确认删除") && stopped.summary.contains("2 项未处理"))
    }

    @Test func legacyServerCannotOfferUnverifiedRotationBackups() {
        var old = CleanupInventory(items: [backup, trash])
        old.protectUnverifiedBackups()
        #expect(old.items == [trash] && old.requiresRotationUpdate)
        var current = CleanupInventory(items: [backup], verifiedRotation: true)
        current.protectUnverifiedBackups()
        #expect(current.items == [backup])
    }

    @Test func cursorMustAdvanceEvenForAnEmptyPage() throws {
        var inventory = CleanupInventory()
        try inventory.append(CleanupInventory(items: [], skipped: 1, next: "rotation-a"))
        #expect(throws: (any Error).self) { try inventory.append(CleanupInventory(next: "rotation-a")) }
        try inventory.append(CleanupInventory(items: [backup], next: "rotation-b"))
        try inventory.append(CleanupInventory(items: [trash]))
        #expect(try inventory.checked().items == [backup, trash])
        #expect(inventory.skipped == 1 && inventory.next == nil)
    }

    @Test func rejectAmbiguousOrInvalidInventory() throws {
        #expect(throws: (any Error).self) { try CleanupInventory(items: [backup, backup]).checked() }
        let invalid = CleanupItem(id: "bad", kind: .trash, title: "C", fileCount: 1, bytes: Int64.max, version: "0", createdAt: nil)
        #expect(throws: (any Error).self) { try CleanupInventory(items: [backup, invalid]).checked() }
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(backup.request)) as? [String: String]
        #expect(body == ["id": "backup", "version": "1"])
    }
}
