import XCTest

/// Smoke test: launch → skip onboarding → open the panel from the status item → type in dot 1 →
/// switch to dot 2 with ⌘2 and back → the text is still there after a relaunch.
@MainActor
final class SmokeUITests: XCTestCase {
    private let storeName = "UITest-\(UUID().uuidString.prefix(8))"

    private func launch(firstRun: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-NotletUITest",
            "-NotletStoreName", storeName,
            "-onboardingCompleted", firstRun ? "NO" : "YES",
            "-panelPinned", "YES",
            "-showInDock", "NO",
            "-showInMenuBar", "YES",
            "-animatePopover", "NO",
        ]
        app.launch()
        return app
    }

    func testTypeSwitchAndPersist() throws {
        let app = launch(firstRun: true)

        // Onboarding appears on first run; Skip closes it and opens the panel.
        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "Onboarding should appear on first launch")
        skip.click()

        // Open (or re-open) the panel from the status item.
        let statusItem = app.statusItems.firstMatch
        if !app.textViews["Note"].waitForExistence(timeout: 2) {
            XCTAssertTrue(statusItem.waitForExistence(timeout: 5))
            statusItem.click()
        }
        let editor = app.textViews["Note"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "The editor should be visible")

        editor.click()
        let text = "UI test \(storeName)"
        editor.typeText(text)
        XCTAssertTrue((editor.value as? String)?.contains(text) == true)

        // ⌘2 switches to dot 2 (empty), ⌘1 comes back.
        editor.typeKey("2", modifierFlags: .command)
        let second = app.textViews["Note"].firstMatch
        XCTAssertFalse((second.value as? String ?? "").contains(text), "Dot 2 should not show dot 1's text")
        second.typeKey("1", modifierFlags: .command)
        XCTAssertTrue((app.textViews["Note"].firstMatch.value as? String)?.contains(text) == true)

        // Relaunch: the text persisted.
        app.terminate()
        let again = launch(firstRun: false)
        let statusAgain = again.statusItems.firstMatch
        XCTAssertTrue(statusAgain.waitForExistence(timeout: 10))
        statusAgain.click()
        let editorAgain = again.textViews["Note"].firstMatch
        XCTAssertTrue(editorAgain.waitForExistence(timeout: 5))
        XCTAssertTrue((editorAgain.value as? String)?.contains(text) == true, "Text should persist across launches")
        again.terminate()
    }
}
