//
//  AdaptiveContentWidth.swift
//  UFree
//

import SwiftUI

enum AdaptiveLayout {
    /// Readable column width for forms and secondary content on regular-width screens.
    static let readableContentMaxWidth: CGFloat = 560
    /// Schedule detail column on iPad / Mac Designed for iPad (banner + week cards).
    static let scheduleContentMaxWidth: CGFloat = 600
    /// Slightly narrower column for auth and dense forms.
    static let formContentMaxWidth: CGFloat = 480
    /// Minimum width for day cells in Who's Free matrix / schedule grids.
    static let dayCellMinWidth: CGFloat = 56
    /// Day cards in My Week grid on regular width (avoid edge-to-edge stretch).
    static let scheduleDayCardMinWidth: CGFloat = 96
    static let scheduleDayCardMaxWidth: CGFloat = 120
    /// Status-option chip cluster inside the expanded status banner.
    static let statusOptionsClusterMaxWidth: CGFloat = 400
    /// Collapsed status banner height on compact height (landscape phone).
    static let statusBannerCollapsedHeightCompact: CGFloat = 88
    /// Collapsed status banner height on regular height.
    static let statusBannerCollapsedHeightRegular: CGFloat = 110
    /// Two-column screens: the fixed leading column (status banner, QR card).
    static let leadingColumnWidth: CGFloat = 380
    /// Two-column screens: widest the whole layout grows before it centers.
    static let twoColumnMaxWidth: CGFloat = 1080
    /// Who's Free matrix: widest it grows before it centers.
    static let matrixMaxWidth: CGFloat = 860
}

/// Layout bucket picked from the width a screen really has, not the device it runs on.
///
/// One rule then covers every iPad size, Split View and Stage Manager windows, a folding
/// phone opened flat, iPhone landscape, and Mac "Designed for iPad". Size class alone
/// cannot: a regular-width iPad gives its detail column anything from 400 to 1000 points.
enum AdaptiveWidthClass: Int, Comparable {
    /// One column; week and day strips scroll sideways.
    case compact
    /// One wide column; grids and the Who's Free matrix fit.
    case medium
    /// Room for two columns side by side.
    case expanded

    static let mediumMinWidth: CGFloat = 600
    static let expandedMinWidth: CGFloat = 840

    init(width: CGFloat) {
        if width >= Self.expandedMinWidth {
            self = .expanded
        } else if width >= Self.mediumMinWidth {
            self = .medium
        } else {
            self = .compact
        }
    }

    /// Before the first layout pass no width is known, so size class is the starting guess.
    static func resolve(
        width: CGFloat?,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) -> AdaptiveWidthClass {
        if let width, width > 0 {
            return AdaptiveWidthClass(width: width)
        }
        return horizontalSizeClass == .regular ? .medium : .compact
    }

    static func < (lhs: AdaptiveWidthClass, rhs: AdaptiveWidthClass) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension View {
    /// Caps width and centers the content, whatever the size class.
    func centeredContentWidth(_ maxWidth: CGFloat) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }

    /// Reports the width this view is laid out in, for `AdaptiveWidthClass.resolve`.
    func readContainerWidth(_ width: Binding<CGFloat?>) -> some View {
        onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            width.wrappedValue = newWidth
        }
    }
}

/// Centers content and caps its width on regular-size screens so forms don't stretch edge-to-edge.
struct AdaptiveContentWidthModifier: ViewModifier {
    let maxWidth: CGFloat

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content
                .frame(maxWidth: maxWidth)
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

extension View {
    func adaptiveContentWidth(_ maxWidth: CGFloat = AdaptiveLayout.readableContentMaxWidth) -> some View {
        modifier(AdaptiveContentWidthModifier(maxWidth: maxWidth))
    }
}
