import SwiftUI
import PuzzleCore

/// A transient "Result deleted — Undo" banner shown after a result is removed,
/// giving a recovery window for an accidental swipe or tap. Re-submitting
/// restores the record exactly (deterministic ID), so undo is loss-free.
///
/// Applied once, high in each platform's view tree (`PuzzleHouseAdaptiveRoot`
/// on iOS/iPad, `RootMacView` on macOS), so it covers every delete entry point
/// — the History swipe and the result detail sheet — from a single place.
struct UndoDeletedResultModifier: ViewModifier {
    let store: HouseholdStore

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let deleted = store.recentlyDeletedResult {
                    UndoBanner(
                        message: "Result deleted",
                        undo: { Task { try? await store.restoreResult(deleted) } },
                        dismiss: { store.clearRecentlyDeletedResult() }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    // Auto-dismiss if ignored — but only if this exact deletion
                    // is still the pending one (a newer delete restarts the clock).
                    .task(id: deleted.id) {
                        try? await Task.sleep(for: .seconds(5))
                        if store.recentlyDeletedResult?.id == deleted.id {
                            store.clearRecentlyDeletedResult()
                        }
                    }
                }
            }
            .animation(.snappy, value: store.recentlyDeletedResult)
    }
}

private struct UndoBanner: View {
    let message: String
    let undo: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
            Text(message)
                .font(.callout)
            Spacer(minLength: 8)
            Button("Undo", action: undo)
                .font(.callout.weight(.semibold))
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 440)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message). Undo available.")
    }
}

extension View {
    /// Show a transient undo banner whenever the store records a just-deleted
    /// result. Apply once near the root so it covers every delete entry point.
    func undoDeletedResult(store: HouseholdStore) -> some View {
        modifier(UndoDeletedResultModifier(store: store))
    }
}
