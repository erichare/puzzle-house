import Foundation
import PuzzleCore

/// Local snapshot of everything `HouseholdStore` needs to paint the home screen
/// on a cold start — so a returning user sees their houses and today's
/// leaderboard *instantly* instead of staring at "Loading your houses…" while
/// CloudKit is queried. The store hydrates from this synchronously at launch,
/// then revalidates over the network (stale-while-revalidate).
///
/// Encoded as JSON at `<appGroup>/household-cache.json`, mirroring
/// `WidgetSnapshot`'s on-disk conventions (atomic write, lenient decode,
/// millisecond dates). It's strictly best-effort: a decode failure or a
/// schema-version bump simply falls back to the normal network bootstrap, so a
/// stale or unreadable cache can never wedge the app.
public struct HouseholdCacheSnapshot: Sendable, Codable {
    /// Bump when the shape changes incompatibly. `HouseholdCacheStore.read()`
    /// discards any snapshot whose version doesn't match the running binary, so
    /// an old cache can never hydrate new code into an inconsistent state.
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    /// The iCloud user this snapshot belongs to. Compared against the live
    /// record name on launch so a different account's data is never adopted.
    public let currentUserID: String
    public let households: [Household]
    public let selectedHouseholdID: Household.ID?
    /// Roster of the *selected* household only — matches what the store keeps
    /// in memory. Other households reload their rosters on demand.
    public let members: [Membership]
    public let todayResults: [PuzzleResult]
    public let recentResults: [PuzzleResult]
    public let reactions: [Reaction]
    /// `today.isoString` at write time. Compared against the current day on read
    /// so yesterday's results are never shown as today's after a day rollover.
    public let dayISO: String
    public let updatedAt: Date

    public init(
        schemaVersion: Int = HouseholdCacheSnapshot.currentSchemaVersion,
        currentUserID: String,
        households: [Household],
        selectedHouseholdID: Household.ID?,
        members: [Membership],
        todayResults: [PuzzleResult],
        recentResults: [PuzzleResult],
        reactions: [Reaction],
        dayISO: String,
        updatedAt: Date
    ) {
        self.schemaVersion = schemaVersion
        self.currentUserID = currentUserID
        self.households = households
        self.selectedHouseholdID = selectedHouseholdID
        self.members = members
        self.todayResults = todayResults
        self.recentResults = recentResults
        self.reactions = reactions
        self.dayISO = dayISO
        self.updatedAt = updatedAt
    }
}

/// Reads/writes the `HouseholdCacheSnapshot` JSON file. Thread-safe via an
/// `NSLock`; shape and conventions intentionally identical to
/// `WidgetSnapshotStore` so both caches behave the same on disk.
public final class HouseholdCacheStore: @unchecked Sendable {
    private let url: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let lock = NSLock()

    public init(container: AppGroupContainer) {
        self.url = container.baseURL.appendingPathComponent("household-cache.json")
        self.encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        self.decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
    }

    /// The cached snapshot, or `nil` if absent, unreadable, or written by an
    /// incompatible schema version.
    public func read() -> HouseholdCacheSnapshot? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? decoder.decode(HouseholdCacheSnapshot.self, from: data),
              snapshot.schemaVersion == HouseholdCacheSnapshot.currentSchemaVersion
        else { return nil }
        return snapshot
    }

    public func write(_ snapshot: HouseholdCacheSnapshot) {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url)
    }
}
