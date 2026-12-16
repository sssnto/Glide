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
