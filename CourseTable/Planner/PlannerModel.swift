import Foundation
import Observation
import OSLog
import SwiftData
import CourseKit

/// A finished or stopped focus session, as the Focus tab lists it.
struct FocusSessionSummary: Hashable, Identifiable, Sendable {
    var id: UUID
    var goal: String
    var startedAt: Date
    var endedAt: Date
    var focusedSeconds: Int
    var finished: Bool
}

/// To-dos and focus history, from `Planner.store`. Views read the arrays and call the methods; every change
/// is saved at once.
@MainActor
@Observable
final class PlannerModel {
    private static let logger = Logger(subsystem: "io.github.hilbert0619.CourseTable", category: "Planner")
    private static let recentSessionLimit = 50

    /// Every to-do, oldest first (the order they're shown in within a group).
    private(set) var todos: [Todo] = []
    /// The to-dos with Highlight on (0.7.3): the flowing glow on Today.
    private(set) var highlightedTodoIDs: Set<UUID> = []
    /// Notes of the to-dos that have them (0.8.0; the agent can send notes too).
    private(set) var todoNotes: [UUID: String] = [:]
    /// To-dos the user's agent (Muse) added through agent-todo (0.8.0).
    private(set) var agentTodoIDs: Set<UUID> = []
    /// Goes up with every change saved here: cloud sync looks for edits when it moves.
    private(set) var revision = 0
    /// Ended focus sessions, newest first (the latest `recentSessionLimit`).
    private(set) var focusSessions: [FocusSessionSummary] = []
    /// How many focus sessions are stored in all.
    private(set) var focusSessionCount = 0
    /// Set when the store couldn't be opened and an in-memory one is used instead.
    let storeProblem: String?

    let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    /// The app's model (`CourseTableApp` sets it), for the To-Dos widget's checkbox (`TodoControl`).
    static var active: PlannerModel?

    init(container: ModelContainer, storeProblem: String? = nil) {
        self.container = container
        self.storeProblem = storeProblem
        reload()
    }

    static func makeForLaunch() -> PlannerModel {
        do {
            return PlannerModel(container: try PlannerStore.makeContainer(inMemory: UITestLaunch.isActive))
        } catch {
            logger.error("Opening Planner.store failed: \(error.localizedDescription)")
            return PlannerModel(container: try! PlannerStore.makeContainer(inMemory: true), storeProblem: error.localizedDescription)
        }
    }

    static func preview(courses: [Course] = [], today: LocalDate = LocalDate(.now)) -> PlannerModel {
        let model = PlannerModel(container: try! PlannerStore.makeContainer(inMemory: true))
        model.insertDemoData(courses: courses, today: today)
        return model
    }

