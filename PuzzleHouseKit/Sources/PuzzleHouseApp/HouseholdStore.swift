import Foundation
import Observation
import CloudKit
#if canImport(WidgetKit)
import WidgetKit
#endif
import PuzzleCore
import PuzzleCloudKit
import PuzzleParsers
import PuzzleScoring
import PuzzleUI

/// Observable application state. Holds the current user, the list of
/// households the user belongs to, the active household, today's results, a
/// 14-day rolling window (`recentResults`) used for today's leaderboard,
/// notifications, and the weekly recap, and the all-time archive (`allResults`)
/// that powers streaks, charts, achievements, and member profiles.
/// Process-wide accessor so the `AppDelegate` (which exists outside the
/// SwiftUI hierarchy) can route incoming silent pushes to whichever store
/// the app set up at launch. Set once during `PuzzleHouseAppEntry.init`.
@MainActor
public enum PuzzleHouseSharedStore {
    public static var current: HouseholdStore?
    /// Share metadata delivered before the store was ready — typically a cold
    /// launch from tapping an invite link, where the scene connects before
    /// `bootstrap()` finishes. Drained by `drainPendingShareIfNeeded()`.
    public static var pendingShareMetadata: CKShare.Metadata?
}

@MainActor
@Observable
public final class HouseholdStore {
    public enum BootstrapState: Sendable, Equatable {
        case idle
        case loading
        case ready
        case error(String)
    }

    public private(set) var state: BootstrapState = .idle
    public private(set) var currentUserID: String?
    public private(set) var households: [Household] = []
    public private(set) var selectedHouseholdID: Household.ID?
    public private(set) var members: [Membership] = []
    public private(set) var today: PuzzleDay
    public private(set) var todayResults: [PuzzleResult] = []
    public private(set) var recentResults: [PuzzleResult] = []
    /// All-time results for the selected household, backed by a local archive
    /// (see `ResultArchiveStore`). Powers charts, achievements, and member
    /// profiles. Falls back to the 14-day window when no archive store is
    /// available (tests / CLI / the Messages extension).
    public private(set) var allResults: [PuzzleResult] = []
    public private(set) var reactions: [Reaction] = []
    public private(set) var notificationStatus: AuthorizationStatus = .notDetermined
    public private(set) var lastDrainError: String?
    public private(set) var lastDrainCount: Int = 0
    /// True while we're in the middle of swapping to / refreshing a household.
    /// Driven by `loadHousehold` so UI can show a spinner.
    public private(set) var isLoadingHousehold: Bool = false
    /// True while we're accepting an incoming invite and waiting for the
    /// shared house to replicate into our account. Drives the "Joining…" UI.
    public private(set) var isJoining: Bool = false
    /// A milestone to celebrate (newly-unlocked achievement). Set by
    /// `detectCelebration`, presented by the root view, cleared via
    /// `consumeCelebration()`.
    public private(set) var pendingCelebration: Celebration?
    /// The most recently deleted result, kept briefly so the UI can offer a
    /// one-tap Undo. Re-submitting restores it exactly (deterministic ID).
    /// Cleared on undo, on a timeout the UI drives, or when the house changes.
    public private(set) var recentlyDeletedResult: PuzzleResult?
    public var preferences: UserPreferences

    /// How many days of history to keep in the rolling `recentResults` window —
    /// the data behind today's leaderboard, the weekly recap, notification
    /// timing, and active-member detection. Streaks read the all-time archive
    /// (`allResults`) instead, so this window no longer caps streak length.
    public static let streakWindowDays = 14

    private let service: any CloudKitServicing
    private let queue: OfflineWriteQueue?
    private let notifications: any NotificationServicing
    private let widgetStore: WidgetSnapshotStore?
    private let archiveStore: ResultArchiveStore?
    private let cacheStore: HouseholdCacheStore?
    private let backupStore: BackupStore?
    private let clock: @Sendable () -> Date

