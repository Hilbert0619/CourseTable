import Foundation
import SwiftData
import Testing
import CourseKit
@testable import CourseTable

/// 0.8.0: cloud sync of the timetable and planner against the in-memory server (`DemoPlannerCloud`, the same rules as
/// the Supabase tables, which backend.yml tests on a real local stack), and Planner.store V2 → V3.
@MainActor
@Suite(.serialized) struct PlannerSyncTests {
    let account = Account(id: UUID(uuidString: "0D3E0000-0000-4000-8000-000000000001")!, email: "learner@example.com")
    let day = LocalDate(year: 2026, month: 12, day: 17)

    /// One device: its own stores, ledger folder and clock, sharing `cloud`.
    @MainActor
    struct Device {
        let timetable: ModelContainer
        let planner: PlannerModel
        let sync: PlannerSync
        var context: ModelContext { timetable.mainContext }

        func courses() throws -> [CourseRecord] { try context.fetch(FetchDescriptor<CourseRecord>(sortBy: [SortDescriptor(\.name)])) }
    }

    func device(_ cloud: DemoPlannerCloud, clock: @escaping () -> Date = { .now }) throws -> Device {
        let timetable = try Persistence.makeContainer(inMemory: true)
        let planner = PlannerModel(container: try PlannerStore.makeContainer(inMemory: true))
        let folder = FileManager.default.temporaryDirectory.appending(path: "PlannerSyncTests-\(UUID().uuidString)")
        let sync = PlannerSync(cloud: cloud, timetable: timetable, planner: planner, folder: folder)
        sync.now = clock
        return Device(timetable: timetable, planner: planner, sync: sync)
    }

    func course(_ name: String, weekday: Weekday = .thursday) -> Course {
        Course(name: name, room: "A101", weekday: weekday, startPeriod: 1, periodCount: 2, weeks: CourseWeeks(first: 1, last: 16))
    }

    func turnOn(_ device: Device) async {
        await device.sync.setAccount(account)
        await device.sync.setEnabled(true)
    }

    @Test func offUntilTurnedOnThenUploadsEverything() async throws {
        let cloud = DemoPlannerCloud()
        let phone = try device(cloud)
        phone.context.insert(CourseRecord(course("Calculus")))
        try phone.context.save()
        phone.planner.save(Todo(title: "Buy milk", day: day), notes: "Oat")
        phone.planner.recordFocus(id: UUID(), goal: "Words", startedAt: .now.addingTimeInterval(-1500), endedAt: .now,
                                  focusedSeconds: 1500, plannedSeconds: 1500, finished: true)

        await phone.sync.setAccount(account)
        #expect(phone.sync.phase == .off)
        #expect(try await cloud.rows(CloudCourse.self).isEmpty, "nothing leaves the phone before sync is turned on")

        await phone.sync.setEnabled(true)
        #expect(phone.sync.phase == .idle)
        #expect(phone.sync.pendingCount == 0)
        #expect(try await cloud.rows(CloudCourse.self).map(\.content.name) == ["Calculus"])
        #expect(try await cloud.rows(CloudTodo.self).map(\.content.notes) == ["Oat"])
        #expect(try await cloud.rows(CloudFocus.self).count == 1)
        #expect(try await cloud.rows(CloudTerm.self).map(\.content.id) == [account.id])
        #expect(try await cloud.rows(CloudPeriod.self).count == PeriodSchedule.standard.count)
    }

    @Test func aSecondDeviceGetsEverythingAndEditsGoBothWays() async throws {
        let cloud = DemoPlannerCloud()
        let phone = try device(cloud)
        let calculus = CourseRecord(course("Calculus"))
        phone.context.insert(calculus)
        calculus.isHighlighted = true
        let settings = Persistence.settings(in: phone.context)
        settings.semester = Semester(startingOn: LocalDate(year: 2026, month: 9, day: 7), totalWeeks: 18)
        settings.periods = PeriodSchedule.standard.appendingPeriod()
        try phone.context.save()
        let exam = Exam(name: "Calculus", day: day, start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 11, minute: 0))
        phone.context.insert(ExamRecord(exam))
        try phone.context.save()
        await turnOn(phone)

        // A reinstall, or an iPad: signs in, turns sync on, gets it all.
        let pad = try device(cloud)
        await turnOn(pad)
        #expect(try pad.courses().map(\.name) == ["Calculus"])
        #expect(try pad.courses().first?.isHighlighted == true)
        let padSettings = Persistence.settings(in: pad.context)
        #expect(padSettings.semester.totalWeeks == 18)
        #expect(padSettings.periods.count == 13)
        #expect(try pad.context.fetch(FetchDescriptor<ExamRecord>()).map(\.exam) == [exam])

        // The iPad renames the room; the phone gets it on its next sync.
        try pad.courses().first?.room = "B202"
        try pad.context.save()
        await pad.sync.sync()
        await phone.sync.sync()
        #expect(try phone.courses().first?.room == "B202")

