import XCTest
@testable import PuzzleCore

final class HouseholdBackupTests: XCTestCase {

    private let hid = "household-1"
    // Whole-second timestamps so the millisecond-precision JSON codec round-trips
    // exactly — `Date()` defaults carry sub-millisecond bits that would break the
    // equality check after encode/decode (a storage-only precision loss).
    private let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    private func sample() -> HouseholdBackup {
        HouseholdBackup(
            exportedAt: fixedDate,
            household: Household(
                id: hid, name: "Smith Family", iconEmoji: "🏠",
                timeZoneIdentifier: "America/Chicago", createdByUserID: "me",
                createdAt: fixedDate
            ),
            members: [
                Membership(
                    id: Membership.deterministicID(householdID: hid, userID: "me"),
                    householdID: hid, userID: "me", displayName: "Me", role: .owner,
                    joinedAt: fixedDate
                )
            ],
            results: [
                PuzzleResult(
                    id: PuzzleResult.deterministicID(authorUserID: "me", gameID: "wordle", puzzleNumber: 1),
                    householdID: hid, authorUserID: "me",
                    gameID: "wordle", puzzleNumber: 1,
                    puzzleDay: PuzzleDay(year: 2026, month: 5, day: 19),
                    rawScore: .guesses(used: 3, outOf: 6, solved: true),
                    rawPayload: "Wordle 1 3/6",
                    submittedAt: fixedDate
                )
            ],
            reactions: [Reaction(targetResultID: "r1", authorUserID: "me", emoji: "🔥", createdAt: fixedDate)]
        )
    }

    func testRoundTripEncodeDecode() throws {
        let original = sample()
        let decoded = try HouseholdBackup.decoded(from: original.encoded())
        XCTAssertEqual(decoded, original)
    }

    func testTolerantDecodeFillsMissingCollections() throws {
        // A minimal bundle (only a household) must decode with empty
        // collections rather than throwing — forward/backward compatibility.
        let json = Data("""
        {"schemaVersion":1,"exportedAt":0,"household":{"id":"household-1","name":"H","iconEmoji":"🏠","timeZoneIdentifier":"UTC","createdByUserID":"me","createdAt":0}}
        """.utf8)
        let decoded = try HouseholdBackup.decoded(from: json)
        XCTAssertEqual(decoded.household.id, "household-1")
        XCTAssertTrue(decoded.members.isEmpty)
        XCTAssertTrue(decoded.results.isEmpty)
        XCTAssertTrue(decoded.reactions.isEmpty)
    }

    func testWithHouseholdIDOnResultKeepsIDAndAuthor() {
        let r = sample().results[0]
        let moved = r.withHouseholdID("household-2")
        XCTAssertEqual(moved.id, r.id, "Deterministic id is household-independent")
        XCTAssertEqual(moved.householdID, "household-2")
        XCTAssertEqual(moved.authorUserID, r.authorUserID)
        XCTAssertEqual(moved.puzzleNumber, r.puzzleNumber)
        XCTAssertEqual(moved.rawPayload, r.rawPayload)
    }

    func testWithHouseholdIDOnMembershipRecomputesID() {
        let m = sample().members[0]
        let moved = m.withHouseholdID("household-2")
        XCTAssertEqual(moved.householdID, "household-2")
        XCTAssertEqual(moved.id, Membership.deterministicID(householdID: "household-2", userID: m.userID),
                       "ID embeds the household, so it must be recomputed")
        XCTAssertEqual(moved.userID, m.userID)
        XCTAssertEqual(moved.displayName, m.displayName)
        XCTAssertEqual(moved.role, m.role)
    }

    func testSuggestedFileNameSanitizes() {
        XCTAssertEqual(sample().suggestedFileName, "Smith-Family.puzzlehouse.json")
    }
}
