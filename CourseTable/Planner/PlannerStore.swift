import Foundation
import SwiftData
import CourseKit

/// To-dos and focus history (docs/todos-focus-spec.md §4): their own SwiftData file, `Planner.store`, so the
/// timetable's store is never migrated for them. Versioned from the start: V2 (0.7.3) adds the to-do's Highlight
/// switch, V3 (0.8.0) its notes and source, each with a lightweight stage.
enum PlannerSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] { [TodoRecord.self, FocusSessionRecord.self] }

    /// A to-do. Its timing is stored as a kind plus the fields that kind uses.
    @Model
    final class TodoRecord {
        @Attribute(.unique) var id: UUID
        var title: String
        /// `yyyy-MM-dd`
        var day: String
        /// `anytime`, `at` or `afterClass`
        var timingKind: String
        /// Minutes after midnight, for `at`.
        var minutes: Int?
        /// For `afterClass`.
        var courseID: UUID?
        var isDone: Bool
        var doneAt: Date?
        var createdAt: Date

        init(_ todo: Todo, createdAt: Date = .now) {
            id = todo.id
            title = todo.title
            day = todo.day.description
            timingKind = "anytime"
            minutes = nil
            courseID = nil
            isDone = todo.isDone
            doneAt = todo.isDone ? createdAt : nil
            self.createdAt = createdAt
            setTiming(todo.timing)
        }

        var todo: Todo {
            let timing: TodoTiming = switch timingKind {
            case "at": minutes.map { TodoTiming.at(TimeOfDay(minutes: $0)) } ?? .anytime
            case "afterClass": courseID.map { TodoTiming.afterClass(courseID: $0) } ?? .anytime
            default: .anytime
            }
            return Todo(id: id, title: title, day: LocalDate(day) ?? LocalDate(createdAt), timing: timing, isDone: isDone)
        }

        func update(from todo: Todo, now: Date = .now) {
            title = todo.title
            day = todo.day.description
            if todo.isDone != isDone {
                doneAt = todo.isDone ? now : nil
            }
            isDone = todo.isDone
            setTiming(todo.timing)
        }

        private func setTiming(_ timing: TodoTiming) {
            switch timing {
            case .anytime:
                timingKind = "anytime"
                minutes = nil
                courseID = nil
            case .at(let time):
                timingKind = "at"
                minutes = time.minutes
                courseID = nil
            case .afterClass(let id):
                timingKind = "afterClass"
                minutes = nil
                courseID = id
            }
        }
    }

    /// A focus session that ended (finished or stopped).
    @Model
    final class FocusSessionRecord {
        @Attribute(.unique) var id: UUID
        var goal: String
        var startedAt: Date
        var endedAt: Date
        var focusedSeconds: Int
        var plannedSeconds: Int
        var finished: Bool

        init(id: UUID, goal: String, startedAt: Date, endedAt: Date, focusedSeconds: Int, plannedSeconds: Int, finished: Bool) {
            self.id = id
            self.goal = goal
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.focusedSeconds = focusedSeconds
            self.plannedSeconds = plannedSeconds
            self.finished = finished
        }
    }
}

enum PlannerSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] { [TodoRecord.self, FocusSessionRecord.self] }

    /// A to-do. Its timing is stored as a kind plus the fields that kind uses. Since 0.7.3 it can be highlighted
    /// (the flowing glow on Today).
    @Model
    final class TodoRecord {
        @Attribute(.unique) var id: UUID
        var title: String
        /// `yyyy-MM-dd`
        var day: String
        /// `anytime`, `at` or `afterClass`
        var timingKind: String
        /// Minutes after midnight, for `at`.
        var minutes: Int?
        /// For `afterClass`.
        var courseID: UUID?
        var isDone: Bool
        var doneAt: Date?
        var createdAt: Date
        var isHighlighted: Bool = false

        init(_ todo: Todo, isHighlighted: Bool = false, createdAt: Date = .now) {
            id = todo.id
            title = todo.title
            day = todo.day.description
            timingKind = "anytime"
            minutes = nil
            courseID = nil
            isDone = todo.isDone
            doneAt = todo.isDone ? createdAt : nil
            self.createdAt = createdAt
            self.isHighlighted = isHighlighted
            setTiming(todo.timing)
        }

        var todo: Todo {
            let timing: TodoTiming = switch timingKind {
            case "at": minutes.map { TodoTiming.at(TimeOfDay(minutes: $0)) } ?? .anytime
            case "afterClass": courseID.map { TodoTiming.afterClass(courseID: $0) } ?? .anytime
            default: .anytime
            }
            return Todo(id: id, title: title, day: LocalDate(day) ?? LocalDate(createdAt), timing: timing, isDone: isDone)
        }

        func update(from todo: Todo, now: Date = .now) {
            title = todo.title
            day = todo.day.description
            if todo.isDone != isDone {
                doneAt = todo.isDone ? now : nil
            }
            isDone = todo.isDone
            setTiming(todo.timing)
        }

        private func setTiming(_ timing: TodoTiming) {
            switch timing {
            case .anytime:
                timingKind = "anytime"
                minutes = nil
                courseID = nil
            case .at(let time):
                timingKind = "at"
                minutes = time.minutes
                courseID = nil
            case .afterClass(let id):
                timingKind = "afterClass"
                minutes = nil
                courseID = id
            }
        }
    }

    /// A focus session that ended (finished or stopped).
    @Model
    final class FocusSessionRecord {
        @Attribute(.unique) var id: UUID
        var goal: String
        var startedAt: Date
        var endedAt: Date
        var focusedSeconds: Int
        var plannedSeconds: Int
        var finished: Bool

        init(id: UUID, goal: String, startedAt: Date, endedAt: Date, focusedSeconds: Int, plannedSeconds: Int, finished: Bool) {
            self.id = id
            self.goal = goal
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.focusedSeconds = focusedSeconds
            self.plannedSeconds = plannedSeconds
            self.finished = finished
        }
    }
}

