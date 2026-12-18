import Foundation

// Timetable and planner sync (0.8.0, docs/design-0.8.md §2): the rows exchanged with the Supabase tables of
// supabase/migrations/20261217100000_planner_sync.sql, and the ledger that decides what to upload and what to take.
//
// The phone's stores stay the source of truth. Edits aren't tracked where they are made: each sync compares every
// row's fingerprint with the one last agreed with the server (the shadow), so any change, from any screen, is found.
// An edit found that way waits in the outbox (pending) with the time it was found, which the server keeps as
// `edited_at`: when the same row changed on two devices, the newer edit wins, on the server (a trigger) and here.

/// The synced tables, in upload order.
public enum CloudTable: String, CaseIterable, Codable, Sendable {
    case terms
    case periodTimes = "period_times"
    case courses
    case exams
    case todos
    case focusSessions = "focus_sessions"

    /// The column that identifies a row for this user.
    public var keyColumn: String { self == .periodTimes ? "period_index" : "id" }
    /// `on_conflict` for uploads.
    public var conflictColumns: String { self == .periodTimes ? "user_id,period_index" : "id" }
}

/// A row's content: everything but the sync columns. Its fingerprint changes when, and only when, the content does.
public protocol CloudContent: Codable, Hashable, Sendable {
    static var table: CloudTable { get }
    /// The row's key (`keyColumn`) as text.
    var key: String { get }
}

/// A row as uploaded and downloaded: its content plus `edited_at`, `deleted_at` and (downloads only) `updated_at`.
public struct CloudRow<Content: CloudContent>: Codable, Hashable, Sendable {
    public var content: Content
    public var editedAt: Date
    public var deletedAt: Date?
    /// The server's write time: the pull cursor. Not uploaded.
    public var updatedAt: Date?

    public init(_ content: Content, editedAt: Date, deletedAt: Date? = nil, updatedAt: Date? = nil) {
        self.content = content
        self.editedAt = editedAt
        self.deletedAt = deletedAt
        self.updatedAt = updatedAt
    }

    private enum Meta: String, CodingKey {
        case editedAt = "edited_at", deletedAt = "deleted_at", updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        content = try Content(from: decoder)
        let meta = try decoder.container(keyedBy: Meta.self)
        editedAt = try meta.decode(Date.self, forKey: .editedAt)
        deletedAt = try meta.decodeIfPresent(Date.self, forKey: .deletedAt)
        updatedAt = try meta.decodeIfPresent(Date.self, forKey: .updatedAt)
    }

    public func encode(to encoder: any Encoder) throws {
        try content.encode(to: encoder)
        var meta = encoder.container(keyedBy: Meta.self)
        try meta.encode(editedAt, forKey: .editedAt)
        // Always sent, so an upload can also bring a row back.
        try meta.encode(deletedAt, forKey: .deletedAt)
    }

    public var isDeleted: Bool { deletedAt != nil }
}

/// The columns of a deletion, sent as an update of rows that exist (a soft delete).
public struct CloudTombstone: Codable, Hashable, Sendable {
    public var editedAt: Date
    public var deletedAt: Date

    public init(at date: Date) {
        editedAt = date
        deletedAt = date
    }

    enum CodingKeys: String, CodingKey {
        case editedAt = "edited_at", deletedAt = "deleted_at"
    }
}

// MARK: - Row contents

/// "08:00:00" (Postgres `time`) or "08:00" → "08:00".
private func clock(_ text: String) -> String { String(text.prefix(5)) }

private func clock(_ time: TimeOfDay) -> String {
    String(format: "%02d:%02d", time.hour, time.minute)
}

/// The term. The app has one, keyed by the account's id.
public struct CloudTerm: CloudContent {
    public static let table = CloudTable.terms
    public var id: UUID
    public var name: String
    /// Monday of week 1, `yyyy-MM-dd`.
    public var startDate: String
    public var weeks: Int
    /// The phone's time zone: what "today" means for the agent.
    public var timeZone: String

    public var key: String { id.uuidString }

