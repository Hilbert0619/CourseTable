import Foundation
import CourseKit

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

    var canAddTodos: Bool { scopes.contains(AgentToken.todoWriteScope) }
    var isRevoked: Bool { revokedAt != nil }

    static let todoWriteScope = "todo:write"

    enum CodingKeys: String, CodingKey {
        case id, name, prefix, scopes
        case createdAt = "created_at", lastUsedAt = "last_used_at", revokedAt = "revoked_at"
    }
}

/// A token just made: the only time the app sees the token itself.
struct NewAgentToken: Codable, Hashable, Sendable {
    var id: UUID
    var token: String
    var prefix: String
    var scopes: [String]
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
    func createAgentToken(name: String, canAddTodos: Bool) async throws -> NewAgentToken
    func revokeAgentToken(_ id: UUID) async throws
}

/// Where the agent calls (docs/agent-api.md).
enum AgentAPI {
    static var base: URL { BackendConfig.url.appending(path: "functions/v1") }
    static var read: URL { base.appending(path: "agent-read") }
    static var todo: URL { base.appending(path: "agent-todo") }
}
