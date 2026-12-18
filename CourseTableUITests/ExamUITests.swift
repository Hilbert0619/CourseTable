import XCTest

/// Final exams and Highlight (0.7.3): the glowing strip, exam blocks and a highlighted course on the timetable, the
/// exam list and editor, and Today with an exam, a highlighted class and a highlighted to-do. Screenshots
/// `exam-<variant>-<n>-<screen>`; then adding an exam by hand.
final class ExamUITests: XCTestCase {
    struct Variant {
        var name: String
        var language: String
        var dark: Bool
        var style: String?
    }

    static let variants = [
        Variant(name: "en-light", language: "en", dark: false),
        Variant(name: "en-dark", language: "en", dark: true),
        Variant(name: "zh-dark", language: "zh-Hans", dark: true),
        Variant(name: "en-classic-light", language: "en", dark: false, style: "classic"),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testExamsInEveryLook() throws {
        for variant in Self.variants {
            let app = launch(variant, extra: ["-examDemo", "YES"])
            snapshot(app, variant, "1-today")

            app.tabBars.buttons.element(boundBy: 1).tap()
            let strip = app.buttons["examStrip"]
            XCTAssertTrue(strip.waitForExistence(timeout: 10), "No Final Exams strip")
            let block = app.descendants(matching: .any).matching(identifier: "examBlock").firstMatch
            if !block.waitForExistence(timeout: 3) {
                // From Thursday on, the demo exams are next week.
                app.buttons["nextWeek"].tap()
            }
            XCTAssertTrue(block.waitForExistence(timeout: 5), "No exam on the grid")
            Thread.sleep(forTimeInterval: 1)
            snapshot(app, variant, "2-timetable")

            strip.tap()
            let firstExam = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'exam-'")).firstMatch
            XCTAssertTrue(firstExam.waitForExistence(timeout: 5), "The exam list is empty")
            // 0.8.1: the demo's to-do names another room than the second exam's.
            let warned = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'exam-' AND label CONTAINS '6102'")).firstMatch
            XCTAssertTrue(warned.waitForExistence(timeout: 5), "No room warning in Final Exams")
            snapshot(app, variant, "3-exam-list")
            firstExam.tap()
            XCTAssertTrue(app.textFields["examName"].waitForExistence(timeout: 5))
            snapshot(app, variant, "4-exam-editor")
            app.buttons["examCancel"].tap()
            app.buttons["examsDone"].tap()

            // Today on the first exam's day.
            app.tabBars.buttons.element(boundBy: 0).tap()
            let todayExam = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'exam-'")).firstMatch
            for _ in 0..<7 where !todayExam.exists {
                app.buttons["nextDay"].tap()
                Thread.sleep(forTimeInterval: 0.5)
            }
            XCTAssertTrue(todayExam.waitForExistence(timeout: 3), "No exam on Today")
            snapshot(app, variant, "5-today-exam")
            app.terminate()
        }
    }

    /// Timetable → + → New Exam: a name and a seat, saved; it shows in Final Exams.
    @MainActor
    func testAddingAnExam() throws {
        let variant = Self.variants[0]
        let app = launch(variant)
        app.tabBars.buttons.element(boundBy: 1).tap()
        app.buttons["addMenu"].tap()
        app.buttons["newExam"].tap()
        let name = app.textFields["examName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Physics")
        let seat = app.textFields["examSeat"]
        seat.tap()
        seat.typeText("42")
        snapshot(app, variant, "6-new-exam")
        app.buttons["examSave"].tap()

        app.buttons["addMenu"].tap()
        app.buttons["finalExams"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["exam-Physics"].waitForExistence(timeout: 5))
        snapshot(app, variant, "7-list-after-adding")
    }

    @MainActor
    private func launch(_ variant: Variant, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(variant.language))",
            "-AppleLocale", variant.language == "en" ? "en_US" : "zh_CN",
            "-uiTesting", "YES",
            "-demoData", "YES",
            "-uiColorScheme", variant.dark ? "dark" : "light",
        ] + (variant.style.map { ["-appStyle", $0] } ?? []) + extra
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 30), "The app didn't show its tab bar")
        return app
    }

    @MainActor
    private func snapshot(_ app: XCUIApplication, _ variant: Variant, _ screen: String) {
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "exam-\(variant.name)-\(screen)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
