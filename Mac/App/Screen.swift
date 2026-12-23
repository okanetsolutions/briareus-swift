// What the detail pane can show (Screen); ScreenView.swift draws each and the Navigator (Navigation.swift) keeps a stack
// of them.
import SwiftUI

/// The web apps the sidebar strip opens in the detail pane.
enum WebApp: String, Hashable, CaseIterable { case whatsapp }

/// What the detail pane shows. Each case's `id` names what it shows, so a repeated choice is not reopened.
enum Screen: Hashable, Identifiable {
    case placeholder
    /// The Windows client's opening view: Welcome back, and the composer that starts a session on a project.
    case newSession(repo: String?)
    /// A conversation; `session` is the record the sidebar had, shown until the server answers.
    case conversation(id: String, session: JSON?)
    /// A project's board: pull requests, issues, SSH sessions and SFTP sessions as tabs.
    case board(repo: String)
    /// A pull request; `stack` is its StackPosition JSON and `summary` its board row, either nil when unknown.
    case pull(repo: String, number: Int, stack: JSON?, summary: JSON?)
    /// The changed files on their own, for the conversation's menu.
    case pullFiles(repo: String, number: Int)
    /// An issue, with its board row.
    case issue(repo: String, issue: JSON)
    /// What every project spent over a window.
    case usage
    /// The conversations waiting for you, with their questions to answer, and those working now.
    case status
    /// The security pass of every open pull request, opened from Status.
    case security
    case webApp(WebApp)
    /// The settings page's forms: `row` is the server's record (nil with `defaults` for a new one).
    case projectSettings(row: JSON?, defaults: JSON?)
    case providerSettings(row: JSON?, defaults: JSON?)
    case sshServerSettings(row: JSON?, defaults: JSON?)
    /// A GitHub account the server reads and writes GitHub with for its projects; nil for a new one (the list has no defaults).
    case githubAccountSettings(row: JSON?)
    case forgeAccountSettings(row: JSON?, defaults: JSON?)
    case slackWorkspaceSettings(row: JSON?, defaults: JSON?)
    case mcpServerSettings(row: JSON?, defaults: JSON?)
    case envoyerAccountSettings(row: JSON?, defaults: JSON?)
    /// A mailbox the server keeps synced, or (nil) adding one.
    case mailSettings(id: Int?)
    /// The server's maintenance and workspaces, and its prompt templates.
    case serverSettings
    case templatesSettings
    /// A session's ⚡ Webhook, pushed over its conversation; `session` is the conversation's record.
    case webhook(session: JSON)
    /// A session's ✉ Mail wake rules, pushed over its conversation as the webhook is.
    case mailWake(session: JSON)
    /// A session's side question, alarms, published files and linked pull request, pushed over its conversation.
    case sessionTools(session: JSON)
    /// The Server dashboard: the machine, the Briareus process and its disks.
    case serverStats
    /// CI/CD history across the token's projects: totals, a daily chart, repositories, failing checks and recent runs.
    case ciStats
    case sshMonitoring(serverID: Double?)
    case personalConnection(PersonalConnectionKind)
    case sharing
    /// The user's own Home Assistant: its devices, the actions it offers and the events its automations listen for.
    case smartHome
    /// Every registered SSH server in a folder per project, and the open SSH sessions.
    case sshServers

    var id: String {
        switch self {
        case .placeholder: return "placeholder"
        case .newSession(let repo): return "new:\(repo ?? "")"
        case .conversation(let id, _): return "conversation:\(id)"
        case .board(let repo): return "pulls:\(repo)"
        case .pull(let repo, let n, _, _): return "pull:\(repo)#\(n)"
        case .pullFiles(let repo, let n): return "files:\(repo)#\(n)"
        case .issue(let repo, let issue): return "issue:\(repo)#\(issue["number"].int ?? 0)"
        case .usage: return "usage"
        case .status: return "status"
        case .security: return "security"
        case .webApp(let app): return app.rawValue
        case .projectSettings(let row, _): return "project-settings:\(row?["id"].int.map(String.init) ?? "new")"
        case .providerSettings(let row, _): return "provider-settings:\(row?["id"].int.map(String.init) ?? "new")"
        case .sshServerSettings(let row, _): return "ssh-server:\(row?["id"].int.map(String.init) ?? "new")"
        case .githubAccountSettings(let row): return "github-account:\(row?["id"].int.map(String.init) ?? "new")"
        case .forgeAccountSettings(let row, _): return "forge-account:\(row?["id"].int.map(String.init) ?? "new")"
        case .slackWorkspaceSettings(let row, _): return "slack-workspace:\(row?["id"].int.map(String.init) ?? "new")"
        case .mcpServerSettings(let row, _): return "mcp-server:\(row?["id"].int.map(String.init) ?? "new")"
        case .envoyerAccountSettings(let row, _): return "envoyer-account:\(row?["id"].int.map(String.init) ?? "new")"
        case .mailSettings(let id): return id.map { "mail-settings:\($0)" } ?? "mail-settings"
        case .serverSettings: return "settings-server"
        case .templatesSettings: return "settings-templates"
        case .webhook(let session): return "webhook:\(session["id"].string ?? "")"
        case .mailWake(let session): return "mail-wake:\(session["id"].string ?? "")"
        case .sessionTools(let session): return "session-tools:\(session["id"].string ?? "")"
        case .serverStats: return "server-stats"
        case .ciStats: return "ci-stats"
        case .sshMonitoring(let id): return "ssh-monitoring:\(id.map { String($0) } ?? "all")"
        case .personalConnection(let kind): return "personal:\(kind.rawValue)"
        case .sharing: return "sharing"
        case .smartHome: return "smart-home"
        case .sshServers: return "ssh-servers"
        }
    }
    /// The project the screen belongs to, for those that show one project's work; nil for the rest.
    var repo: String? {
        switch self {
        case .newSession(let repo): return repo
        case .conversation(_, let session): return session.flatMap { Session(raw: $0).repo }
        case .board(let repo), .pull(let repo, _, _, _), .pullFiles(let repo, _), .issue(let repo, _): return repo
        case .webhook(let session), .mailWake(let session), .sessionTools(let session): return Session(raw: session).repo
        default: return nil
        }
    }
    static func == (a: Screen, b: Screen) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}
