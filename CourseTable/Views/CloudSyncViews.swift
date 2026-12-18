import SwiftUI
import UIKit
import CourseKit

/// Settings → Cloud Sync (0.8.0): sync the timetable, exams, to-dos and focus history with the Words account, and
/// give the user's agent (Muse) access (docs/agent-api.md).
struct CloudSyncSection: View {
    @Environment(PlannerSync.self) private var sync

    var body: some View {
        Section {
            if let account = sync.account {
                Toggle(isOn: Binding(get: { sync.isEnabled }, set: { on in Task { await sync.setEnabled(on) } })) {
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
    }
}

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
            if sync.pendingCount > 0 {
                Text("\(sync.pendingCount) changes to upload")
            } else if let lastSync = sync.lastSync {
                Text(lastSync, format: .relative(presentation: .named))
                    .accessibilityIdentifier("syncUpToDate")
            } else {
                Text("Not synced yet")
            }
        }
    }
}

/// Settings → Cloud Sync → AI Agent Access: tokens the user's agent calls agent-read (and agent-todo) with.
struct AgentAccessView: View {
    @Environment(PlannerSync.self) private var sync
    @State private var tokens: [AgentToken] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var creating = false
    @State private var revoking: AgentToken?

    private var active: [AgentToken] { tokens.filter { !$0.isRevoked } }
    private var revoked: [AgentToken] { tokens.filter(\.isRevoked) }

    var body: some View {
        Form {
            Section {
                Text("Your agent (such as Muse) can read your timetable, exams, to-dos and focus time to plan reminders around your classes. Give it a token below; you can revoke it at any time.")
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
                    TokenRow(token: token)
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
                    Text("Swipe a token to revoke it. A revoked token stops working at once.")
                }
            }

            if !revoked.isEmpty {
                Section("Revoked") {
                    ForEach(revoked) { token in
                        TokenRow(token: token)
                    }
                }
            }

            Section {
                AddressRow(title: "Read", url: AgentAPI.read)
                AddressRow(title: "Add to-dos", url: AgentAPI.todo)
                Link(destination: URL(string: "https://github.com/Hilbert0619/CourseTable/blob/main/docs/agent-api.md")!) {
                    Label("API Guide for Agents", systemImage: "book")
                }
            } header: {
                Text("For your agent")
            } footer: {
                Text("Send the token as \"Authorization: Bearer ctk_…\". Views: today, week, now (in class? next free time) and focus.")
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
            Text("Your agent can no longer read your data with it.")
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
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(verbatim: token.name)
                    .font(.headline)
                if token.canAddTodos {
                    Text("Can add to-dos")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.15), in: Capsule())
                        .foregroundStyle(.purple)
                }
            }
            Text(verbatim: "\(token.prefix)…")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Group {
                if let revokedAt = token.revokedAt {
                    Text("Revoked \(revokedAt.formatted(.relative(presentation: .named)))")
                } else if let lastUsedAt = token.lastUsedAt {
                    Text("Last used \(lastUsedAt.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Not used yet")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .opacity(token.isRevoked ? 0.6 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("agentToken-\(token.name)")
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

/// Makes a token: its name and whether the agent may add to-dos, then the token itself, shown this once.
struct NewAgentTokenView: View {
    @Environment(PlannerSync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Muse"
    @State private var canAddTodos = false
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
                    Section {
                        Toggle("Can add to-dos", isOn: $canAddTodos)
                            .accessibilityIdentifier("agentCanAddTodos")
                    } footer: {
                        Text("Your agent can then add to-dos, such as a reminder to hand in homework; they show here marked \"From Muse\". It can never change or delete anything.")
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
                                                            canAddTodos: canAddTodos)
            problem = nil
        } catch {
            problem = PlannerSync.message(for: error)
        }
        working = false
    }

    /// What to paste into the agent's settings: the token, the addresses and an example request.
    private func setupText(for token: NewAgentToken) -> String {
        var lines = [
            "CourseTable agent access",
            "Token: \(token.token)",
            "Read: GET \(AgentAPI.read.absoluteString)?view=today|week|now|focus",
            "Header: Authorization: Bearer \(token.token)",
        ]
        if token.scopes.contains(AgentToken.todoWriteScope) {
            lines.append("Add a to-do: POST \(AgentAPI.todo.absoluteString) {\"title\": \"…\", \"due_date\": \"YYYY-MM-DD\", \"due_time\": \"HH:MM\"}")
        }
        lines.append("Guide: https://github.com/Hilbert0619/CourseTable/blob/main/docs/agent-api.md")
        lines.append("Example: curl -H \"Authorization: Bearer \(token.token)\" \"\(AgentAPI.read.absoluteString)?view=now\"")
        return lines.joined(separator: "\n")
    }
}
