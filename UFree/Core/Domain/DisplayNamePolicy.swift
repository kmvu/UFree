//
//  DisplayNamePolicy.swift
//  UFree
//

import Foundation

enum DisplayNamePolicy {
    static let maxLength = 40

    static var invalidMessage: String {
        String(localized: "Use a name between 1 and 40 characters.")
    }

    /// Trimmed name, or nil when it is empty or longer than `maxLength`.
    static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }
        return trimmed
    }
}
