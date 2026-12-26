import SwiftUI

extension View {
    /// Sets the navigation title for feature views without wrapping them in a
    /// nested `NavigationStack`. On iOS/iPadOS, `PuzzleHouseAdaptiveRoot` owns
    /// one `NavigationStack` per tab; on macOS, `RootMacView`'s
    /// `NavigationSplitView` owns both the chrome and the household title.
    @ViewBuilder
    func paneNavigation(title: String) -> some View {
        #if os(macOS)
        self
        #else
        self.navigationTitle(title)
        #endif
    }

    /// On macOS / regular-width iPad, constrain content to a comfortable reading
    /// width and center it — content-dense card layouts look awkward stretched
    /// across a wide window. No-op on a compact iPhone.
    @ViewBuilder
    func macReadableWidth(_ maxWidth: CGFloat = 760) -> some View {
        #if os(macOS)
        self.frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
        #else
        ReadableWidth(maxWidth: maxWidth) { self }
        #endif
    }
}

#if os(iOS)
/// Centers and width-limits content in regular width (iPad), no-op when compact.
private struct ReadableWidth<Content: View>: View {
    let maxWidth: CGFloat
    @ViewBuilder let content: () -> Content
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .regular {
            content().frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
        } else {
            content()
        }
    }
}
#endif
