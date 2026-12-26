import WidgetKit
import SwiftUI
import PuzzleCloudKit

@main
struct PuzzleHouseWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayLeaderboardWidget()
    }
}

struct TodayLeaderboardWidget: Widget {
    let kind = "TodayLeaderboardWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            TodayLeaderboardWidgetView(entry: entry)
        }
        .configurationDisplayName("Today's House")
        .description("Today's leaderboard from your Puzzle House.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Timeline

struct LeaderboardEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    private var snapshotStore: WidgetSnapshotStore? {
        AppGroupContainer(appGroupIdentifier: PuzzleHouseIdentifiers.appGroup)
            .map { WidgetSnapshotStore(container: $0) }
    }

    func placeholder(in context: Context) -> LeaderboardEntry {
        LeaderboardEntry(date: Date(), snapshot: Self.demoSnapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (LeaderboardEntry) -> Void) {
        let snap = snapshotStore?.read() ?? Self.demoSnapshot
        completion(LeaderboardEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LeaderboardEntry>) -> Void) {
        let snap = snapshotStore?.read()
        let entry = LeaderboardEntry(date: Date(), snapshot: snap)
        // Refresh hourly — the main app calls WidgetCenter.reloadAllTimelines()
        // on every CloudKit sync so this is just a backstop.
        let next = Date().addingTimeInterval(60 * 60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    static let demoSnapshot = WidgetSnapshot(
        updatedAt: Date(),
        householdName: "Family",
        householdIcon: "🏠",
        dayISO: "—",
        houseStreak: 0,
        entries: [
            .init(userID: "demo1", displayName: "Mom", avatarEmoji: "👩", combinedScore: 1.2, gamesPlayed: 3),
            .init(userID: "demo2", displayName: "Dad", avatarEmoji: "👨", combinedScore: 0.4, gamesPlayed: 2),
            .init(userID: "demo3", displayName: "Eric", avatarEmoji: "🧑", combinedScore: -0.3, gamesPlayed: 2),
        ]
    )
}

// MARK: - Views

struct TodayLeaderboardWidgetView: View {
    let entry: LeaderboardEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let snap = entry.snapshot {
                switch family {
                case .systemSmall: small(snap)
                default: medium(snap)
                }
            } else {
                ContentUnavailableView(
                    "Open Puzzle House",
                    systemImage: "puzzlepiece",
                    description: Text("Sign in to see today's leaderboard.")
                )
            }
        }
        .containerBackground(for: .widget) {
            widgetBackground
        }
    }

    @ViewBuilder
    private var widgetBackground: some View {
        if renderingMode == .accented {
            Color.clear
        } else {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.10, green: 0.07, blue: 0.05),
                       Color(red: 0.16, green: 0.10, blue: 0.06)]
                    : [Color(red: 1.00, green: 0.97, blue: 0.93),
                       Color(red: 1.00, green: 0.91, blue: 0.83)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    @ViewBuilder
    private func small(_ snap: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(snap)
            ForEach(Array(snap.entries.prefix(3).enumerated()), id: \.element.userID) { idx, e in
                HStack(spacing: 6) {
                    rankLabel(idx, suffix: ".", font: .caption)
                    avatar(e, small: true)
                    Text(e.displayName).font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Text(String(format: "%+.1f", e.combinedScore))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func medium(_ snap: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(snap)
            ForEach(Array(snap.entries.prefix(4).enumerated()), id: \.element.userID) { idx, e in
                HStack(spacing: 8) {
                    rankLabel(idx, font: .callout)
                        .frame(width: 18)
                    avatar(e, small: false)
                    Text(e.displayName).font(.subheadline)
                        .lineLimit(1)
                    Spacer()
                    Text("\(e.gamesPlayed)×")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Text(String(format: "%+.2f", e.combinedScore))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func rankLabel(_ index: Int, suffix: String = "", font: Font) -> some View {
        Text("\(index + 1)\(suffix)")
            .font(font.weight(.bold))
            .foregroundStyle(index == 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .widgetAccentable(index == 0)
    }

    @ViewBuilder
    private func avatar(_ entry: WidgetSnapshot.Entry, small: Bool) -> some View {
        if renderingMode == .accented {
            Text(WidgetFormatting.initials(for: entry.displayName))
                .font(.system(size: small ? 9 : 11, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .frame(width: small ? 18 : 22, height: small ? 18 : 22)
                .background(Circle().fill(.primary.opacity(0.14)))
                .overlay(Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 0.5))
        } else {
            Text(entry.avatarEmoji)
                .font(small ? .body : .title3)
        }
    }

    @ViewBuilder
    private func header(_ snap: WidgetSnapshot) -> some View {
        HStack(spacing: 4) {
            if renderingMode == .accented {
                Image(systemName: "house.fill")
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
            } else {
                Text(snap.householdIcon)
                    .font(.caption.weight(.semibold))
            }
            Text(snap.householdName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Spacer()
            if snap.houseStreak > 0 {
                if renderingMode == .accented {
                    HStack(spacing: 2) {
                        Image(systemName: "flame.fill")
                            .widgetAccentable()
                        Text("\(snap.houseStreak)")
                            .widgetAccentable()
                    }
                    .font(.caption.weight(.semibold))
                } else {
                    Text("🔥\(snap.houseStreak)")
                        .font(.caption.weight(.semibold))
                }
            }
        }
    }
}
