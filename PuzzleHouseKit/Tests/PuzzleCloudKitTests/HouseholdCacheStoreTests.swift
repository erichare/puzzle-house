import XCTest
import PuzzleCore
@testable import PuzzleCloudKit

final class HouseholdCacheStoreTests: XCTestCase {

    private var tmpDir: URL!
    private var store: HouseholdCacheStore!

    override func setUpWithError() throws {
        tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hcache-\(UUID().uuidString)")
        store = HouseholdCacheStore(container: AppGroupContainer(baseURL: tmpDir))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    private func sampleSnapshot(
        schemaVersion: Int = HouseholdCacheSnapshot.currentSchemaVersion
    ) -> HouseholdCacheSnapshot {
        let house = Household(id: "h1", name: "Family", iconEmoji: "🏠", createdByUserID: "me")
        let day = PuzzleDay(year: 2026, month: 5, day: 19)
        let result = PuzzleResult(
            householdID: "h1", authorUserID: "me",
            gameID: "wordle", puzzleNumber: 1247, puzzleDay: day,
            rawScore: .guesses(used: 3, outOf: 6, solved: true), rawPayload: ""
        )
        return HouseholdCacheSnapshot(
            schemaVersion: schemaVersion,
            currentUserID: "me",
            households: [house],
            selectedHouseholdID: "h1",
            members: [Membership(householdID: "h1", userID: "me", displayName: "Me", role: .owner)],
            todayResults: [result],
            recentResults: [result],
            reactions: [],
            dayISO: day.isoString,
            updatedAt: Date(timeIntervalSince1970: 1_747_000_000)
        )
    }

    func testMissingSnapshotIsNil() {
        XCTAssertNil(store.read())
    }

    func testRoundTripPreservesContents() {
        let snap = sampleSnapshot()
        store.write(snap)
        let read = store.read()
        XCTAssertEqual(read?.currentUserID, "me")
        XCTAssertEqual(read?.households.map(\.id), ["h1"])
        XCTAssertEqual(read?.selectedHouseholdID, "h1")
        XCTAssertEqual(read?.members.count, 1)
        XCTAssertEqual(read?.todayResults.count, 1)
        XCTAssertEqual(read?.recentResults.count, 1)
        XCTAssertEqual(read?.dayISO, "2026-05-19")
    }

    func testIncompatibleSchemaVersionIsDiscarded() {
        store.write(sampleSnapshot(schemaVersion: 0))   // older/incompatible
        XCTAssertNil(store.read(), "A snapshot from an incompatible schema must be ignored")
    }

    func testClearRemovesSnapshot() {
        store.write(sampleSnapshot())
        XCTAssertNotNil(store.read())
        store.clear()
        XCTAssertNil(store.read())
    }

    func testClearOfMissingIsHarmless() {
        store.clear()   // no throw, no crash
        XCTAssertNil(store.read())
    }
}