    public init(id: UUID, name: String = "", startDate: String, weeks: Int, timeZone: String) {
        self.id = id
        self.name = name
        self.startDate = startDate
        self.weeks = weeks
        self.timeZone = timeZone
    }

    public init(id: UUID, semester: Semester, timeZone: TimeZone = .current) {
        self.init(id: id, startDate: semester.firstMonday.description, weeks: semester.totalWeeks, timeZone: timeZone.identifier)
    }

    public var semester: Semester? {
        LocalDate(startDate).map { Semester(startingOn: $0, totalWeeks: min(max(weeks, 1), Semester.maxWeeks)) }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, weeks
        case startDate = "start_date", timeZone = "time_zone"
    }
}

/// One period of the bell schedule.
public struct CloudPeriod: CloudContent {
    public static let table = CloudTable.periodTimes
    /// 1-based.
    public var periodIndex: Int
    public var startTime: String
    public var endTime: String

    public var key: String { String(periodIndex) }

    public init(periodIndex: Int, startTime: String, endTime: String) {
        self.periodIndex = periodIndex
        self.startTime = clock(startTime)
        self.endTime = clock(endTime)
    }

    public init(index: Int, period: ClassPeriod) {
        self.init(periodIndex: index, startTime: clock(period.start), endTime: clock(period.end))
    }

    public var period: ClassPeriod? {
        guard let start = TimeOfDay(startTime), let end = TimeOfDay(endTime) else { return nil }
        return ClassPeriod(start: start, end: end)
    }

    /// Every period of `schedule`.
    public static func rows(_ schedule: PeriodSchedule) -> [CloudPeriod] {
        schedule.periods.enumerated().map { CloudPeriod(index: $0.offset + 1, period: $0.element) }
    }

    enum CodingKeys: String, CodingKey {
        case periodIndex = "period_index", startTime = "start_time", endTime = "end_time"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(periodIndex: try container.decode(Int.self, forKey: .periodIndex),
                  startTime: try container.decode(String.self, forKey: .startTime),
                  endTime: try container.decode(String.self, forKey: .endTime))
    }
}

public struct CloudCourse: CloudContent {
    public static let table = CloudTable.courses
    public var id: UUID
    public var name: String
    public var teacher: String
    public var room: String
    /// Monday = 1 … Sunday = 7.
    public var weekday: Int
    public var startPeriod: Int
    /// Consecutive periods.
    public var length: Int
    public var firstWeek: Int
    public var lastWeek: Int
    /// `all`, `odd` or `even`.
    public var oddEven: String
    public var color: Int
    public var isHighlighted: Bool

    public var key: String { id.uuidString }

    public init(_ course: Course, highlighted: Bool) {
        id = course.id
        name = course.name
        teacher = course.teacher
        room = course.room
        weekday = course.weekday.rawValue
        startPeriod = course.startPeriod
        length = course.periodCount
        firstWeek = course.weeks.first
        lastWeek = course.weeks.last
        oddEven = switch course.weeks.parity {
        case .every: "all"
        case .odd: "odd"
        case .even: "even"
        }
        color = course.colorIndex
        isHighlighted = highlighted
    }

    public var course: Course {
        Course(id: id, name: name, teacher: teacher, room: room, weekday: Weekday(rawValue: weekday) ?? .monday,
               startPeriod: startPeriod, periodCount: max(length, 1),
               weeks: CourseWeeks(first: firstWeek, last: lastWeek, parity: oddEven == "odd" ? .odd : oddEven == "even" ? .even : .every),
               colorIndex: color)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, teacher, room, weekday, length, color
        case startPeriod = "start_period", firstWeek = "first_week", lastWeek = "last_week", oddEven = "odd_even"
        case isHighlighted = "is_highlighted"
    }
}

public struct CloudExam: CloudContent {
    public static let table = CloudTable.exams
    public var id: UUID
    public var name: String
    public var courseID: UUID?
    public var color: Int
    public var day: String
    public var startTime: String
    public var endTime: String
    public var room: String
    public var seat: String
    public var note: String

    public var key: String { id.uuidString }