        // The phone deletes the course; the iPad loses it too, and it doesn't come back.
        phone.context.delete(try phone.courses()[0])
        try phone.context.save()
        await phone.sync.sync()
        #expect(try await cloud.rows(CloudCourse.self).first?.isDeleted == true)
        await pad.sync.sync()
        #expect(try pad.courses().isEmpty)
        await phone.sync.sync()
        #expect(try phone.courses().isEmpty)
    }

    @Test func newestEditWinsWhenBothDevicesChangedTheSameCourse() async throws {
        let cloud = DemoPlannerCloud()
        var phoneTime = Date(timeIntervalSince1970: 1_800_000_000)
        var padTime = phoneTime
        let phone = try device(cloud, clock: { phoneTime })
        let pad = try device(cloud, clock: { padTime })
        phone.context.insert(CourseRecord(course("Calculus")))
        try phone.context.save()
        await turnOn(phone)
        await turnOn(pad)

        // Both offline: the phone edits first, the iPad a minute later.
        try phone.courses().first?.room = "Phone room"
        try phone.context.save()
        try pad.courses().first?.room = "iPad room"
        try pad.context.save()
        phoneTime += 600
        padTime += 660
        await phone.sync.sync()
        await pad.sync.sync()
        await phone.sync.sync()
        #expect(try phone.courses().first?.room == "iPad room")
        #expect(try pad.courses().first?.room == "iPad room")
    }

    @Test func toDosFromTheAgentArriveWithNotesAndSource() async throws {
        let cloud = DemoPlannerCloud()
        let phone = try device(cloud)
        await turnOn(phone)
        // What agent-todo writes (source muse), as another device would.
        let todo = Todo(title: "Hand in essay", day: day, timing: .at(TimeOfDay(hour: 15, minute: 0)))
        try await cloud.push([CloudRow(CloudTodo(todo, notes: "Room 204", completedAt: nil, highlighted: false, source: .muse), editedAt: .now)])
        await phone.sync.syncNow()
        #expect(phone.planner.todos == [todo])
        #expect(phone.planner.isFromAgent(todo.id))
        #expect(phone.planner.notes(for: todo.id) == "Room 204")
        #expect(phone.sync.pendingCount == 0, "taking a row doesn't queue it for upload again")

        // Ticked off on the phone: the server has when.
        phone.planner.setDone(todo.id, true)
        await phone.sync.sync()
        let row = try await cloud.rows(CloudTodo.self).first
        #expect(row?.content.completedAt != nil)
        #expect(row?.content.source == "muse")
    }

    @Test func offlineEditsWaitAndUploadLater() async throws {
        let cloud = DemoPlannerCloud()
        let phone = try device(cloud)
        await turnOn(phone)
        await cloud.setFailure(.notConnectedToInternet)
        phone.planner.save(Todo(title: "Offline to-do", day: day))
        await phone.sync.sync()
        guard case .failed = phone.sync.phase else {
            Issue.record("expected a failure, got \(phone.sync.phase)")
            return
        }
        #expect(phone.sync.pendingCount == 1)
        await cloud.setFailure(nil)
        await phone.sync.syncNow()
        await phone.sync.syncNow()
        #expect(phone.sync.phase == .idle)
        #expect(try await cloud.rows(CloudTodo.self).map(\.content.title) == ["Offline to-do"], "uploaded once, no duplicate")
    }

    @Test func signingOutKeepsEverythingAndStopsSyncing() async throws {
        let cloud = DemoPlannerCloud()
        let phone = try device(cloud)
        phone.context.insert(CourseRecord(course("Calculus")))
        try phone.context.save()
        await turnOn(phone)
        await phone.sync.setAccount(nil)
        #expect(phone.sync.phase == .off)
        #expect(try phone.courses().count == 1)
        phone.context.insert(CourseRecord(course("Physics")))
        try phone.context.save()
        await phone.sync.sync()
        #expect(try await cloud.rows(CloudCourse.self).count == 1)
        // Signing in again: still on, and only the new course goes up.
        await phone.sync.setAccount(account)
        #expect(phone.sync.isEnabled)
        #expect(try await cloud.rows(CloudCourse.self).count == 2)
    }

    @Test func agentTokens() async throws {
        let cloud = DemoPlannerCloud()
        let token = try await cloud.createAgentToken(name: "Muse", canAddTodos: true)
        #expect(token.token.hasPrefix("ctk_") && token.token.count > 40)
        #expect(token.scopes == ["read", "todo:write"])
        var listed = try await cloud.agentTokens()
        #expect(listed.map(\.name) == ["Muse"] && listed[0].canAddTodos && !listed[0].isRevoked)
        try await cloud.revokeAgentToken(token.id)
        listed = try await cloud.agentTokens()
        #expect(listed[0].isRevoked)
    }

    /// A Planner.store from 0.7.3 (V2) migrates to V3: to-dos keep their Highlight, get no notes and come from the app.
    @Test func plannerStoreFromV2Migrates() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "PlannerSyncTests-\(UUID().uuidString)").appending(path: "Planner.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let todo = Todo(title: "Hand in the paper", day: day)
        do {
            let v2 = Schema(versionedSchema: PlannerSchemaV2.self)
            let container = try ModelContainer(for: v2, configurations: [ModelConfiguration("Planner", schema: v2, url: url, cloudKitDatabase: .none)])
            container.mainContext.insert(PlannerSchemaV2.TodoRecord(todo, isHighlighted: true))
            try container.mainContext.save()
        }
        let planner = PlannerModel(container: try PlannerStore.makeContainer(at: url))
        #expect(planner.todos == [todo])
        #expect(planner.isHighlighted(todo.id))
        #expect(planner.notes(for: todo.id).isEmpty)
        #expect(!planner.isFromAgent(todo.id))
        planner.save(todo, notes: "Printed")
        #expect(planner.notes(for: todo.id) == "Printed")
    }
}
