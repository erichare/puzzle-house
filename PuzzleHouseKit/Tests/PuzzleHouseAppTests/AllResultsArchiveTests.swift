import XCTest
import PuzzleCore
import PuzzleCloudKit
@testable import PuzzleHouseApp

@MainActor
final class AllResultsArchiveTests: XCTestCase {

    private func household(_ id: String = "h1") -> Household {
        Household(id: id, name: "Family", iconEmoji: "🏠", createdByUserID: "me")
    }

    private func result(_ puzzleNumber: Int, day: PuzzleDay) -> PuzzleResult {
        PuzzleResult(
            id: PuzzleResult.deterministicID(authorUserID: "me", gameID: "wordle", puzzleNumber: puzzleNumber),
            householdID: "h1",
            authorUserID: "me",
            gameID: "wordle",
            puzzleNumber: puzzleNumber,
            puzzleDay: day,
            rawScore: .guesses(used: 3, outOf: 6, solved: true),
            rawPayload: ""
        )
    }

    private func tmpArchive() -> ResultArchiveStore {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("ph-archive-\(UUID().uuidString)", isDirectory: true)
        return ResultArchiveStore(container: AppGroupContainer(baseURL: base))
    }

    func testAllResultsBackfillsBeyondRecentWindow() async {
        let todayDay = PuzzleDay(year: 2026, month: 5, day: 19)
        let oldDay = todayDay.advanced(by: -30)   // outside the 14-day window
        let service = FakeCloudKitService(
            households: [household()],
            members: ["h1": [Membership(householdID: "h1", userID: "me", displayName: "Me", role: .owner)]],
            resultsByDay: ["h1": [todayDay: [result(100, day: todayDay)], oldDay: [result(70, day: oldDay)]]]
        )
        let store = HouseholdStore(
            service: service,
            notifications: FakeNotificationService(),
            archiveStore: tmpArchive(),
            now: { HouseholdStoreTests.fixedNow() }
        )
        await store.bootstrap()

        // The 14-day window excludes the 30-day-old result...
        XCTAssertEqual(store.recentResults.count, 1)
        // ...but the all-time archive includes both.
        XCTAssertEqual(store.allResults.count, 2)
        XCTAssertTrue(store.allResults.contains { $0.puzzleNumber == 70 })
    }

    func testStreaksCountBeyondRecentWindow() async {
        // A 20-day unbroken run — longer than the 14-day rolling window. Streaks
        // read the all-time archive, so the full run is counted rather than
        // capping at the window length (the old "15 house streak" bug, where the
        // 14-days-back-inclusive window held exactly 15 days).
        let todayDay = PuzzleDay(year: 2026, month: 5, day: 19)
        var byDay: [PuzzleDay: [PuzzleResult]] = [:]
        for offset in 0..<20 {
            let day = todayDay.advanced(by: -offset)
            byDay[day] = [result(2000 + offset, day: day)]
        }
        let service = FakeCloudKitService(
            households: [household()],
            members: ["h1": [Membership(householdID: "h1", userID: "me", displayName: "Me", role: .owner)]],
            resultsByDay: ["h1": byDay]
        )
        let store = HouseholdStore(
            service: service,
            notifications: FakeNotificationService(),
            archiveStore: tmpArchive(),
            now: { HouseholdStoreTests.fixedNow() }
        )
        await store.bootstrap()

        // The rolling window still holds only its ~2 weeks (the old streak cap)…
        XCTAssertEqual(store.recentResults.count, 15)
        // …but the all-time archive has the full run, and the streaks use it.
        XCTAssertEqual(store.allResults.count, 20)
        XCTAssertEqual(store.gameStreak(userID: "me", gameID: "wordle"), 20)
        XCTAssertEqual(store.houseStreak, 20)
    }

    func testArchivePersistsAcrossStoresWithoutRefetch() async {
        let archive = tmpArchive()
        let todayDay = PuzzleDay(year: 2026, month: 5, day: 19)
        let oldDay = todayDay.advanced(by: -30)

        let seeded = FakeCloudKitService(
            households: [household()],
            members: ["h1": [Membership(householdID: "h1", userID: "me", displayName: "Me", role: .owner)]],
            resultsByDay: ["h1": [todayDay: [result(100, day: todayDay)], oldDay: [result(70, day: oldDay)]]]
        )
        let first = HouseholdStore(
            service: seeded, notifications: FakeNotificationService(),
            archiveStore: archive, now: { HouseholdStoreTests.fixedNow() }
        )
        await first.bootstrap()
        XCTAssertEqual(first.allResults.count, 2)

        // A second store whose service has NO results still sees full history
        // from the persisted archive (proves we don't depend on a re-fetch).
        let empty = FakeCloudKitService(
            households: [household()],
            members: ["h1": [Membership(householdID: "h1", userID: "me", displayName: "Me", role: .owner)]]
        )
        let second = HouseholdStore(
            service: empty, notifications: FakeNotificationService(),
            archiveStore: archive, now: { HouseholdStoreTests.fixedNow() }
        )
        await second.bootstrap()
        XCTAssertEqual(second.allResults.count, 2)
    }
}