    public init(_ exam: Exam) {
        id = exam.id
        name = exam.name
        courseID = exam.courseID
        color = exam.colorIndex
        day = exam.day.description
        startTime = clock(exam.start)
        endTime = clock(exam.end)
        room = exam.room
        seat = exam.seat
        note = exam.note
    }

    public var exam: Exam? {
        guard let date = LocalDate(day), let start = TimeOfDay(startTime), let end = TimeOfDay(endTime) else { return nil }
        return Exam(id: id, name: name, courseID: courseID, colorIndex: color, day: date, start: start, end: end,
                    room: room, seat: seat, note: note)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, color, day, room, seat, note
        case courseID = "course_id", startTime = "start_time", endTime = "end_time"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        courseID = try c.decodeIfPresent(UUID.self, forKey: .courseID)
        color = try c.decode(Int.self, forKey: .color)
        day = try c.decode(String.self, forKey: .day)
        startTime = clock(try c.decode(String.self, forKey: .startTime))
        endTime = clock(try c.decode(String.self, forKey: .endTime))
        room = try c.decode(String.self, forKey: .room)
        seat = try c.decode(String.self, forKey: .seat)
        note = try c.decode(String.self, forKey: .note)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(courseID, forKey: .courseID) // null when the exam has no course
        try c.encode(color, forKey: .color)
        try c.encode(day, forKey: .day)
        try c.encode(startTime, forKey: .startTime)
        try c.encode(endTime, forKey: .endTime)
        try c.encode(room, forKey: .room)
        try c.encode(seat, forKey: .seat)
        try c.encode(note, forKey: .note)
    }
}

/// Who made a to-do: the app, or the user's agent (Muse) through agent-todo.
public enum TodoSource: String, Codable, Sendable {
    case app
    case muse
}

public struct CloudTodo: CloudContent {
    public static let table = CloudTable.todos
    public var id: UUID
    public var title: String
    public var notes: String
    public var dueDate: String
    /// "HH:mm" for a to-do at a time.
    public var dueTime: String?
    /// For a to-do due when that course's class ends.
    public var afterCourseID: UUID?
    public var completedAt: Date?
    public var isHighlighted: Bool
    public var source: String

    public var key: String { id.uuidString }

    public init(_ todo: Todo, notes: String = "", completedAt: Date?, highlighted: Bool, source: TodoSource = .app) {
        id = todo.id
        title = todo.title
        self.notes = notes
        dueDate = todo.day.description
        switch todo.timing {
        case .anytime:
            dueTime = nil
            afterCourseID = nil
        case .at(let time):
            dueTime = clock(time)
            afterCourseID = nil
        case .afterClass(let courseID):
            dueTime = nil
            afterCourseID = courseID
        }
        self.completedAt = todo.isDone ? CloudLedger.wholeSeconds(completedAt ?? .now) : nil
        isHighlighted = highlighted
        self.source = source.rawValue
    }

    public var todo: Todo? {
        guard let day = LocalDate(dueDate) else { return nil }
        let timing: TodoTiming = if let dueTime, let time = TimeOfDay(dueTime) {
            .at(time)
        } else if let afterCourseID {
            .afterClass(courseID: afterCourseID)
        } else {
            .anytime
        }
        return Todo(id: id, title: title, day: day, timing: timing, isDone: completedAt != nil)
    }

    public var todoSource: TodoSource { TodoSource(rawValue: source) ?? .app }

    enum CodingKeys: String, CodingKey {
        case id, title, notes, source
        case dueDate = "due_date", dueTime = "due_time", afterCourseID = "after_course_id", completedAt = "completed_at"
        case isHighlighted = "is_highlighted"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        dueDate = try c.decode(String.self, forKey: .dueDate)
        dueTime = try c.decodeIfPresent(String.self, forKey: .dueTime).map(clock)
        afterCourseID = try c.decodeIfPresent(UUID.self, forKey: .afterCourseID)
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt).map(CloudLedger.wholeSeconds)
        isHighlighted = try c.decodeIfPresent(Bool.self, forKey: .isHighlighted) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? TodoSource.app.rawValue
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(notes, forKey: .notes)
        try c.encode(dueDate, forKey: .dueDate)
        try c.encode(dueTime, forKey: .dueTime)
        try c.encode(afterCourseID, forKey: .afterCourseID)
        try c.encode(completedAt, forKey: .completedAt)
        try c.encode(isHighlighted, forKey: .isHighlighted)
        try c.encode(source, forKey: .source)
    }
}

