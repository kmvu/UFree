//
//  AdaptiveWidthClassTests.swift
//  UFreeTests
//

import SwiftUI
import XCTest
@testable import UFree

@MainActor
final class AdaptiveWidthClassTests: XCTestCase {

    func test_init_phonePortraitWidth_isCompact() {
        XCTAssertEqual(AdaptiveWidthClass(width: 402), .compact)
        XCTAssertEqual(AdaptiveWidthClass(width: AdaptiveWidthClass.mediumMinWidth - 1), .compact)
    }

    func test_init_midWidth_isMedium() {
        XCTAssertEqual(AdaptiveWidthClass(width: AdaptiveWidthClass.mediumMinWidth), .medium)
        XCTAssertEqual(AdaptiveWidthClass(width: 744), .medium)
        XCTAssertEqual(AdaptiveWidthClass(width: AdaptiveWidthClass.expandedMinWidth - 1), .medium)
    }

    func test_init_wideWidth_isExpanded() {
        XCTAssertEqual(AdaptiveWidthClass(width: AdaptiveWidthClass.expandedMinWidth), .expanded)
        XCTAssertEqual(AdaptiveWidthClass(width: 1056), .expanded)
    }

    func test_resolve_measuredWidth_winsOverSizeClass() {
        // A regular-width iPad can still hand a screen a narrow split column.
        XCTAssertEqual(
            AdaptiveWidthClass.resolve(width: 420, horizontalSizeClass: .regular),
            .compact
        )
        // A compact-width phone in landscape (or a folded-out phone) can be wide.
        XCTAssertEqual(
            AdaptiveWidthClass.resolve(width: 874, horizontalSizeClass: .compact),
            .expanded
        )
    }

    func test_resolve_noWidthYet_fallsBackToSizeClass() {
        XCTAssertEqual(AdaptiveWidthClass.resolve(width: nil, horizontalSizeClass: .regular), .medium)
        XCTAssertEqual(AdaptiveWidthClass.resolve(width: nil, horizontalSizeClass: .compact), .compact)
        XCTAssertEqual(AdaptiveWidthClass.resolve(width: 0, horizontalSizeClass: .regular), .medium)
        XCTAssertEqual(AdaptiveWidthClass.resolve(width: nil, horizontalSizeClass: nil), .compact)
    }

    func test_comparable_ordersByWidth() {
        XCTAssertLessThan(AdaptiveWidthClass.compact, .medium)
        XCTAssertLessThan(AdaptiveWidthClass.medium, .expanded)
    }
}

@MainActor
final class UFreeMotionTests: XCTestCase {

    func test_resolved_underXCTest_returnsNil() {
        XCTAssertTrue(UFreeMotion.isSuppressed)
        XCTAssertNil(UFreeMotion.resolved(UFreeMotion.fluid))
    }

    func test_animate_underXCTest_stillAppliesChanges() {
        var didRun = false

        UFreeMotion.animate(UFreeMotion.bouncy) { didRun = true }

        XCTAssertTrue(didRun)
    }
}
