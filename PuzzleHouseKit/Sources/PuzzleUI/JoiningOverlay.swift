import SwiftUI

/// Shown while accepting an invite and waiting for the shared house to
/// replicate, so tapping a link gives immediate feedback instead of a blank
/// beat before the house appears.
public struct JoiningOverlay: View {
    public init() {}

    public var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: PuzzleSpacing.m) {
                ProgressView().controlSize(.large)
                Text("Joining house\u{2026}")
                    .font(PuzzleFont.sectionHeader)
            }
            .padding(PuzzleSpacing.xxl)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .transition(.opacity)
    }
}
