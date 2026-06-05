import SwiftUI
import PuzzleCore

/// "Export backup" — serializes the selected household to a `HouseholdBackup`
/// JSON file and offers it through a `ShareLink` (Save to Files, AirDrop,
/// Messages…). Mirrors `RecapShareButton`: the artifact is prepared lazily in a
/// `.task`, then the share affordance appears. Works on iOS and macOS.
///
/// The file is the user's portable copy of data that otherwise lives only in
/// iCloud, and the same bundle a member can later restore from.
struct BackupExportButton: View {
    let store: HouseholdStore
    @State private var fileURL: URL?
    @State private var failed = false

    var body: some View {
        Group {
            if let fileURL {
                ShareLink(item: fileURL) {
                    Label("Export backup\u{2026}", systemImage: "square.and.arrow.up")
                }
            } else if failed {
                Label("Couldn't prepare backup", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            } else {
                Label("Preparing backup\u{2026}", systemImage: "square.and.arrow.up")
                    .foregroundStyle(.secondary)
            }
        }
        // Re-prepare whenever the house changes or its history grows, so the
        // shared file is always current within the session.
        .task(id: "\(store.selectedHouseholdID ?? "")-\(store.allResults.count)") {
            prepare()
        }
    }

    @MainActor
    private func prepare() {
        guard let backup = store.makeBackup() else {
            fileURL = nil
            return
        }
        do {
            let data = try backup.encoded()
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(backup.suggestedFileName)
            try data.write(to: url, options: .atomic)
            fileURL = url
            failed = false
        } catch {
            fileURL = nil
            failed = true
        }
    }
}
