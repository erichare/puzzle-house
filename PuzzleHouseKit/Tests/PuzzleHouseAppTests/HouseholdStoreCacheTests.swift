import XCTest
import PuzzleCore
import PuzzleCloudKit
@testable import PuzzleHouseApp

/// Cold-start cache hydration + non-destructive-refresh behavior for
/// `HouseholdStore`. The clock is fixed to 2026-05-19 so "today" is stable.
@MainActor
final class HouseholdStoreCacheTests: XCTestCase {

    private nonisolated static func fixedNow() -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 5; c.day = 19; c.hour = 12
        c.timeZone = .current
        return Calendar(identifier: .gregorian).date(from: c)!
    }
    private let todayISO = "2026-05-19"
    private let yesterdayISO = "2026-05-18"

    private func makeCacheStore() -> (store: HouseholdCacheStore, dir: URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hcache-\(UUID().uuidString)")
        return (HouseholdCacheStore(container: AppGroupContainer(baseURL: dir)), dir)
    }

    private func household(_ id: String, createdBy: String = "me") -> Household {
        Household(id: id, name: id, iconEmoji: "🏠", createdByUserID: createdBy)
    }

    private func membership(_ uid: String, in hid: String, name: String) -> Membership {
        Membership(householdID: hid, userID: uid, displayName: name, role: .owner)
    }

    private func sampleResult(_ hid: String, uid: String, day: PuzzleDay) -> PuzzleResult {
        PuzzleResult(
            householdID: hid, authorUserID: uid,
            gameID: "wordle", puzzleNumber: 1247, puzzleDay: day,
            rawScore: .guesses(used: 3, outOf: 6, solved: true), rawPayload: ""
        )
    }

    private func snapshot(
        userID: String = "me",
        households: [Household],
        selected: Household.ID?,
        members: [Membership] = [],
        todayResults: [PuzzleResult] = [],
        recentResults: [PuzzleResult] = [],
        dayISO: String
    ) -> HouseholdCacheSnapshot {
        HouseholdCacheSnapshot(
            currentUserID: userID,
            households: households,
            selectedHouseholdID: selected,
            members: members,
            todayResults: todayResults,
            recentResults: recentResults,
            reactions: [],
            dayISO: dayISO,
            updatedAt: Self.fixedNow()
        )
    }

    private func makeStore(
        service: any CloudKitServicing,
        cacheStore: HouseholdCacheStore?
    ) -> HouseholdStore {
        HouseholdStore(
            service: service,
            notifications: FakeNotificationService(),
            cacheStore: cacheStore,
            now: { Self.fixedNow() }
        )
    }

    // MARK: - hydrateFromCache (synchronous, no network)

    func testCacheHitHydratesReadyWithData() {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let today = PuzzleDay(year: 2026, month: 5, day: 19)
        cache.write(snapshot(
            households: [household("h1")],
            selected: "h1",
            members: [membership("me", in: "h1", name: "Me")],
            todayResults: [sampleResult("h1", uid: "me", day: today)],
            dayISO: todayISO
        ))
        let store = makeStore(service: FakeCloudKitService(), cacheStore: cache)

        let painted = store.hydrateFromCache()

        XCTAssertTrue(painted)
        XCTAssertEqual(store.state, .ready, "Cache hit paints instantly — no spinner")
        XCTAssertEqual(store.currentUserID, "me")
        XCTAssertEqual(store.households.map(\.id), ["h1"])
        XCTAssertEqual(store.selectedHouseholdID, "h1")
        XCTAssertEqual(store.members.count, 1)
        XCTAssertEqual(store.todayResults.count, 1)
    }

    func testCacheMissReturnsFalseAndStaysIdle() {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = makeStore(service: FakeCloudKitService(), cacheStore: cache)

        let painted = store.hydrateFromCache()

        XCTAssertFalse(painted)
        XCTAssertEqual(store.state, .idle, "No cache → caller shows the spinner")
        XCTAssertTrue(store.households.isEmpty)
    }

    func testStaleDayClearsTodayButKeepsHouseholdsAndHistory() {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let yesterday = PuzzleDay(year: 2026, month: 5, day: 18)
        cache.write(snapshot(
            households: [household("h1")],
            selected: "h1",
            members: [membership("me", in: "h1", name: "Me")],
            todayResults: [sampleResult("h1", uid: "me", day: yesterday)],
            recentResults: [sampleResult("h1", uid: "me", day: yesterday)],
            dayISO: yesterdayISO
        ))
        let store = makeStore(service: FakeCloudKitService(), cacheStore: cache)

        let painted = store.hydrateFromCache()

        XCTAssertTrue(painted)
        XCTAssertEqual(store.state, .ready)
        XCTAssertTrue(store.todayResults.isEmpty, "Yesterday's results must not show as today's")
        XCTAssertEqual(store.households.map(\.id), ["h1"], "Shell still renders")
        XCTAssertEqual(store.recentResults.count, 1, "History retained so streaks don't flicker")
    }

    // MARK: - bootstrap revalidation

    func testBootstrapAccountMismatchDiscardsOldAndAdoptsNew() async {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        cache.write(snapshot(
            userID: "old",
            households: [household("old-h", createdBy: "old")],
            selected: "old-h",
            members: [membership("old", in: "old-h", name: "Old")],
            dayISO: todayISO
        ))
        let service = FakeCloudKitService(
            userID: "new",
            households: [household("new-h", createdBy: "new")],
            members: ["new-h": [membership("new", in: "new-h", name: "Newbie")]]
        )
        let store = makeStore(service: service, cacheStore: cache)

        await store.bootstrap()

        XCTAssertEqual(store.currentUserID, "new")
        XCTAssertEqual(store.households.map(\.id), ["new-h"])
        XCTAssertFalse(store.households.contains { $0.id == "old-h" }, "Old account's house must not leak")
        XCTAssertTrue(store.members.contains { $0.userID == "new" })
        XCTAssertEqual(cache.read()?.currentUserID, "new", "Cache rewritten for the new account")
    }

    func testBootstrapSignedOutDiscardsCacheAndErrors() async {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        cache.write(snapshot(
            households: [household("h1")],
            selected: "h1",
            members: [membership("me", in: "h1", name: "Me")],
            dayISO: todayISO
        ))
        let service = FailingFakeService()
        service.shouldFailIdentity = true
        let store = makeStore(service: service, cacheStore: cache)

        await store.bootstrap()

        if case .error = store.state {} else {
            XCTFail("Signed-out launch should surface an error, got \(store.state)")
        }
        XCTAssertTrue(store.households.isEmpty, "A gone account's data must be discarded, not shown")
        XCTAssertNil(cache.read(), "On-disk cache cleared on sign-out")
    }

    func testRefreshFailureKeepsWorkingScreen() async {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let service = FakeCloudKitService(
            households: [household("h1")],
            members: ["h1": [membership("me", in: "h1", name: "Me")]]
        )
        let store = makeStore(service: service, cacheStore: cache)
        await store.bootstrap()
        XCTAssertEqual(store.state, .ready)
        XCTAssertEqual(store.members.count, 1)

        // A transient failure on a background refresh must NOT nuke the screen.
        service.shouldFailReads = true
        await store.refresh()

        XCTAssertEqual(store.state, .ready, "A failed refresh keeps the working screen")
        XCTAssertEqual(store.members.count, 1, "Stale-but-good data is retained")
    }

    func testBootstrapFailureWithNoCacheErrors() async {
        // Same failure, but a first-ever launch (no cache) has nothing to fall
        // back on — so surfacing the error is the correct behavior.
        let service = FakeCloudKitService(
            households: [household("h1")],
            members: ["h1": [membership("me", in: "h1", name: "Me")]]
        )
        service.shouldFailReads = true
        let store = makeStore(service: service, cacheStore: nil)

        await store.bootstrap()

        if case .error = store.state {} else {
            XCTFail("First-ever launch with a failing load should error, got \(store.state)")
        }
    }

    func testStaleCacheDoesNotResurrectDeletedHouse() async {
        let (cache, dir) = makeCacheStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        // Cache still lists h1 + h2, but h1 was deleted on another device.
        cache.write(snapshot(
            households: [household("h1"), household("h2")],
            selected: "h1",
            members: [membership("me", in: "h1", name: "Me")],
            dayISO: todayISO
        ))
        let service = FakeCloudKitService(
            households: [household("h2")],
            members: ["h2": [membership("me", in: "h2", name: "Me")]]
        )
        let store = makeStore(service: service, cacheStore: cache)

        await store.bootstrap()

        XCTAssertEqual(store.households.map(\.id), ["h2"])
        XCTAssertFalse(store.households.contains { $0.id == "h1" }, "Deleted house must not resurrect")
        XCTAssertEqual(store.selectedHouseholdID, "h2")
        XCTAssertEqual(cache.read()?.households.map(\.id), ["h2"], "Cache reconciled to the live list")
    }
}
