# Changelog

All notable changes to Puzzle House are documented here. This project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.6.0]

### Changed
- **SDK 27 & CI migration.** Moved the release workflow
  (`.github/workflows/release.yml`) to `xcode-27` runners and bumped the
  marketing version to `0.6.0` across all seven iOS and macOS app/extension
  targets (`26.0` minimum OS).
- **Liquid Glass chrome-vs-content refresh.** Separated translucent content
  card surfaces (opaque under Reduce Transparency; `puzzleCard()`, scoped
  background shadows) from Liquid Glass overlays and navigation chrome
  (`JoiningOverlay`, `UndoToast`), migrated `EmojiPicker` pinned headers from
  `.thinMaterial` to `.background(.bar)`, and removed glass-on-glass stacking
  in `CelebrationOverlay`.
- **Navigation modernization.** Adopted the SwiftUI `Tab` API with
  `.tabViewStyle(.sidebarAdaptable)` on iOS/iPadOS and consolidated each tab
  onto a single `NavigationStack` (`PuzzleHouseAdaptiveRoot`, `PaneNavigation`),
  keeping `RootMacView` on a single `NavigationSplitView`.
- **`HistoryView`, `TodayView`, `ResultCard`, and `ResultDetailSheet` redesign.**
  Refreshed card layout and visual hierarchy, updated day-by-day history
  presentation and detail sheets, and allowed the Today leaderboard rank badge
  to scale for Dynamic Type.
- **Interactive charts & 4-week calendar heatmap.** Upgraded `WinRateChart` and
  `GuessDistributionChart` with interactive selection, added a 4-week calendar
  activity heatmap and expanded member stats in `MemberDetailSheet`, and
  refined `StatsView`.
- **WidgetKit `.accented` Home Screen mode.** Added accented Liquid Glass
  rendering support and clean member initial formatting across `WidgetSnapshot`
  and `PuzzleHouseWidget` (shared with `PuzzleHouseMacWidget`).
- **Tech-debt cleanup.** Removed legacy `puzzleGlassCard()` /
  `puzzleGlassPill()` helpers, `AdaptivePane`, and pre-SDK-27 `.tabItem` /
  legacy material modifiers.

### Fixed
- **macOS parity.** Enabled cross-platform avatar photo upload in `SettingsView`
  and modernized `MacAddResultSheet` and `QuickEntryView`.

## [0.5.2]

### Changed
- **Streaks and highlights are now all-time.** The house streak and per-game
  streaks count the household's full run since day one instead of capping at the
  ~2-week rolling window (the old "15 house streak"). The Stats tab's
  "Highlights" — most-played game, reigning champion, longest current streak,
  sweep days, puzzles solved — are computed over your complete history too. Both
  read the local all-time archive that already powers History, charts,
  achievements, and profiles, so there's no extra fetch. The Stats tab now
  separates an explicit **This week** section (the weekly leaderboard and recap)
  from the **All-time** section, and active-member detection still uses a 14-day
  recency window so one person's vacation doesn't break the house streak.

### Performance
- Made the now-all-time streak math cheap as history grows: active-member
  detection is a single pass over results instead of one scan per member, and
  per-game streak scans in the achievement engine run over the per-member slice
  rather than the whole household. Today's house-streak badge is computed once
  per render instead of twice. All behavior-preserving.

### Security
- Hardened the shared-zone trust boundary (members can write to each other's
  data): reactions are validated against the curated picker set before syncing,
  result deletion now enforces author-only at the API layer (not just in the UI),
  member display names are length-capped where they're saved and where they
  appear in notifications, and the offline-queue filename is sanitized against
  path traversal. No behavior change for normal use.

## [0.5.1]

### Fixed
- **Full history restored.** The History tab now shows your complete all-time
  history grouped by day instead of only the most recent ~15 days. It reads from
  the local all-time archive (the same source that already powers charts,
  achievements, and member profiles), so there's no extra fetch and it renders
  instantly on launch. The 14-day rolling window is still used internally for
  streak math and today's leaderboard.

## [0.5.0]

### Added
- **Data safety: backup, export, undo & restore.** Puzzle House now keeps local
  backups of your household data and can export them, so your history isn't tied
  to a single iCloud zone. Deleting a result offers a one-tap Undo, and a full
  restore flow can bring a household's data back from a backup.

## [0.4.1]

### Added
- **Instant cold start.** The app now caches your houses and today's leaderboard
  locally and paints them immediately on launch, then refreshes from iCloud in
  the background — no more multi-second "Loading your houses…" spinner for
  returning users.
- **Offline resilience.** If iCloud is unreachable on launch, the app shows your
  last-known data instead of an error screen.

### Changed
- Trimmed work off the launch critical path: identity and the household list now
  load concurrently, and silent-push subscription setup, the offline-queue
  drain, and notification scheduling run after the UI is already up.

### Fixed
- A failed background refresh (e.g. a brief network drop or a pull-to-refresh
  while offline) no longer wipes a working screen — your data stays put and the
  next refresh retries.
- Switching to a house that fails to load now keeps the previous house on screen
  instead of leaving an empty pane under the new house's name.
