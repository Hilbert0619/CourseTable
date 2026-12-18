import SwiftUI
import SwiftData
import UserNotifications
import CourseKit

@main
struct CourseTableApp: App {
    private let container: ModelContainer
    /// The Words tab: its own store (Vocabulary.store) and the vocabulary backend.
    @State private var vocab: VocabApp
    /// To-dos and focus history (Planner.store).
    @State private var planner: PlannerModel
    /// AI connections (keys in the Keychain), usage and saved answers.
    @State private var ai = AIStore.makeForLaunch()
    /// Cloud sync of the timetable and planner, for the Words account (0.8.0).
    @State private var cloudSync: PlannerSync

    init() {
        do {
            container = try Persistence.makeContainer(inMemory: UITestLaunch.isActive)
        } catch {
            fatalError("Could not open the course database: \(error)")
        }
        if UITestLaunch.isActive {
            // @AppStorage values survive between UI-test launches: every test starts from the defaults.
            for key in [TimetableAppearance.blockStyleKey, BackgroundPhoto.fadeKey, BackgroundPhoto.blockOpacityKey, AppAppearance.styleKey,
                        AppBackground.key, AppBackground.glassFadeKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            if let style = UITestLaunch.appStyle {
                UserDefaults.standard.set(style.rawValue, forKey: AppAppearance.styleKey)
            }
        }
        let vocab = VocabApp.makeForLaunch()
        _vocab = State(initialValue: vocab)
        let planner = PlannerModel.makeForLaunch()
        if UITestLaunch.isActive && UITestLaunch.wantsDemoData {
            Persistence.insertDemoData(into: container.mainContext)
            if UITestLaunch.wantsExamDemo {
                Persistence.insertExamDemo(into: container.mainContext)
            }
            let courses = (try? container.mainContext.fetch(FetchDescriptor<CourseRecord>()))?.map(\.course) ?? []
            planner.insertDemoData(courses: courses, today: LocalDate(.now))
        }
        _planner = State(initialValue: planner)
        _cloudSync = State(initialValue: PlannerSync.makeForLaunch(vocab: vocab, timetable: container, planner: planner))
        FocusEngine.shared.planner = planner
        PlannerModel.active = planner
        // The widgets get the to-dos and focus time also from before this version.
        WidgetSync.publishPlanner(planner)
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(vocab)
                .environment(planner)
                .environment(ai)
                .environment(cloudSync)
                // UI tests only (`-uiColorScheme`); nil follows the system.
                .preferredColorScheme(UITestLaunch.colorScheme == "dark" ? .dark : UITestLaunch.colorScheme == "light" ? .light : nil)
        }
        .modelContainer(container)
        // Ends class Live Activities whose class is over, whenever iOS grants a refresh after one ends.
        .backgroundTask(.appRefresh(ClassLiveActivities.cleanupTaskID)) {
            await ClassLiveActivities.endFinished()
        }
        // Cloud sync while the app isn't open (0.8.1): to-dos the agent added arrive, with their notifications.
        .backgroundTask(.appRefresh(PlannerSync.refreshTaskID)) {
            await cloudSync.backgroundRefresh(vocab: vocab)
        }
    }
}

/// Shows the app's notifications (a focus switch, a to-do, a class) while the app is open too.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
