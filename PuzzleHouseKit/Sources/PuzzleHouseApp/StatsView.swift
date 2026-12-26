import SwiftUI
import PuzzleCore
import PuzzleScoring
import PuzzleUI

public struct StatsView: View {
    @Bindable var store: HouseholdStore
    @State private var openMember: String?

    public init(store: HouseholdStore) {
        self.store = store
    }

    private struct MemberID: Identifiable { let id: String }

    public var body: some View {
        ScrollView {
            let stats = WeeklyStatsCalculator.compute(
                results: store.recentResults,
                memberUserIDs: store.members.map(\.userID),
                today: store.today,
                windowDays: 7
            )
            VStack(alignment: .leading, spacing: 16) {
                summaryCards(stats: stats)

                sectionHeader("This week")
                memberTable(stats: stats)
                RecapShareButton(store: store)

                sectionHeader("All-time")
                highlightsSection
                GameBreakdownSection(store: store)
                if let uid = store.currentUserID {
                    TrophyShelfView(items: store.achievements(for: uid))
                        .puzzleCard()
                }
            }
            .padding()
            .macReadableWidth()
        }
        .background(PuzzleBackground().ignoresSafeArea())
        .refreshable { await store.refresh() }
        .sheet(item: Binding(
            get: { openMember.map(MemberID.init) },
            set: { openMember = $0?.id }
        )) { picked in
            MemberDetailSheet(store: store, userID: picked.id)
        }
        .paneNavigation(title: "Stats")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }

    @ViewBuilder
    private var highlightsSection: some View {
        let highlights = StatsHighlights.compute(
            results: store.allResults,
            memberDisplayName: { store.displayName(for: $0) },
            memberAvatar: { store.avatarEmoji(for: $0) },
            today: store.today
        )
        if !highlights.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Highlights")
                    .font(PuzzleFont.sectionHeader)
                    .padding(.bottom, PuzzleSpacing.m)
                ForEach(Array(highlights.enumerated()), id: \.element.id) { index, h in
                    if index > 0 {
                        Divider()
                            .padding(.vertical, PuzzleSpacing.s)
                    }
                    HStack(alignment: .top, spacing: PuzzleSpacing.m) {
                        Image(systemName: h.glyph)
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: PuzzleSpacing.xxs) {
                            Text(h.title).font(PuzzleFont.cardTitle)
                            Text(h.detail).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .puzzleCard()
        }
    }

    @ViewBuilder
    private func summaryCards(stats: WeeklyStats) -> some View {
        HStack(spacing: PuzzleSpacing.m) {
            summaryCard("Days", value: "\(stats.totalDaysPlayed)/\(stats.windowDays)")
            summaryCard("Puzzles", value: "\(stats.totalResults)")
            summaryCard("🔥 house", value: "\(store.houseStreak)")
        }
    }

    private func summaryCard(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: PuzzleSpacing.xs) {
            Text(label).font(PuzzleFont.caption).foregroundStyle(.secondary)
            Text(value).font(.title2).fontWeight(.bold).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .puzzleCard()
    }

    @ViewBuilder
    private func memberTable(stats: WeeklyStats) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Member").bold().frame(maxWidth: .infinity, alignment: .leading)
                Text("🏆").frame(width: 36, alignment: .trailing)
                Text("Days").frame(width: 48, alignment: .trailing)
                Text("✓").frame(width: 40, alignment: .trailing)
                Text("🔥").frame(width: 40, alignment: .trailing)
            }
            .font(PuzzleFont.caption).foregroundStyle(.secondary)
            .padding(.bottom, PuzzleSpacing.s)
            ForEach(stats.perMember, id: \.userID) { m in
                Divider()
                Button {
                    openMember = m.userID
                } label: {
                    HStack {
                        HStack(spacing: PuzzleSpacing.m) {
                            Avatar(
                                emoji: store.avatarEmoji(for: m.userID),
                                displayName: store.displayName(for: m.userID),
                                size: 28,
                                photoData: store.avatarPhotoData(for: m.userID)
                            )
                            Text(store.displayName(for: m.userID))
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(m.championships)").monospacedDigit().frame(width: 36, alignment: .trailing)
                        Text("\(m.daysPlayed)").monospacedDigit().frame(width: 48, alignment: .trailing)
                        Text("\(m.totalSolved)").monospacedDigit().frame(width: 40, alignment: .trailing)
                        Text("\(m.longestStreak)").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    .padding(.vertical, PuzzleSpacing.s)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .puzzleCard()
    }
}
