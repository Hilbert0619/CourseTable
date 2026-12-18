import XCTest

/// Cloud sync and agent access (0.8.0, 0.8.1), with the in-memory server (`-syncDemo`) and the demo account: Settings
/// → Cloud Sync, AI Agent Access with a token and Recent Changes, undoing a change, making a token with permissions,
/// a token's screen and revoking it, Today with a to-do from the agent; and Today's Overdue group (`-overdueDemo`).
/// Screenshots `sync-<variant>-<n>-<screen>`.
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

            // AI Agent Access: the demo token with what it may change, and Recent Changes.
            app.buttons["agentAccessLink"].tap()
            let muse = app.descendants(matching: .any)["agentToken-Muse"]
            XCTAssertTrue(muse.waitForExistence(timeout: 10), "No demo token")
            snapshot(app, variant, "3-agent-access")
            let undo = app.buttons["undoAgentChange"].firstMatch
            for _ in 0..<4 where !undo.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(undo.waitForExistence(timeout: 5), "No Recent Changes")
            snapshot(app, variant, "4-recent-changes")

            // Undo the newest change.
            undo.tap()
            let confirmUndo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Undo ' OR label BEGINSWITH '撤销：'")).firstMatch
            XCTAssertTrue(confirmUndo.waitForExistence(timeout: 5), "No undo confirmation")
            confirmUndo.tap()
            let undone = app.staticTexts.matching(NSPredicate(format: "label == 'Undone' OR label == '已撤销'")).firstMatch
            XCTAssertTrue(undone.waitForExistence(timeout: 10), "The change wasn't marked undone")
            snapshot(app, variant, "5-undone")
            for _ in 0..<4 where !app.buttons["newAgentToken"].isHittable {
                app.swipeDown()
            }

            // A new token that can add to-dos and edit exams, expiring: shown once.
            app.buttons["newAgentToken"].tap()
            let name = app.textFields["agentTokenName"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            name.tap()
            name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Muse Planner")
            // The switch itself, at the row's trailing edge (a tap on the row's middle lands on the label).
            for scope in ["todo:write", "exam:write"] {
                let toggle = app.switches["agentPermission-\(scope)"]
                XCTAssertTrue(toggle.waitForExistence(timeout: 5), "No switch for \(scope)")
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
                XCTAssertEqual(toggle.value as? String, "1", "\(scope) didn't turn on")
            }
            snapshot(app, variant, "6-new-token")
            app.buttons["createAgentToken"].tap()
            let value = app.staticTexts["newTokenValue"]
            XCTAssertTrue(value.waitForExistence(timeout: 10), "The token wasn't shown")
            XCTAssertTrue(value.label.hasPrefix("ctk_"))
            app.buttons["copyToken"].tap()
            app.buttons["agentTokenDone"].tap()

            // The demo token's screen: allow deleting too, then revoke it.
            XCTAssertTrue(muse.waitForExistence(timeout: 10))
            muse.tap()
            let delete = app.switches["agentPermission-delete"]
            XCTAssertTrue(delete.waitForExistence(timeout: 5), "No token screen")
            delete.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(delete.value as? String, "1", "Delete didn't turn on")
            snapshot(app, variant, "7-token-permissions")
            let revoke = app.buttons["revokeAgentToken"]
            for _ in 0..<4 where !revoke.isHittable {
                app.swipeUp()
            }
            revoke.tap()
            let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Revoke ' OR label BEGINSWITH '撤销 '")).firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), "No confirmation")
            confirm.tap()
            XCTAssertTrue(app.descendants(matching: .any)["agentToken-Muse Planner"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, variant, "8-after-revoking")
            app.terminate()
        }
    }

    /// 0.8.1: Today's Overdue group, folded, opened, and its actions (Move All to Today).
    @MainActor
    func testOverdueToDos() throws {
        for variant in Self.variants {
            let app = launch(variant, extra: ["-overdueDemo", "YES"])
            let toggle = app.buttons["overdueToggle"]
            for _ in 0..<6 where !toggle.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), "No Overdue group")
            XCTAssertTrue(toggle.label.contains("3"), "Three overdue to-dos: \(toggle.label)")
            toggle.tap()
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, variant, "9-today-overdue")
            app.buttons["overdueActions"].tap()
            let move = app.buttons.matching(NSPredicate(format: "label == 'Move All to Today' OR label == '全部移到今天'")).firstMatch
            XCTAssertTrue(move.waitForExistence(timeout: 5), "No Overdue actions")
            snapshot(app, variant, "10-overdue-actions")
            move.tap()
            XCTAssertTrue(toggle.waitForNonExistence(timeout: 5), "The Overdue group stayed after moving everything to today")
            snapshot(app, variant, "11-moved-to-today")
            app.terminate()
        }
    }

    @MainActor
    private func launch(_ variant: Variant, extra: [String] = ["-vocabDemo", "YES", "-syncDemo", "YES"]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(variant.language))",
            "-AppleLocale", variant.language == "en" ? "en_US" : "zh_CN",
            "-uiTesting", "YES",
            "-demoData", "YES",
            "-uiColorScheme", variant.dark ? "dark" : "light",
        ] + extra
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
