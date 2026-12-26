import Foundation
import Testing
import PuzzleCore
@testable import PuzzleScoring

@Suite struct MemberProfileStatsTests {
    private let today = PuzzleDay(year: 2026, month: 5, day: 31)

    private func result(_ uid: String, _ game: String, _ n: Int, _ score: RawScore, day: PuzzleDay? = nil) -> PuzzleResult {
        PuzzleResult(
            id: "\(uid)-\(game)-\(n)",
            householdID: "h",
            authorUserID: uid,
            gameID: game,
            puzzleNumber: n,
            puzzleDay: day ?? today,
            rawScore: score,
            rawPayload: ""
        )
    }

    @Test func recordsTracksBestsAndRate() {
        let results = [
            result("me", "wordle", 1, .guesses(used: 3, outOf: 6, solved: true)),
            result("me", "wordle", 2, .guesses(used: 2, outOf: 6, solved: true)),
            result("me", "wordle", 3, .guesses(used: 6, outOf: 6, solved: false)),
            result("me", "connections", 1, .mistakes(count: 1, maxAllowed: 4, solved: true)),
        ]
        let r = MemberProfileStats.records(results: results, userID: "me")
        #expect(r.totalPlayed == 4)
        #expect(r.totalSolved == 3)
        #expect(r.bestWordleGuesses == 2)
        #expect(r.bestConnectionsMistakes == 1)
        #expect(abs(r.solveRate - 0.75) < 0.0001)
    }

    @Test func headToHeadComparesSharedPuzzlesOnly() {
        let results = [
            result("me", "wordle", 1, .guesses(used: 2, outOf: 6, solved: true)),   // me better
            result("mom", "wordle", 1, .guesses(used: 4, outOf: 6, solved: true)),
            result("me", "wordle", 2, .guesses(used: 5, outOf: 6, solved: true)),   // mom better
            result("mom", "wordle", 2, .guesses(used: 3, outOf: 6, solved: true)),
            result("me", "connections", 1, .mistakes(count: 0, maxAllowed: 4, solved: true)),  // only me
        ]
        let h2h = MemberProfileStats.headToHead(results: results, viewer: "me", opponent: "mom")
        #expect(h2h.wins == 1)
        #expect(h2h.losses == 1)
        #expect(h2h.total == 2)
    }

    @Test func activityTimelineIsContinuous() {
        let results = [result("me", "wordle", 1, .guesses(used: 3, outOf: 6, solved: true), day: today)]
        let timeline = MemberProfileStats.activityTimeline(results: results, userID: "me", today: today, days: 7)
        #expect(timeline.count == 7)
        #expect(timeline.last?.day == today)
        #expect(timeline.last?.gamesPlayed == 1)
        #expect(timeline.first?.gamesPlayed == 0)
    }

