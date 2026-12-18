import XCTest

/// Cloud sync and agent access (0.8.0), with the in-memory server (`-syncDemo`) and the demo account: Settings → Cloud
/// Sync, AI Agent Access with a token, making a token that can add to-dos, revoking one, and Today with a to-do from
/// the agent. Screenshots `sync-<variant>-<n>-<screen>`.
final class CloudSyncUITests: XCTestCase {
    struct Variant {
        var name: String
        var language: String
        var dark: Bool
    }

    static let variants = [
        Variant(name: "en-light", language: "en", dark: false),
        Variant(name: "zh-dark", language: "zh-Hans", dark: true),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSyncAndAgentAccess() throws {
        for variant in Self.variants {
            let app = launch(variant)

            // Today: the agent's to-do, with its notes.
            // The row's identifier covers its texts, so the label is found by its words.
            let fromAgent = app.staticTexts.matching(NSPredicate(format: "label == 'From Muse' OR label == '来自 Muse'")).firstMatch
            for _ in 0..<6 where !fromAgent.exists {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.5)
            }
            XCTAssertTrue(fromAgent.waitForExistence(timeout: 10), "No to-do marked From Muse")
            snapshot(app, variant, "1-today-agent-todo")

            // Settings → Cloud Sync: on, synced.
            app.tabBars.buttons.element(boundBy: 4).tap()
            let toggle = app.switches["cloudSyncToggle"]
            for _ in 0..<8 where !toggle.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(toggle.waitForExistence(timeout: 5), "No Cloud Sync switch")
            XCTAssertEqual(toggle.value as? String, "1", "Sync should be on in the demo")
            XCTAssertTrue(app.staticTexts["syncUpToDate"].waitForExistence(timeout: 15), "The demo sync didn't finish")
            snapshot(app, variant, "2-settings-sync")

            // AI Agent Access: the demo token.
            app.buttons["agentAccessLink"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["agentToken-Muse"].waitForExistence(timeout: 10), "No demo token")
            snapshot(app, variant, "3-agent-access")

            // A new token that can add to-dos: shown once.
            app.buttons["newAgentToken"].tap()
            let name = app.textFields["agentTokenName"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            name.tap()
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Muse Planner")
            // The switch itself, at the row's trailing edge (a tap on the row's middle lands on the label).
            let canAdd = app.switches["agentCanAddTodos"]
            canAdd.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(canAdd.value as? String, "1", "Can add to-dos didn't turn on")
            snapshot(app, variant, "4-new-token")
            app.buttons["createAgentToken"].tap()
            let value = app.staticTexts["newTokenValue"]
            XCTAssertTrue(value.waitForExistence(timeout: 10), "The token wasn't shown")
            XCTAssertTrue(value.label.hasPrefix("ctk_"))
            snapshot(app, variant, "5-token-created")
            app.buttons["copyToken"].tap()
            app.buttons["agentTokenDone"].tap()

            // Revoke the demo token.
            let muse = app.descendants(matching: .any)["agentToken-Muse"]
            XCTAssertTrue(muse.waitForExistence(timeout: 10))
            muse.swipeLeft()
            app.buttons.matching(NSPredicate(format: "label == 'Revoke' OR label == '撤销'")).firstMatch.tap()
            let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Revoke ' OR label BEGINSWITH '撤销 '")).firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), "No confirmation")
            confirm.tap()
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, variant, "6-after-revoking")
            app.terminate()
        }
    }

    @MainActor
    private func launch(_ variant: Variant) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(variant.language))",
            "-AppleLocale", variant.language == "en" ? "en_US" : "zh_CN",
            "-uiTesting", "YES",
            "-demoData", "YES",
            "-vocabDemo", "YES",
            "-syncDemo", "YES",
            "-uiColorScheme", variant.dark ? "dark" : "light",
        ]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30), "The app didn't show its tab bar")
        return app
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ variant: Variant, _ screen: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "sync-\(variant.name)-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
