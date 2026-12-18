import Foundation
import CourseKit

/// What a token lets the agent change, besides reading (0.8.1; `todo:write` since 0.8.0). The server's names
/// (`agent_tokens.scopes`, supabase/migrations/20261218100000_agent_write.sql).
enum AgentScope: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case todoWrite = "todo:write"
    case todoEdit = "todo:edit"
    case timetableWrite = "timetable:write"
    case examWrite = "exam:write"
    case delete

    var id: String { rawValue }

    /// The switch in the token's settings.
    var title: LocalizedStringResource {
        switch self {
        case .todoWrite: "Add to-dos"
        case .todoEdit: "Edit and complete to-dos"
        case .timetableWrite: "Add and edit courses"
        case .examWrite: "Add and edit exams"
        case .delete: "Delete to-dos, courses and exams"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .todoWrite: "Reminders such as handing in homework, marked From Muse."
        case .todoEdit: "Change times and notes, or tick off what you finished."
        case .timetableWrite: "Including the term dates and the period times."
        case .examWrite: "Dates, times, rooms and seats of your final exams."
        case .delete: "You can undo any change in Recent Changes."
        }
    }

    /// The short label on the token's row.
    var badge: LocalizedStringResource {
        switch self {
        case .todoWrite: "Adds to-dos"
        case .todoEdit: "Edits to-dos"
        case .timetableWrite: "Courses"
        case .examWrite: "Exams"
        case .delete: "Deletes"
        }
    }

    var symbol: String {
        switch self {
        case .todoWrite: "plus.circle"
        case .todoEdit: "checklist"
        case .timetableWrite: "calendar"
        case .examWrite: "graduationcap"
        case .delete: "trash"
        }
    }
}

/// A token for the user's agent (Settings → AI agent access), as listed: the token itself is never shown again.
struct AgentToken: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
    /// The token's first characters ("ctk_AbC123"), to tell tokens apart.
    var prefix: String
    var scopes: [String]
    var createdAt: Date
    var lastUsedAt: Date?
    var revokedAt: Date?
    /// 0.8.1: when it stops working; nil for never.
    var expiresAt: Date?

    var canAddTodos: Bool { scopes.contains(AgentToken.todoWriteScope) }
    var isRevoked: Bool { revokedAt != nil }
    func isExpired(at now: Date = .now) -> Bool { expiresAt.map { $0 <= now } ?? false }
    /// Neither revoked nor expired.
    var isActive: Bool { !isRevoked && !isExpired() }
    /// What it may change, in the order of `AgentScope.allCases`.
    var permissions: [AgentScope] { AgentScope.allCases.filter { scopes.contains($0.rawValue) } }

    static let todoWriteScope = AgentScope.todoWrite.rawValue

    enum CodingKeys: String, CodingKey {
        case id, name, prefix, scopes
        case createdAt = "created_at", lastUsedAt = "last_used_at", revokedAt = "revoked_at", expiresAt = "expires_at"
    }
}

/// One change the agent made (`agent_activity`), for Recent Changes; the owner can undo it.
struct AgentActivity: Codable, Hashable, Identifiable, Sendable {
    enum Op: String, Codable, Sendable {
        case create, update, delete, complete, reopen, set
    }

    enum ItemType: String, Codable, Sendable {
        case todo, course, exam, term, periods
    }

    var id: UUID
    var tokenName: String
    var createdAt: Date
    var op: Op
    var itemType: ItemType
    var summary: String
    var undoneAt: Date?

    var isUndone: Bool { undoneAt != nil }

    /// "Added a course", "Completed a to-do", "Changed the term", …
    var title: String {
        switch (op, itemType) {
        case (.create, .course): String(localized: "Added a course")
        case (.update, .course): String(localized: "Edited a course")
        case (.delete, .course): String(localized: "Deleted a course")
        case (.create, .exam): String(localized: "Added an exam")
        case (.update, .exam): String(localized: "Edited an exam")
        case (.delete, .exam): String(localized: "Deleted an exam")
        case (.create, .todo): String(localized: "Added a to-do")
        case (.update, .todo): String(localized: "Edited a to-do")
        case (.delete, .todo): String(localized: "Deleted a to-do")
        case (.complete, _): String(localized: "Completed a to-do")
        case (.reopen, _): String(localized: "Reopened a to-do")
        case (_, .term): String(localized: "Changed the term")
        default: String(localized: "Changed the period times")
        }
    }

    var symbol: String {
        switch op {
        case .create: "plus.circle.fill"
        case .update, .set: "pencil.circle.fill"
        case .delete: "trash.circle.fill"
        case .complete: "checkmark.circle.fill"
        case .reopen: "arrow.uturn.backward.circle.fill"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, op, summary
        case tokenName = "token_name", createdAt = "created_at", itemType = "item_type", undoneAt = "undone_at"
    }
}

/// A token just made: the only time the app sees the token itself.
struct NewAgentToken: Codable, Hashable, Sendable {
    var id: UUID
    var token: String
    var prefix: String
    var scopes: [String]
    var expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, token, prefix, scopes
        case expiresAt = "expires_at"
    }
}

/// The server side of timetable and planner sync and of the agent tokens (supabase/migrations/20261217100000_planner_sync.sql).
/// `SupabaseBackend` is the real one, with the Words account's session; `DemoPlannerCloud` keeps everything in memory for
/// tests and UI tests.
protocol PlannerCloud: AnyObject, Sendable {
    /// Rows of `type`'s table written after `after` (all if nil), oldest write first; rows `from...to` (0-based).
    func pull<Content: CloudContent>(_ type: Content.Type, after: Date?, from: Int, to: Int) async throws -> [CloudRow<Content>]
    /// Adds or replaces rows by key; the server drops an edit older than the one it has.
    func push<Content: CloudContent>(_ rows: [CloudRow<Content>]) async throws
    /// Marks rows deleted (soft delete), unless they were edited after `date`.
    func markDeleted(_ table: CloudTable, keys: [String], at date: Date) async throws

    func agentTokens() async throws -> [AgentToken]
    /// - Parameter expiresInDays: nil for a token that never expires.
    func createAgentToken(name: String, scopes: Set<AgentScope>, expiresInDays: Int?) async throws -> NewAgentToken
    func updateAgentToken(_ id: UUID, scopes: Set<AgentScope>) async throws
    func revokeAgentToken(_ id: UUID) async throws

    /// What the agent changed, newest first (0.8.1).
    func agentActivity(limit: Int) async throws -> [AgentActivity]
    /// Puts back what a change replaced; the result arrives with the next sync. Fails if the item changed since.
    func undoAgentActivity(_ id: UUID) async throws
}

/// Where the agent calls (docs/agent-api.md).
enum AgentAPI {
    static var base: URL { BackendConfig.url.appending(path: "functions/v1") }
    static var read: URL { base.appending(path: "agent-read") }
    static var todo: URL { base.appending(path: "agent-todo") }
    /// 0.8.1: every change the token is allowed (agent-write).
    static var write: URL { base.appending(path: "agent-write") }
}
