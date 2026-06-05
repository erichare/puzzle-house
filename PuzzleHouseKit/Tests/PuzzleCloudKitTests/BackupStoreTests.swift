import XCTest
import PuzzleCore
@testable import PuzzleCloudKit

final class BackupStoreTests: XCTestCase {

    private func makeStore() -> (BackupStore, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bstore-\(UUID().uuidString)")
        return (BackupStore(container: AppGroupContainer(baseURL: dir)), dir)
    }

    private func backup(
        _ id: String,
        results: Int = 0,
        exportedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> HouseholdBackup {
        HouseholdBackup(
            exportedAt: exportedAt,
            household: Household(id: id, name: id, createdByUserID: "me"),
            members: [],
            results: (0..<results).map {
                PuzzleResult(
                    householdID: id, authorUserID: "me",
                    gameID: "wordle", puzzleNumber: $0,
                    puzzleDay: PuzzleDay(year: 2026, month: 1, day: 1),
                    rawScore: .guesses(used: 3, outOf: 6, solved: true), rawPayload: ""
                )
            },
            reactions: []
        )
    }

    func testWriteReadRoundTrip() {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertTrue(store.write(backup("household-a", results: 3)))
        let read = store.read(householdID: "household-a")
        XCTAssertEqual(read?.household.id, "household-a")
        XCTAssertEqual(read?.results.count, 3)
    }

    func testReadMissingReturnsNil() {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertNil(store.read(householdID: "nope"))
    }

    func testReadAllSortedNewestFirst() {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.write(backup("household-old", exportedAt: Date(timeIntervalSince1970: 1_000)))
        store.write(backup("household-new", exportedAt: Date(timeIntervalSince1970: 2_000)))

        XCTAssertEqual(store.readAll().map(\.household.id), ["household-new", "household-old"])
    }

    func testClearRemovesOne() {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        store.write(backup("household-a"))
        store.write(backup("household-b"))

        store.clear(householdID: "household-a")

        XCTAssertNil(store.read(householdID: "household-a"))
        XCTAssertEqual(store.readAll().map(\.household.id), ["household-b"])
    }
}