enum PlannerSchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }

    static var models: [any PersistentModel.Type] { [TodoRecord.self, FocusSessionRecord.self] }

    /// A to-do. Its timing is stored as a kind plus the fields that kind uses. Since 0.7.3 it can be highlighted
    /// (the flowing glow on Today); since 0.8.0 it has notes and a source (the app, or the user's agent through
    /// agent-todo, docs/agent-api.md).
    @Model
    final class TodoRecord {
        @Attribute(.unique) var id: UUID
        var title: String
        /// `yyyy-MM-dd`
        var day: String
        /// `anytime`, `at` or `afterClass`
        var timingKind: String
        /// Minutes after midnight, for `at`.
        var minutes: Int?
        /// For `afterClass`.
        var courseID: UUID?
        var isDone: Bool
        var doneAt: Date?
        var createdAt: Date
        var isHighlighted: Bool = false
        var notes: String = ""
        /// `app` or `muse` (CourseKit `TodoSource`).
        var source: String = "app"

        init(_ todo: Todo, isHighlighted: Bool = false, notes: String = "", source: TodoSource = .app, createdAt: Date = .now) {
            id = todo.id
            title = todo.title
            day = todo.day.description
            timingKind = "anytime"
            minutes = nil
            courseID = nil
            isDone = todo.isDone
            doneAt = todo.isDone ? createdAt : nil
            self.createdAt = createdAt
            self.isHighlighted = isHighlighted
            self.notes = notes
            self.source = source.rawValue
            setTiming(todo.timing)
        }

        var todo: Todo {
            let timing: TodoTiming = switch timingKind {
            case "at": minutes.map { TodoTiming.at(TimeOfDay(minutes: $0)) } ?? .anytime
            case "afterClass": courseID.map { TodoTiming.afterClass(courseID: $0) } ?? .anytime
            default: .anytime
            }
            return Todo(id: id, title: title, day: LocalDate(day) ?? LocalDate(createdAt), timing: timing, isDone: isDone)
        }

        func update(from todo: Todo, now: Date = .now) {
            title = todo.title
            day = todo.day.description
            if todo.isDone != isDone {
                doneAt = todo.isDone ? now : nil
            }
            isDone = todo.isDone
            setTiming(todo.timing)
        }

        private func setTiming(_ timing: TodoTiming) {
            switch timing {
            case .anytime:
                timingKind = "anytime"
                minutes = nil
                courseID = nil
            case .at(let time):
                timingKind = "at"
                minutes = time.minutes
                courseID = nil
            case .afterClass(let id):
                timingKind = "afterClass"
                minutes = nil
                courseID = id
            }
        }
    }

    /// A focus session that ended (finished or stopped).
    @Model
    final class FocusSessionRecord {
        @Attribute(.unique) var id: UUID
        var goal: String
        var startedAt: Date
        var endedAt: Date
        var focusedSeconds: Int
        var plannedSeconds: Int
        var finished: Bool

        init(id: UUID, goal: String, startedAt: Date, endedAt: Date, focusedSeconds: Int, plannedSeconds: Int, finished: Bool) {
            self.id = id
            self.goal = goal
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.focusedSeconds = focusedSeconds
            self.plannedSeconds = plannedSeconds
            self.finished = finished
        }
    }
}

typealias TodoRecord = PlannerSchemaV3.TodoRecord
typealias FocusSessionRecord = PlannerSchemaV3.FocusSessionRecord

enum PlannerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [PlannerSchemaV1.self, PlannerSchemaV2.self, PlannerSchemaV3.self] }
    /// 0.7.3 added `TodoRecord.isHighlighted` (false for every existing to-do); 0.8.0 `notes` ("") and `source` ("app").
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: PlannerSchemaV1.self, toVersion: PlannerSchemaV2.self),
         .lightweight(fromVersion: PlannerSchemaV2.self, toVersion: PlannerSchemaV3.self)]
    }
}

enum PlannerStore {
    static var schema: Schema { Schema(versionedSchema: PlannerSchemaV3.self) }

    /// The store in Application Support (`Planner.store`), or in memory for tests and UI tests.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration("Planner", schema: schema, isStoredInMemoryOnly: true)
        } else {
            let folder = URL.applicationSupportDirectory
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            configuration = ModelConfiguration("Planner", schema: schema, url: folder.appending(path: "Planner.store"),
                                               cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, migrationPlan: PlannerMigrationPlan.self, configurations: [configuration])
    }

    /// The store at `url`, migrated like the app's, for tests of opening older stores.
    static func makeContainer(at url: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration("Planner", schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, migrationPlan: PlannerMigrationPlan.self, configurations: [configuration])
    }
}
