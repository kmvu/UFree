import XCTest

final class AccessibilityAuditUITests: XCTestCase {
    @MainActor
    func test_mainTabs_passAccessibilityAudit() throws {
        let app = UITestLaunch.makeApp()
        app.launch()
        app.openScheduleTab()
        try audit(app)
        app.openWhosFreeTab()
        try audit(app)
        app.openFriendsTab()
        try audit(app)
    }

    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit { issue in
            // Contrast on gradients and Dynamic Type overflow are tracked in the visual pass.
            // The audit still fails the build for missing labels and other audit types.
            issue.auditType == .contrast || issue.auditType == .dynamicType
        }
    }
}
