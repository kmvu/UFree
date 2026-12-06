//
//  InboxUITests.swift
//  UFreeUITests
//
//  Accept + nudge-reply under UI_TESTING_MODE (seeded Casey request + Alex nudge).
//

import XCTest

final class InboxUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = UITestLaunch.makeApp(scenario: "unreadInbox")
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    @MainActor
    func test_acceptFriendRequest_fromNotificationCenter() throws {
        openNotificationCenter()

        let accept = firstExisting(
            app.buttons["notifications.accept"],
            app.buttons["Accept"]
        )
        XCTAssertTrue(accept.waitForExistence(timeout: 5), "Expected Accept on Casey's request")
        accept.tap()

        // The toast is drawn behind the inbox sheet, so it is outside the sheet's
        // accessibility tree until the sheet closes.
        if app.buttons["Done"].waitForExistence(timeout: 2) {
            app.buttons["Done"].tap()
        }
        let toast = app.descendants(matching: .any)["celebration.toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 6), "Accept should show the Casey toast")
        XCTAssertTrue(
            toast.label.localizedCaseInsensitiveContains("Casey"),
            "Toast should name Casey. label=\(toast.label)"
        )

        let inbox = app.descendants(matching: .any)["notifications.root"]
        if inbox.exists {
            _ = inbox.waitForNonExistence(timeout: 8)
        } else if app.buttons["Done"].waitForExistence(timeout: 2) {
            app.buttons["Done"].tap()
        }

        let friendsTab = app.tabBars.buttons["tab.friends"]
        XCTAssertTrue(friendsTab.waitForExistence(timeout: 8))
        friendsTab.tap()

        let casey = firstExisting(
            app.descendants(matching: .any)["friends.friend.casey-ui-test"],
            app.staticTexts["Casey"]
        )
        XCTAssertTrue(
            casey.waitForExistence(timeout: 8),
            "Accepting Casey's request should add Casey to Friends"
        )
    }

    @MainActor
    func test_replyToNudge_fromNotificationCenter() throws {
        openNotificationCenter()

        let imIn = app.buttons["notifications.reply.imIn"]
        XCTAssertTrue(imIn.waitForExistence(timeout: 5), "Expected I'm in on Alex's nudge")
        imIn.tap()

        let replied = app.staticTexts["You replied: I'm in"]
        XCTAssertTrue(
            replied.waitForExistence(timeout: 5),
            "Nudge reply should stamp the inbox row"
        )
    }

    @MainActor
    func test_bellBadge_showsUnreadCount() throws {
        let scheduleTab = firstExisting(
            app.tabBars.buttons["tab.schedule"],
            app.tabBars.buttons["Schedule"]
        )
        XCTAssertTrue(scheduleTab.waitForExistence(timeout: 20))
        scheduleTab.tap()

        let bell = app.buttons["notifications.bell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5), "BVT-40: notification bell")
        let value = (bell.value as? String) ?? ""
        XCTAssertTrue(
            value.contains("unread") || value.contains("2") || value.contains("1"),
            "BVT-40: unread badge is exposed; value=\(value)"
        )
    }

    @MainActor
    func test_replyMaybe_stampsInbox() throws {
        openNotificationCenter()

        let maybe = app.buttons["notifications.reply.maybe"]
        XCTAssertTrue(maybe.waitForExistence(timeout: 5), "BVT-34: Maybe reply")
        maybe.tap()

        let replied = app.staticTexts["You replied: Maybe"]
        XCTAssertTrue(replied.waitForExistence(timeout: 5), "BVT-34: Maybe stamps the row")
    }

    @MainActor
    func test_replyBusy_stampsInbox() throws {
        openNotificationCenter()

        let busy = app.buttons["notifications.reply.busy"]
        XCTAssertTrue(busy.waitForExistence(timeout: 5), "BVT-35: Busy reply")
        busy.tap()

        let replied = app.staticTexts["You replied: Busy"]
        XCTAssertTrue(replied.waitForExistence(timeout: 5), "BVT-35: Busy stamps the row")
    }

    private func openNotificationCenter() {
        let scheduleTab = firstExisting(
            app.tabBars.buttons["tab.schedule"],
            app.tabBars.buttons["Schedule"]
        )
        XCTAssertTrue(
            scheduleTab.waitForExistence(timeout: 20),
            "Expected Schedule tab after UI_TESTING_MODE bootstrap"
        )
        scheduleTab.tap()

        let bell = app.buttons["notifications.bell"]
        XCTAssertTrue(
            bell.waitForExistence(timeout: 5),
            "Expected notification bell"
        )
        bell.tap()

        let inbox = app.descendants(matching: .any)["notifications.root"]
        XCTAssertTrue(
            inbox.waitForExistence(timeout: 5) || app.navigationBars["Notifications"].waitForExistence(timeout: 2),
            "Expected notification center"
        )
    }

    private func firstExisting(_ primary: XCUIElement, _ fallback: XCUIElement) -> XCUIElement {
        if primary.waitForExistence(timeout: 2) { return primary }
        return fallback
    }
}
