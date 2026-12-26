import SwiftUI

/// The top app section, shared by the iPhone tab bar and the iPad sidebar.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case today, stats, history, houses, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .stats: return "Stats"
        case .history: return "History"
        case .houses: return "Houses"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "calendar.circle"
        case .stats: return "chart.bar.xaxis"
        case .history: return "clock.arrow.circlepath"
        case .houses: return "house"
        case .settings: return "gearshape"
        }
    }
}

/// Adaptive shell: uses `TabView` with `.sidebarAdaptable` so iPhone shows a
/// bottom tab bar and iPad adapts between a tab bar and sidebar. Each tab owns
/// a single `NavigationStack` around its feature view.
struct PuzzleHouseAdaptiveRoot: View {
    @Bindable var store: HouseholdStore
    @State private var section: AppSection = .today

    var body: some View {
        TabView(selection: $section) {
            ForEach(AppSection.allCases) { section in
                Tab(section.title, systemImage: section.symbol, value: section) {
                    NavigationStack {
                        view(for: section)
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    @ViewBuilder
    private func view(for section: AppSection) -> some View {
        switch section {
        case .today: TodayView(store: store)
        case .stats: StatsView(store: store)
        case .history: HistoryView(store: store)
        case .houses: HouseSwitcherView(store: store)
        case .settings: SettingsView(store: store)
        }
    }
}
