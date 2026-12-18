import Foundation
import CourseKit

/// The sync server in memory, for app tests, UI tests and previews: the same rules as the Supabase tables (upsert by
/// key, the newest edit wins, soft deletes, a server clock for `updated_at`) and agent tokens. Nothing leaves the device.
actor DemoPlannerCloud: PlannerCloud {
    private struct Stored {
        var object: [String: Any]
        var editedAt: Date
        var updatedAt: Date
    }

    /// A change "the agent" made (`agentEdit`), with what it replaced, for undo.
    private struct Change {
        var entry: AgentActivity
        var table: String
        var key: String
        var before: Stored?
        var editedAt: Date
    }

    private var tables: [String: [String: Stored]] = [:]
    private var tokens: [AgentToken] = []
    private var changes: [Change] = []
    /// The server's clock: moves forward with every write.
    private var clock: Date
    /// Fails every call with this error, to test going offline.
    private var failure: URLError.Code?

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// - Parameter agentToken: start as after setting up the agent: a token "Muse" that adds to-dos and edits the
    ///   timetable and exams, an old revoked one, and a few recent changes (UI tests).
    init(agentToken: Bool = false, now: Date = .now) {
        clock = now
        if agentToken {
            tokens = [
                AgentToken(id: UUID(), name: "Muse", prefix: "ctk_Mu5eDm",
                           scopes: ["read", "todo:write", "todo:edit", "timetable:write", "exam:write"],
                           createdAt: now.addingTimeInterval(-3 * 86_400), lastUsedAt: now.addingTimeInterval(-600), revokedAt: nil,
                           expiresAt: now.addingTimeInterval(27 * 86_400)),
            ]
            let chinese = Locale.current.language.languageCode?.identifier == "zh"
            let demo: [(AgentActivity.Op, AgentActivity.ItemType, String, TimeInterval)] = [
                (.create, .exam, chinese ? "高等数学" : "Calculus", -480),
                (.update, .course, chinese ? "大学英语" : "English", -900),
                (.complete, .todo, chinese ? "交实验报告" : "Hand in the lab report", -3_600),
                (.create, .todo, chinese ? "背 50 个单词" : "Review 50 words", -7_200),
            ]
            changes = demo.map { op, type, summary, offset in
                Change(entry: AgentActivity(id: UUID(), tokenName: "Muse", createdAt: now.addingTimeInterval(offset), op: op,
                                            itemType: type, summary: summary, undoneAt: nil),
                       table: "", key: "", before: nil, editedAt: now)
            }
        }
    }

    private func tick() -> Date {
        clock = max(clock.addingTimeInterval(0.001), .now)
        return clock
    }

    private func check() throws {
        if let failure { throw URLError(failure) }
    }

    func setFailure(_ code: URLError.Code?) { failure = code }

    // MARK: - Rows

    func pull<Content: CloudContent>(_ type: Content.Type, after: Date?, from: Int, to: Int) async throws -> [CloudRow<Content>] {
        try check()
        let rows = (tables[Content.table.rawValue] ?? [:]).values
            .filter { after == nil || $0.updatedAt > after! }
            .sorted { $0.updatedAt < $1.updatedAt }
        guard from < rows.count else { return [] }
        return try rows[from...min(to, rows.count - 1)].map { stored in
            var object = stored.object
            object["updated_at"] = ISO8601DateFormatter.string(from: stored.updatedAt, timeZone: .gmt,
                                                               formatOptions: [.withInternetDateTime])
            return try Self.decoder.decode(CloudRow<Content>.self, from: JSONSerialization.data(withJSONObject: object))
        }
    }

    func push<Content: CloudContent>(_ rows: [CloudRow<Content>]) async throws {
        try check()
        for row in rows {
            let key = row.content.key
            if let existing = tables[Content.table.rawValue]?[key], row.editedAt < existing.editedAt { continue }
            let object = try JSONSerialization.jsonObject(with: Self.encoder.encode(row)) as? [String: Any] ?? [:]
            tables[Content.table.rawValue, default: [:]][key] = Stored(object: object, editedAt: row.editedAt, updatedAt: tick())
        }
    }

    func markDeleted(_ table: CloudTable, keys: [String], at date: Date) async throws {
        try check()
        let stamp = ISO8601DateFormatter().string(from: date)
        for key in keys {
            guard var stored = tables[table.rawValue]?[key], date >= stored.editedAt else { continue }
            stored.object["deleted_at"] = stamp
            stored.object["edited_at"] = stamp
            stored.editedAt = date
            stored.updatedAt = tick()
            tables[table.rawValue]?[key] = stored
        }
    }

    /// The rows of `type`'s table as the server has them, deleted ones included (tests).
    func rows<Content: CloudContent>(_ type: Content.Type) async throws -> [CloudRow<Content>] {
        try await pull(type, after: nil, from: 0, to: Int.max - 1)
    }

    // MARK: - Agent tokens

    func agentTokens() async throws -> [AgentToken] {
        try check()
        return tokens.sorted { $0.createdAt > $1.createdAt }
    }

    func createAgentToken(name: String, scopes: Set<AgentScope>, expiresInDays: Int?) async throws -> NewAgentToken {
        try check()
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let token = "ctk_" + String((0..<43).map { _ in alphabet.randomElement()! })
        let names = ["read"] + scopes.map(\.rawValue).sorted()
        let id = UUID()
        let created = tick()
        let expiry = expiresInDays.map { created.addingTimeInterval(Double($0) * 86_400) }
        tokens.append(AgentToken(id: id, name: name, prefix: String(token.prefix(10)), scopes: names, createdAt: created,
                                 lastUsedAt: nil, revokedAt: nil, expiresAt: expiry))
        return NewAgentToken(id: id, token: token, prefix: String(token.prefix(10)), scopes: names, expiresAt: expiry)
    }

    func updateAgentToken(_ id: UUID, scopes: Set<AgentScope>) async throws {
        try check()
        guard let index = tokens.firstIndex(where: { $0.id == id && $0.revokedAt == nil }) else { throw URLError(.fileDoesNotExist) }
        tokens[index].scopes = ["read"] + scopes.map(\.rawValue).sorted()
    }

    func revokeAgentToken(_ id: UUID) async throws {
        try check()
        if let index = tokens.firstIndex(where: { $0.id == id }), tokens[index].revokedAt == nil {
            tokens[index].revokedAt = tick()
        }
    }

    // MARK: - The agent's changes

    func agentActivity(limit: Int) async throws -> [AgentActivity] {
        try check()
        return Array(changes.map(\.entry).sorted { $0.createdAt > $1.createdAt }.prefix(limit))
    }

    func undoAgentActivity(_ id: UUID) async throws {
        try check()
        guard let index = changes.firstIndex(where: { $0.entry.id == id }) else { throw URLError(.fileDoesNotExist) }
        let change = changes[index]
        if change.entry.isUndone { throw DemoCloudError.alreadyUndone }
        if !change.table.isEmpty {
            guard let current = tables[change.table]?[change.key], current.editedAt == change.editedAt else {
                throw DemoCloudError.changedSince
            }
            let now = tick()
            let stamp = ISO8601DateFormatter().string(from: now)
            var restored = change.before ?? current
            if change.before == nil { restored.object["deleted_at"] = stamp }
            restored.object["edited_at"] = stamp
            restored.editedAt = now
            restored.updatedAt = now
            tables[change.table]?[change.key] = restored
        }
        changes[index].entry.undoneAt = tick()
    }

    /// The agent writes a row (tests): the server's clock as its edit time, logged for undo like agent-write does.
    func agentEdit<Content: CloudContent>(_ content: Content, op: AgentActivity.Op, type: AgentActivity.ItemType,
                                          summary: String, deleted: Bool = false) async throws {
        let table = Content.table.rawValue
        let before = tables[table]?[content.key]
        let now = tick()
        try await push([CloudRow(content, editedAt: now, deletedAt: deleted ? now : nil)])
        changes.append(Change(entry: AgentActivity(id: UUID(), tokenName: "Muse", createdAt: now, op: op, itemType: type,
                                                   summary: summary, undoneAt: nil),
                              table: table, key: content.key, before: before, editedAt: now))
    }
}

/// The server's undo errors, in the words `PlannerSync.message(for:)` looks for.
enum DemoCloudError: Error, CustomStringConvertible {
    case changedSince
    case alreadyUndone

    var description: String {
        switch self {
        case .changedSince: return "CT001 changed since"
        case .alreadyUndone: return "CT002 already undone"
        }
    }
}