public struct CloudFocus: CloudContent {
    public static let table = CloudTable.focusSessions
    public var id: UUID
    public var goal: String
    public var startedAt: Date
    public var endedAt: Date
    public var focusSeconds: Int
    public var plannedSeconds: Int
    public var finished: Bool

    public var key: String { id.uuidString }

    public init(id: UUID, goal: String, startedAt: Date, endedAt: Date, focusSeconds: Int, plannedSeconds: Int, finished: Bool) {
        self.id = id
        self.goal = goal
        // Whole seconds, as the server keeps them to the microsecond: the fingerprint is the same both ways.
        self.startedAt = CloudLedger.wholeSeconds(startedAt)
        self.endedAt = CloudLedger.wholeSeconds(endedAt)
        self.focusSeconds = min(max(focusSeconds, 0), 86_400)
        self.plannedSeconds = min(max(plannedSeconds, 0), 86_400)
        self.finished = finished
    }

    enum CodingKeys: String, CodingKey {
        case id, goal, finished
        case startedAt = "started_at", endedAt = "ended_at", focusSeconds = "focus_seconds", plannedSeconds = "planned_seconds"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), goal: try c.decode(String.self, forKey: .goal),
                  startedAt: try c.decode(Date.self, forKey: .startedAt), endedAt: try c.decode(Date.self, forKey: .endedAt),
                  focusSeconds: try c.decode(Int.self, forKey: .focusSeconds), plannedSeconds: try c.decode(Int.self, forKey: .plannedSeconds),
                  finished: try c.decode(Bool.self, forKey: .finished))
    }
}

// MARK: - The ledger

/// A local edit waiting for upload: when it was found, and the content's fingerprint (nil for a deletion).
public struct PendingEdit: Codable, Hashable, Sendable {
    public var editedAt: Date
    public var fingerprint: UInt64?

    public init(editedAt: Date, fingerprint: UInt64?) {
        self.editedAt = editedAt
        self.fingerprint = fingerprint
    }

    public var isDeletion: Bool { fingerprint == nil }
}

/// What to do with a downloaded row.
public enum MergeDecision: Hashable, Sendable {
    /// Nothing changed that matters here.
    case unchanged
    /// Write it to the store (or delete the local row, for a deleted one).
    case takeRemote
    /// This device's edit is newer: keep it; it goes up in this sync.
    case keepLocal
}

/// What this device last agreed with the server, the edits waiting for upload, and the pull cursors: one per account,
/// kept in a file next to the stores (it survives signing out, so signing in again doesn't upload everything anew).
public struct CloudLedger: Codable, Hashable, Sendable {
    /// Sync is on for this account on this device (Settings → Cloud Sync).
    public var isEnabled = false
    /// Table → key → fingerprint of the content the server has.
    public var shadow: [String: [String: UInt64]] = [:]
    /// Table → key → the edit waiting for upload.
    public var pending: [String: [String: PendingEdit]] = [:]
    /// Table → the newest `updated_at` downloaded.
    public var cursors: [String: Date] = [:]
    public var lastSyncAt: Date?

    /// Downloads start this long before the cursor: rows written in a transaction that committed late are still seen.
    public static let cursorOverlap: TimeInterval = 120

    /// The edit time of what a device has before its first sync: older than anything synced, so where the account
    /// already has a row (the term, the bell schedule, a course synced from another device), the account's wins, and
    /// what only this device has is added. A new iPhone's default term never replaces the real one.
    public static let firstSyncStamp = Date(timeIntervalSince1970: 946_684_800) // 2000-01-01

    /// When to stamp edits found now: `now`, or `firstSyncStamp` until the first sync has finished.
    public func editStamp(now: Date) -> Date {
        lastSyncAt == nil ? Self.firstSyncStamp : now
    }

    public init() {}

    // Fingerprints

