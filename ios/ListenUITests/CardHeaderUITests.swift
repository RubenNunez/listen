import XCTest

/// Production card view in a narrow, explicitly selected synthetic fixture. No audio,
/// recording, provider or action gateway is used.
@MainActor final class CardHeaderUITests: XCTestCase {
    func testNarrowHeaderKeepsStatusAndAllControlsReachable() {
        for largeText in [false, true] {
            continueAfterFailure = false
            let app = ProcessInfo.processInfo.environment["LISTEN_UI_TEST_APP_ID"].map { XCUIApplication(bundleIdentifier: $0) } ?? XCUIApplication()
            app.launchEnvironment["LISTEN_TEST_NO_MICROPHONE"] = "1"
            app.launchEnvironment["LISTEN_TALKBACK_MUTE"] = "1"
            app.launchArguments = ["-microphoneOn", "NO", "-recordRuns", "NO", "-cardConversationFixture", UUID().uuidString]
            if largeText {
                app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            }
            app.launch()
            defer { app.terminate() }

            // The status capsule combines its children for accessibility. The label
            // retains the entire word; the frame check catches vertical lettering.
            let status = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Listening")).firstMatch
            XCTAssertTrue(status.waitForExistence(timeout: 15))
            XCTAssertTrue(status.isHittable)
            XCTAssertGreaterThan(status.frame.width, status.frame.height, "Listening must not collapse into vertical lettering")

            let heard = app.buttons.matching(NSPredicate(format: "label IN %@", ["Hide what was heard", "Show what was heard"])).firstMatch
            let layers = app.buttons.matching(NSPredicate(format: "label IN %@", ["Hide layers", "Show layers"])).firstMatch
            let timeline = app.buttons["Timeline of this conversation"]
            for control in [heard, timeline, layers] {
                XCTAssertTrue(control.isHittable, "All header controls must remain in reach")
                XCTAssertGreaterThanOrEqual(control.frame.minX, app.frame.minX)
                XCTAssertLessThanOrEqual(control.frame.maxX, app.frame.maxX)
                XCTAssertGreaterThanOrEqual(control.frame.minY, app.frame.minY)
                XCTAssertLessThanOrEqual(control.frame.maxY, app.frame.maxY)
            }
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = largeText ? "card-header-narrow-accessibility-text" : "card-header-narrow"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
