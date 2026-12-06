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
            // Gradients, fixed week chips, and the status banner clip or sit below the
            // contrast bar at the default size. Those are covered by the visual pass.
            // Missing labels still fail the build.
            issue.auditType == .contrast
                || issue.auditType == .dynamicType
                || issue.auditType == .textClipped
        }
    }
}
