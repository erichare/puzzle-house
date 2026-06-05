import SwiftUI
import UniformTypeIdentifiers
import PuzzleCore

/// Restore controls for the Settings backup area: import an exported backup
/// file, or rebuild a saved house whose original is no longer available (e.g.
/// the owner left iCloud, so the shared zone vanished for everyone). Shared by
/// iOS `SettingsView` and macOS `MacSettingsView`; designed to sit inside a
/// `Section`.
struct BackupRestoreControls: View {
    let store: HouseholdStore

    @State private var importing = false
    @State private var pending: HouseholdBackup?
    @State private var working = false
    @State private var message: String?
    /// Cached so the file-reading `restorableBackups()` isn't re-run on every
    /// view update; refreshed on appear and after a restore.
    @State private var restorable: [HouseholdBackup] = []

    var body: some View {
        Group {
            Button {
                importing = true
            } label: {
                Label("Restore from backup file\u{2026}", systemImage: "square.and.arrow.down")
            }
            .disabled(working)

            ForEach(restorable, id: \.household.id) { backup in
                Button {
                    pending = backup
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Restore \(backup.household.iconEmoji) \(backup.household.name)")
                            Text("\(backup.results.count) result\(backup.results.count == 1 ? "" : "s") · saved \(backup.exportedAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
                .disabled(working)
            }

            if working {
                HStack { ProgressView(); Text("Restoring\u{2026}").foregroundStyle(.secondary) }
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { restorable = store.restorableBackups() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): Task { await restoreFromFile(url) }
            case .failure(let error): message = "Couldn't open that file: \(error.localizedDescription)"
            }
        }
        .confirmationDialog(
            pending.map { "Restore \($0.household.name)?" } ?? "",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { backup in
            Button("Restore") { Task { await restore(backup) } }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { backup in
            Text("Creates a fresh copy of \(backup.household.name) in your iCloud with \(backup.results.count) result\(backup.results.count == 1 ? "" : "s"). You'll need to re-invite the other members.")
        }
    }

    private func restoreFromFile(_ url: URL) async {
        working = true
        defer { working = false }
        // The picked file lives outside our sandbox — open a security-scoped
        // session to read it.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let backup = try HouseholdBackup.decoded(from: data)
            let outcome = try await store.restore(from: backup)
            restorable = store.restorableBackups()
            message = restoredMessage(outcome)
        } catch {
            message = "Couldn't restore that file — it may not be a Puzzle House backup."
        }
    }

    private func restore(_ backup: HouseholdBackup) async {
        pending = nil
        working = true
        defer { working = false }
        do {
            let outcome = try await store.restore(from: backup)
            restorable = store.restorableBackups()
            message = restoredMessage(outcome)
        } catch {
            message = "Couldn't restore \(backup.household.name)."
        }
    }

    private func restoredMessage(_ outcome: HouseholdStore.RestoreOutcome) -> String {
        if outcome.isComplete {
            return "Restored \(outcome.household.name)."
        }
        return "Restored \(outcome.household.name) — \(outcome.restoredResults) of \(outcome.totalResults) results saved so far; the rest will finish syncing when you're back online."
    }
}