    public init(
        service: any CloudKitServicing,
        queue: OfflineWriteQueue? = nil,
        notifications: any NotificationServicing = NotificationService(),
        widgetStore: WidgetSnapshotStore? = nil,
        archiveStore: ResultArchiveStore? = nil,
        cacheStore: HouseholdCacheStore? = nil,
        backupStore: BackupStore? = nil,
        preferences: UserPreferences = .init(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.service = service
        self.queue = queue
        self.notifications = notifications
        self.widgetStore = widgetStore
        self.archiveStore = archiveStore
        self.cacheStore = cacheStore
        self.backupStore = backupStore
        self.preferences = preferences
        self.clock = now
        self.today = PuzzleDay(date: now(), timeZone: .current)
    }

    // MARK: - Derived

    public var selectedHousehold: Household? {
        guard let id = selectedHouseholdID else { return nil }
        return households.first(where: { $0.id == id })
    }

    public var spoilerMap: [PuzzleResult.ID: SpoilerVisibility] {
        guard let uid = currentUserID else { return [:] }
        return SpoilerPolicy.visibilities(
            for: todayResults,
            viewerUserID: uid,
            viewerPreferences: preferences
        )
    }

    public var leaderboard: [PlayerDailyScore] {
        CombinedScore.leaderboard(todayResults, day: today)
    }

    /// All-time consecutive-day house streak. Computed from `allResults` (the
    /// local archive), not the 14-day `recentResults` window, so it counts the
    /// household's full run since day one rather than capping at ~14. The
    /// "active member" vacation tolerance still uses a 14-day recency cutoff
    /// internally, so the longer history doesn't change who counts as active.
    public var houseStreak: Int {
        StreakCalculator.houseStreak(
            results: allResults,
            memberUserIDs: members.map(\.userID),
            today: today
        )
    }

    /// All-time per-game streak for a member — read from `allResults` so it isn't
    /// truncated by the rolling window.
    public func gameStreak(userID: String, gameID: String) -> Int {
        StreakCalculator.gameStreak(
            results: allResults,
            gameID: gameID,
            userID: userID,
            today: today
        )
    }

    /// The full achievement shelf for a member, computed locally from all-time
    /// history (`allResults`). Works for any member since the shared zone gives
    /// everyone read access to every result.
    public func achievements(
        for userID: String
    ) -> [(definition: AchievementDefinition, earned: Bool, progress: AchievementProgress?)] {
        AchievementEngine.evaluate(
            AchievementEngine.context(results: allResults, userID: userID, today: today)
        )
    }

    /// Just the earned badge tokens — used by the milestone-celebration de-dup.
    public func earnedAchievements(for userID: String) -> [Achievement] {
        AchievementEngine.earned(
            AchievementEngine.context(results: allResults, userID: userID, today: today)
        )
    }

    public func displayName(for userID: String) -> String {
        members.first(where: { $0.userID == userID })?.displayName ?? "Someone"
    }

    public func avatarEmoji(for userID: String) -> String {
        members.first(where: { $0.userID == userID })?.avatarEmoji ?? "🧩"
    }

    public func avatarPhotoData(for userID: String) -> Data? {
        members.first(where: { $0.userID == userID })?.avatarPhotoData
    }

    /// True when we belong to the current house but haven't picked a name yet —
    /// drives the one-time first-run profile prompt.
    public var needsProfileSetup: Bool {
        guard ProfileDefaults.displayName == nil, let uid = currentUserID else { return false }
        return members.contains { $0.userID == uid }
    }

    // MARK: - Bootstrap

    public func bootstrap() async {
        // Paint the last-known state from the local cache immediately so a cold
        // start shows the user's houses without waiting on the network. Returns
        // false on a first-ever launch (nothing cached) — then we show the
        // spinner while the first load runs.
        var painted = hydrateFromCache()
        if !painted { state = .loading }
        do {
            // Identity and the household list don't depend on each other — fetch
            // them concurrently to shave a round-trip off the critical path.
            async let identity = service.currentUserRecordName()
            async let houses = service.households()
            let liveUserID = try await identity
            let liveHouseholds = try await houses

            // Optimistic paint may have shown a *previous* iCloud account's
            // data. If the account changed since we cached, discard everything
            // (including the on-disk caches) before adopting the new account.
            if painted, let cached = currentUserID, cached != liveUserID {
                discardHydratedState()
                painted = false
            }
            currentUserID = liveUserID
            households = liveHouseholds

            // Reconcile the selection against the live list so a house deleted
            // on another device doesn't linger — and can't resurrect from cache.
            if let selected = selectedHouseholdID,
               !households.contains(where: { $0.id == selected }) {
                selectedHouseholdID = households.first?.id
                clearSelectedHouseholdData()
            } else if selectedHouseholdID == nil {
                selectedHouseholdID = households.first?.id
            }

            if let id = selectedHouseholdID {
                await loadHousehold(id, destructiveOnError: !painted)
            }
            // A destructive load failure (first-ever launch) leaves state in
            // `.error`; don't paper over it with `.ready`.
            if case .error = state {} else {
                state = .ready
                writeCacheSnapshot()
            }
        } catch {
            // Distinguish "no iCloud account / signed out" (discard — we must
            // not keep showing a gone account's data) from a transient network
            // blip (keep the cache-painted screen rather than nuking it).
            if !painted || isAccountFailure(error) {
                if painted { discardHydratedState() }
                state = .error(String(describing: error))
            }
            // else: transient failure with cached data on screen — keep it.
        }

        // Everything below is off the critical path — none of it affects first
        // paint, so it runs only after we're already `.ready`.
        Task { await service.ensureSyncSubscriptions() }  // idempotent setup
        await drainPendingResults()   // catch up on Share-Ext submissions
        notificationStatus = await notifications.currentAuthorizationStatus()
        if notificationStatus == .authorized {
            await rescheduleNotifications()
        }
    }

    // MARK: - Local cache (stale-while-revalidate)

    /// Synchronously paint the last cached state so the very first SwiftUI
    /// render already sees `.ready` instead of the loading spinner. No `await`
    /// happens between reading the file and assigning `state`, so the spinner
    /// never flashes. Returns whether a snapshot was applied.
    /// Internal (not private) so unit tests can exercise the day-rollover and
    /// hit/miss logic in isolation from the network revalidation.
    func hydrateFromCache() -> Bool {
        guard let snapshot = cacheStore?.read() else { return false }
        currentUserID = snapshot.currentUserID
        households = snapshot.households
        selectedHouseholdID = snapshot.selectedHouseholdID
        members = snapshot.members
        recentResults = snapshot.recentResults
        reactions = snapshot.reactions

        // Day rollover: only treat cached "today" results as today's if they
        // were written today (in the selected household's time zone). Otherwise
        // drop them — but keep households, roster, and the rolling history so
        // the shell and streaks still render without a flicker.
        let timeZone = snapshot.households
            .first(where: { $0.id == snapshot.selectedHouseholdID })?.timeZone ?? .current
        let liveToday = PuzzleDay(date: clock(), timeZone: timeZone)
        today = liveToday
        todayResults = snapshot.dayISO == liveToday.isoString ? snapshot.todayResults : []

        // All-time history lives in its own local archive (keyed by household);
        // read it synchronously too so charts / achievements render instantly.
        if let selected = snapshot.selectedHouseholdID {
            allResults = archiveStore?.read(householdID: selected) ?? []
        }

        state = .ready
        return true
    }

    /// Persist the current state so the next cold start can paint instantly.
    /// Written synchronously (the payload is a few hundred bytes, atomic) —
    /// same as `writeWidgetSnapshot()` — so the on-disk cache is always coherent
    /// with what's on screen right after any mutation.
    private func writeCacheSnapshot() {
        guard let cacheStore, let uid = currentUserID else { return }
        let snapshot = HouseholdCacheSnapshot(
            currentUserID: uid,
            households: households,
            selectedHouseholdID: selectedHouseholdID,
            members: members,
            todayResults: todayResults,
            recentResults: recentResults,
            reactions: reactions,
            dayISO: today.isoString,
            updatedAt: clock()
        )
        cacheStore.write(snapshot)
    }

    /// Wipe everything tied to the signed-in account, including the on-disk app
    /// and widget caches — used when the cache turns out to belong to a
    /// different iCloud user, or the user signed out, so neither the app nor the
    /// widget keeps showing the previous account's data.
    private func discardHydratedState() {
        currentUserID = nil
        households = []
        selectedHouseholdID = nil
        clearSelectedHouseholdData()
        cacheStore?.clear()
        widgetStore?.clear()
    }

    /// Clear the per-household data (roster, results, reactions) without
    /// touching the household list — used when the selected house is gone but
    /// others remain.
    private func clearSelectedHouseholdData() {
        members = []
        todayResults = []
        recentResults = []
        allResults = []
        reactions = []
        recentlyDeletedResult = nil
    }

    /// Whether an error means "no usable iCloud account" (discard cached data
    /// and surface an error) rather than a transient blip (keep showing stale
    /// data). Mirrors the CloudKit failure classification in `friendlyShareError`.
    private func isAccountFailure(_ error: Error) -> Bool {
        if let ck = error as? CKError { return ck.code == .notAuthenticated }
        if let svc = error as? CloudKitServiceError {
            switch svc {
            case .accountUnavailable, .missingContainer: return true
            case .householdNotFound, .zoneCreationFailed, .shareCreationFailed: return false
            }
        }
        return false
    }

    // MARK: - Notifications

    public func requestNotificationPermission() async {
        if let granted = try? await notifications.requestAuthorization() {
            notificationStatus = granted ? .authorized : .denied
            if granted { await rescheduleNotifications() }
        }
    }

    /// Wipes the offline write queue. Returns the number of items dropped so
    /// the UI can report it. Doesn't touch CloudKit — for that, delete the
    /// household in the Houses tab.
    @discardableResult
    public func clearLocalData() -> Int {
        guard let queue else { return 0 }
        let dropped = (try? queue.count()) ?? 0
        for r in (try? queue.pending()) ?? [] { queue.remove(r.id) }
        return dropped
    }

    public func rescheduleNotifications() async {
        // Clear everything first; we re-add based on current prefs.
        await notifications.cancelAll()
        if preferences.notifyDailyReminder {
            let mySubmissions = recentResults
                .filter { $0.authorUserID == currentUserID }
                .map(\.submittedAt)
            let timeZone = selectedHousehold?.timeZone ?? .current
            let (hour, minute) = NotificationPolicy.reminderTime(
                preference: preferences.preferredReminderTime,
                recentSubmissions: mySubmissions,
                in: timeZone
            )
            try? await notifications.scheduleDailyReminder(hour: hour, minute: minute)
        }
        if preferences.notifyWeeklyRecap {
            try? await notifications.scheduleWeeklyRecap(
                weekday: NotificationPolicy.weeklyRecapWeekday,
                hour: NotificationPolicy.weeklyRecapHour
            )
        }
    }

    public func switchHousehold(_ id: Household.ID) async {
        let previous = selectedHouseholdID
        // A pending undo belongs to the house the result was deleted in; drop it
        // on a real switch so we can't re-submit into — or paint a banner over —
        // a different house.
        if id != previous { recentlyDeletedResult = nil }
        selectedHouseholdID = id
        // On a failed switch, revert the selection so the header and the
        // on-screen data stay coherent (we keep the previous house showing
        // rather than an empty pane under the new house's name).
        if await loadHousehold(id) == false {
            selectedHouseholdID = previous
        }
    }

    public func refresh() async {
        guard let id = selectedHouseholdID else { return }
        await loadHousehold(id)
    }

    /// How many submissions are currently waiting in the offline queue. The
    /// Settings → Diagnostics screen reads this; the Share Extension drops
    /// entries here when it can't reach iCloud directly.
    public func pendingQueueCount() -> Int {
        (try? queue?.count()) ?? 0
    }

    /// Called from the app entry point on `scenePhase` → `.active` and after
    /// successful submits. Idempotent; safe to call repeatedly. Records the
    /// last drain count + any error so the Diagnostics view can show what
    /// happened.
    public func drainPendingResults() async {
        guard let queue else {
            lastDrainError = "No App Group container available — drain skipped."
            return
        }
        guard let householdID = selectedHouseholdID,
              let uid = currentUserID,
              let household = selectedHousehold
        else {
            lastDrainError = "No household selected yet — drain skipped."
            return
        }

        let pending = (try? queue.pending()) ?? []
        guard !pending.isEmpty else {
            lastDrainCount = 0
            lastDrainError = nil
            return
        }

        var submitted = 0
        var firstError: String?
        for placeholder in pending {
            let deterministicID = PuzzleResult.deterministicID(
                authorUserID: uid,
                gameID: placeholder.gameID,
                puzzleNumber: placeholder.puzzleNumber
            )
            // The Share Extension computed `puzzleDay` at share time using
            // the user's then-current time zone; respect that rather than
            // re-deriving from submittedAt (which would jump to a new day
            // if the user crossed midnight between sharing and the drain
            // running). `household` is kept in the guard above so we can
            // still surface it as an error if it disappears, but we don't
            // need its time zone here.
            _ = household
            let real = PuzzleResult(
                id: deterministicID,
                householdID: householdID,
                authorUserID: uid,
                gameID: placeholder.gameID,
                puzzleNumber: placeholder.puzzleNumber,
                puzzleDay: placeholder.puzzleDay,
                rawScore: placeholder.rawScore,
                rawPayload: placeholder.rawPayload,
                gridData: placeholder.gridData,
                submittedAt: placeholder.submittedAt
            )
            do {
                try await service.submit(real)
                queue.remove(placeholder.id)
                insertOptimistically(real)
                submitted += 1
            } catch {
                if firstError == nil {
                    firstError = String(describing: error)
                }
                continue
            }
        }
        lastDrainCount = submitted
        lastDrainError = firstError
        if submitted > 0 {
            await refresh()
        }
    }

    /// Loads the selected household's roster, results, and reactions.
    /// - Parameter destructiveOnError: when `true`, a query failure flips the
    ///   whole app into `.error`. Pass `true` only when there's no already-good
    ///   data on screen to fall back on (a first-ever launch). A background
    ///   refresh passes `false`, so a transient blip never nukes a working
    ///   screen. Returns whether the load committed fresh data.
    @discardableResult
    private func loadHousehold(_ id: Household.ID, destructiveOnError: Bool = false) async -> Bool {
        isLoadingHousehold = true
        defer { isLoadingHousehold = false }

        let now = clock()
        let timeZone = households.first(where: { $0.id == id })?.timeZone ?? .current
        today = PuzzleDay(date: now, timeZone: timeZone)
        let windowStart = today.advanced(by: -Self.streakWindowDays)

        async let m = try service.members(in: id)
        async let r = try service.results(in: id, on: today)
        async let recent = try service.recentResults(in: id, since: windowStart)
        let loadedMembers: [Membership]
        let loadedToday: [PuzzleResult]
        let loadedRecent: [PuzzleResult]
        do {
            // Stage into locals and commit together, so a mid-flight failure
            // can't leave a half-updated screen (or clobber good cached data).
            loadedMembers = try await m
            loadedToday = Self.dedupe(try await r)
            loadedRecent = Self.dedupe(try await recent)
        } catch {
            if destructiveOnError { state = .error(String(describing: error)) }
            return false
        }
        members = loadedMembers
        todayResults = loadedToday
        recentResults = loadedRecent
        // Self-heal: if we belong to this house but have no membership record
        // yet (joined before membership-on-join shipped, or the accept-time
        // write lost a race with zone replication), create one now so we show
        // up in everyone's roster — then reflect it locally.
        if let uid = currentUserID, !members.contains(where: { $0.userID == uid }) {
            if (try? await service.ensureMembership(in: id)) != nil {
                members = (try? await service.members(in: id)) ?? members
            }
        }
        // If our membership still has a placeholder name ("Me"/"New member"),
        // replace it with the name we picked elsewhere — leaving any custom
        // per-house name alone.
        await applySavedProfileIfPlaceholder()
        // Reactions are optional. If the Reaction record type isn't indexed in
        // CloudKit yet (typical on a fresh container), or any other error
        // happens, just show an empty list rather than failing the whole load.
        reactions = (try? await service.reactions(in: id, since: windowStart)) ?? []
        await refreshArchive(householdID: id)
        detectCelebration()
        writeWidgetSnapshot()
        writeCacheSnapshot()
        snapshotBackupIfDue()
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        return true
    }

    /// Read the on-disk archive, backfill all-time from CloudKit the first time
    /// we see this house on this device, fold in the freshly-loaded recent
    /// window, then publish + persist `allResults`. Avoids re-fetching all
    /// history on every launch — only the initial backfill is a full fetch.
    private func refreshArchive(householdID: Household.ID) async {
        guard let archiveStore else {
            // No App Group: fall back to the loaded window so history-dependent
            // features still have the recent data to work with.
            allResults = recentResults
            return
        }
        var cached = archiveStore.read(householdID: householdID)
        if cached.isEmpty {
            cached = (try? await service.allResults(in: householdID)) ?? []
        }
        // `dedupe` collapses by (user, game, puzzle, day) keeping the latest
        // submission, so folding the fresh window over the cache also absorbs
        // edits and any stray pre-deterministic-ID records.
        allResults = Self.dedupe(cached + recentResults)
        archiveStore.write(allResults, householdID: householdID)
    }

    private func writeWidgetSnapshot() {
        guard let widgetStore, let household = selectedHousehold else { return }
        let entries = leaderboard.map { score in
            WidgetSnapshot.Entry(
                userID: score.userID,
                displayName: displayName(for: score.userID),
                avatarEmoji: avatarEmoji(for: score.userID),
                combinedScore: score.combined,
                gamesPlayed: score.perGame.count
            )
        }
        let snap = WidgetSnapshot(
            updatedAt: clock(),
            householdName: household.name,
            householdIcon: household.iconEmoji,
            dayISO: today.isoString,
            houseStreak: houseStreak,
            entries: entries
        )
        widgetStore.write(snap)
    }

    /// True when a result falls within the rolling window for which reactions
    /// are loaded and kept in memory.
    public func isWithinReactionWindow(_ result: PuzzleResult) -> Bool {
        result.puzzleDay >= today.advanced(by: -Self.streakWindowDays)
    }

    public func reactions(for resultID: PuzzleResult.ID) -> [Reaction] {
        reactions.filter { $0.targetResultID == resultID }
    }

    public func reactionSummary(for resultID: PuzzleResult.ID) -> [(emoji: String, count: Int)] {
        let r = reactions(for: resultID)
        let grouped = Dictionary(grouping: r, by: \.emoji)
        return grouped.map { ($0.key, $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    /// Collapse duplicate (user, game, puzzleNumber, day) tuples — defends
    /// against any stray pre-deterministic-ID records still sitting in the
    /// shared zone. Keeps the most recently submitted entry.
    static func dedupe(_ results: [PuzzleResult]) -> [PuzzleResult] {
        let sorted = results.sorted { $0.submittedAt < $1.submittedAt }
        var byKey: [String: PuzzleResult] = [:]
        for r in sorted {
            let key = "\(r.authorUserID)|\(r.gameID)|\(r.puzzleNumber)|\(r.puzzleDay.epoch)"
            byKey[key] = r        // later overwrites earlier
        }
        return Array(byKey.values).sorted { $0.submittedAt < $1.submittedAt }
    }

    // MARK: - Mutations

    public func createHousehold(name: String, iconEmoji: String) async throws {
        let new = try await service.createHousehold(name: name, iconEmoji: iconEmoji)
        households.append(new)
        await switchHousehold(new.id)
    }

    public func renameHousehold(_ household: Household, name: String, iconEmoji: String) async throws {
        var updated = household
        updated.name = name
        updated.iconEmoji = iconEmoji
        try await service.update(updated)
        if let idx = households.firstIndex(where: { $0.id == household.id }) {
            households[idx] = updated
        }
        writeCacheSnapshot()
    }

    public func deleteHousehold(_ household: Household) async throws {
        try await service.deleteHousehold(household.id)
        archiveStore?.clear(householdID: household.id)
        households.removeAll { $0.id == household.id }
        if selectedHouseholdID == household.id {
            selectedHouseholdID = households.first?.id
            if let id = selectedHouseholdID { await loadHousehold(id) }
            else { clearSelectedHouseholdData() }
        }
        // Persist the smaller list so a relaunch can't resurrect the deleted
        // house from a stale cache (bootstrap's reconcile is the second guard).
        writeCacheSnapshot()
    }

    public func inviteURL(for household: Household) async throws -> URL {
        try await service.shareURL(for: household)
    }

    /// Called by the AppDelegate when iOS hands us a CKShare metadata after
    /// the recipient taps a share URL. Accepts the share, refreshes the
    /// household list so the new entry shows up in the Houses tab, and
    /// switches to it.
    public func acceptIncomingShare(_ metadata: CKShare.Metadata) async {
        isJoining = true
        defer { isJoining = false }
        do {
            let id = try await service.acceptShare(metadata)
            // The shared zone may still be replicating into our account. Poll
            // briefly for the house to surface in our list before switching, so
            // we don't land on an empty screen the first time.
            for attempt in 0..<6 {
                let all = (try? await service.households()) ?? households
                households = all
                if all.contains(where: { $0.id == id }) { break }
                if attempt < 5 { try? await Task.sleep(for: .milliseconds(700)) }
            }
            // Switch regardless — `loadHousehold` retries zone resolution and
            // its backfill writes our membership so we appear in the roster.
            await switchHousehold(id)
        } catch {
            state = .error(friendlyShareError(error))
        }
    }

    /// Accept an invite that arrived before we were ready (cold launch). Safe
    /// to call repeatedly; it no-ops until we're bootstrapped and only runs
    /// once per stashed invite. Call after `bootstrap()`.
    public func drainPendingShareIfNeeded() async {
        guard currentUserID != nil else { return }   // wait until bootstrapped
        guard let metadata = PuzzleHouseSharedStore.pendingShareMetadata else { return }
        PuzzleHouseSharedStore.pendingShareMetadata = nil
        await acceptIncomingShare(metadata)
    }

    public func submit(parsed: ParsedResult, rawPayload: String) async throws {
        guard let householdID = selectedHouseholdID,
              let uid = currentUserID,
              let household = selectedHousehold
        else { return }
        let result = PuzzleResult(
            parsed: parsed,
            householdID: householdID,
            authorUserID: uid,
            rawPayload: rawPayload,
            timeZone: household.timeZone,
            submittedAt: clock()
        )
        try await service.submit(result)
        insertOptimistically(result)
        await refresh()
    }

    /// Insert a freshly-submitted result into the in-memory lists so the UI
    /// updates immediately, without waiting for the CloudKit roundtrip.
    /// Dedupe in `loadHousehold` handles any duplicate that comes back from
    /// the subsequent refresh.
    private func insertOptimistically(_ result: PuzzleResult) {
        if result.puzzleDay == today {
            todayResults = Self.dedupe(todayResults + [result])
        }
        let windowStart = today.advanced(by: -Self.streakWindowDays)
        if result.puzzleDay >= windowStart {
            recentResults = Self.dedupe(recentResults + [result])
        }
        allResults = Self.dedupe(allResults + [result])
        if let archiveStore, let id = selectedHouseholdID {
            archiveStore.write(allResults, householdID: id)
        }
        writeWidgetSnapshot()
        writeCacheSnapshot()
    }

    public func deleteResult(_ result: PuzzleResult) async throws {
        guard let householdID = selectedHouseholdID else { return }
        // Defense in depth: the shared CloudKit zone grants every participant
        // write access to every record, so authorship is enforced here (matching
        // the author-only UI gate) rather than relying on the platform — you can
        // only delete results you submitted.
        guard result.authorUserID == currentUserID else { return }
        try await service.deleteResult(result.id, in: householdID)
        todayResults.removeAll { $0.id == result.id }
        recentResults.removeAll { $0.id == result.id }
        allResults.removeAll { $0.id == result.id }
        archiveStore?.write(allResults, householdID: householdID)
        writeCacheSnapshot()
        // Offer a recovery window: a hard delete is otherwise irreversible.
        recentlyDeletedResult = result
    }

    /// Undo a result deletion by re-submitting it. `submit` is idempotent on the
    /// deterministic record ID, so the original CloudKit record comes back
    /// exactly. No-op if the marker was already consumed/cleared.
    public func restoreResult(_ result: PuzzleResult) async throws {
        recentlyDeletedResult = nil
        try await service.submit(result)
        insertOptimistically(result)
        await refresh()
    }

    /// Dismiss the pending Undo affordance without restoring (timeout / manual).
    public func clearRecentlyDeletedResult() {
        recentlyDeletedResult = nil
    }

    public func react(to resultID: PuzzleResult.ID, emoji: String) async throws {
        guard let householdID = selectedHouseholdID, let uid = currentUserID else { return }
        // Only persist reactions from the curated set the picker offers, so the
        // shared zone can't accumulate arbitrary or oversized strings that every
        // other member would then render.
        guard ReactionPicker.quickReactions.contains(emoji) else { return }
        try await service.react(to: resultID, in: householdID, emoji: emoji)
        // Optimistic local update: replace any existing reaction by the same
        // user on the same result so the UI reflects "one reaction per
        // person" immediately.
        reactions.removeAll { $0.targetResultID == resultID && $0.authorUserID == uid }
        let id = Reaction.deterministicID(targetResultID: resultID, authorUserID: uid)
        reactions.append(Reaction(id: id, targetResultID: resultID, authorUserID: uid, emoji: emoji))
        writeCacheSnapshot()
    }

    public func clearMyReaction(on resultID: PuzzleResult.ID) async throws {
        guard let householdID = selectedHouseholdID, let uid = currentUserID else { return }
        try await service.clearReaction(to: resultID, in: householdID)
        reactions.removeAll { $0.targetResultID == resultID && $0.authorUserID == uid }
        writeCacheSnapshot()
    }

    public func myReaction(for resultID: PuzzleResult.ID) -> String? {
        guard let uid = currentUserID else { return nil }
        return reactions.first { $0.targetResultID == resultID && $0.authorUserID == uid }?.emoji
    }

    // MARK: - Backup

    /// Assemble a complete, portable backup of the selected household from the
    /// already-loaded in-memory state: metadata, roster, all-time results (the
    /// longitudinal record worth protecting, read from the local archive), and
    /// the reactions currently held. Returns nil when no house is selected.
    ///
    /// Reactions are the recent rolling window the app keeps in memory rather
    /// than the full all-time set — acceptable since reactions are ephemeral;
    /// the results (the data worth protecting) are complete.
    public func makeBackup() -> HouseholdBackup? {
        guard let household = selectedHousehold else { return nil }
        return HouseholdBackup(
            exportedAt: clock(),
            household: household,
            members: members,
            results: allResults,
            reactions: reactions
        )
    }

    /// Write a full durable backup of the just-loaded household to this member's
    /// own on-device store, throttled to once a day per house. Runs off the main
    /// actor (file I/O); the throttle stamp updates only on a successful write so
    /// a failure retries on the next load.
    private func snapshotBackupIfDue() {
        guard let backupStore, let backup = makeBackup() else { return }
        let key = "puzzle-house.lastBackup.\(backup.household.id)"
        let now = clock()
        if let last = UserDefaults.standard.object(forKey: key) as? Date,
           now.timeIntervalSince(last) < 24 * 60 * 60 {
            return
        }
        Task.detached(priority: .utility) {
            if backupStore.write(backup) {
                UserDefaults.standard.set(now, forKey: key)
            }
        }
    }

    /// Locally-stored backups for households NOT in the current live list — i.e.
    /// houses that have gone away (e.g. the creator's account is no longer
    /// reachable) and can be rebuilt from this device's copy. Drives the
    /// "Restore a saved house" list in Settings.
    public func restorableBackups() -> [HouseholdBackup] {
        guard let backupStore else { return [] }
        let liveIDs = Set(households.map(\.id))
        return backupStore.readAll().filter { !liveIDs.contains($0.household.id) }
    }

    /// Outcome of a restore: the rebuilt household plus how many results actually
    /// made it into CloudKit, so the UI can flag a partial restore (e.g. some
    /// writes failed on a flaky connection) instead of reporting a misleading
    /// success.
    public struct RestoreOutcome: Sendable {
        public let household: Household
        public let restoredResults: Int
        public let totalResults: Int
        public var isComplete: Bool { restoredResults == totalResults }
    }

    /// Rebuild a household from a backup bundle in the current user's own
    /// CloudKit account — recovering a house whose original zone is gone, or
    /// importing an exported file. The new house gets a fresh zone owned by this
    /// user; results and roster entries are rewritten to the new household ID
    /// (authorship preserved via `authorUserID`). Other members rejoin via a
    /// fresh invite — their history is already restored.
    @discardableResult
    public func restore(from backup: HouseholdBackup) async throws -> RestoreOutcome {
        // 1. Fresh zone + household in our private DB. `createHousehold` also
        //    writes our own owner membership.
        var new = try await service.createHousehold(
            name: backup.household.name,
            iconEmoji: backup.household.iconEmoji
        )
        // Preserve the original time zone (createHousehold uses the device's).
        if backup.household.timeZoneIdentifier != new.timeZoneIdentifier {
            var adjusted = new
            adjusted.timeZoneIdentifier = backup.household.timeZoneIdentifier
            try? await service.update(adjusted)
            new = adjusted   // keep the local copy in step with CloudKit
        }
        // 2. Re-seed results under the new household ID, counting successes so a
        //    partial write (flaky network) is surfaced rather than hidden behind
        //    the locally-seeded archive below. `submit` writes each record as-is
        //    (authorUserID preserved) and queues failures for later retry.
        var restored = 0
        for result in backup.results {
            do {
                try await service.submit(result.withHouseholdID(new.id))
                restored += 1
            } catch {
                continue
            }
        }
        // 3. Re-seed other members so the roster looks complete before they
        //    rejoin. Skip our own — `createHousehold` already made our owner
        //    membership, and we don't want to downgrade our role to the backup's.
        for membership in backup.members where membership.userID != currentUserID {
            try? await service.updateMembership(membership.withHouseholdID(new.id))
        }
        // Seed the local all-time archive immediately so the restored house
        // shows its full history right away, without waiting for CloudKit's
        // query index to catch up with the re-submitted records.
        archiveStore?.write(backup.results.map { $0.withHouseholdID(new.id) }, householdID: new.id)
        // The source orphan backup (if any) is superseded by the rebuilt house —
        // drop it so it doesn't reappear as restorable and invite a duplicate
        // restore. A no-op for imported files (not in our store).
        backupStore?.clear(householdID: backup.household.id)
        // 4. Adopt + switch to the restored house (also writes a fresh backup).
        if !households.contains(where: { $0.id == new.id }) {
            households.append(new)
        }
        await switchHousehold(new.id)
        return RestoreOutcome(
            household: new, restoredResults: restored, totalResults: backup.results.count
        )
    }

    // MARK: - Remote notification handling

    /// Called by the AppDelegate when a CloudKit silent push arrives. Refresh
    /// data, then run two derived-state checks: "Mom solved before you" and
    /// "Today's champion is decided".
    public func handleRemoteCloudKitNotification() async {
        await refresh()
        await runSolvedBeforeYouCheck()
        await runChampionCheck()
    }

    /// Fires a local notification the first time, per (household, game, day),
    /// that another member submits a result the viewer hasn't matched yet.
    private func runSolvedBeforeYouCheck() async {
        guard preferences.notifySolvedBeforeYou,
              let uid = currentUserID,
              let householdID = selectedHouseholdID
        else { return }
        let myToday = Set(
            todayResults.filter { $0.authorUserID == uid }
                .map { "\($0.gameID)|\($0.puzzleNumber)" }
        )
        for result in todayResults where result.authorUserID != uid {
            let key = "\(result.gameID)|\(result.puzzleNumber)"
            if myToday.contains(key) { continue }
            let dedupeKey = "solved-before-you|\(householdID)|\(key)|\(result.authorUserID)"
            if recentlyFired(dedupeKey) { continue }
            let body = "\(displayName(for: result.authorUserID).prefix(50)) just submitted \(Game.known(by: result.gameID)?.displayName ?? result.gameID) — your turn."
            await notifications.scheduleOneShot(
                identifier: dedupeKey,
                title: "Solved before you",
                body: body
            )
            markFired(dedupeKey)
        }
    }

    /// Fires a "today's champion" notification once per (household, day),
    /// when everyone in the active set has at least one submission today.
    private func runChampionCheck() async {
        guard preferences.notifyHouseholdChampion,
              let householdID = selectedHouseholdID
        else { return }
        let active = StreakCalculator.activeMembers(
            results: recentResults,
            memberUserIDs: members.map(\.userID),
            today: today
        )
        guard !active.isEmpty else { return }
        let playedToday = Set(todayResults.map(\.authorUserID))
        guard active.isSubset(of: playedToday) else { return }
        guard let champion = leaderboard.first else { return }
        let dedupeKey = "champion|\(householdID)|\(today.isoString)"
        if recentlyFired(dedupeKey) { return }
        let body = "🏆 \(displayName(for: champion.userID).prefix(50)) takes the crown — everyone's played."
        await notifications.scheduleOneShot(
            identifier: dedupeKey,
            title: "Today's house champion",
            body: body
        )
        markFired(dedupeKey)
    }

    // MARK: - Per-day notification dedupe

    /// `UserDefaults`-backed sentinel so we don't re-fire the same alert.
    private func recentlyFired(_ key: String) -> Bool {
        UserDefaults.standard.string(forKey: "puzzle-house.fired.\(key)") == today.isoString
    }
    private func markFired(_ key: String) {
        UserDefaults.standard.set(today.isoString, forKey: "puzzle-house.fired.\(key)")
    }

    // MARK: - Celebrations

    public func consumeCelebration() { pendingCelebration = nil }

    /// Surface a celebration for any newly-earned achievement, deduped per
    /// (household, user) so each unlock celebrates once on this device. The
    /// first time we ever see a (household, user) we seed the set silently, so a
    /// member with existing history isn't buried under a backlog of unlocks.
    private func detectCelebration() {
        guard let uid = currentUserID, let householdID = selectedHouseholdID else { return }
        let key = "puzzle-house.celebrated.\(householdID).\(uid)"
        let earned = earnedAchievements(for: uid)
        let earnedIDs = earned.map(\.id)
        guard let existing = UserDefaults.standard.stringArray(forKey: key) else {
            UserDefaults.standard.set(earnedIDs, forKey: key)   // seed silently
            return
        }
        var celebrated = Set(existing)
        let fresh = earned.filter { !celebrated.contains($0.id) }
        celebrated.formUnion(earnedIDs)
        UserDefaults.standard.set(Array(celebrated), forKey: key)
        // Only surface UI when the app is settled (not joining / first-run).
        guard state == .ready, !isJoining else { return }
        guard let newest = fresh.max(by: { $0.tier < $1.tier }),
              let def = AchievementCatalog.all.first(where: { $0.id == newest.id })
        else { return }
        pendingCelebration = Celebration(
            id: newest.id, title: def.title, message: def.blurb, glyph: def.glyph
        )
    }

    public func updateMyMembership(
        displayName: String,
        avatarEmoji: String,
        avatarPhotoData: Data?
    ) async throws {
        guard let uid = currentUserID,
              let existing = members.first(where: { $0.userID == uid })
        else { return }
        // Bound the name at the write boundary so it can't bloat the shared
        // record or overflow notification bodies and roster rows for everyone.
        let displayName = String(displayName.prefix(50))
        var updated = existing
        updated.displayName = displayName
        updated.avatarEmoji = avatarEmoji
        updated.avatarPhotoData = avatarPhotoData
        try await service.updateMembership(updated)
        // Reassign the entire array so the @Observable registrar definitely
        // fires for any view tracking `members` (including ones that look up
        // a member via `members.first(where:)` rather than indexing).
        members = members.map { $0.userID == uid ? updated : $0 }
        // Remember as our default for houses we join later, so the name only
        // ever has to be typed once.
        ProfileDefaults.displayName = displayName
        ProfileDefaults.avatarEmoji = avatarEmoji
        writeCacheSnapshot()
    }

    /// Replace our placeholder membership name with the name we picked
    /// elsewhere. Only touches placeholders, so a custom per-house nickname is
    /// preserved. Runs after each household load.
    private func applySavedProfileIfPlaceholder() async {
        guard let uid = currentUserID,
              let me = members.first(where: { $0.userID == uid }),
              me.hasPlaceholderName,
              let savedName = ProfileDefaults.displayName
        else { return }
        var updated = me
        updated.displayName = savedName
        if me.avatarEmoji == "🧩", let savedEmoji = ProfileDefaults.avatarEmoji {
            updated.avatarEmoji = savedEmoji
        }
        try? await service.updateMembership(updated)
        members = members.map { $0.userID == uid ? updated : $0 }
    }

    public func isOwner(of household: Household) -> Bool {
        household.createdByUserID == currentUserID
    }

    /// Owner action: remove someone else from the current house. Drops them as
    /// a CKShare participant and deletes their membership record.
    public func removeMember(_ membership: Membership) async throws {
        guard let householdID = selectedHouseholdID else { return }
        try await service.removeMember(userID: membership.userID, from: householdID)
        members = members.filter { $0.userID != membership.userID }
        writeCacheSnapshot()
    }

    /// Leave a shared house (or delete it if you're the owner). Mirrors the
    /// Houses-tab swipe action; exposed by name for the Manage Members screen.
    public func leaveHousehold(_ household: Household) async throws {
        try await deleteHousehold(household)
    }

    /// Maps the common CloudKit sharing failures to copy a person can act on,
    /// instead of dumping a raw `CKError`.
    private func friendlyShareError(_ error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated:
                return "You need to be signed in to iCloud to join a house. Open Settings, tap your name, turn on iCloud, then tap the link again."
            case .networkUnavailable, .networkFailure:
                return "No internet connection. Reconnect, then tap the invite link again."
            case .serviceUnavailable, .requestRateLimited, .zoneBusy, .serverResponseLost:
                return "iCloud is busy right now. Give it a moment, then tap the invite link again."
            default:
                break
            }
        }
        return "We couldn't open that invite. Make sure you're signed in to iCloud, then tap the link again."
    }
}
