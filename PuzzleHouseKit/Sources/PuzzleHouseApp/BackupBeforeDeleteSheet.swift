import SwiftUI
import PuzzleCore

/// A pre-delete prompt offered when an owner is about to permanently delete a
/// house. Deleting destroys the only copy of the household for every member —
/// the zone lives in the owner's iCloud — so this makes exporting a backup the
/// easy, prominent first step. Reused by iOS (`HouseSwitcherView`) and macOS
/// (`RootMacView`).
///
/// Exports the *selected* household via `BackupExportButton`; callers present
/// it only when the house being deleted is the active one, so `makeBackup()`
/// has its data loaded.
struct BackupBeforeDeleteSheet: View {
    let store: HouseholdStore
    let household: Household
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    BackupExportButton(store: store)
                } header: {
                    Text("Back up first")
                } footer: {
                    Text("Deleting \(household.name) erases it for everyone — its only copy lives in iCloud. Save a backup now so the house can be restored later if you need it.")
                }
            }
            .navigationTitle("Back up \(household.name)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            #if os(macOS)
            .frame(minWidth: 440, minHeight: 220)
            #endif
        }
    }
}
