//
//  NudgeResponse+Style.swift
//  UFree
//
//  One colour and one symbol per nudge reply, shared by the inbox and Who's Free.
//

import SwiftUI

extension AppNotification.NudgeResponse {
    var tint: Color {
        switch self {
        case .imIn: return .green
        case .maybe: return .orange
        case .busy: return .red
        }
    }

    var symbolName: String {
        switch self {
        case .imIn: return "checkmark"
        case .maybe: return "questionmark"
        case .busy: return "xmark"
        }
    }
}
