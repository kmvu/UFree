//
//  HapticManager.swift
//  UFree
//
//  Created by Khang Vu on 07/01/26.
//

import Foundation
#if canImport(UIKit)
import UIKit
#endif

struct HapticManager {
    /// Named feedback for the moments that carry meaning in the nudge loop, so each one
    /// feels different in the hand. Generic taps keep using `light()` / `medium()` / etc.
    enum Signature: Equatable {
        /// The instant a reply button is tapped, before anything is sent.
        case replyChosen(AppNotification.NudgeResponse)
        /// The reply reached the friend.
        case replyConfirmed(AppNotification.NudgeResponse)
        /// The reply could not be sent and the row went back to its buttons.
        case replyFailed
        /// A day just became free for both of you.
        case mutualFree
    }

    /// Reports every signature that is played. Tests use it to check the sequence.
    static var observer: ((Signature) -> Void)?

    static func play(_ signature: Signature) {
        observer?(signature)
        perform(signature)
    }
}

#if canImport(UIKit)
extension HapticManager {
    /// Light impact feedback (selection, subtle interactions)
    static func light() {
        let feedback = UIImpactFeedbackGenerator(style: .light)
        feedback.impactOccurred()
    }

    /// Medium impact feedback (primary actions, status changes)
    static func medium() {
        let feedback = UIImpactFeedbackGenerator(style: .medium)
        feedback.impactOccurred()
    }

    /// Heavy impact feedback (significant changes, confirmations)
    static func heavy() {
        let feedback = UIImpactFeedbackGenerator(style: .heavy)
        feedback.impactOccurred()
    }

    /// Success notification (friend added, data saved)
    static func success() {
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.success)
    }

    /// Warning notification (action might have consequences)
    static func warning() {
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.warning)
    }

    /// Error notification (action failed)
    static func error() {
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.error)
    }

    /// Selection feedback (subtle for navigation/selection)
    static func selection() {
        let feedback = UISelectionFeedbackGenerator()
        feedback.selectionChanged()
    }

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat) {
        let feedback = UIImpactFeedbackGenerator(style: style)
        feedback.impactOccurred(intensity: intensity)
    }

    private static func perform(_ signature: Signature) {
        switch signature {
        case .replyChosen(.imIn):
            impact(.rigid, intensity: 1.0)
        case .replyChosen(.maybe):
            impact(.soft, intensity: 0.8)
        case .replyChosen(.busy):
            impact(.light, intensity: 0.7)
        case .replyConfirmed(.imIn):
            success()
        case .replyConfirmed(.maybe):
            selection()
        case .replyConfirmed(.busy):
            impact(.soft, intensity: 0.5)
        case .replyFailed:
            warning()
        case .mutualFree:
            // Two beats: a firm tap, then the success chime.
            impact(.medium, intensity: 1.0)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(140))
                success()
            }
        }
    }
}
#else
extension HapticManager {
    static func light() {}
    static func medium() {}
    static func heavy() {}
    static func success() {}
    static func warning() {}
    static func error() {}
    static func selection() {}
    private static func perform(_ signature: Signature) {}
}
#endif
