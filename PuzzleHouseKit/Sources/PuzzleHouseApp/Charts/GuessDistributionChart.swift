import SwiftUI
import Charts
import PuzzleScoring
import PuzzleUI

/// Bar chart of how a single game was solved — one bar per guess/mistake count,
/// emphasizing the peak solved bucket, with the fail ("X") bucket in red at the far right.
struct GuessDistributionChart: View {
    let distribution: GuessDistribution
    let color: Color

    @State private var selectedLabel: String?

    private var ordered: [DistributionBucket] {
        distribution.buckets.sorted { $0.order < $1.order }
    }

    var body: some View {
        let selectedBucket = selectedLabel.flatMap { label in
            ordered.first(where: { $0.label == label })
        }
        VStack(alignment: .leading, spacing: PuzzleSpacing.xs) {
            readoutHeader(selectedBucket: selectedBucket)
            Chart(ordered) { bucket in
                let isFail = bucket.label == "X"
                let isPeak = !isFail && bucket.count > 0 && bucket.count == distribution.peakSolvedCount
                let isSelected = selectedBucket?.label == bucket.label
                let isDimmed = selectedBucket != nil && !isSelected

                BarMark(
                    x: .value("Result", bucket.label),
                    y: .value("Count", bucket.count)
                )
                .foregroundStyle(barStyle(isFail: isFail, isPeak: isPeak, isSelected: isSelected))
                .opacity(isDimmed ? 0.45 : 1.0)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 6,
                        bottomLeadingRadius: 2,
                        bottomTrailingRadius: 2,
                        topTrailingRadius: 6,
                        style: .continuous
                    )
                )
                .annotation(position: .top, spacing: 2) {
                    if bucket.count > 0 {
                        Text("\(bucket.count)")
                            .font(isPeak || isSelected ? PuzzleFont.captionStrong : PuzzleFont.caption)
                            .foregroundStyle(isPeak || isSelected ? .primary : .secondary)
                            .monospacedDigit()
                    }
                }
                .accessibilityLabel(isFail ? "Did not solve" : "\(bucket.label) tries")
                .accessibilityValue("\(bucket.count), \(percent(distribution.share(of: bucket))) percent")
            }
            .chartXScale(domain: ordered.map(\.label))
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                }
            }
            .chartXSelection(value: $selectedLabel)
            .frame(height: 128)
        }
    }

    private func readoutHeader(selectedBucket: DistributionBucket?) -> some View {
        HStack {
            if let bucket = selectedBucket {
                Text(bucket.label == "X" ? "Did not solve (X)" : bucket.label)
                    .font(PuzzleFont.captionStrong)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(bucket.count) · \(percent(distribution.share(of: bucket)))%")
                    .font(PuzzleFont.captionStrong)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            } else {
                Text("Touch and hold or drag a bar for share")
                    .font(PuzzleFont.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(minHeight: 16)
    }

    private func barStyle(isFail: Bool, isPeak: Bool, isSelected: Bool) -> AnyShapeStyle {
        if isFail {
            return AnyShapeStyle(PuzzleColor.failed.opacity(isSelected ? 0.95 : 0.78).gradient)
        }
        if isPeak {
            return AnyShapeStyle(color.gradient)
        }
        return AnyShapeStyle(color.opacity(isSelected ? 0.95 : 0.58).gradient)
    }

    private func percent(_ share: Double) -> Int { Int((share * 100).rounded()) }
}
