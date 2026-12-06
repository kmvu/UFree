//
//  LegalLinks.swift
//  UFree
//

import Foundation

enum LegalLinks {
    static let site = URL(string: "https://ufree-313a2.web.app")!
    static let privacy = site.appendingPathComponent("privacy")
    static let terms = site.appendingPathComponent("terms")
    static let support = site.appendingPathComponent("support")
}
