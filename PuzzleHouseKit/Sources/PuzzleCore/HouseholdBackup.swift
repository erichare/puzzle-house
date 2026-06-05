import Foundation

/// A complete, portable snapshot of a single household: its metadata, roster,
/// all-time results, and reactions. Serialized as JSON for two jobs:
///
/// 1. **User-facing export** — "download my history" so a copy lives outside
///    iCloud and the data is portable.
/// 2. **Resilience backups** — written to each member's *own* iCloud so a
///    household survives any one member (including the creator) losing their
///    account, which is otherwise a single point of failure: the household zone
///    lives only in the creator's private database.
///
/// Every field is the same `Codable` domain model used everywhere else, so the
/// bundle is just their natural JSON. Decoding is tolerant — an unknown
/// `schemaVersion` and missing collections degrade to empty rather than failing
/// the whole restore — mirroring the lenient-decode convention of the on-disk
/// caches (`HouseholdCacheStore`, `ResultArchiveStore`).
public struct HouseholdBackup: Codable, Sendable, Equatable {
    /// Bumped only on a breaking wire-format change. Readers accept any value
    /// (forward/backward compatible) and fall back to empty collections for
    /// anything they can't read, rather than rejecting the bundle.
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let exportedAt: Date
    public let household: Household
    public let members: [Membership]
    public let results: [PuzzleResult]
    public let reactions: [Reaction]

    public init(
        schemaVersion: Int = HouseholdBackup.currentSchemaVersion,
        exportedAt: Date,
        household: Household,
        members: [Membership],
        results: [PuzzleResult],
        reactions: [Reaction] = []
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.household = household
        self.members = members
        self.results = results
        self.reactions = reactions
    }

    /// Tolerant decode: a missing roster/results/reactions collection becomes
    /// empty instead of throwing, so a bundle written by a newer or older build
    /// still restores everything it can. Only `household` is required — a backup
    /// with no household is meaningless, so that one is allowed to throw.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decode(Int.self, forKey: .schemaVersion))
            ?? HouseholdBackup.currentSchemaVersion
        self.exportedAt = (try? c.decode(Date.self, forKey: .exportedAt))
            ?? Date(timeIntervalSince1970: 0)
        self.household = try c.decode(Household.self, forKey: .household)
        self.members = (try? c.decode([Membership].self, forKey: .members)) ?? []
        self.results = (try? c.decode([PuzzleResult].self, forKey: .results)) ?? []
        self.reactions = (try? c.decode([Reaction].self, forKey: .reactions)) ?? []
    }
}

public extension HouseholdBackup {
    /// Stable JSON encoding for files shared with the user and written to
    /// iCloud. Pretty-printed with sorted keys so the file is inspectable and
    /// diff-friendly; dates as milliseconds since 1970 to match the app's other
    /// on-disk stores. `decoded(from:)` must use the same date strategy.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(self)
    }

    /// Decode a bundle produced by `encoded()`. Tolerant of missing collections
    /// via the custom initializer above.
    static func decoded(from data: Data) throws -> HouseholdBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(HouseholdBackup.self, from: data)
    }

    /// A filesystem-safe file name like `Smith-Family.puzzlehouse.json`, used
    /// for the export `ShareLink` and the per-household iCloud backup file.
    var suggestedFileName: String {
        let base = household.name.isEmpty ? "household" : household.name
        let allowed = CharacterSet.alphanumerics
        let safe = String(base.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        return "\(safe).puzzlehouse.json"
    }
}
