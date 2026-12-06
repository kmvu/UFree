//
//  UFreeSurface.swift
//  UFree
//
//  Shared corner radii and the two surfaces the app is built from:
//  solid content cards, and translucent glass for anything that floats above content.
//

import SwiftUI

/// Corner radii. Always drawn with the continuous (squircle) curve.
enum UFreeRadius {
    /// Hero cards: status banner, day cards, share-invite.
    static let card: CGFloat = 24
    /// Floating glass panels and the QR card.
    static let panel: CGFloat = 20
    /// Rows, fields, and wide call-to-action buttons.
    static let row: CGFloat = 16
    /// Compact buttons and matrix cells.
    static let control: CGFloat = 12

    static func shape(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }
}

enum UFreeSurface {
    /// Liquid Glass needs iOS 26. Unit tests keep the material fallback so hosted views
    /// render through the same path on every simulator runtime.
    static var usesLiquidGlass: Bool {
        !TestConfiguration.isRunningUnitTests
    }

    /// Page behind content cards, so cards read as raised in light and dark mode.
    static let pageBackground = Color(.systemGroupedBackground)
    static let cardBackground = Color(.secondarySystemGroupedBackground)
}

/// Translucent surface for elements that float above content: banners, toasts, overlays.
private struct UFreeGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isInteractive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = UFreeRadius.shape(cornerRadius)
        if reduceTransparency {
            content
                .background(Color(.secondarySystemGroupedBackground), in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.16)) }
        } else if #available(iOS 26.0, *), UFreeSurface.usesLiquidGlass {
            content
                .glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.08)) }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

/// Solid surface for content that sits on the page: rows, fields, grouped sections.
private struct UFreeCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = UFreeRadius.shape(cornerRadius)
        content
            .background(UFreeSurface.cardBackground, in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.06)) }
            .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
            .hoverEffect(.lift)
    }
}

extension View {
    /// Liquid Glass on iOS 26 and later, `.ultraThinMaterial` before that.
    func ufreeGlass(
        cornerRadius: CGFloat = UFreeRadius.panel,
        interactive: Bool = false
    ) -> some View {
        modifier(UFreeGlassModifier(cornerRadius: cornerRadius, isInteractive: interactive))
    }

    func ufreeCard(cornerRadius: CGFloat = UFreeRadius.row) -> some View {
        modifier(UFreeCardModifier(cornerRadius: cornerRadius))
    }

    /// Grouped page background that also fills behind the navigation bar and home indicator.
    func ufreePageBackground() -> some View {
        background(UFreeSurface.pageBackground.ignoresSafeArea())
    }
}
