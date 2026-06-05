import XCTest
import PuzzleCore
import PuzzleCloudKit
@testable import PuzzleHouseApp

/// Backup, undo, and restore behavior for `HouseholdStore`. Clock fixed to
/// 2026-05-19 so "today" is stable.
@MainActor
final class HouseholdStoreBackupTests: XCTestCase {

    private nonisolated static func fixedNow() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 19; c.hour = 12
        c.timeZone = .current
        return Calendar(identifier: .gregorian).date(from: c)!
    }
    private let today = PuzzleDay(year: 2026, month: 5, day: 19)

    private func owner(_ uid: String, in hid: String) -> Membership {
        Membership(
            id: Membership.deterministicID(householdID: hid, userID: uid),
            householdID: hid, userID: uid, displayName: uid, role: .owner
        )
    }

    private func result(_ hid: String, uid: String, puzzle: Int) -> PuzzleResult {
        PuzzleResult(
            id: PuzzleResult.deterministicID(authorUserID: uid, gameID: "wordle", puzzleNumber: puzzle),
            householdID: hid, authorUserID: uid,
            gameID: "wordle", puzzleNumber: puzzle, puzzleDay: today,
            rawScore: .guesses(used: 3, outOf: 6, solved: true), rawPayload: ""
        )
    }

    private func makeStore(
        service: any CloudKitServicing,
        archive: ResultArchiveStore? = nil,
        backup: BackupStore? = nil
    ) -> HouseholdStore {
        HouseholdStore(
            service: service,
            notifications: FakeNotificationService(),
            archiveStore: archive,
            backupStore: backup,
            now: { Self.fixedNow() }
        )
    }

    // MARK: makeBackup

    func testMakeBackupGathersSelectedHousehold() async {
        let service = FakeCloudKitService(
            households: [Household(id: "h1", name: "Home", createdByUserID: "me")],
            members: ["h1": [owner("me", in: "h1")]],
            resultsByDay: ["h1": [today: [result("h1", uid: "me", puzzle: 1)]]]
        )
        let store = makeStore(service: service)
        await store.bootstrap()

        let backup = store.makeBackup()
        XCTAssertEqual(backup?.household.id, "h1")
        XCTAssertEqual(backup?.members.count, 1)
        XCTAssertEqual(backup?.results.count, 1)
        XCTAssertEqual(backup?.schemaVersion, HouseholdBackup.currentSchemaVersion)
    }

    // MARK: Undo

    func testDeleteResultSetsUndoMarkerAndRestoreReSubmits() async throws {
        let r = result("h1", uid: "me", puzzle: 1)
        let service = FakeCloudKitService(
            households: [Household(id: "h1", name: "Home", createdByUserID: "me")],
            members: ["h1": [owner("me", in: "h1")]],
            resultsByDay: ["h1": [today: [r]]]
        )
        let store = makeStore(service: service)
        await store.bootstrap()
        XCTAssertEqual(store.todayResults.count, 1)

        try await store.deleteResult(r)
        XCTAssertEqual(store.recentlyDeletedResult?.id, r.id, "Undo marker set on delete")
        XCTAssertTrue(store.todayResults.isEmpty)
        let cleared = try await service.results(in: "h1", on: today)
        XCTAssertTrue(cleared.isEmpty, "Removed from CloudKit")

        try await store.restoreResult(r)
        XCTAssertNil(store.recentlyDeletedResult, "Marker cleared after undo")
        let restored = try await service.results(in: "h1", on: today)
        XCTAssertEqual(restored.count, 1, "Re-submitted to CloudKit")
        XCTAssertEqual(store.todayResults.count, 1, "Back on screen")
    }

    func testClearRecentlyDeletedResultDismissesMarker() async throws {
        let r = result("h1", uid: "me", puzzle: 1)
        let service = FakeCloudKitService(
            households: [Household(id: "h1", name: "Home", createdByUserID: "me")],
            members: ["h1": [owner("me", in: "h1")]],
            resultsByDay: ["h1": [today: [r]]]
        )
        let store = makeStore(service: service)
        await store.bootstrap()

        try await store.deleteResult(r)
        XCTAssertNotNil(store.recentlyDeletedResult)
        store.clearRecentlyDeletedResult()
        XCTAssertNil(store.recentlyDeletedResult)
    }

    // MARK: Restore

    func testRestoreRebuildsHouseholdWithRewrittenIDs() async throws {
        let oldID = "household-old"
        let backup = HouseholdBackup(
            exportedAt: Self.fixedNow(),
            household: Household(
                id: oldID, name: "Family", iconEmoji: "👪",
                timeZoneIdentifier: "America/Chicago", createdByUserID: "mom"
            ),
            members: [owner("mom", in: oldID), owner("me", in: oldID)],
            results: [result(oldID, uid: "mom", puzzle: 1), result(oldID, uid: "me", puzzle: 1)],
            reactions: []
        )
        let service = FakeCloudKitService(userID: "me")
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("restore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = AppGroupContainer(baseURL: dir)
        let store = makeStore(
            service: service,
            archive: ResultArchiveStore(container: container),
            backup: BackupStore(container: container)
        )
        await store.bootstrap()

        let outcome = try await store.restore(from: backup)
        let new = outcome.household

        XCTAssertEqual(outcome.totalResults, 2)
        XCTAssertEqual(outcome.restoredResults, 2, "All results re-submitted")
        XCTAssertTrue(outcome.isComplete)
        XCTAssertNotEqual(new.id, oldID, "Restored into a fresh zone")
        XCTAssertEqual(new.name, "Family")
        XCTAssertEqual(store.selectedHouseholdID, new.id, "Switched to the restored house")

        let restoredResults = try await service.allResults(in: new.id)
        XCTAssertEqual(restoredResults.count, 2)
        XCTAssertTrue(restoredResults.allSatisfy { $0.householdID == new.id }, "Results relocated")
        XCTAssertEqual(Set(restoredResults.map(\.authorUserID)), ["mom", "me"], "Authorship preserved")

        let roster = try await service.members(in: new.id)
        XCTAssertTrue(roster.contains { $0.userID == "mom" && $0.householdID == new.id },
                      "Other member's roster entry restored under the new id")
    }

    func testRestorableBackupsExcludesLiveHouses() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("restorable-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = AppGroupContainer(baseURL: dir)
        let backupStore = BackupStore(container: container)
        // One backup for a live house, one for a vanished house.
        backupStore.write(HouseholdBackup(
            exportedAt: Self.fixedNow(),
            household: Household(id: "h-live", name: "Live", createdByUserID: "me"),
            members: [], results: [], reactions: []
        ))
        backupStore.write(HouseholdBackup(
            exportedAt: Self.fixedNow(),
            household: Household(id: "h-gone", name: "Gone", createdByUserID: "me"),
            members: [], results: [], reactions: []
        ))
        let service = FakeCloudKitService(
            households: [Household(id: "h-live", name: "Live", createdByUserID: "me")],
            members: ["h-live": [owner("me", in: "h-live")]]
        )
        let store = makeStore(service: service, backup: backupStore)
        await store.bootstrap()

        let restorable = store.restorableBackups()
        XCTAssertEqual(restorable.map(\.household.id), ["h-gone"],
                       "Only houses absent from the live list are offered for restore")
    }

    func testRestoringOrphanBackupClearsItFromRestorable() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("orphan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = AppGroupContainer(baseURL: dir)
        let backupStore = BackupStore(container: container)
        let goneID = "household-gone"
        backupStore.write(HouseholdBackup(
            exportedAt: Self.fixedNow(),
            household: Household(id: goneID, name: "Gone", createdByUserID: "me"),
            members: [owner("me", in: goneID)],
            results: [result(goneID, uid: "me", puzzle: 1)],
            reactions: []
        ))
        let service = FakeCloudKitService(userID: "me")
        let store = makeStore(
            service: service,
            archive: ResultArchiveStore(container: container),
            backup: backupStore
        )
        await store.bootstrap()
        XCTAssertEqual(store.restorableBackups().map(\.household.id), [goneID])

        let orphan = backupStore.read(householdID: goneID)!
        _ = try await store.restore(from: orphan)

        XCTAssertNil(backupStore.read(householdID: goneID), "Superseded orphan cleared")
        XCTAssertTrue(store.restorableBackups().isEmpty, "Not offered again → no duplicate restore")
    }

    func testSwitchingHouseholdClearsPendingUndo() async throws {
        let r = result("h1", uid: "me", puzzle: 1)
        let service = FakeCloudKitService(
            userID: "me",
            households: [
                Household(id: "h1", name: "One", createdByUserID: "me"),
                Household(id: "h2", name: "Two", createdByUserID: "me"),
            ],
            members: ["h1": [owner("me", in: "h1")], "h2": [owner("me", in: "h2")]],
            resultsByDay: ["h1": [today: [r]]]
        )
        let store = makeStore(service: service)
        await store.bootstrap()
        XCTAssertEqual(store.selectedHouseholdID, "h1")

        try await store.deleteResult(r)
        XCTAssertNotNil(store.recentlyDeletedResult)

        await store.switchHousehold("h2")
        XCTAssertNil(store.recentlyDeletedResult, "Undo marker dropped when leaving the house")
    }
}
