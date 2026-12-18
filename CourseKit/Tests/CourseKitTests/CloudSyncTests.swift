import Foundation
import Testing
@testable import CourseKit

@Suite("Cloud sync: rows and ledger")
struct CloudSyncTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var t1: Date { t0.addingTimeInterval(60) }
    var t2: Date { t0.addingTimeInterval(120) }

    func course(room: String = "A101", parity: WeekParity = .odd) -> Course {
        Course(id: UUID(uuidString: "C0000000-0000-4000-8000-000000000001")!, name: "Calculus", teacher: "Li", room: room,
               weekday: .thursday, startPeriod: 3, periodCount: 2, weeks: CourseWeeks(first: 1, last: 16, parity: parity), colorIndex: 4)
    }

    func json<T: Encodable>(_ value: T) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try JSONSerialization.jsonObject(with: encoder.encode(value)) as! [String: Any]
    }

    func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: Data(text.utf8))
    }

    @Test func courseRoundTripAndColumns() throws {
        let row = CloudCourse(course(), highlighted: true)
        #expect(row.course == course())
        #expect(row.oddEven == "odd")
        #expect(CloudCourse(course(parity: .every), highlighted: false).oddEven == "all")
        let object = try json(CloudRow(row, editedAt: t0))
        #expect(object["weekday"] as? Int == 4)
        #expect(object["length"] as? Int == 2)
        #expect(object["is_highlighted"] as? Bool == true)
        #expect(object["edited_at"] != nil)
        #expect(object.keys.contains("deleted_at"), "deleted_at is always sent, as null, so an upload can bring a row back")
        #expect(object["updated_at"] == nil, "the server stamps updated_at")
    }

    @Test func downloadedRowsWithServerColumns() throws {
        let row = try decode(CloudRow<CloudCourse>.self, """
        {"id": "c0000000-0000-4000-8000-000000000001", "user_id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "name": "Calculus",
         "teacher": "Li", "room": "A101", "weekday": 4, "start_period": 3, "length": 2, "first_week": 1, "last_week": 16,
         "week_range": "1-16", "odd_even": "odd", "color": 4, "is_highlighted": true,
         "edited_at": "2027-01-15T08:00:00Z", "updated_at": "2027-01-15T08:00:01Z", "deleted_at": null}
        """)
        #expect(row.content == CloudCourse(course(), highlighted: true))
        #expect(CloudLedger.fingerprint(row.content) == CloudLedger.fingerprint(CloudCourse(course(), highlighted: true)),
                "a lower-case id from the server has the same fingerprint")
        #expect(row.updatedAt != nil)
        #expect(!row.isDeleted)
    }

    @Test func todoTimingsAndNulls() throws {
        let day = LocalDate(year: 2026, month: 12, day: 17)
        let at = Todo(title: "Milk", day: day, timing: .at(TimeOfDay(hour: 15, minute: 0)))
        let row = CloudTodo(at, completedAt: nil, highlighted: false)
        #expect(row.dueTime == "15:00")
        #expect(row.todo == at)
        let object = try json(row)
        #expect(object["after_course_id"] is NSNull, "cleared fields are sent as null, not left out")
        #expect(object["completed_at"] is NSNull)

        let course = UUID()
        let after = Todo(title: "Homework", day: day, timing: .afterClass(courseID: course), isDone: true)
        let done = CloudTodo(after, completedAt: t0.addingTimeInterval(0.7), highlighted: true, source: .muse)
        #expect(done.afterCourseID == course && done.dueTime == nil)
        #expect(done.completedAt == t0, "whole seconds")
        #expect(done.todo == after)
        #expect(done.todoSource == .muse)

        let fromServer = try decode(CloudTodo.self, """
        {"id": "\(at.id.uuidString.lowercased())", "title": "Milk", "notes": "", "due_date": "2026-12-17", "due_time": "15:00:00",
         "after_course_id": null, "completed_at": null, "is_highlighted": false, "source": "app"}
        """)
        #expect(fromServer == row, "Postgres times (15:00:00) read as 15:00")
    }

    @Test func termPeriodsExamsFocus() throws {
        let semester = Semester(startingOn: LocalDate(year: 2026, month: 9, day: 9), totalWeeks: 18)
        let term = CloudTerm(id: UUID(), semester: semester, timeZone: TimeZone(identifier: "Asia/Shanghai")!)
        #expect(term.startDate == "2026-09-07")
        #expect(term.semester == semester)
        let periods = CloudPeriod.rows(.standard)
        #expect(periods.count == 12 && periods[0].key == "1" && periods[0].startTime == "08:00")
        #expect(periods.compactMap(\.period) == PeriodSchedule.standard.periods)
        let exam = Exam(id: UUID(), name: "Final", courseID: nil, colorIndex: 1, day: LocalDate(year: 2027, month: 1, day: 8),
                        start: TimeOfDay(hour: 9, minute: 0), end: TimeOfDay(hour: 11, minute: 0), room: "Hall", seat: "12", note: "")
        #expect(CloudExam(exam).exam == exam)
        #expect(try json(CloudExam(exam))["course_id"] is NSNull)
        let focus = CloudFocus(id: UUID(), goal: "Words", startedAt: t0.addingTimeInterval(0.4), endedAt: t1.addingTimeInterval(0.9),
                               focusSeconds: 90_000, plannedSeconds: 1500, finished: true)
        #expect(focus.startedAt == t0 && focus.endedAt == t1 && focus.focusSeconds == 86_400)
    }

    @Test func fingerprintsFollowContent() {
        let a = CloudCourse(course(), highlighted: false)
        var b = a
        #expect(CloudLedger.fingerprint(a) == CloudLedger.fingerprint(b))
        b.room = "B202"
        #expect(CloudLedger.fingerprint(a) != CloudLedger.fingerprint(b))
        b.room = "A101"
        b.isHighlighted = true
        #expect(CloudLedger.fingerprint(a) != CloudLedger.fingerprint(b), "the highlight syncs too")
    }

    @Test func firstSyncQueuesEverythingThenNothing() {
        var ledger = CloudLedger()
        #expect(ledger.noteLocal(.courses, fingerprints: ["a": 1, "b": 2], at: t0) == 2)
        #expect(ledger.noteLocal(.courses, fingerprints: ["a": 1, "b": 2], at: t1) == 0, "already queued, unchanged")
        for item in ledger.pendingEdits(.courses) { ledger.uploaded(.courses, key: item.key, edit: item.edit) }
        #expect(ledger.pendingCount == 0)
        #expect(ledger.noteLocal(.courses, fingerprints: ["a": 1, "b": 2], at: t2) == 0, "in step with the server")
    }

    @Test func editsDeletionsAndRowsNeverUploaded() {
        var ledger = CloudLedger()
        ledger.tookRemote(.courses, key: "a", fingerprint: 1)
        ledger.tookRemote(.courses, key: "b", fingerprint: 2)
        #expect(ledger.noteLocal(.courses, fingerprints: ["a": 10, "c": 3], at: t1) == 3)
        let edits = Dictionary(uniqueKeysWithValues: ledger.pendingEdits(.courses).map { ($0.key, $0.edit) })
        #expect(edits["a"] == PendingEdit(editedAt: t1, fingerprint: 10))
        #expect(edits["b"]?.isDeletion == true)
        #expect(edits["c"]?.fingerprint == 3)
        // c is deleted before it was ever uploaded: nothing to tell the server.
        ledger.noteLocal(.courses, fingerprints: ["a": 10], at: t2)
        #expect(ledger.pendingEdits(.courses).map(\.key) == ["a", "b"])
        ledger.uploaded(.courses, key: "b", edit: edits["b"]!)
        #expect(ledger.shadow["courses"]?["b"] == nil)
        #expect(ledger.decide(.courses, key: "b", editedAt: t1, fingerprint: nil) == .unchanged, "our own deletion coming back")
    }

    @Test func anEditDuringUploadStaysQueued() {
        var ledger = CloudLedger()
        ledger.noteLocal(.todos, fingerprints: ["x": 1], at: t0)
        let sent = ledger.pendingEdits(.todos)[0].edit
        ledger.noteLocal(.todos, fingerprints: ["x": 2], at: t1)
        ledger.uploaded(.todos, key: "x", edit: sent)
        #expect(ledger.pendingEdits(.todos).first?.edit == PendingEdit(editedAt: t1, fingerprint: 2))
    }

    @Test func newestEditWinsWhenBothChanged() {
        var ledger = CloudLedger()
        ledger.tookRemote(.courses, key: "a", fingerprint: 1)
        ledger.noteLocal(.courses, fingerprints: ["a": 2], at: t1)
        #expect(ledger.decide(.courses, key: "a", editedAt: t0, fingerprint: 3) == .keepLocal)
        #expect(ledger.decide(.courses, key: "a", editedAt: t2, fingerprint: 3) == .takeRemote)
        ledger.tookRemote(.courses, key: "a", fingerprint: 3)
        #expect(ledger.pendingCount == 0)
        #expect(ledger.decide(.courses, key: "a", editedAt: t2, fingerprint: 3) == .unchanged)
        #expect(ledger.decide(.courses, key: "a", editedAt: t2, fingerprint: nil) == .takeRemote, "deleted elsewhere")
        #expect(ledger.decide(.courses, key: "new", editedAt: t2, fingerprint: 9) == .takeRemote, "made elsewhere")
        #expect(ledger.decide(.courses, key: "gone", editedAt: t2, fingerprint: nil) == .unchanged, "never here")
    }

    @Test func beforeTheFirstSyncTheAccountWins() {
        var ledger = CloudLedger()
        let stamp = ledger.editStamp(now: t2)
        #expect(stamp == CloudLedger.firstSyncStamp)
        // A new device's default term against the account's real one, edited long ago.
        ledger.noteLocal(.terms, fingerprints: ["me": 1], at: stamp)
        #expect(ledger.decide(.terms, key: "me", editedAt: t0, fingerprint: 2) == .takeRemote)
        ledger.lastSyncAt = t2
        #expect(ledger.editStamp(now: t2) == t2)
    }

    @Test func cursorsOverlapAndOnlyMoveForward() {
        var ledger = CloudLedger()
        #expect(ledger.pullStart(.todos) == nil)
        ledger.advanceCursor(.todos, past: [t1, t0])
        #expect(ledger.pullStart(.todos) == t1.addingTimeInterval(-CloudLedger.cursorOverlap))
        ledger.advanceCursor(.todos, past: [t0])
        #expect(ledger.cursors["todos"] == t1)
        ledger.advanceCursor(.todos, past: [])
        #expect(ledger.cursors["todos"] == t1)
    }

    @Test func ledgerSurvivesAFile() throws {
        var ledger = CloudLedger()
        ledger.isEnabled = true
        ledger.tookRemote(.courses, key: "a", fingerprint: UInt64.max - 7)
        ledger.noteLocal(.todos, fingerprints: ["x": 5], at: t0)
        ledger.advanceCursor(.courses, past: [t1])
        let data = try JSONEncoder().encode(ledger)
        #expect(try JSONDecoder().decode(CloudLedger.self, from: data) == ledger)
    }
}
