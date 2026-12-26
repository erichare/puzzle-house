import SwiftUI
import Charts
import PuzzleCore
import PuzzleScoring
import PuzzleUI

/// Horizontal bars comparing win rate across games, each tinted by the game's
/// accent color with a full-width background track and trailing stats label.
struct WinRateChart: View {
    let rates: [WinRate]

    @State private var selectedGame: String?

    var body: some View {
        let selectedRate = selectedGame.flatMap(rate(named:))
        let selectedName = selectedRate.map { displayName(for: $0.gameID) }
        VStack(alignment: .leading, spacing: PuzzleSpacing.xs) {
            readoutHeader(selectedRate: selectedRate, selectedName: selectedName)
            Chart {
                ForEach(rates) { wr in
                    let name = displayName(for: wr.gameID)
                    let tint = Game.known(by: wr.gameID)?.color ?? .accentColor
                    let isSelected = selectedName == name
                    let isDimmed = selectedRate != nil && !isSelected

                    BarMark(
                        xStart: .value("Track Start", 0.0),
                        xEnd: .value("Track End", 1.0),
                        y: .value("Game", name),
                        height: .fixed(14)
                    )
                    .foregroundStyle(Color.secondary.opacity(0.12))
                    .clipShape(Capsule())
                    .accessibilityHidden(true)

                    BarMark(
                        xStart: .value("Start", 0.0),
                        xEnd: .value("Win rate", wr.rate),
                        y: .value("Game", name),
                        height: .fixed(14)
                    )
                    .foregroundStyle(tint.gradient)
                    .opacity(isDimmed ? 0.45 : 1.0)
                    .clipShape(Capsule())
                    .accessibilityLabel(name)
                    .accessibilityValue("\(percent(wr.rate)) percent, \(wr.solved) of \(wr.played)")
                }
            }
            .chartXScale(domain: 0...1)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    if let name = value.as(String.self) {
                        AxisValueLabel {
                            Text(name)
                                .font(PuzzleFont.caption)
                                .foregroundStyle(selectedName == name ? .primary : .secondary)
                                .lineLimit(1)
                        }
                    }
                }
                AxisMarks(position: .trailing) { value in
                    if let name = value.as(String.self),
                       let wr = rate(named: name) {
                        AxisValueLabel {
                            Text("\(percent(wr.rate))% · \(wr.solved)/\(wr.played)")
                                .font(PuzzleFont.caption)
                                .foregroundStyle(selectedName == name ? .primary : .secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                }
            }
            .chartYSelection(value: $selectedGame)
            .frame(height: CGFloat(max(rates.count, 1)) * 38 + 12)
        }
    }

    private func readoutHeader(selectedRate: WinRate?, selectedName: String?) -> some View {
        HStack {
            if let wr = selectedRate, let name = selectedName {
                let emoji = Game.known(by: wr.gameID)?.emoji ?? "🧩"
                Text("\(emoji) \(name)")
                    .font(PuzzleFont.captionStrong)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(percent(wr.rate))% · \(wr.solved) of \(wr.played)")
                    .font(PuzzleFont.captionStrong)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            } else {
                Text("Touch and hold or drag a bar for details")
                    .font(PuzzleFont.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(minHeight: 16)
    }

    private func displayName(for gameID: String) -> String {
        Game.known(by: gameID)?.displayName ?? gameID
    }

    private func rate(named name: String) -> WinRate? {
        rates.first(where: { displayName(for: $0.gameID) == name })
    }

    private func percent(_ rate: Double) -> Int { Int((rate * 100).rounded()) }
}