    func reload() {
        let records = (try? context.fetch(FetchDescriptor<TodoRecord>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        todos = records.map(\.todo)
        highlightedTodoIDs = Set(records.filter(\.isHighlighted).map(\.id))
        todoNotes = Dictionary(records.filter { !$0.notes.isEmpty }.map { ($0.id, $0.notes) }, uniquingKeysWith: { a, _ in a })
        agentTodoIDs = Set(records.filter { $0.source == TodoSource.muse.rawValue }.map(\.id))
        var recent = FetchDescriptor<FocusSessionRecord>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        recent.fetchLimit = Self.recentSessionLimit
        focusSessions = ((try? context.fetch(recent)) ?? []).map(Self.summary)
        focusSessionCount = (try? context.fetchCount(FetchDescriptor<FocusSessionRecord>())) ?? focusSessions.count
    }

    // MARK: - To-dos

    /// Adds `todo`, or saves the changes to the one with its id; `highlighted` sets Highlight and `notes` the notes
    /// (nil keeps them).
    func save(_ todo: Todo, highlighted: Bool? = nil, notes: String? = nil) {
        let title = todo.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var cleaned = todo
        cleaned.title = String(title.prefix(200))
        if let record = record(for: todo.id) {
            record.update(from: cleaned)
            if let highlighted { record.isHighlighted = highlighted }
            if let notes { record.notes = String(notes.prefix(2000)) }
        } else {
            context.insert(TodoRecord(cleaned, isHighlighted: highlighted ?? false, notes: String((notes ?? "").prefix(2000))))
        }
        commit()
    }

    func isHighlighted(_ id: UUID) -> Bool { highlightedTodoIDs.contains(id) }

    func notes(for id: UUID) -> String { todoNotes[id] ?? "" }

    func isFromAgent(_ id: UUID) -> Bool { agentTodoIDs.contains(id) }

    func setDone(_ id: UUID, _ isDone: Bool) {
        guard let record = record(for: id), record.isDone != isDone else { return }
        var todo = record.todo
        todo.isDone = isDone
        record.update(from: todo)
        commit()
    }

    func delete(_ id: UUID) {
        guard let record = record(for: id) else { return }
        context.delete(record)
        commit()
    }

    // MARK: - Overdue to-dos (0.8.1)

    /// Ticks off several to-dos at once (Today → Overdue → Complete All).
    func setDone(_ ids: [UUID]) {
        let ids = Set(ids)
        for record in (try? context.fetch(FetchDescriptor<TodoRecord>())) ?? [] where ids.contains(record.id) && !record.isDone {
            var todo = record.todo
            todo.isDone = true
            record.update(from: todo)
        }
        commit()
    }

    /// Moves to-dos to `day`, keeping their time (Today → Overdue → Move All to Today).
    func move(_ ids: [UUID], to day: LocalDate, in timetable: Timetable) {
        let ids = Set(ids)
        for record in (try? context.fetch(FetchDescriptor<TodoRecord>())) ?? [] where ids.contains(record.id) {
            record.update(from: timetable.moved(record.todo, to: day))
        }
        commit()
    }

    func delete(_ ids: [UUID]) {
        let ids = Set(ids)
        for record in (try? context.fetch(FetchDescriptor<TodoRecord>())) ?? [] where ids.contains(record.id) {
            context.delete(record)
        }
        commit()
    }

    private func record(for id: UUID) -> TodoRecord? {
        try? context.fetch(FetchDescriptor<TodoRecord>(predicate: #Predicate { $0.id == id })).first
    }

    // MARK: - Focus history

    func recordFocus(id: UUID, goal: String, startedAt: Date, endedAt: Date, focusedSeconds: Int, plannedSeconds: Int, finished: Bool) {
        guard (try? context.fetch(FetchDescriptor<FocusSessionRecord>(predicate: #Predicate { $0.id == id })).first) == nil else { return }
        context.insert(FocusSessionRecord(id: id, goal: goal, startedAt: startedAt, endedAt: endedAt,
                                          focusedSeconds: focusedSeconds, plannedSeconds: plannedSeconds, finished: finished))
        commit()
    }

    /// Focus time of the sessions that started on `day`.
    func focusedSeconds(on day: LocalDate) -> Int {
        focusSessions.filter { LocalDate($0.startedAt) == day }.reduce(0) { $0 + $1.focusedSeconds }
    }

    /// Every stored session, newest first (Focus → History → All Sessions).
    func allFocusSessions() -> [FocusSessionSummary] {
        let all = FetchDescriptor<FocusSessionRecord>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        return ((try? context.fetch(all)) ?? []).map(Self.summary)
    }

    func deleteFocusSessions(_ ids: [UUID]) {
        let ids = Set(ids)
        guard !ids.isEmpty else { return }
        for record in (try? context.fetch(FetchDescriptor<FocusSessionRecord>())) ?? [] where ids.contains(record.id) {
            context.delete(record)
        }
        commit()
    }

    /// Focus → History → Clear History, and Settings → Storage.
    func deleteAllFocusSessions() {
        do {
            try context.delete(model: FocusSessionRecord.self)
        } catch {
            Self.logger.error("Deleting the focus history failed: \(error.localizedDescription)")
        }
        commit()
    }

    private static func summary(_ record: FocusSessionRecord) -> FocusSessionSummary {
        FocusSessionSummary(id: record.id, goal: record.goal, startedAt: record.startedAt, endedAt: record.endedAt,
                            focusedSeconds: record.focusedSeconds, finished: record.finished)
    }

    // MARK: - Clearing

    var completedTodoCount: Int { todos.filter(\.isDone).count }

    /// Settings → Storage: deletes every ticked-off to-do.
    func deleteCompletedTodos() {
        for record in (try? context.fetch(FetchDescriptor<TodoRecord>(predicate: #Predicate { $0.isDone == true }))) ?? [] {
            context.delete(record)
        }
        commit()
    }

    private func commit() {
        do {
            try context.save()
        } catch {
            Self.logger.error("Saving Planner.store failed: \(error.localizedDescription)")
        }
        reload()
        revision += 1
        WidgetSync.publishPlanner(self)
    }

    /// After cloud sync wrote downloaded rows into the store: show them, without counting them as edits.
    func syncDidWrite() {
        reload()
        WidgetSync.publishPlanner(self)
    }

    // MARK: - Widgets

    /// What the To-Dos and Focus widgets need: the to-dos, focus time per day and the session in progress.
    func widgetSnapshot(run: FocusRun?, today: LocalDate = LocalDate(.now)) -> PlannerSnapshot {
        let cutoff = today.adding(days: -PlannerSnapshot.focusDaysBack).date()
        let descriptor = FetchDescriptor<FocusSessionRecord>(predicate: #Predicate { $0.startedAt >= cutoff })
        let sessions = ((try? context.fetch(descriptor)) ?? []).map { (startedAt: $0.startedAt, focusedSeconds: $0.focusedSeconds) }
        return PlannerSnapshot(todos: todos, focusSessions: sessions, run: run, today: today)
    }

    // MARK: - Demo

    /// A few to-dos for today, for previews and UI tests (`-demoData`): one at a time, one after the first
    /// class of the day, one for any time, one done.
    func insertDemoData(courses: [Course], today: LocalDate) {
        let chinese = Locale.current.language.languageCode?.identifier == "zh"
        let first = courses.filter { $0.weekday == today.weekday }.min { $0.startPeriod < $1.startPeriod }
        var demo = [
            Todo(title: chinese ? "取快递" : "Pick up the package", day: today, timing: .at(TimeOfDay(hour: 12, minute: 10))),
            Todo(title: chinese ? "买牛奶" : "Buy milk", day: today),
            Todo(title: chinese ? "还图书馆的书" : "Return the library book", day: today, timing: .at(TimeOfDay(hour: 7, minute: 30)), isDone: true),
        ]
        if let first {
            demo.insert(Todo(title: chinese ? "交论文" : "Hand in the paper", day: today, timing: .afterClass(courseID: first.id)), at: 0)
        }
        for (index, todo) in demo.enumerated() {
            // With `-examDemo`, "Buy milk" is highlighted.
            let highlighted = UITestLaunch.wantsExamDemo && todo.timing == .anytime && !todo.isDone
            context.insert(TodoRecord(todo, isHighlighted: highlighted, createdAt: Date(timeIntervalSinceNow: Double(index - demo.count))))
        }
        if UITestLaunch.wantsOverdueDemo {
            // Three to-dos left from earlier days (Today's Overdue group, 0.8.1).
            let old = chinese ? [("交读书笔记", -1), ("预习第五章", -3), ("取回借书证", -36)] : [("Hand in reading notes", -1),
                                                                                           ("Read chapter 5", -3), ("Pick up the library card", -36)]
            for (title, days) in old {
                context.insert(TodoRecord(Todo(title: title, day: today.adding(days: days)), createdAt: Date(timeIntervalSinceNow: Double(days * 86_400))))
            }
        }
        if UITestLaunch.wantsExamDemo {
            // A to-do naming another room than the exam's (the room warning, 0.8.1).
            let room = chinese ? "考场改到西6102？" : "Exam room changed to W6102?"
            context.insert(TodoRecord(Todo(title: room, day: Persistence.examDemoSecondDay(today: today)), createdAt: .now))
        }
        if UITestLaunch.wantsSyncDemo {
            // A to-do the agent added, with its notes.
            let todo = Todo(title: chinese ? "背 50 个单词" : "Review 50 words", day: today, timing: .at(TimeOfDay(hour: 21, minute: 0)))
            context.insert(TodoRecord(todo, notes: chinese ? "晚课后的空档" : "In the gap after the evening class", source: .muse))
        }
        commit()
    }
}
