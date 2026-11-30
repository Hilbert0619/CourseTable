import Foundation
import SwiftData
import Testing
import CourseKit
@testable import CourseTable

/// 0.7.3: exams in the timetable's store, Highlight on courses and to-dos, and stores from 0.7.2 opening with them.
@MainActor
@Suite(.serialized) struct ExamStoreTests {
    let day = LocalDate(year: 2026, month: 12, day: 29)

    func temporaryStore() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "ExamStoreTests-\(UUID().uuidString)").appending(path: "test.store")
    }

    @Test func examRecordRoundTrips() throws {
        let exam = Exam(name: "Calculus", courseID: UUID(), colorIndex: 2, day: day, start: TimeOfDay(hour: 9, minute: 0),
                        end: TimeOfDay(hour: 11, minute: 0), room: "A101", seat: "27", note: "Calculator")
        let record = ExamRecord(exam)
        #expect(record.exam == exam)
        var moved = exam
        moved.day = day.adding(days: 1)
        moved.start = TimeOfDay(hour: 14, minute: 0)
        moved.end = TimeOfDay(hour: 16, minute: 30)
        moved.seat = ""
        record.update(from: moved)
        #expect(record.exam == moved)

        let container = try Persistence.makeContainer(inMemory: true)
        container.mainContext.insert(ExamRecord(exam))
        try container.mainContext.save()
        #expect(try container.mainContext.fetch(FetchDescriptor<ExamRecord>()).map(\.exam) == [exam])
    }

    @Test func coursesStartNotHighlighted() {
        let record = CourseRecord(Course(name: "Physics", weekday: .monday, startPeriod: 1, weeks: CourseWeeks(first: 1, last: 16)))
        #expect(!record.isHighlighted)
    }

    /// A store written by 0.7.2 (courses without Highlight, no exams) opens, keeps its courses and takes exams.
    @Test func timetableStoreFrom072Opens() throws {
        let url = temporaryStore()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let id = UUID()
        do {
            let old = Schema([Timetable072.CourseRecord.self])
            let container = try ModelContainer(for: old, configurations: [ModelConfiguration(schema: old, url: url)])
            container.mainContext.insert(Timetable072.CourseRecord(id: id, name: "Calculus"))
            try container.mainContext.save()
        }
        let container = try Persistence.makeContainer(at: url)
        let courses = try container.mainContext.fetch(FetchDescriptor<CourseRecord>())
        #expect(courses.map(\.id) == [id])
        #expect(courses.first?.name == "Calculus")
        #expect(courses.first?.isHighlighted == false)
        courses.first?.isHighlighted = true
        container.mainContext.insert(ExamRecord(Exam(name: "Calculus", day: day, start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 11, minute: 0))))
        try container.mainContext.save()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ExamRecord>()) == 1)
    }

    /// A Planner.store from 0.7.2 (schema V1) migrates to V2: its to-dos stay, none highlighted.
    @Test func plannerStoreFromV1Migrates() throws {
        let url = temporaryStore()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let todo = Todo(title: "Hand in the paper", day: day, timing: .at(TimeOfDay(hour: 12, minute: 0)))
        do {
            let v1 = Schema(versionedSchema: PlannerSchemaV1.self)
            let container = try ModelContainer(for: v1, configurations: [ModelConfiguration("Planner", schema: v1, url: url, cloudKitDatabase: .none)])
            container.mainContext.insert(PlannerSchemaV1.TodoRecord(todo))
            try container.mainContext.save()
        }
        let planner = PlannerModel(container: try PlannerStore.makeContainer(at: url))
        #expect(planner.todos == [todo])
        #expect(planner.highlightedTodoIDs.isEmpty)
        planner.save(todo, highlighted: true)
        #expect(planner.isHighlighted(todo.id))
    }

    @Test func toDoHighlightIsSavedKeptAndCleared() throws {
        let planner = PlannerModel(container: try PlannerStore.makeContainer(inMemory: true))
        let milk = Todo(title: "Buy milk", day: day)
        let paper = Todo(title: "Hand in the paper", day: day)
        planner.save(milk, highlighted: true)
        planner.save(paper)
        #expect(planner.highlightedTodoIDs == [milk.id])
        var renamed = milk
        renamed.title = "Buy oat milk"
        planner.save(renamed)  // nil: kept
        #expect(planner.isHighlighted(milk.id))
        planner.save(renamed, highlighted: false)
        #expect(!planner.isHighlighted(milk.id))
        #expect(planner.todos.map(\.title) == ["Buy oat milk", "Hand in the paper"])
    }
}

/// `CourseRecord` as 0.7.2 stored it (before Highlight).
enum Timetable072 {
    @Model
    final class CourseRecord {
        @Attribute(.unique) var id: UUID
        var name: String
        var teacher: String
        var room: String
        var weekday: Int
        var startPeriod: Int
        var periodCount: Int
        var firstWeek: Int
        var lastWeek: Int
        var parity: String
        var colorIndex: Int
        var createdAt: Date

        init(id: UUID, name: String) {
            self.id = id
            self.name = name
            teacher = ""
            room = ""
            weekday = 1
            startPeriod = 1
            periodCount = 2
            firstWeek = 1
            lastWeek = 16
            parity = "every"
            colorIndex = 0
            createdAt = .now
        }
    }
}
