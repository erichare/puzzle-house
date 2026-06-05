import Foundation
import PuzzleCore

/// Durable, full-household backups — one complete `HouseholdBackup` bundle per
/// household, persisted as JSON in the App Group container. Unlike
/// `ResultArchiveStore` (results only), this captures everything needed to
/// *restore* a household: metadata, roster, results, and reactions.
///
/// Why this matters: a household zone lives only in its creator's private
/// CloudKit database, so if the creator loses their iCloud account the house
/// vanishes for everyone — a single point of failure. Because every member's
/// device keeps its own backup here, any *other* member can rebuild the house
/// from their copy. (This copy lives in the app's App Group, so it survives app
/// updates but not a full reinstall/device loss of *this* device — that case is
/// covered by the manual export, and a future iCloud-Drive or CloudKit mirror
/// could automate off-device durability. The ubiquity-container entitlement is
/// currently empty, so that mirror is intentionally deferred.)
///
/// Mirrors the lock-guarded, lenient `@unchecked Sendable` shape of the other
/// App Group stores so a schema addition never crashes a read.
public final class BackupStore: @unchecked Sendable {
    private let directory: URL
    private let lock = NSLock()

    public init(container: AppGroupContainer) {
        self.directory = container.subdirectory("full-backups")
    }

    /// Persist a household's backup atomically. Returns whether it was written.
    /// Safe to call off the main thread.
    @discardableResult
    public func write(_ backup: HouseholdBackup) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? backup.encoded() else { return false }
        return (try? data.write(to: fileURL(backup.household.id), options: .atomic)) != nil
    }

    public func read(householdID: String) -> HouseholdBackup? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL(householdID)) else { return nil }
        return try? HouseholdBackup.decoded(from: data)
    }

    /// Every stored backup, newest first — used to offer restoring a house that
    /// is no longer present in the user's live household list.
    public func readAll() -> [HouseholdBackup] {
        let urls: [URL]
        do {
            lock.lock(); defer { lock.unlock() }
            urls = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil
            )) ?? []
        }
        let bundles = urls
            .filter { $0.lastPathComponent.hasSuffix(".puzzlehouse.json") }
            .compactMap { url -> HouseholdBackup? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? HouseholdBackup.decoded(from: data)
            }
        return bundles.sorted { $0.exportedAt > $1.exportedAt }
    }

    public func clear(householdID: String) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL(householdID))
    }

    private func fileURL(_ householdID: String) -> URL {
        // Household IDs are CloudKit zone names ([A-Za-z0-9_.-]); sanitize
        // defensively so the value is always a safe single path component —
        // same approach as `ResultArchiveStore`.
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-")
        let safe = String(householdID.unicodeScalars.map {
            allowed.contains($0) ? Character($0) : "_"
        })
        return directory.appendingPathComponent("\(safe).puzzlehouse.json")
    }
}
