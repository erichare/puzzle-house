import SwiftUI

public extension View {
    /// The standard content card: padding + adaptive translucent surface +
    /// hairline border + subtle light-mode drop shadow.
    /// Keeps scrolling content calm; Liquid Glass is reserved for chrome,
    /// floating overlays, and interactive badges/controls.
    func puzzleCard(cornerRadius: CGFloat = PuzzleTheme.cardCornerRadius) -> some View {
        self
            .padding(PuzzleTheme.cardPadding)
            .modifier(PuzzleCardModifier(cornerRadius: cornerRadius))
    }

    /// Flat subtle secondary surface for nested sub-tiles inside `puzzleCard()`.
    /// Avoids glass-on-glass and double-card elevation.
    func puzzleInnerSurface(cornerRadius: CGFloat = PuzzleTheme.innerCornerRadius) -> some View {
        self.modifier(PuzzleInnerSurfaceModifier(cornerRadius: cornerRadius))
    }
}

private struct PuzzleCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape
                    .fill(surfaceFill)
                    .shadow(
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.05),
                        radius: colorScheme == .dark ? 0 : 8,
                        x: 0,
                        y: colorScheme == .dark ? 0 : 2
                    )
            }
            .overlay(shape.strokeBorder(borderColor, lineWidth: 0.5))
    }

    private var surfaceFill: Color {
        if reduceTransparency {
            return Self.opaqueSurface
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.white.opacity(0.76)
    }

    private var borderColor: Color {
        let isHighContrast = colorSchemeContrast == .increased
        if colorScheme == .dark {
            return Color.white.opacity(isHighContrast ? 0.30 : 0.14)
        }
        return Color.black.opacity(isHighContrast ? 0.24 : 0.07)
    }

    private static var opaqueSurface: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemGroupedBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.primary.opacity(0.08)
        #endif
    }
}

private struct PuzzleInnerSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(fillColor, in: shape)
            .overlay(shape.strokeBorder(borderColor, lineWidth: 0.5))
    }

    private var fillColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.06)
            : Color.primary.opacity(0.04)
    }

    private var borderColor: Color {
        let isHighContrast = colorSchemeContrast == .increased
        if colorScheme == .dark {
            return Color.white.opacity(isHighContrast ? 0.24 : 0.10)
        }
        return Color.black.opacity(isHighContrast ? 0.20 : 0.06)
    }
}
