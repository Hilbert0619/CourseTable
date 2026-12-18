import Foundation

/// Launch arguments set by `CourseTableUITests`. A normal launch has neither.
enum UITestLaunch {
    /// Use in-memory stores and the demo vocabulary backend, and skip side effects outside the app
    /// (widget snapshot, notifications, speech).
    static let isActive = ProcessInfo.processInfo.arguments.contains("-uiTesting")
    /// Start with the demo timetable instead of an empty one.
    static let wantsDemoData = ProcessInfo.processInfo.arguments.contains("-demoData")
    /// Start the Words tab signed in as the demo learner, with two weeks of answers.
    static let wantsVocabDemo = ProcessInfo.processInfo.arguments.contains("-vocabDemo")
    /// The demo learner's review question type (`-vocabMode recognition`); mixed if not given.
    static let vocabReviewMode = UserDefaults.standard.string(forKey: "vocabMode")
    /// Open the Focus tab with a session running (`-focusDemo`).
    static let wantsFocusDemo = isActive && ProcessInfo.processInfo.arguments.contains("-focusDemo")
    /// One AI connection answered by canned text instead of a provider (`-aiDemo`).
    static let wantsAIDemo = isActive && ProcessInfo.processInfo.arguments.contains("-aiDemo")
    /// Photo buttons also offer a drawn sample timetable (`-aiDemoPhoto`), since UI tests can't pick photos.
    static let wantsAIDemoPhoto = isActive && ProcessInfo.processInfo.arguments.contains("-aiDemoPhoto")
    /// Write the widget snapshots from the demo data, for the widget screenshots (`-widgetDemo`).
    static let wantsWidgetDemo = isActive && ProcessInfo.processInfo.arguments.contains("-widgetDemo")
    /// Exams and highlights on top of the demo data (`-examDemo`): two exams ahead, one finished, a highlighted
    /// course and to-do.
    static let wantsExamDemo = isActive && ProcessInfo.processInfo.arguments.contains("-examDemo")
    /// Cloud sync on with the in-memory server, an agent token ("Muse") and a to-do from the agent (`-syncDemo`, with
    /// `-vocabDemo` for the account).
    static let wantsSyncDemo = isActive && ProcessInfo.processInfo.arguments.contains("-syncDemo")
    /// Today shows an Overdue group: to-dos left from earlier days (0.8.1).
    static let wantsOverdueDemo = isActive && ProcessInfo.processInfo.arguments.contains("-overdueDemo")
    /// Start a demo class Live Activity (`-liveActivityDemo before|during|switch`).
    static let liveActivityDemo = isActive ? UserDefaults.standard.string(forKey: "liveActivityDemo") : nil
    /// The app's appearance, `dark` or `light` (`-uiColorScheme dark`): setting the Simulator's from the test
    /// didn't take.
    static let colorScheme = isActive ? UserDefaults.standard.string(forKey: "uiColorScheme") : nil
    /// The look, `glass` or `classic` (`-appStyle classic`); the default otherwise. Copied into the setting at launch
    /// (a launch argument with the setting's own key would hide changes made in the app).
    static let appStyle = isActive ? UserDefaults.standard.string(forKey: "appStyle").flatMap(AppStyle.init(rawValue:)) : nil
}