    @Test func activityCalendarAlignsMidWeekAcrossMonthBoundary() {
        let wednesday = PuzzleDay(year: 2026, month: 6, day: 3)
        let utc = TimeZone(identifier: "UTC")!
        let heavyDay = PuzzleDay(year: 2026, month: 6, day: 1)
        let singleDay = PuzzleDay(year: 2026, month: 5, day: 31)
        let futureDay = PuzzleDay(year: 2026, month: 6, day: 5)
        let results = [
            // 4 distinct games on 2026-06-01 -> intensity clamped to 3
            result("me", "wordle", 1, .guesses(used: 3, outOf: 6, solved: true), day: heavyDay),
            result("me", "connections", 1, .mistakes(count: 1, maxAllowed: 4, solved: true), day: heavyDay),
            result("me", "strands", 1, .hints(count: 0, solved: true), day: heavyDay),
            result("me", "mini", 1, .custom(value: 45, solved: true), day: heavyDay),
            // Duplicate game on same day counts once
            result("me", "wordle", 2, .guesses(used: 4, outOf: 6, solved: true), day: singleDay),
            result("me", "wordle", 3, .guesses(used: 5, outOf: 6, solved: true), day: singleDay),
            // Another member ignored
            result("mom", "connections", 2, .mistakes(count: 0, maxAllowed: 4, solved: true), day: singleDay),
            // Future result must stay hidden as zeroed future cell
            result("me", "wordle", 4, .guesses(used: 3, outOf: 6, solved: true), day: futureDay),
        ]

        let weeks = MemberProfileStats.activityCalendar(
            results: results,
            userID: "me",
            today: wednesday,
            timeZone: utc,
            weeks: 4
        )
        #expect(weeks.count == 4)
        #expect(weeks.allSatisfy { $0.days.count == 7 })
        #expect(weeks.first?.days.first?.day == PuzzleDay(year: 2026, month: 5, day: 10))
        let lastWeek = weeks.last!
        #expect(lastWeek.days.first?.day == PuzzleDay(year: 2026, month: 5, day: 31))
        #expect(lastWeek.days.last?.day == PuzzleDay(year: 2026, month: 6, day: 6))

        let allCells = weeks.flatMap(\.days)
        let sunCell = allCells.first(where: { $0.day == singleDay })
        #expect(sunCell?.gamesPlayed == 1)
        #expect(sunCell?.intensity == 1)
        #expect(sunCell?.isFuture == false)

        let heavyCell = allCells.first(where: { $0.day == heavyDay })
        #expect(heavyCell?.gamesPlayed == 4)
        #expect(heavyCell?.intensity == 3)
        #expect(heavyCell?.isFuture == false)

        let futureCells = allCells.filter { $0.day > wednesday }
        #expect(futureCells.count == 3)
        #expect(futureCells.allSatisfy { $0.isFuture && $0.gamesPlayed == 0 && $0.intensity == 0 })
    }

    @Test func activityCalendarHandlesSundayAndSaturdayToday() {
        let utc = TimeZone(identifier: "UTC")!
        let sunday = PuzzleDay(year: 2026, month: 5, day: 31)
        let sunWeeks = MemberProfileStats.activityCalendar(
            results: [],
            userID: "me",
            today: sunday,
            timeZone: utc,
            weeks: 4
        )
        #expect(sunWeeks.count == 4)
        #expect(sunWeeks.last?.days.first?.day == sunday)
        #expect(sunWeeks.last?.days.last?.day == PuzzleDay(year: 2026, month: 6, day: 6))
        #expect(sunWeeks.last?.days.filter(\.isFuture).count == 6)

        let saturday = PuzzleDay(year: 2026, month: 6, day: 6)
        let satWeeks = MemberProfileStats.activityCalendar(
            results: [],
            userID: "me",
            today: saturday,
            timeZone: utc,
            weeks: 4
        )
        #expect(satWeeks.count == 4)
        #expect(satWeeks.last?.days.first?.day == PuzzleDay(year: 2026, month: 5, day: 31))
        #expect(satWeeks.last?.days.last?.day == saturday)
        #expect(satWeeks.last?.days.filter(\.isFuture).count == 0)
    }

    @Test func activityCalendarUsesExplicitTimeZone() {
        let la = TimeZone(identifier: "America/Los_Angeles")!
        let dstSpringForward = PuzzleDay(year: 2026, month: 3, day: 8) // Sunday in America/Los_Angeles
        let results = [
            result("me", "wordle", 1, .guesses(used: 3, outOf: 6, solved: true), day: dstSpringForward),
            result("me", "connections", 1, .mistakes(count: 2, maxAllowed: 4, solved: true), day: dstSpringForward),
        ]
        let weeks = MemberProfileStats.activityCalendar(
            results: results,
            userID: "me",
            today: dstSpringForward,
            timeZone: la,
            weeks: 4
        )
        #expect(weeks.count == 4)
        #expect(weeks.allSatisfy { $0.days.count == 7 })
        #expect(weeks.last?.days.first?.day == dstSpringForward)
        #expect(weeks.last?.days.first?.gamesPlayed == 2)
        #expect(weeks.last?.days.first?.intensity == 2)
        #expect(weeks.last?.days.last?.day == PuzzleDay(year: 2026, month: 3, day: 14))
        #expect(weeks.last?.days.filter(\.isFuture).count == 6)
    }
}
