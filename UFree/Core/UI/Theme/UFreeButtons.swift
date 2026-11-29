//
//  UFreeButtons.swift
//  UFree
//
//  Roomy, consistent product CTAs (primary / secondary / compact).
//

import SwiftUI

/// Accent-filled primary action — full-width friendly, comfortable padding.
struct UFreePrimaryButtonStyle: ButtonStyle {
    var isEnabled: Bool = true
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(UFreeType.ctaLabel)
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(minHeight: 48)
            .background(
                UFreeRadius.shape(UFreeRadius.row)
                    .fill(isEnabled ? tint : Color.gray.opacity(0.35))
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1)
            .opacity(configuration.isPressed && isEnabled ? 0.88 : 1)
            .ufreeAnimation(UFreeMotion.snappy, value: configuration.isPressed)
    }
}

/// Subtle filled / stroked secondary action with the same breathing room as primary.
struct UFreeSecondaryButtonStyle: ButtonStyle {
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(UFreeType.ctaLabel)
            .foregroundStyle(tint)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(minHeight: 48)
            .background(
                UFreeRadius.shape(UFreeRadius.row)
                    .fill(tint.opacity(0.12))
            )
            .overlay(
                UFreeRadius.shape(UFreeRadius.row)
                    .strokeBorder(tint.opacity(0.25), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .ufreeAnimation(UFreeMotion.snappy, value: configuration.isPressed)
    }
}

/// Inline row actions — still padded; not system `.controlSize(.small)`.
struct UFreeCompactButtonStyle: ButtonStyle {
    var prominent: Bool = true
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(UFreeType.compactCTALabel)
            .foregroundStyle(prominent ? Color.white : tint)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 36)
            .background(
                UFreeRadius.shape(UFreeRadius.control)
                    .fill(prominent ? tint : tint.opacity(0.12))
            )
            .overlay {
                if !prominent {
                    UFreeRadius.shape(UFreeRadius.control)
                        .strokeBorder(tint.opacity(0.25), lineWidth: 1)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .ufreeAnimation(UFreeMotion.snappy, value: configuration.isPressed)
    }
}

extension View {
    func ufreePrimaryButton(isEnabled: Bool = true, tint: Color = .accentColor) -> some View {
        buttonStyle(UFreePrimaryButtonStyle(isEnabled: isEnabled, tint: tint))
    }

    func ufreeSecondaryButton(tint: Color = .accentColor) -> some View {
        buttonStyle(UFreeSecondaryButtonStyle(tint: tint))
    }

    func ufreeCompactButton(prominent: Bool = true, tint: Color = .accentColor) -> some View {
        buttonStyle(UFreeCompactButtonStyle(prominent: prominent, tint: tint))
    }
}
