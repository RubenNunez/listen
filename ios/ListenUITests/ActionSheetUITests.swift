import XCTest

/// Only synthetic approval data. This fixture has no action gateway or audio input/output.
@MainActor final class ActionSheetUITests: XCTestCase {
    private func launch(largeText: Bool = false, preempt: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = ProcessInfo.processInfo.environment["LISTEN_UI_TEST_APP_ID"].map { XCUIApplication(bundleIdentifier: $0) } ?? XCUIApplication()
        app.launchArguments = ["-microphoneOn", "NO", "-recordRuns", "NO", "-assistantActionSheetFixture", UUID().uuidString]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        if preempt { app.launchArguments.append("-preemptActionBeforePresentation") }
        app.launch()
        XCTAssertTrue(app.buttons["assistant.action.allow"].waitForExistence(timeout: 10))
        return app
    }

    func testDecisionButtonsStayVisibleWhileLongDetailsScroll() {
        let app = launch(); defer { app.terminate() }
        let allow = app.buttons["assistant.action.allow"]
        let deny = app.buttons["assistant.action.deny"]
        XCTAssertTrue(allow.isHittable)
        XCTAssertTrue(deny.isHittable)
        let before = allow.frame
        app.scrollViews["assistant.action.details"].swipeUp()
        XCTAssertTrue(allow.isHittable)
        XCTAssertTrue(deny.isHittable)
        XCTAssertEqual(allow.frame.minY, before.minY, accuracy: 2)
        deny.tap()
        let next = app.descendants(matching: .any)["assistant.action.request.synthetic-2"]
        let appeared = next.waitForExistence(timeout: 5)
        if !appeared { print("Synthetic approval hierarchy: \(app.debugDescription)") }
        XCTAssertTrue(appeared)
        XCTAssertTrue(app.buttons["assistant.action.allow"].isHittable)
    }

    func testAccessibilityTextKeepsBothDecisionsReachable() {
        let app = launch(largeText: true); defer { app.terminate() }
        XCTAssertTrue(app.buttons["assistant.action.allow"].isHittable)
        XCTAssertTrue(app.buttons["assistant.action.deny"].isHittable)
        XCTAssertLessThanOrEqual(app.buttons["assistant.action.deny"].frame.maxY,
                                 app.buttons["assistant.action.allow"].frame.minY,
                                 "Accessibility layout stacks the two decisions without overlap")
    }

    func testWithdrawalBeforePresentationDoesNotBlockTheNextAction() {
        let app = launch(preempt: true); defer { app.terminate() }
        XCTAssertTrue(app.descendants(matching: .any)["assistant.action.request.synthetic-2"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["assistant.action.request.synthetic-1"].exists)
        XCTAssertTrue(app.buttons["assistant.action.deny"].isHittable)
    }
}
