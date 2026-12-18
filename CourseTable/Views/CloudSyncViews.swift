import SwiftUI
import UIKit
import CourseKit

/// Settings → Cloud Sync (0.8.0): sync the timetable, exams, to-dos and focus history with the Words account, and
/// give the user's agent (Muse) access (docs/agent-api.md). 0.8.1: what each token may change, and Recent Changes.
struct CloudSyncSection: View {
    @Environment(PlannerSync.self) private var sync
    @State private var confirmingFirstSync = false

    private var accountEmail: String { sync.account?.email ?? "" }

    var body: some View {
        Section {
            if let account = sync.account {
                Toggle(isOn: Binding(get: { sync.isEnabled }, set: { on in
                    if on && sync.isFirstSyncForAccount {
                        confirmingFirstSync = true
                    } else {
                        Task { await sync.setEnabled(on) }
                    }
                })) {
                    Label("Sync Timetable & To-Dos", systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityIdentifier("cloudSyncToggle")
                if sync.isEnabled {
                    LabeledContent("Status") {
                        SyncStatusText()
                    }
                    Button {
                        Task { await sync.syncNow() }
                    } label: {
                        Label("Sync Now", systemImage: "arrow.clockwise")
                    }
                    .disabled(sync.phase == .syncing)
                    .accessibilityIdentifier("syncNow")
                }
                NavigationLink {
                    AgentAccessView()
                } label: {
                    Label("AI Agent Access", systemImage: "key.horizontal")
                }
                .accessibilityIdentifier("agentAccessLink")
                Text(verbatim: account.email)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Label("Sign in on the Words tab to sync your timetable, to-dos and focus history.", systemImage: "person.crop.circle")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Cloud Sync")
        } footer: {
            Text("Your courses, term, period times, exams, to-dos and focus history are kept in your account and stay on this iPhone too: it works offline and uploads later. Signing out keeps everything here.")
        }
        .confirmationDialog(Text("Sync with \(accountEmail)?"), isPresented: $confirmingFirstSync, titleVisibility: .visible) {
            Button("Turn On Sync") { Task { await sync.setEnabled(true) } }
                .accessibilityIdentifier("confirmFirstSync")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything on this iPhone (courses, exams, to-dos, focus history) is added to this account, and what the account already has comes here. If you used another account on this iPhone, its timetable is added too.")
        }
    }
}

/// "Synced 2 min ago", with the edits still waiting for upload (0.8.1: both at once).
private struct SyncStatusText: View {
    @Environment(PlannerSync.self) private var sync

    var body: some View {
        switch sync.phase {
        case .syncing:
            Text("Syncing…")
        case .failed(let message):
            Text(verbatim: message)
                .foregroundStyle(.red)
                .multilineTextAlignment(.trailing)
        default:
            VStack(alignment: .trailing, spacing: 2) {
                if let lastSync = sync.lastSync {
                    Text("Synced \(lastSync.formatted(.relative(presentation: .named)))")
                        .accessibilityIdentifier("syncUpToDate")
                } else {
                    Text("Not synced yet")
                }
                if sync.pendingCount > 0 {
                    Text("\(sync.pendingCount) changes to upload")
                        .font(.caption)
                }
            }
        }
    }
}

/// Settings → Cloud Sync → AI Agent Access: the tokens the user's agent calls the API with, what each may change, and
/// what the agent changed (Recent Changes, with undo).
struct AgentAccessView: View {
    @Environment(PlannerSync.self) private var sync
    @State private var tokens: [AgentToken] = []
    @State private var changes: [AgentActivity] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var creating = false
    @State private var revoking: AgentToken?

    private var active: [AgentToken] { tokens.filter(\.isActive) }
    private var inactive: [AgentToken] { tokens.filter { !$0.isActive } }
    static let recentCount = 5

    var body: some View {
        Form {
            Section {
                Text("Your agent (such as Muse) can read your timetable, exams, to-dos and focus time to plan around your classes. Choose for each token what else it may change: every change is listed below, and you can undo it.")
                    .font(.callout)
                if !sync.isEnabled {
                    Label("Turn on Cloud Sync: your agent reads what is synced.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
            }

            Section {
                if loading && tokens.isEmpty {
                    ProgressView()
                } else if active.isEmpty {
                    Text("No tokens")
                        .foregroundStyle(.secondary)
                }
                ForEach(active) { token in
                    NavigationLink {
                        AgentTokenView(token: token, revoked: { Task { await load() } })
                    } label: {
                        TokenRow(token: token)
                    }
                    .swipeActions {
                        Button("Revoke", role: .destructive) { revoking = token }
                    }
                    .contextMenu {
                        Button("Revoke", systemImage: "xmark.circle", role: .destructive) { revoking = token }
                    }
                }
                Button {
                    creating = true
                } label: {
                    Label("New Token", systemImage: "plus")
                }
                .disabled(sync.account == nil || active.count >= 10)
                .accessibilityIdentifier("newAgentToken")
            } header: {
                Text("Tokens")
            } footer: {
                if let problem {
                    Text(verbatim: problem).foregroundStyle(.red)
                } else {
                    Text("Tap a token to change what it may do. Swipe to revoke it: a revoked token stops working at once.")
                }
            }

            Section {
                if changes.isEmpty {
                    Text("Nothing yet")
                        .foregroundStyle(.secondary)
                }
                ForEach(changes.prefix(Self.recentCount)) { change in
                    AgentChangeRow(change: change, undone: { Task { await load() } })
                }
                if changes.count > Self.recentCount {
                    NavigationLink {
                        AgentChangesView()
                    } label: {
                        Text("All Changes")
                    }
                    .accessibilityIdentifier("allAgentChanges")
                }
            } header: {
                Text("Recent Changes")
            } footer: {
                Text("What your agent added, edited, completed or deleted. Undo puts back what was there before, on all your devices.")
            }

            if !inactive.isEmpty {
                Section("Revoked or Expired") {
                    ForEach(inactive) { token in
                        TokenRow(token: token)
                    }
                }
            }

            Section {
                AddressRow(title: "Read", url: AgentAPI.read)
                AddressRow(title: "Make changes", url: AgentAPI.write)
                Link(destination: URL(string: "https://github.com/Hilbert0619/CourseTable/blob/main/docs/agent-api.md")!) {
                    Label("API Guide for Agents", systemImage: "book")
                }
                Link(destination: URL(string: "https://github.com/Hilbert0619/CourseTable/blob/main/docs/agent-api.zh-CN.md")!) {
                    Label("API Guide (Chinese)", systemImage: "book")
                }
            } header: {
                Text("For your agent")
            } footer: {
                Text("Send the token as \"Authorization: Bearer ctk_…\". Views: today, week, now, focus, exams and timetable.")
            }
        }
        .paperBackground()
        .navigationTitle("AI Agent Access")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating, onDismiss: { Task { await load() } }) {
            NewAgentTokenView()
        }
        .confirmationDialog(Text("Revoke this token?"), isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                            titleVisibility: .visible, presenting: revoking) { token in
            Button("Revoke \(token.name)", role: .destructive) {
                Task {
                    do {
                        try await sync.cloud.revokeAgentToken(token.id)
                        await load()
                    } catch {
                        problem = PlannerSync.message(for: error)
                    }
                }
            }
        } message: { _ in
            Text("Your agent can no longer read or change your data with it.")
        }
    }

    private func load() async {
        guard sync.account != nil else {
            loading = false
            return
        }
        loading = true
        do {
            tokens = try await sync.cloud.agentTokens()
            changes = try await sync.cloud.agentActivity(limit: Self.recentCount + 1)
            problem = nil
        } catch {
            problem = PlannerSync.message(for: error)
        }
        loading = false
    }
}

private struct TokenRow: View {
    let token: AgentToken

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: token.name)
                .font(.headline)
            PermissionChips(permissions: token.permissions)
            Text(verbatim: "\(token.prefix)…")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Group {
                if let revokedAt = token.revokedAt {
                    Text("Revoked \(revokedAt.formatted(.relative(presentation: .named)))")
                } else if let expiresAt = token.expiresAt, token.isExpired() {
                    Text("Expired \(expiresAt.formatted(.relative(presentation: .named)))")
                } else if let lastUsedAt = token.lastUsedAt {
                    Text("Last used \(lastUsedAt.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Not used yet")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if token.isActive, let expiresAt = token.expiresAt {
                Text("Expires \(expiresAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(token.isActive ? 1 : 0.6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("agentToken-\(token.name)")
    }
}

/// "Read only", or what the token may change, as small purple chips.
private struct PermissionChips: View {
    let permissions: [AgentScope]

    var body: some View {
        if permissions.isEmpty {
            chip(Text("Read only"), color: .secondary)
        } else {
            // Tokens with many permissions take two lines.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    ForEach(permissions) { chip(Text($0.badge), color: .purple) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(permissions.prefix(3)) { chip(Text($0.badge), color: .purple) }
                    }
                    HStack(spacing: 4) {
                        ForEach(permissions.dropFirst(3)) { chip(Text($0.badge), color: .purple) }
                    }
                }
            }
        }
    }

    private func chip(_ text: Text, color: Color) -> some View {
        text
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

/// One change the agent made: what, which item, which token and when, and Undo.
private struct AgentChangeRow: View {
    @Environment(PlannerSync.self) private var sync
    let change: AgentActivity
    let undone: () -> Void
    @State private var confirming = false
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: change.symbol)
                .font(.title3)
                .foregroundStyle(change.isUndone ? Color.secondary : Color.purple)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: change.title)
                    .font(.subheadline.weight(.semibold))
                    .strikethrough(change.isUndone)
                if !change.summary.isEmpty {
                    Text(verbatim: change.summary)
                        .font(.subheadline)
                        .lineLimit(2)
                }
                Text(verbatim: "\(change.tokenName) · \(change.createdAt.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let problem {
                    Text(verbatim: problem)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Spacer(minLength: 0)
            if change.isUndone {
                Text("Undone")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if working {
                ProgressView()
            } else {
                Button("Undo") { confirming = true }
                    .buttonStyle(.borderless)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("undoAgentChange")
            }
        }
        // No identifier on the row: it would replace the Undo button's own.
        .padding(.vertical, 2)
        .confirmationDialog(Text("Undo this change?"), isPresented: $confirming, titleVisibility: .visible) {
            Button("Undo \(change.title)") { Task { await undo() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What was there before comes back on all your devices.")
        }
    }

    private func undo() async {
        working = true
        do {
            // Take the agent's change first, so this iPhone's copy doesn't win over the undo.
            await sync.syncNow()
            try await sync.cloud.undoAgentActivity(change.id)
            await sync.syncNow()
            problem = nil
            undone()
        } catch {
            problem = PlannerSync.message(for: error)
        }
        working = false
    }
}

/// Every change the agent made in the last 90 days, newest first, by day.
struct AgentChangesView: View {
    @Environment(PlannerSync.self) private var sync
    @State private var changes: [AgentActivity] = []
    @State private var problem: String?

    var body: some View {
        List {
            if let problem {
                Text(verbatim: problem).foregroundStyle(.red)
            }
            ForEach(days, id: \.self) { day in
                Section {
                    ForEach(changes.filter { Calendar.current.startOfDay(for: $0.createdAt) == day }) { change in
                        AgentChangeRow(change: change, undone: { Task { await load() } })
                    }
                } header: {
                    Text(day.formatted(date: .complete, time: .omitted))
                }
            }
        }
        .paperBackground()
        .navigationTitle("Recent Changes")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private var days: [Date] {
        Array(Set(changes.map { Calendar.current.startOfDay(for: $0.createdAt) })).sorted(by: >)
    }

    private func load() async {
        do {
            changes = try await sync.cloud.agentActivity(limit: 300)
            problem = nil
        } catch {
            problem = PlannerSync.message(for: error)
        }
    }
}

/// A token: what it may change (saved as soon as a switch moves), when it expires, and Revoke.
struct AgentTokenView: View {
    @Environment(PlannerSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    let token: AgentToken
    let revoked: () -> Void
    @State private var permissions: Set<AgentScope>
    @State private var problem: String?
    @State private var confirmingRevoke = false

    init(token: AgentToken, revoked: @escaping () -> Void) {
        self.token = token
        self.revoked = revoked
        _permissions = State(initialValue: Set(token.permissions))
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Token") {
                    Text(verbatim: "\(token.prefix)…").font(.callout.monospaced())
                }
                LabeledContent("Created") {
                    Text(token.createdAt.formatted(date: .abbreviated, time: .shortened))
                }
                LabeledContent("Last used") {
                    if let lastUsedAt = token.lastUsedAt {
                        Text(lastUsedAt.formatted(.relative(presentation: .named)))
                    } else {
                        Text("Not used yet")
                    }
                }
                LabeledContent("Expires") {
                    if let expiresAt = token.expiresAt {
                        Text(expiresAt.formatted(date: .abbreviated, time: .omitted))
                    } else {
                        Text("Never")
                    }
                }
            }

            PermissionsSection(permissions: Binding(get: { permissions }, set: { save($0) }))

            if let problem {
                Section {
                    Text(verbatim: problem).foregroundStyle(.red)
                }
            }

            Section {
                Button("Revoke Token", role: .destructive) { confirmingRevoke = true }
                    .accessibilityIdentifier("revokeAgentToken")
            }
        }
        .paperBackground()
        .navigationTitle(Text(verbatim: token.name))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(Text("Revoke this token?"), isPresented: $confirmingRevoke, titleVisibility: .visible) {
            Button("Revoke \(token.name)", role: .destructive) {
                Task {
                    do {
                        try await sync.cloud.revokeAgentToken(token.id)
                        revoked()
                        dismiss()
                    } catch {
                        problem = PlannerSync.message(for: error)
                    }
                }
            }
        } message: {
            Text("Your agent can no longer read or change your data with it.")
        }
    }

    private func save(_ new: Set<AgentScope>) {
        let old = permissions
        permissions = new
        Task {
            do {
                try await sync.cloud.updateAgentToken(token.id, scopes: new)
                problem = nil
            } catch {
                permissions = old
                problem = PlannerSync.message(for: error)
            }
        }
    }
}

/// The switches for what a token may change (new token and token screen).
private struct PermissionsSection: View {
    @Binding var permissions: Set<AgentScope>

    var body: some View {
        Section {
            Label("Read timetable, exams, to-dos and focus time", systemImage: "eye")
                .foregroundStyle(.secondary)
            ForEach(AgentScope.allCases) { scope in
                Toggle(isOn: Binding(get: { permissions.contains(scope) }, set: { on in
                    if on { permissions.insert(scope) } else { permissions.remove(scope) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label { Text(scope.title) } icon: { Image(systemName: scope.symbol) }
                        Text(scope.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("agentPermission-\(scope.rawValue)")
            }
        } header: {
            Text("Allowed")
        } footer: {
            Text("Changes show up after the next sync. Deleting is off unless you turn it on; every change can be undone in Recent Changes.")
        }
    }
}

private struct AddressRow: View {
    let title: LocalizedStringKey
    let url: URL
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = url.absoluteString
            copied = true
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                    Spacer()
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: url.absoluteString)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .tint(.primary)
    }
}

/// How long a new token works.
private enum TokenLifetime: Int, CaseIterable, Identifiable {
    case never = 0
    case week = 7
    case month = 30
    case quarter = 90
    case year = 365

    var id: Int { rawValue }
    var days: Int? { self == .never ? nil : rawValue }

    var label: Text {
        switch self {
        case .never: Text("Never")
        case .week: Text("In 7 days")
        case .month: Text("In 30 days")
        case .quarter: Text("In 90 days")
        case .year: Text("In a year")
        }
    }
}

/// Makes a token: its name, what it may change and when it expires, then the token itself, shown this once.
struct NewAgentTokenView: View {
    @Environment(PlannerSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Muse"
    @State private var permissions: Set<AgentScope> = []
    @State private var lifetime = TokenLifetime.never
    @State private var created: NewAgentToken?
    @State private var working = false
    @State private var problem: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Form {
                if let created {
                    Section {
                        Text(verbatim: created.token)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                            .accessibilityIdentifier("newTokenValue")
                        Button {
                            UIPasteboard.general.string = created.token
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy Token", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .accessibilityIdentifier("copyToken")
                        Button {
                            UIPasteboard.general.string = setupText(for: created)
                            copied = true
                        } label: {
                            Label("Copy Setup for Your Agent", systemImage: "text.badge.plus")
                        }
                    } header: {
                        Text("Your new token")
                    } footer: {
                        Text("Copy it now and give it to your agent: you won't see it again. Treat it like a password.")
                    }
                } else {
                    Section {
                        TextField("Name", text: $name)
                            .accessibilityIdentifier("agentTokenName")
                    } footer: {
                        Text("Who will use it, e.g. Muse.")
                    }
                    PermissionsSection(permissions: $permissions)
                    Section {
                        Picker("Expires", selection: $lifetime) {
                            ForEach(TokenLifetime.allCases) { $0.label.tag($0) }
                        }
                        .accessibilityIdentifier("agentTokenExpiry")
                    }
                    if let problem {
                        Section {
                            Text(verbatim: problem).foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle(created == nil ? Text("New Token") : Text("Token Created"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if created == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create") { Task { await create() } }
                            .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("createAgentToken")
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("agentTokenDone")
                    }
                }
            }
            .interactiveDismissDisabled(created != nil && !copied)
        }
    }

    private func create() async {
        working = true
        do {
            created = try await sync.cloud.createAgentToken(name: String(name.trimmingCharacters(in: .whitespaces).prefix(60)),
                                                            scopes: permissions, expiresInDays: lifetime.days)
            problem = nil
        } catch {
            problem = PlannerSync.message(for: error)
        }
        working = false
    }

    /// What to paste into the agent's settings: the token, what it may do, the addresses and an example request.
    private func setupText(for token: NewAgentToken) -> String {
        let scopes = Set(token.scopes.compactMap(AgentScope.init(rawValue:)))
        var lines = [
            "CourseTable agent access",
            "Token: \(token.token)",
            "Header: Authorization: Bearer \(token.token)",
            "Read: GET \(AgentAPI.read.absoluteString)?view=today|week|now|focus|exams|timetable",
        ]
        if !scopes.isEmpty {
            lines.append("Allowed changes: \(AgentScope.allCases.filter(scopes.contains).map(\.rawValue).joined(separator: ", "))")
            lines.append("Change: POST \(AgentAPI.write.absoluteString) {\"op\": \"create|update|complete|reopen|delete|set\", \"type\": \"todo|course|exam|term|periods\", \"id\": \"…\", \"fields\": {…}}")
        }
        if let expiresAt = token.expiresAt {
            lines.append("Expires: \(expiresAt.formatted(.iso8601))")
        }
        lines.append("Guide: https://github.com/Hilbert0619/CourseTable/blob/main/docs/agent-api.md")
        lines.append("Example: curl -H \"Authorization: Bearer \(token.token)\" \"\(AgentAPI.read.absoluteString)?view=now\"")
        return lines.joined(separator: "\n")
    }
}
