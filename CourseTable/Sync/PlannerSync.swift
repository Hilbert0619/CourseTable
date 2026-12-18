import BackgroundTasks
import Foundation
import Observation
import OSLog
import SwiftData
import CourseKit

/// Keeps the term, bell schedule, courses, exams, to-dos and focus history in step with the Supabase tables
/// (docs/design-0.8.md §2), for the account signed in on the Words tab, once Settings → Cloud Sync is on.
///
/// The phone's stores stay the source of truth and everything works offline. A sync finds what changed here by
/// comparing every row with what the server last had (`CloudLedger`), downloads what changed elsewhere (newest edit
/// wins), then uploads the rest. It runs when the app opens or comes back, 5 seconds after an edit, from the
/// Sync Now button, and (0.8.1) in a background refresh when iOS grants one; after a failure it tries again later.
@MainActor
@Observable
final class PlannerSync {
    enum Phase: Equatable {
        /// Signed out, or sync turned off.
        case off
        case idle
        case syncing
        case failed(String)
    }

    private(set) var phase: Phase = .off
    private(set) var lastSync: Date?
    /// Edits waiting for upload.
    private(set) var pendingCount = 0
    private(set) var account: Account?

    let cloud: any PlannerCloud
    private let timetable: ModelContainer
    private let planner: PlannerModel
    /// Where each account's ledger is kept (`<account id>.json`).
    private let folder: URL
    private var ledger = CloudLedger()
    private var debounce: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var failures = 0
    /// The clock edits are stamped with (tests move it).
    var now: () -> Date = { .now }

    static let pageSize = 1000
    /// The background refresh (Info.plist `BGTaskSchedulerPermittedIdentifiers`): fetches what the agent added while
    /// the app wasn't open and schedules its notifications (0.8.1).
    static let refreshTaskID = "io.github.hilbert0619.CourseTable.cloudSync"
    /// How soon after a sync to ask for the next background refresh; iOS decides when it really runs.
    static let refreshInterval: TimeInterval = 30 * 60
    static let batchSize = 500
    static let debounceSeconds: Double = 5

    private static let logger = Logger(subsystem: "io.github.hilbert0619.CourseTable", category: "Sync")

    init(cloud: any PlannerCloud, timetable: ModelContainer, planner: PlannerModel, folder: URL) {
        self.cloud = cloud
        self.timetable = timetable
        self.planner = planner
        self.folder = folder
    }

    /// The app's instance: the Words tab's Supabase session, or the in-memory server for UI tests.
    static func makeForLaunch(vocab: VocabApp, timetable: ModelContainer, planner: PlannerModel) -> PlannerSync {
        let cloud: any PlannerCloud = (vocab.backend as? any PlannerCloud)
            ?? DemoPlannerCloud(agentToken: UITestLaunch.wantsSyncDemo)
        let folder = UITestLaunch.isActive
            ? URL.temporaryDirectory.appending(path: "CloudSync-\(UUID().uuidString)")
            : URL.applicationSupportDirectory.appending(path: "CloudSync")
        return PlannerSync(cloud: cloud, timetable: timetable, planner: planner, folder: folder)
    }

    var isEnabled: Bool { ledger.isEnabled }

    /// Turning sync on would merge this iPhone's timetable with the account for the first time: Settings asks first
    /// (another account may have used this phone before, 0.8.1).
    var isFirstSyncForAccount: Bool { account != nil && ledger.lastSyncAt == nil }

    // MARK: - Account and switch

    /// The account signed in on the Words tab changed (nil: signed out). Signing out keeps everything on this iPhone.
    func setAccount(_ account: Account?) async {
        guard account != self.account else { return }
        debounce?.cancel()
        retry?.cancel()
        self.account = account
        ledger = account.map(loadLedger) ?? CloudLedger()
        lastSync = ledger.lastSyncAt
        pendingCount = ledger.pendingCount
        failures = 0
        phase = account != nil && ledger.isEnabled ? .idle : .off
        if account != nil && ledger.isEnabled {
            await sync()
        }
    }

