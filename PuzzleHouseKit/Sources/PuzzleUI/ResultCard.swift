import SwiftUI
import PuzzleCore

public struct ResultCard: View {
    public let result: PuzzleResult
    public let authorName: String
    public let authorEmoji: String
    public let authorPhotoData: Data?
    public let gameDisplayName: String
    public let gameEmoji: String
    public let accentColor: Color
    public let hideGrid: Bool
    public let reactionSummary: [(emoji: String, count: Int)]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var totalReactions: Int { reactionSummary.reduce(0) { $0 + $1.count } }

    public init(
        result: PuzzleResult,
        authorName: String,
        authorEmoji: String,
        authorPhotoData: Data? = nil,
        gameDisplayName: String,
        gameEmoji: String,
        accentColor: Color = .accentColor,
        hideGrid: Bool,
        reactionSummary: [(emoji: String, count: Int)] = []
    ) {
        self.result = result
        self.authorName = authorName
        self.authorEmoji = authorEmoji
        self.authorPhotoData = authorPhotoData
        self.gameDisplayName = gameDisplayName
        self.gameEmoji = gameEmoji
        self.accentColor = accentColor
        self.hideGrid = hideGrid
        self.reactionSummary = reactionSummary
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.m) {
            header
            GridReveal(gridData: result.gridData, isHidden: hideGrid)
            if !hideGrid {
                footer
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .puzzleCard()
    }

    private var header: some View {
        HStack(spacing: PuzzleSpacing.m) {
            Avatar(emoji: authorEmoji, displayName: authorName, photoData: authorPhotoData)
            VStack(alignment: .leading, spacing: PuzzleSpacing.xs) {
                Text(authorName)
                    .font(PuzzleFont.cardTitle)
                HStack(spacing: PuzzleSpacing.xs) {
                    Text(gameEmoji)
                    Text(gameDisplayName)
                        .foregroundStyle(.primary)
                    Text("#\(result.puzzleNumber)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(PuzzleFont.captionStrong)
                .padding(.horizontal, PuzzleSpacing.s)
                .padding(.vertical, 3)
                .background(accentColor.opacity(0.14), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(accentColor.opacity(0.32), lineWidth: 0.5)
                )
            }
            Spacer(minLength: PuzzleSpacing.s)
            if hideGrid {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: PuzzleSpacing.s) {
            Text(scoreSummary)
                .font(PuzzleFont.metricValue)
                .foregroundStyle(.primary)
                .padding(.horizontal, PuzzleSpacing.m)
                .padding(.vertical, PuzzleSpacing.xs)
                .background(accentColor.opacity(0.16), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(accentColor.opacity(0.38), lineWidth: 0.5)
                )
            if !reactionSummary.isEmpty {
                HStack(spacing: PuzzleSpacing.xxs) {
                    ForEach(reactionSummary.prefix(3), id: \.emoji) { pair in
                        Text(pair.emoji)
                    }
                    Text("\(totalReactions)")
                        .font(PuzzleFont.captionStrong)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, PuzzleSpacing.s)
                .padding(.vertical, PuzzleSpacing.xs)
                .background(Color.secondary.opacity(0.10), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(Color.secondary.opacity(0.18), lineWidth: 0.5)
                )
                .animation(reduceMotion ? nil : .snappy, value: totalReactions)
            }
            Spacer()
            Text(result.submittedAt, style: .time)
                .font(PuzzleFont.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var scoreSummary: String {
        switch result.rawScore {
        case .guesses(let used, let outOf, let solved):
            return solved ? "\(used)/\(outOf)" : "X/\(outOf)"
        case .mistakes(let count, let maxAllowed, let solved):
            return solved ? "\(count) mistake\(count == 1 ? "" : "s")" : "Failed (\(maxAllowed) mistakes)"
        case .hints(let count, _):
            return "\(count) hint\(count == 1 ? "" : "s")"
        case .custom(let value, let solved):
            return solved ? "Solved (\(Int(value)))" : "Not solved (\(Int(value)))"
        }
    }
}
