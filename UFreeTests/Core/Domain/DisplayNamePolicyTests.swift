import XCTest
@testable import UFree

final class DisplayNamePolicyTests: XCTestCase {
    func test_normalized_trimsAndAcceptsAShortName() {
        XCTAssertEqual(DisplayNamePolicy.normalized("  Alex  "), "Alex")
    }

    func test_normalized_rejectsEmptyAndOverlongNames() {
        XCTAssertNil(DisplayNamePolicy.normalized("   "))
        XCTAssertNil(DisplayNamePolicy.normalized(String(repeating: "a", count: 41)))
    }
}
