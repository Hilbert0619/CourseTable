import SwiftUI
import SwiftData
import CourseKit
import VocabKit

struct RootView: View {
    enum Tab: Hashable {
        case today
        case timetable
        case focus
        case words
        case settings
    }

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(VocabApp.self) private var vocab
    @Environment(PlannerModel.self) private var planner
    @Environment(PlannerSync.self) private var cloudSync
    @State private var tab = Tab.today
    @Query(sort: \CourseRecord.createdAt) private var courseRecords: [CourseRecord]
    @Query private var settingsRecords: [SettingsRecord]
    @Query(sort: \ExamRecord.createdAt) private var examRecords: [ExamRecord]
    @AppStorage(ReminderSettings.enabledKey) private var remindersEnabled = false
    @AppStorage(ReminderSettings.leadMinutesKey) private var reminderLeadMinutes = ReminderSettings.defaultLeadMinutes
    @AppStorage(LiveActivitySettings.enabledKey) private var liveActivitiesEnabled = LiveActivitySettings.defaultEnabled
    /// UI tests only: why the demo Live Activity couldn't start.
    @State private var liveActivityDemoError: String?

    var body: some View {
        let timetable = Persistence.timetable(settings: settingsRecords.first, courses: courseRecords)
        let exams = examRecords.map(\.exam)
        let alertRequest = Alerts.SyncRequest(
            timetable: timetable, remindersEnabled: remindersEnabled, liveActivitiesEnabled: liveActivitiesEnabled,
            leadMinutes: reminderLeadMinutes, todos: planner.todos, isActive: scenePhase == .active
        )
        TabView(selection: $tab) {
            TodayView(timetable: timetable, exams: exams)
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)
            WeekView(timetable: timetable, exams: exams)
                .tabItem { Label("Timetable", systemImage: "calendar") }
                .tag(Tab.timetable)
            FocusView()
                .tabItem { Label("Focus", systemImage: "timer") }
                .tag(Tab.focus)
            WordsTab()
                .tabItem { Label("Words", systemImage: "character.book.closed") }
                .tag(Tab.words)
            SettingsView(timetable: timetable)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .environment(\.highlightedCourses, Set(courseRecords.filter(\.isHighlighted).map(\.id)))
        // Sign-in email links (io.github.hilbert0619.coursetable://auth-callback#…) open the Words tab,
        // where the result (signed in, a new password to choose, or what went wrong) is shown.
        .onOpenURL { url in
            guard AuthLink(url) != .notAuthLink else { return }
            tab = .words
            Task { await vocab.open(url) }
        }
        .onAppear { Persistence.settings(in: context) }
        // Any change to courses or settings refreshes the widget's copy.
        .onChange(of: timetable, initial: true) { _, newValue in
            WidgetSync.publish(newValue)
        }
        // Class Live Activities, class reminders and to-do notifications, whenever the timetable, the
        // to-dos or the settings change, and each time the app comes to the foreground (which moves the
        // window of scheduled alerts forward).
        .task(id: alertRequest) {
            await Alerts.sync(alertRequest)
        }
        // A focus session may have switched phase or ended while the app wasn't running.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                FocusEngine.shared.refresh()
                // Cloud sync: what changed on other devices, or what the agent added (0.8.0).
                Task { await cloudSync.syncNow() }
            } else if phase == .background {
                // Keep fetching the agent's changes while the app is away (0.8.1).
                cloudSync.scheduleBackgroundRefresh()
            }
        }
        // The Words account is also the sync account: restore it at launch, not only on the Words tab.
        .task { await vocab.start() }
        .task(id: vocab.account) {
            await cloudSync.setAccount(vocab.account)
            if UITestLaunch.wantsSyncDemo && vocab.account != nil {
                await cloudSync.setEnabled(true)
            }
        }
        // Any edit to the timetable, exams, highlights, to-dos or focus history: sync a few seconds later.
        .onChange(of: SyncTrigger(timetable: timetable, exams: exams, highlighted: Set(courseRecords.filter(\.isHighlighted).map(\.id)),
                                  planner: planner.revision)) {
            cloudSync.localChanged()
        }
        .task {
            if UITestLaunch.wantsFocusDemo {
                tab = .focus
                FocusEngine.shared.startDemo()
            }
            if let mode = UITestLaunch.liveActivityDemo {
                liveActivityDemoError = await ClassLiveActivities.startDemo(mode)
            }
        }
        .overlay(alignment: .center) {
            if let liveActivityDemoError {
                Text(verbatim: liveActivityDemoError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding()
                    .background(.background)
                    .accessibilityIdentifier("liveActivityDemoError")
            }
        }
    }
}

/// What cloud sync watches for edits (`PlannerSync.localChanged`).
private struct SyncTrigger: Equatable {
    var timetable: Timetable
    var exams: [Exam]
    var highlighted: Set<UUID>
    var planner: Int
}

/// What the course editor sheet is showing.
enum EditorTarget: Identifiable {
    case new(weekday: Weekday, period: Int)
    case edit(Course)

    var id: String {
        switch self {
        case .new(let weekday, let period): "new-\(weekday.rawValue)-\(period)"
        case .edit(let course): course.id.uuidString
        }
    }
}

#Preview {
    RootView()
        .modelContainer(Persistence.previewContainer())
        .environment(VocabApp.preview())
        .environment(PlannerModel.preview())
}
