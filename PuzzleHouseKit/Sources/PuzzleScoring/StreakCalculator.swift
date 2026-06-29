import Foundation
import PuzzleCore

public enum StreakCalculator {

    /// "Active" cutoff: a member who hasn't played in this many days is excluded
    /// from house-streak math, so one person on vacation doesn't break it.
    public static let activeWindowDays = 14

    /// Per-game streak for a single user.
    /// Counts consecutive days ending at `today` (inclusive) that contain at least
    /// one result for `gameID`. A gap of one day breaks it.
    public static func gameStreak(
        results: [PuzzleResult],
        gameID: String,
        userID: String,
        today: PuzzleDay
    ) -> Int {
        let days = Set(
            results
                .filter { $0.gameID == gameID && $0.authorUserID == userID }
                .map(\.puzzleDay)
        )
        return countBackwards(from: today, while: { days.contains($0) })
    }

    /// House streak: consecutive days where every *active* household member
    /// submitted at least one puzzle.
    public static func houseStreak(
        results: [PuzzleResult],
        memberUserIDs: [String],
        today: PuzzleDay
    ) -> Int {
        let active = activeMembers(results: results, memberUserIDs: memberUserIDs, today: today)
        guard !active.isEmpty else { return 0 }

        let resultsByDay = Dictionary(grouping: results, by: \.puzzleDay)
        return countBackwards(from: today) { day in
            guard let dayResults = resultsByDay[day] else { return false }
            let playersThatDay = Set(dayResults.map(\.authorUserID))
            return active.isSubset(of: playersThatDay)
        }
    }

    public static func activeMembers(
        results: [PuzzleResult],
        memberUserIDs: [String],
        today: PuzzleDay
    ) -> Set<String> {
        // Collect everyone who played inside the recency window in a single pass,
        // then intersect with the roster — O(results) regardless of member count.
        // (Streaks now run over the all-time archive, so the old per-member
        // `contains` scan was O(members × all-time-results).)
        let cutoff = today.advanced(by: -activeWindowDays)
        let recentAuthors = Set(
            results.lazy.filter { $0.puzzleDay > cutoff }.map(\.authorUserID)
        )
        return Set(memberUserIDs.filter(recentAuthors.contains))
    }

    private static func countBackwards(
        from start: PuzzleDay,
        while predicate: (PuzzleDay) -> Bool
    ) -> Int {
        var count = 0
        var cursor = start
        while predicate(cursor) {
            count += 1
            cursor = cursor.advanced(by: -1)
        }
        return count
    }
}