    /// A stable 64-bit FNV-1a hash of the content's JSON (sorted keys): the same on every device and run.
    public static func fingerprint<Content: CloudContent>(_ content: Content) -> UInt64 {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = (try? encoder.encode(content)) ?? Data()
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    public static func fingerprints<Content: CloudContent>(_ rows: [Content]) -> [String: UInt64] {
        Dictionary(rows.map { ($0.key, fingerprint($0)) }, uniquingKeysWith: { first, _ in first })
    }

    public static func wholeSeconds(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    // Local edits

    /// Compares the store's rows of `table` (key → fingerprint) with what the server has and queues what differs:
    /// new and changed rows, and deletions of rows the server has. Returns how many edits were queued.
    @discardableResult
    public mutating func noteLocal(_ table: CloudTable, fingerprints rows: [String: UInt64], at now: Date) -> Int {
        let synced = shadow[table.rawValue] ?? [:]
        var waiting = pending[table.rawValue] ?? [:]
        var queued = 0
        for (key, fingerprint) in rows {
            if let edit = waiting[key] {
                if edit.fingerprint != fingerprint {
                    waiting[key] = PendingEdit(editedAt: now, fingerprint: fingerprint)
                    queued += 1
                }
            } else if synced[key] != fingerprint {
                waiting[key] = PendingEdit(editedAt: now, fingerprint: fingerprint)
                queued += 1
            }
        }
        for key in Set(synced.keys).union(waiting.keys) where rows[key] == nil {
            if waiting[key]?.isDeletion == true { continue }
            if synced[key] == nil {
                waiting[key] = nil // made and deleted here before it was ever uploaded
            } else {
                waiting[key] = PendingEdit(editedAt: now, fingerprint: nil)
                queued += 1
            }
        }
        pending[table.rawValue] = waiting.isEmpty ? nil : waiting
        return queued
    }

    public func pendingEdits(_ table: CloudTable) -> [(key: String, edit: PendingEdit)] {
        (pending[table.rawValue] ?? [:]).map { (key: $0.key, edit: $0.value) }.sorted { $0.key < $1.key }
    }

    public var pendingCount: Int { pending.values.reduce(0) { $0 + $1.count } }

    /// An upload of `edit` went through. If the row was edited again meanwhile, the newer edit stays queued.
    public mutating func uploaded(_ table: CloudTable, key: String, edit: PendingEdit) {
        guard pending[table.rawValue]?[key] == edit else { return }
        pending[table.rawValue]?[key] = nil
        if pending[table.rawValue]?.isEmpty == true { pending[table.rawValue] = nil }
        shadow[table.rawValue, default: [:]][key] = edit.fingerprint
    }

    // Downloads

    /// What to do with a downloaded row of `table`: its edit time and fingerprint (nil if it is deleted).
    public func decide(_ table: CloudTable, key: String, editedAt: Date, fingerprint: UInt64?) -> MergeDecision {
        if let edit = pending[table.rawValue]?[key] {
            return edit.editedAt > editedAt ? .keepLocal : .takeRemote
        }
        let synced = shadow[table.rawValue]?[key]
        if fingerprint == nil {
            // Deleted elsewhere: delete it here if this device has it from the server.
            return synced == nil ? .unchanged : .takeRemote
        }
        return synced == fingerprint ? .unchanged : .takeRemote
    }

    /// The downloaded row was written to the store (nil: the row was deleted).
    public mutating func tookRemote(_ table: CloudTable, key: String, fingerprint: UInt64?) {
        pending[table.rawValue]?[key] = nil
        if pending[table.rawValue]?.isEmpty == true { pending[table.rawValue] = nil }
        shadow[table.rawValue, default: [:]][key] = fingerprint
    }

    /// Download rows written after this (nil: everything).
    public func pullStart(_ table: CloudTable) -> Date? {
        cursors[table.rawValue].map { $0.addingTimeInterval(-Self.cursorOverlap) }
    }

    public mutating func advanceCursor(_ table: CloudTable, past dates: [Date]) {
        guard let newest = dates.max() else { return }
        cursors[table.rawValue] = max(cursors[table.rawValue] ?? newest, newest)
    }
}
