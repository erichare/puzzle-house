import SwiftUI
import PuzzleCore
import PuzzleParsers
import PuzzleScoring
import PuzzleUI

/// Groups the full all-time history by day, rendering each day as a single
/// card with a compact podium strip and tappable result rows. Pulled straight
/// from `allResults` (the local all-time archive) so there's no extra fetch —
/// and so history isn't capped to the 14-day streak window that `recentResults`
/// keeps loaded.
public struct HistoryView: View {
    @Bindable var store: HouseholdStore
    @State private var openResult: PuzzleResult?

    public init(store: HouseholdStore) {
        self.store = store
    }

    public var body: some View {
        Group {
            if store.allResults.isEmpty {
                PuzzleEmptyState(
                    symbol: "clock.arrow.circlepath",
                    title: "No history yet",
                    message: "Submit a few results — they'll show up here grouped by day."
                )
            } else {
                historyScroll
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PuzzleBackground().ignoresSafeArea())
        .sheet(item: $openResult) { result in
            ResultDetailSheet(store: store, result: result)
        }
        .refreshable { await store.refresh() }
        .paneNavigation(title: "History")
    }

    private var historyScroll: some View {
        ScrollView {
            LazyVStack(spacing: PuzzleSpacing.l) {
                ForEach(groupedDays, id: \.day) { group in
                    dayCard(group)
                }
            }
            .padding()
            .macReadableWidth()
        }
    }

    private func dayCard(_ group: DayGroup) -> some View {
        let board = CombinedScore.leaderboard(group.results, day: group.day)
        let visibility = store.spoilerMap
        return VStack(alignment: .leading, spacing: PuzzleSpacing.m) {
            Text(group.label)
                .font(PuzzleFont.sectionHeader)
            if !board.isEmpty {
                podiumStrip(board)
            }
            Divider()
            VStack(spacing: 0) {
                ForEach(Array(group.results.enumerated()), id: \.element.id) { idx, result in
                    if idx > 0 {
                        Divider()
                    }
                    resultRow(result, isHidden: (visibility[result.id] ?? .full) == .hidden)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .puzzleCard()
    }

    private func podiumStrip(_ board: [PlayerDailyScore]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: PuzzleSpacing.s) {
                ForEach(Array(board.enumerated()), id: \.element.userID) { idx, score in
                    let isLeader = idx == 0
                    HStack(spacing: PuzzleSpacing.s) {
                        Text("\(idx + 1)")
                            .font(PuzzleFont.captionStrong.monospacedDigit())
                            .foregroundStyle(isLeader ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        Avatar(
                            emoji: store.avatarEmoji(for: score.userID),
                            displayName: store.displayName(for: score.userID),
                            size: 24,
                            photoData: store.avatarPhotoData(for: score.userID)
                        )
                        Text(store.displayName(for: score.userID))
                            .font(isLeader ? PuzzleFont.captionStrong : PuzzleFont.caption)
                            .lineLimit(1)
                        Text(String(format: "%+.2f", score.combined))
                            .font(PuzzleFont.metricValue)
                            .foregroundStyle(isLeader ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    }
                    .padding(.horizontal, PuzzleSpacing.m)
                    .padding(.vertical, PuzzleSpacing.s)
                    .puzzleInnerSurface()
                }
            }
        }
    }

    private func resultRow(_ result: PuzzleResult, isHidden: Bool) -> some View {
        let game = Game.known(by: result.gameID)
        return Button {
            openResult = result
        } label: {
            HStack(spacing: PuzzleSpacing.m) {
                Text(game?.emoji ?? "🧩")
                VStack(alignment: .leading, spacing: PuzzleSpacing.xxs) {
                    Text("\(game?.displayName ?? result.gameID) #\(result.puzzleNumber)")
                        .font(PuzzleFont.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: PuzzleSpacing.xs) {
                        Avatar(
                            emoji: store.avatarEmoji(for: result.authorUserID),
                            displayName: store.displayName(for: result.authorUserID),
                            size: 20,
                            photoData: store.avatarPhotoData(for: result.authorUserID)
                        )
                        Text(store.displayName(for: result.authorUserID))
                            .font(PuzzleFont.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: PuzzleSpacing.s)
                if isHidden {
                    Image(systemName: "lock.fill")
                        .font(PuzzleFont.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Hidden until you play")
                } else {
                    Text(scoreSummary(for: result))
                        .font(PuzzleFont.captionStrong.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, PuzzleSpacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .deleteContextMenu(enabled: result.authorUserID == store.currentUserID) {
            Task { try? await store.deleteResult(result) }
        }
    }

    private func scoreSummary(for result: PuzzleResult) -> String {
        switch result.rawScore {
        case .guesses(let used, let outOf, let solved):
            return solved ? "\(used)/\(outOf)" : "X/\(outOf)"
        case .mistakes(let count, let maxAllowed, let solved):
            return solved ? "\(count) mistake\(count == 1 ? "" : "s")" : "Failed (\(maxAllowed))"
        case .hints(let count, _):
            return "\(count) hint\(count == 1 ? "" : "s")"
        case .custom(let value, let solved):
            return solved ? "Solved (\(Int(value)))" : "Not solved (\(Int(value)))"
        }
    }

    private struct DayGroup {
        let day: PuzzleDay
        let label: String
        let results: [PuzzleResult]
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        return formatter
    }()

    private var groupedDays: [DayGroup] {
        let byDay = Dictionary(grouping: store.allResults, by: \.puzzleDay)
        let tz = store.selectedHousehold?.timeZone ?? .current
        return byDay.keys.sorted(by: >).map { day in
            let date = day.startOfDay(in: tz)
            let label = day == store.today ? "Today" : Self.dayFormatter.string(from: date)
            return DayGroup(
                day: day,
                label: label,
                results: (byDay[day] ?? []).sorted { $0.submittedAt < $1.submittedAt }
            )
        }
    }
}

private extension View {
    @ViewBuilder
    func deleteContextMenu(enabled: Bool, action: @escaping () -> Void) -> some View {
        if enabled {
            contextMenu {
                Button(role: .destructive, action: action) {
                    Label("Delete", systemImage: "trash")
                }
            }
        } else {
            self
        }
    }
}
