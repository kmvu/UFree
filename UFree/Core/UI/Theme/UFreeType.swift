//
//  UFreeType.swift
//  UFree
//
//  Shared typography for hero surfaces and product CTAs.
//

import SwiftUI

enum UFreeType {
    static let heroTitle = Font.system(.title2, design: .rounded).weight(.bold)
    static let heroBody = Font.body
    static let ctaLabel = Font.subheadline.weight(.semibold)
    static let compactCTALabel = Font.footnote.weight(.semibold)
}

extension Font {
    /// A text style chosen from the previous fixed size, so the glyph still scales with Dynamic Type.
    static func ufree(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        let style: Font.TextStyle
        switch size {
        case 34...: style = .largeTitle
        case 26..<34: style = .title
        case 22..<26: style = .title2
        case 18..<22: style = .title3
        case 16..<18: style = .headline
        case 14..<16: style = .subheadline
        case 12..<14: style = .footnote
        case 11..<12: style = .caption
        default: style = .caption2
        }
        return Font.system(style, design: design).weight(weight)
    }
}