    /// Settings → Cloud Sync. Turning it on uploads what this iPhone has and downloads what the account has.
    func setEnabled(_ enabled: Bool) async {
        guard let account, enabled != ledger.isEnabled else { return }
        ledger.isEnabled = enabled
        saveLedger(for: account)
        if enabled {
            phase = .idle
            await sync()
        } else {
            debounce?.cancel()
            retry?.cancel()
            phase = .off
        }
    }

    // MARK: - When to sync

    /// Something was edited: sync in a few seconds (edits in a row make one sync).
    func localChanged() {
        guard account != nil, ledger.isEnabled else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.debounceSeconds))
            guard !Task.isCancelled else { return }
            await self?.sync(onlyIfEdited: true)
        }
    }

    /// The app opened or came back, or Sync Now.
    func syncNow() async {
        debounce?.cancel()
        await sync()
    }

    // MARK: - Sync

    /// - Parameter onlyIfEdited: skip the server when nothing changed here (after an edit that turned out to be none,
    ///   e.g. the store changing because a sync wrote downloaded rows).
    func sync(onlyIfEdited: Bool = false) async {
        guard let account, ledger.isEnabled, phase != .syncing else { return }
        noteLocalChanges(account: account)
        pendingCount = ledger.pendingCount
        if onlyIfEdited && ledger.pendingCount == 0 { return }
        phase = .syncing
        retry?.cancel()
        do {
            try await pullAll(account: account)
            try await pushAll(account: account)
            ledger.lastSyncAt = now()
            lastSync = ledger.lastSyncAt
            failures = 0
            phase = .idle
            scheduleBackgroundRefresh()
        } catch {
            Self.logger.error("Sync failed: \(error.localizedDescription)")
            failures += 1
            phase = .failed(Self.message(for: error))
            scheduleRetry()
        }
        if self.account == account { saveLedger(for: account) }
        pendingCount = ledger.pendingCount
    }

    private func scheduleRetry() {
        let delay = min(30 * pow(2, Double(failures - 1)), 600)
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    static func message(for error: any Error) -> String {
        if let urlError = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost, .dataNotAllowed]
            .contains(urlError.code) {
            return String(localized: "Offline. Changes are saved on this iPhone and will upload later.")
        }
        let text = String(describing: error)
        if text.contains("PGRST205") || text.contains("Could not find the table") {
            return String(localized: "The server isn't set up for sync yet.")
        }
        if text.contains("CT001") || text.contains("changed since") {
            return String(localized: "It was changed again since, so it can't be undone.")
        }
        if text.contains("CT002") || text.contains("already undone") {
            return String(localized: "Already undone.")
        }
        if text.contains("JWT") || text.contains("401") {
            return String(localized: "Your sign-in has expired. Sign in again on the Words tab.")
        }
        return error.localizedDescription
    }

    // MARK: - Background refresh (0.8.1)

    /// Asks iOS to wake the app in a while to sync (a background app refresh: iOS picks the time, from what it learns
    /// of how the app is used; it may be hours, and never while Background App Refresh is off).
    func scheduleBackgroundRefresh() {
        guard account != nil, ledger.isEnabled, !UITestLaunch.isActive else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = now().addingTimeInterval(Self.refreshInterval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            Self.logger.info("No background refresh: \(error.localizedDescription)")
        }
    }

    /// The background refresh: restore the account if the app was launched for it, sync, then schedule the
    /// notifications of what arrived (class reminders and to-dos; Live Activities need the app in front).
    func backgroundRefresh(vocab: VocabApp) async {
        if account == nil, let restored = await vocab.backend.restoreAccount() {
            await setAccount(restored) // syncs, if sync is on for it
        } else {
            await sync()
        }
        scheduleBackgroundRefresh()
        let timetable = Persistence.timetable(settings: settings(), courses: courseRecords())
        let defaults = UserDefaults.standard
        let lead = defaults.object(forKey: ReminderSettings.leadMinutesKey) as? Int ?? ReminderSettings.defaultLeadMinutes
        await ClassReminders.sync(timetable: timetable, enabled: defaults.bool(forKey: ReminderSettings.enabledKey), leadMinutes: lead)
        await TodoReminders.sync(timetable: timetable, todos: planner.todos)
    }

    // MARK: - Local rows

    private var timetableContext: ModelContext { timetable.mainContext }
    private var plannerContext: ModelContext { planner.container.mainContext }

    private func settings() -> SettingsRecord { Persistence.settings(in: timetableContext) }

    private func localTerms(account: Account) -> [CloudTerm] {
        [CloudTerm(id: account.id, semester: settings().semester)]
    }

    private func localPeriods() -> [CloudPeriod] { CloudPeriod.rows(settings().periods) }

    private func courseRecords() -> [CourseRecord] { (try? timetableContext.fetch(FetchDescriptor<CourseRecord>())) ?? [] }
    private func examRecords() -> [ExamRecord] { (try? timetableContext.fetch(FetchDescriptor<ExamRecord>())) ?? [] }
    private func todoRecords() -> [TodoRecord] { (try? plannerContext.fetch(FetchDescriptor<TodoRecord>())) ?? [] }
    private func focusRecords() -> [FocusSessionRecord] { (try? plannerContext.fetch(FetchDescriptor<FocusSessionRecord>())) ?? [] }

    private func localCourses() -> [CloudCourse] { courseRecords().map { CloudCourse($0.course, highlighted: $0.isHighlighted) } }
    private func localExams() -> [CloudExam] { examRecords().map { CloudExam($0.exam) } }
    private func localTodos() -> [CloudTodo] {
        todoRecords().map {
            CloudTodo($0.todo, notes: $0.notes, completedAt: $0.doneAt ?? $0.createdAt, highlighted: $0.isHighlighted,
                      source: TodoSource(rawValue: $0.source) ?? .app)
        }
    }
    private func localFocus() -> [CloudFocus] {
        focusRecords().map {
            CloudFocus(id: $0.id, goal: $0.goal, startedAt: $0.startedAt, endedAt: $0.endedAt, focusSeconds: $0.focusedSeconds,
                       plannedSeconds: $0.plannedSeconds, finished: $0.finished)
        }
    }

    private func noteLocalChanges(account: Account) {
        let stamp = ledger.editStamp(now: now())
        ledger.noteLocal(.terms, fingerprints: CloudLedger.fingerprints(localTerms(account: account)), at: stamp)
        ledger.noteLocal(.periodTimes, fingerprints: CloudLedger.fingerprints(localPeriods()), at: stamp)
        ledger.noteLocal(.courses, fingerprints: CloudLedger.fingerprints(localCourses()), at: stamp)
        ledger.noteLocal(.exams, fingerprints: CloudLedger.fingerprints(localExams()), at: stamp)
        ledger.noteLocal(.todos, fingerprints: CloudLedger.fingerprints(localTodos()), at: stamp)
        ledger.noteLocal(.focusSessions, fingerprints: CloudLedger.fingerprints(localFocus()), at: stamp)
    }

    // MARK: - Download

    private func pullAll(account: Account) async throws {
        // To-dos first: what the agent added should arrive even if the rest of the sync fails (0.8.1).
        var plannerWrote = try await pull(CloudTodo.self) { row in self.apply(row) }
        if plannerContext.hasChanges { try plannerContext.save() }
        if plannerWrote { planner.syncDidWrite() }

        _ = try await pull(CloudTerm.self) { row in
            // The app keeps one term: take the account's (deleting the term isn't something the app does).
            guard row.content.id == account.id, !row.isDeleted, let semester = row.content.semester else { return }
            self.settings().semester = semester
        }
        var periods: [Int: ClassPeriod?] = [:]
        _ = try await pull(CloudPeriod.self) { row in
            if row.isDeleted {
                periods[row.content.periodIndex] = .some(nil)
            } else if let period = row.content.period {
                periods[row.content.periodIndex] = .some(period)
            }
        }
        if !periods.isEmpty { applyPeriods(periods) }
        _ = try await pull(CloudCourse.self) { row in self.apply(row) }
        _ = try await pull(CloudExam.self) { row in self.apply(row) }
        try saveTimetable()

        plannerWrote = try await pull(CloudFocus.self) { row in self.apply(row) }
        if plannerContext.hasChanges { try plannerContext.save() }
        if plannerWrote { planner.syncDidWrite() }
    }

    /// Downloads what changed in `type`'s table since the last sync and writes the rows this device should take.
    /// Returns whether it wrote any.
    private func pull<Content: CloudContent>(_ type: Content.Type, apply: (CloudRow<Content>) -> Void) async throws -> Bool {
        let start = ledger.pullStart(Content.table)
        var offset = 0
        var written = false
        var stamps: [Date] = []
        while true {
            let page = try await cloud.pull(Content.self, after: start, from: offset, to: offset + Self.pageSize - 1)
            for row in page {
                let fingerprint = row.isDeleted ? nil : CloudLedger.fingerprint(row.content)
                if ledger.decide(Content.table, key: row.content.key, editedAt: row.editedAt, fingerprint: fingerprint) == .takeRemote {
                    apply(row)
                    ledger.tookRemote(Content.table, key: row.content.key, fingerprint: fingerprint)
                    written = true
                }
                if let updatedAt = row.updatedAt { stamps.append(updatedAt) }
            }
            offset += page.count
            if page.count < Self.pageSize { break }
        }
        ledger.advanceCursor(Content.table, past: stamps)
        return written
    }

    /// Changed periods (nil: deleted) merged into the bell schedule; deleted ones come off the end.
    private func applyPeriods(_ changes: [Int: ClassPeriod?]) {
        var periods = settings().periods.periods
        for (index, period) in changes.sorted(by: { $0.key < $1.key }) {
            guard let period, index >= 1 else { continue }
            while periods.count < index - 1 { periods.append(periods.last ?? period) }
            if index - 1 < periods.count { periods[index - 1] = period } else { periods.append(period) }
        }
        for index in changes.filter({ $0.value == nil }).keys.sorted(by: >) where index >= 1 && index - 1 < periods.count {
            periods.remove(at: index - 1)
        }
        if !periods.isEmpty { settings().periods = PeriodSchedule(periods: periods) }
    }

    private func apply(_ row: CloudRow<CloudCourse>) {
        let id = row.content.id
        let existing = try? timetableContext.fetch(FetchDescriptor<CourseRecord>(predicate: #Predicate { $0.id == id })).first
        if row.isDeleted {
            if let existing { timetableContext.delete(existing) }
        } else if let existing {
            existing.update(from: row.content.course)
            existing.isHighlighted = row.content.isHighlighted
        } else {
            let record = CourseRecord(row.content.course)
            record.isHighlighted = row.content.isHighlighted
            timetableContext.insert(record)
        }
    }

    private func apply(_ row: CloudRow<CloudExam>) {
        let id = row.content.id
        let existing = try? timetableContext.fetch(FetchDescriptor<ExamRecord>(predicate: #Predicate { $0.id == id })).first
        if row.isDeleted {
            if let existing { timetableContext.delete(existing) }
        } else if let exam = row.content.exam {
            if let existing { existing.update(from: exam) } else { timetableContext.insert(ExamRecord(exam)) }
        }
    }

    private func apply(_ row: CloudRow<CloudTodo>) {
        let id = row.content.id
        let existing = try? plannerContext.fetch(FetchDescriptor<TodoRecord>(predicate: #Predicate { $0.id == id })).first
        if row.isDeleted {
            if let existing { plannerContext.delete(existing) }
            return
        }
        guard let todo = row.content.todo else { return }
        let record: TodoRecord
        if let existing {
            existing.update(from: todo)
            record = existing
        } else {
            record = TodoRecord(todo, createdAt: row.editedAt)
            plannerContext.insert(record)
        }
        record.doneAt = row.content.completedAt
        record.isHighlighted = row.content.isHighlighted
        record.notes = row.content.notes
        record.source = row.content.todoSource.rawValue
    }

    private func apply(_ row: CloudRow<CloudFocus>) {
        let id = row.content.id
        let existing = try? plannerContext.fetch(FetchDescriptor<FocusSessionRecord>(predicate: #Predicate { $0.id == id })).first
        if row.isDeleted {
            if let existing { plannerContext.delete(existing) }
            return
        }
        let focus = row.content
        if let existing {
            existing.goal = focus.goal
            existing.startedAt = focus.startedAt
            existing.endedAt = focus.endedAt
            existing.focusedSeconds = focus.focusSeconds
            existing.plannedSeconds = focus.plannedSeconds
            existing.finished = focus.finished
        } else {
            plannerContext.insert(FocusSessionRecord(id: focus.id, goal: focus.goal, startedAt: focus.startedAt, endedAt: focus.endedAt,
                                                     focusedSeconds: focus.focusSeconds, plannedSeconds: focus.plannedSeconds,
                                                     finished: focus.finished))
        }
    }

    private func saveTimetable() throws {
        if timetableContext.hasChanges { try timetableContext.save() }
    }

    // MARK: - Upload

    private func pushAll(account: Account) async throws {
        // Edits made while downloading are found too.
        noteLocalChanges(account: account)
        try await push(localTerms(account: account))
        try await push(localPeriods())
        try await push(localCourses())
        try await push(localExams())
        try await push(localTodos())
        try await push(localFocus())
    }

    /// Uploads the waiting edits of `Content`'s table: changed rows as upserts, deletions as soft deletes.
    private func push<Content: CloudContent>(_ local: [Content]) async throws {
        let table = Content.table
        let edits = ledger.pendingEdits(table)
        guard !edits.isEmpty else { return }
        let contents = Dictionary(local.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let upserts = edits.filter { !$0.edit.isDeletion }.compactMap { item in
            contents[item.key].map { (item: item, row: CloudRow($0, editedAt: item.edit.editedAt)) }
        }
        for start in stride(from: 0, to: upserts.count, by: Self.batchSize) {
            let batch = upserts[start..<min(start + Self.batchSize, upserts.count)]
            try await cloud.push(batch.map { $0.row })
            for entry in batch { ledger.uploaded(table, key: entry.item.key, edit: entry.item.edit) }
        }
        // Deletions found together share their time: one request each time.
        let deletions = Dictionary(grouping: edits.filter { $0.edit.isDeletion }, by: { $0.edit.editedAt })
        for (date, items) in deletions.sorted(by: { $0.key < $1.key }) {
            try await cloud.markDeleted(table, keys: items.map(\.key), at: date)
            for item in items { ledger.uploaded(table, key: item.key, edit: item.edit) }
        }
    }

    // MARK: - Ledger file

    private func ledgerURL(for account: Account) -> URL {
        folder.appending(path: "\(account.id.uuidString).json")
    }

    private func loadLedger(for account: Account) -> CloudLedger {
        guard let data = try? Data(contentsOf: ledgerURL(for: account)),
              let ledger = try? JSONDecoder().decode(CloudLedger.self, from: data) else { return CloudLedger() }
        return ledger
    }

    private func saveLedger(for account: Account) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(ledger).write(to: ledgerURL(for: account), options: .atomic)
        } catch {
            Self.logger.error("Saving the sync ledger failed: \(error.localizedDescription)")
        }
    }
}
