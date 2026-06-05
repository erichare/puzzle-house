import Foundation
import CloudKit
import PuzzleCore
import PuzzleCloudKit

/// In-memory `CloudKitServicing` for unit tests. Avoids any real CK calls.
final class FakeCloudKitService: CloudKitServicing, @unchecked Sendable {
    var userID: String
    var households: [Household]
    var members: [Household.ID: [Membership]]
    var resultsByDay: [Household.ID: [PuzzleDay: [PuzzleResult]]]
    var reactions: [Reaction] = []
    /// When true, the per-household read queries throw — lets a test simulate a
    /// transient failure on `refresh()` to verify a working screen survives it.
    var shouldFailReads: Bool = false

    init(
        userID: String = "me",
        households: [Household] = [],
        members: [Household.ID: [Membership]] = [:],
        resultsByDay: [Household.ID: [PuzzleDay: [PuzzleResult]]] = [:]
    ) {
        self.userID = userID
        self.households = households
        self.members = members
        self.resultsByDay = resultsByDay
    }

    func currentUserRecordName() async throws -> String { userID }
    func households() async throws -> [Household] { households }

    func createHousehold(name: String, iconEmoji: String) async throws -> Household {
        let h = Household(
            id: Household.newZoneName(),
            name: name,
            iconEmoji: iconEmoji,
            createdByUserID: userID
        )
        households.append(h)
        members[h.id] = [
            Membership(householdID: h.id, userID: userID, displayName: "Me", role: .owner)
        ]
        return h
    }

    func update(_ household: Household) async throws {
        if let idx = households.firstIndex(where: { $0.id == household.id }) {
            households[idx] = household
        }
    }

    func deleteHousehold(_ id: Household.ID) async throws {
        households.removeAll { $0.id == id }
        members.removeValue(forKey: id)
        resultsByDay.removeValue(forKey: id)
    }

    func shareURL(for household: Household) async throws -> URL {
        URL(string: "https://www.icloud.com/share/fake-\(household.id)")!
    }

    func acceptShare(_ metadata: CKShare.Metadata) async throws -> Household.ID {
        metadata.rootRecordID.recordName
    }

    func ensureSyncSubscriptions() async {}

    func members(in householdID: Household.ID) async throws -> [Membership] {
        if shouldFailReads { throw CloudKitServiceError.accountUnavailable }
        return members[householdID] ?? []
    }

    func ensureMembership(in householdID: Household.ID) async throws -> Membership? {
        let existing = members[householdID] ?? []
        if existing.contains(where: { $0.userID == userID }) { return nil }
        let m = Membership(
            id: Membership.deterministicID(householdID: householdID, userID: userID),
            householdID: householdID,
            userID: userID,
            displayName: "New member",
            role: .member
        )
        members[householdID, default: []].append(m)
        return m
    }

    func removeMember(userID: String, from householdID: Household.ID) async throws {
        members[householdID]?.removeAll { $0.userID == userID }
    }

    func submit(_ result: PuzzleResult) async throws {
        resultsByDay[result.householdID, default: [:]][result.puzzleDay, default: []].append(result)
    }

    func deleteResult(_ resultID: PuzzleResult.ID, in householdID: Household.ID) async throws {
        guard var byDay = resultsByDay[householdID] else { return }
        for (day, results) in byDay {
            byDay[day] = results.filter { $0.id != resultID }
        }
        resultsByDay[householdID] = byDay
    }

    func results(in householdID: Household.ID, on day: PuzzleDay) async throws -> [PuzzleResult] {
        if shouldFailReads { throw CloudKitServiceError.accountUnavailable }
        return resultsByDay[householdID]?[day] ?? []
    }

    func recentResults(in householdID: Household.ID, since day: PuzzleDay) async throws -> [PuzzleResult] {
        if shouldFailReads { throw CloudKitServiceError.accountUnavailable }
        let allDays = resultsByDay[householdID] ?? [:]
        return allDays.flatMap { d, results in d >= day ? results : [] }
    }

    func allResults(in householdID: Household.ID) async throws -> [PuzzleResult] {
        (resultsByDay[householdID] ?? [:]).flatMap { _, results in results }
    }

    func react(to resultID: PuzzleResult.ID, in householdID: Household.ID, emoji: String) async throws {
        let id = Reaction.deterministicID(targetResultID: resultID, authorUserID: userID)
        reactions.removeAll { $0.id == id }
        reactions.append(Reaction(id: id, targetResultID: resultID, authorUserID: userID, emoji: emoji))
    }

    func clearReaction(to resultID: PuzzleResult.ID, in householdID: Household.ID) async throws {
        let id = Reaction.deterministicID(targetResultID: resultID, authorUserID: userID)
        reactions.removeAll { $0.id == id }
    }

    func reactions(in householdID: Household.ID, since day: PuzzleDay) async throws -> [Reaction] {
        reactions
    }

    func updateMembership(_ membership: Membership) async throws {
        for (hid, mems) in members {
            if let idx = mems.firstIndex(where: { $0.id == membership.id }) {
                members[hid]?[idx] = membership
                return
            }
        }
        // Not found → upsert into its household. Mirrors the real service's
        // `.changedKeys` save, which creates the record if it doesn't exist
        // (relied on by restore to re-seed other members' roster entries).
        members[membership.householdID, default: []].append(membership)
    }
}
