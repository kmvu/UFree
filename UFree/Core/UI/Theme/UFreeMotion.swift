//
//  UFreeMotion.swift
//  UFree
//
//  One motion vocabulary for the app, so every card, chip and drawer moves the same way.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum UFreeMotion {
    /// Selection, chips, and press releases.
    static let snappy = Animation.spring(response: 0.3, dampingFraction: 0.82)
    /// Cards, drawers, and rows that grow or shrink.
    static let fluid = Animation.spring(response: 0.42, dampingFraction: 0.8)
    /// Small rewards: a stamp landing, a "Both" badge appearing.
    static let bouncy = Animation.spring(response: 0.38, dampingFraction: 0.62)
    /// Stand-in for every spring when Reduce Motion is on.
    static let reduced = Animation.easeInOut(duration: 0.2)

    /// Animations are off under XCTest. An in-flight transaction on a hosted hierarchy that
    /// is being torn down trips the iOS 26.2 XCTest allocator abort.
    static var isSuppressed: Bool {
        TestConfiguration.isRunningUnitTests
    }

    static var prefersReducedMotion: Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #else
        false
        #endif
    }

    /// The animation to actually run: `nil` under XCTest, a short fade with Reduce Motion.
    static func resolved(_ animation: Animation) -> Animation? {
        if isSuppressed { return nil }
        return prefersReducedMotion ? reduced : animation
    }

    /// `withAnimation` that follows the same rules as `resolved(_:)`.
    static func animate(_ animation: Animation = snappy, _ changes: () -> Void) {
        guard let animation = resolved(animation) else {
            changes()
            return
        }
        withAnimation(animation, changes)
    }
}

extension View {
    /// Value-driven animation that honours Reduce Motion and stays off under XCTest.
    func ufreeAnimation<Value: Equatable>(
        _ animation: Animation = UFreeMotion.snappy,
        value: Value
    ) -> some View {
        self.animation(UFreeMotion.resolved(animation), value: value)
    }

    /// One bounce of an SF Symbol each time `value` changes. Removed under XCTest.
    func ufreeSymbolBounce<Value: Equatable>(value: Value) -> some View {
        symbolEffect(.bounce, value: value)
            .symbolEffectsRemoved(UFreeMotion.isSuppressed)
    }
}

/// Springy press feedback for custom-drawn buttons (chips, cards, icon buttons).
struct UFreePressableButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .ufreeAnimation(UFreeMotion.snappy, value: configuration.isPressed)
    }
}

extension View {
    func ufreePressable(scale: CGFloat = 0.96) -> some View {
        buttonStyle(UFreePressableButtonStyle(pressedScale: scale))
    }
}
