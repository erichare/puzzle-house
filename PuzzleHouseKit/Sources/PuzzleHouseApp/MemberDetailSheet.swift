import SwiftUI
import PuzzleCore
import PuzzleParsers
import PuzzleScoring
import PuzzleUI

/// Tap a member's row in the leaderboard or stats to see their results today,
/// this week's snapshot, all-time records, and all-time per-game streaks.
public struct MemberDetailSheet: View {
    @Bindable var store: HouseholdStore
    let userID: String
    @State private var openResult: PuzzleResult?
    @Environment(\.dismiss) private var dismiss

    public init(store: HouseholdStore, userID: String) {
        self.store = store
        self.userID = userID
    }

    public var body: some View {
        let mine = store.todayResults.filter { $0.authorUserID == userID }
        let weekly = WeeklyStatsCalculator.compute(
            results: store.recentResults,
            memberUserIDs: [userID],
            today: store.today,
            windowDays: 7
        ).perMember.first
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let weekly {
                        weeklyCard(weekly)
                    }
                    recordsCard
                    if userID != store.currentUserID, let me = store.currentUserID {
                        headToHeadCard(viewer: me)
                    }
                    activityStrip
                    streakRows
                    GameBreakdownSection(store: store, userID: userID)
                    TrophyShelfView(items: store.achievements(for: userID))
                        .puzzleCard()
                    todaySection(mine)
                }
                .padding()
            }
            .background(PuzzleBackground().ignoresSafeArea())
            .navigationTitle(store.displayName(for: userID))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $openResult) { r in
                ResultDetailSheet(store: store, result: r)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Avatar(
                emoji: store.avatarEmoji(for: userID),
                displayName: store.displayName(for: userID),
                size: 64,
                photoData: store.avatarPhotoData(for: userID)
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(store.displayName(for: userID)).font(.title3).bold()
                if let h = store.selectedHousehold {
                    Text("in \(h.iconEmoji) \(h.name)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    private var recordsCard: some View {
        let r = MemberProfileStats.records(results: store.allResults, userID: userID)
        return VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Text("Records").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: PuzzleSpacing.s) {
                stat("Solved", String(r.totalSolved))
                stat("Played", String(r.totalPlayed))
                stat("Rate", "\(Int((r.solveRate * 100).rounded()))%")
                stat("Days", String(r.activeDays))
            }
            if r.bestWordleGuesses != nil || r.bestConnectionsMistakes != nil {
                HStack(spacing: PuzzleSpacing.s) {
                    if let w = r.bestWordleGuesses { stat("Best Wordle", "\(w)/6") }
                    if let c = r.bestConnectionsMistakes { stat("Best Conn.", "\(c) off") }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .puzzleCard()
    }

    private func headToHeadCard(viewer: String) -> some View {
        let h = MemberProfileStats.headToHead(results: store.allResults, viewer: viewer, opponent: userID)
        return VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Text("Head-to-head").font(.subheadline).foregroundStyle(.secondary)
            if h.total == 0 {
                Text("No shared puzzles yet.").font(.caption).foregroundStyle(.tertiary)
            } else {
                HStack {
                    Text("You").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(h.wins)–\(h.losses)\(h.ties > 0 ? "–\(h.ties)" : "")")
                        .font(.title3.bold().monospacedDigit())
                    Spacer()
                    Text(store.displayName(for: userID)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .puzzleCard()
    }

    private var activityStrip: some View {
        let weeks = MemberProfileStats.activityCalendar(
            results: store.allResults,
            userID: userID,
            today: store.today,
            timeZone: store.selectedHousehold?.timeZone ?? .current,
            weeks: 4
        )
        return ActivityCalendarHeatmap(weeks: weeks)
            .puzzleCard()
    }

    private func weeklyCard(_ m: WeeklyStats.PerMember) -> some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Text("This week").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: PuzzleSpacing.s) {
                stat("Days", String(m.daysPlayed))
                stat("🏆", String(m.championships))
                stat("✓", String(m.totalSolved))
                stat("🔥 best", String(m.longestStreak))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .puzzleCard()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.xs) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PuzzleSpacing.m)
        .puzzleInnerSurface()
    }

    @ViewBuilder
    private var streakRows: some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Text("Current streaks")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(Game.known, id: \.id) { game in
                let s = store.gameStreak(userID: userID, gameID: game.id)
                HStack {
                    Text("\(game.emoji) \(game.displayName)")
                    Spacer()
                    if s > 0 {
                        Text("🔥 \(s)").monospacedDigit()
                    } else {
                        Text("—").foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, PuzzleSpacing.xs)
            }
        }
        .puzzleCard()
    }

    @ViewBuilder
    private func todaySection(_ mine: [PuzzleResult]) -> some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Text("Today's results")
                .font(.subheadline).foregroundStyle(.secondary)
            if mine.isEmpty {
                Text("No results today yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .puzzleCard()
            } else {
                let visibility = store.spoilerMap
                ForEach(mine) { result in
                    let g = Game.known(by: result.gameID)
                    Button {
                        openResult = result
                    } label: {
                        ResultCard(
                            result: result,
                            authorName: store.displayName(for: result.authorUserID),
                            authorEmoji: store.avatarEmoji(for: result.authorUserID),
                            authorPhotoData: store.avatarPhotoData(for: result.authorUserID),
                            gameDisplayName: g?.displayName ?? result.gameID,
                            gameEmoji: g?.emoji ?? "🧩",
                            accentColor: g?.color ?? .accentColor,
                            hideGrid: (visibility[result.id] ?? .full) == .hidden,
                            reactionSummary: store.reactionSummary(for: result.id)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// 4-week Sun–Sat contribution heatmap with responsive cells, dimmed future days,
/// a Less–More intensity legend, and a single VoiceOver summary.
private struct ActivityCalendarHeatmap: View {
    let weeks: [ActivityCalendarWeek]

    private static let weekdayHeaders = ["S", "M", "T", "W", "T", "F", "S"]

    private var summaryText: String {
        let pastCells = weeks.flatMap(\.days).filter { !$0.isFuture }
        let activeDays = pastCells.filter { $0.gamesPlayed > 0 }.count
        let totalGames = pastCells.reduce(0) { $0 + $1.gamesPlayed }
        return "\(activeDays) active day\(activeDays == 1 ? "" : "s"), \(totalGames) game\(totalGames == 1 ? "" : "s") played"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.s) {
            Text("Last 4 weeks")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack {
                Spacer(minLength: 0)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        ForEach(Array(Self.weekdayHeaders.enumerated()), id: \.offset) { _, letter in
                            Text(letter)
                                .font(PuzzleFont.caption)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 24, maxWidth: 32)
                        }
                    }
                    ForEach(weeks) { week in
                        GridRow {
                            ForEach(week.days) { cell in
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(cellFill(cell))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(cellBorder(cell), lineWidth: 0.5)
                                    )
                                    .opacity(cell.isFuture ? 0.45 : 1.0)
                                    .aspectRatio(1, contentMode: .fit)
                                    .frame(minWidth: 24, maxWidth: 32, minHeight: 24, maxHeight: 32)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Activity over the last 4 weeks")
            .accessibilityValue(summaryText)

            HStack(spacing: PuzzleSpacing.xs) {
                Spacer()
                Text("Less")
                    .font(PuzzleFont.caption)
                    .foregroundStyle(.secondary)
                ForEach(0...3, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(intensityColor(level))
                        .frame(width: 11, height: 11)
                }
                Text("More")
                    .font(PuzzleFont.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cellFill(_ cell: ActivityCalendarCell) -> Color {
        cell.isFuture ? Color.secondary.opacity(0.06) : intensityColor(cell.intensity)
    }

    private func cellBorder(_ cell: ActivityCalendarCell) -> Color {
        if cell.isFuture {
            return Color.secondary.opacity(0.14)
        }
        return cell.intensity == 0 ? Color.secondary.opacity(0.18) : .clear
    }

    private func intensityColor(_ level: Int) -> Color {
        switch level {
        case 0: return Color.secondary.opacity(0.14)
        case 1: return Color.accentColor.opacity(0.32)
        case 2: return Color.accentColor.opacity(0.62)
        default: return Color.accentColor
        }
    }
}
