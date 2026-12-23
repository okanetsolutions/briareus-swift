// The client API (/api/v1) over HTTPS: one token, no cookies, no cache, no redirects. Only a GET that got no answer
// because the link dropped is tried again (ConnectivityLogic.swift), and identical GETs at once share one request.
import Foundation

// MARK: - Errors

struct APIError: Error, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case invalidAddress, invalidToken, redirected, nonJSON, incompatibleVersion, oversizedRequest
        case http        // status and message set
        case network     // could not reach or finish talking to the server; message says why
        case cancelled   // the screen that asked went away
    }
    var kind: Kind
    var status = 0
    var message: String?
    /// Seconds to wait; nil without a Retry-After header.
    var retryAfter: Double?
    /// The refusal's machine-readable `code` when the server gave one (`review_round_limit`, say); nil otherwise.
    var code: String?
    /// For a `.network` failure, the system's reason (a `URLError.Code` raw value), which says whether trying again at
    /// once may help (`readRetryDelay`); nil otherwise.
    var networkCode: Int?

    init(_ kind: Kind, status: Int = 0, message: String? = nil, retryAfter: Double? = nil, code: String? = nil) {
        self.kind = kind; self.status = status; self.message = message; self.retryAfter = retryAfter; self.code = code
    }
    static func refused(_ message: String) -> APIError { APIError(.http, status: 403, message: message) }

    var unauthorized: Bool { kind == .http && status == 401 }
    /// A 4xx is a definite refusal, as is the core's missing GitHub token (a 503 sent before anything was tried);
    /// anything else may have gone through.
    var isRefusal: Bool { kind == .http && ((status >= 400 && status < 500) || missingGithubToken != nil) }
    /// A code review refused because the pull request has used the project's `reviewRoundLimit` rounds: nothing started,
    /// and sending it again with `continueReview` runs exactly one more (`BoardAction.arguments(continueReview:)`).
    var isReviewRoundLimit: Bool { kind == .http && status == 409 && code == "review_round_limit" }
    /// The core's 503 `no GitHub token for <repo>`: neither the project's GitHub account nor GITHUB_TOKEN is set, so
    /// waiting will not help until an admin assigns one. Only that status with exactly that message counts.
    var missingGithubToken: String? { kind == .http && status == 503 ? missingGithubTokenRepo(message) : nil }

    /// The server's own words where a screen shows them bare, except the missing GitHub token, which is explained.
    var serverMessage: String { missingGithubToken == nil ? message ?? description : description }

    /// What the user is told.
    var description: String {
        switch kind {
        case .invalidAddress: return "Enter an HTTPS server address, optionally ending in /api/v1, without credentials or query parameters."
        case .invalidToken: return "Paste the complete token the server printed when it was issued (npm run create-token)."
        case .redirected: return "The server redirected this request. Check the Cloudflare Access exception for /api/v1 and /api/v1/*."
        case .nonJSON: return "The server returned an unexpected response. Check that the client API is deployed and reachable through Cloudflare Access."
        case .incompatibleVersion: return "This server uses an unsupported client API version."
        case .oversizedRequest: return "This message exceeds the server’s 1 MiB request limit. Shorten it before sending."
        case .network: return message ?? "The server could not be reached."
        case .cancelled: return "Cancelled."
        case .http:
            if let repo = missingGithubToken { return missingGithubTokenText(repo) }
            if status == 401 { return "This token has expired or was revoked. Reconnect with a new token." }
            if status == 403 { return "Access denied: \(message ?? "")" }
            if status == 429 { return "The server is rate limiting requests. Updates will resume after a delay." }
            return "\(message ?? "Request failed") (HTTP \(status))"
        }
    }

    static func statusText(_ status: Int) -> String {
        switch status {
        case 400: return "bad request"; case 401: return "unauthorized"; case 403: return "forbidden"; case 404: return "not found"
        case 405: return "method not allowed"; case 408: return "request timeout"; case 409: return "conflict"; case 413: return "request too large"
        case 422: return "unprocessable entity"; case 429: return "too many requests"; case 500: return "internal server error"
        case 502: return "bad gateway"; case 503: return "service unavailable"; case 504: return "gateway timeout"
        default: return "request failed"
        }
    }
}

extension APIError: LocalizedError { var errorDescription: String? { description } }

// MARK: - Address

/// An HTTPS origin and the client API base beneath it.
struct ServerAddress: Equatable, Sendable {
    var baseURL: String
    var origin: String
    var host: String
    var port: Int   // 0 for the default

    init?(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8, trimmed.prefix(8).lowercased() == "https://" else { return nil }
        let rest = String(trimmed.dropFirst(8))
        if rest.contains("?") || rest.contains("#") { return nil }
        let authority: String, path: String
        if let slash = rest.firstIndex(of: "/") { authority = String(rest[..<slash]); path = String(rest[slash...]) }
        else { authority = rest; path = "" }
        if authority.isEmpty || authority.contains("@") { return nil }
        var host: String, port = 0
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            host = String(authority[...close])
            let after = authority[authority.index(after: close)...]
            if after.hasPrefix(":") {
                guard let n = Int(after.dropFirst()), n >= 1, n <= 65535 else { return nil }
                port = n
            } else if !after.isEmpty { return nil }
        } else if let colon = authority.firstIndex(of: ":") {
            host = String(authority[..<colon])
            guard let n = Int(authority[authority.index(after: colon)...]), n >= 1, n <= 65535 else { return nil }
            port = n
        } else { host = authority }
        if host.isEmpty { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-.[]:_"))
        if host.unicodeScalars.contains(where: { !allowed.contains($0) || !$0.isASCII }) { return nil }
        host = host.lowercased()
        guard ["", "/", "/api/v1", "/api/v1/"].contains(path) else { return nil }
        if port == 443 { port = 0 }
        self.host = host; self.port = port
        origin = port != 0 ? "https://\(host):\(port)" : "https://\(host)"
        baseURL = origin + "/api/v1/"
    }
}

/// Whether a ▶ Run preview's Cloudflare Access service token (`GET /preview/access`) may go with a request to `url`: only
/// over HTTPS, to a host ending in `.` + `hostSuffix`, so the secret never reaches any other site.
func previewAccessApplies(url: String, hostSuffix: String) -> Bool {
    guard url.count > 8, url.prefix(8).lowercased() == "https://", !hostSuffix.isEmpty else { return false }
    let rest = url.dropFirst(8)
    var authority = String(rest.prefix { !"/?#".contains($0) })
    // Credentials in the address would let it name one host and reach another.
    if authority.contains("@") { return false }
    if let colon = authority.firstIndex(of: ":") { authority = String(authority[..<colon]) }
    while authority.hasSuffix(".") { authority.removeLast() }
    var suffix = hostSuffix.lowercased()
    if suffix.hasPrefix(".") { suffix.removeFirst() }
    let host = authority.lowercased()
    return !suffix.isEmpty && host.count > suffix.count + 1 && host.hasSuffix("." + suffix)
}

func apiTokenValid(_ token: String) -> Bool {
    guard token.hasPrefix("brm_"), token.utf8.count == 47 else { return false }
    return token.dropFirst(4).unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-") }
}

/// Seconds to wait from a Retry-After header, or nil when it cannot be read.
func retryAfterSeconds(_ value: String?, now: Date = Date()) -> Double? {
    guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
    if let seconds = Double(value), seconds.isFinite { return max(0, seconds) }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "GMT")
    f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    guard let when = f.date(from: value) else { return nil }
    return max(0, when.timeIntervalSince(now))
}

// MARK: - Routes

/// One of the calls this app makes, and the route that answers it. A `{name}` in `path` is filled with the argument of
/// that name, URL-encoded; the other arguments go in the query of a GET or DELETE and in the JSON body otherwise. `set`
/// names a body flag the call always sends as true. `filter` names an argument the route has no parameter for: it is
/// kept back, and the answer's `list` is cut to the rows whose field of that name equals it.
struct APIRoute: Sendable {
    let name: String, method: String, path: String
    var set: String? = nil, filter: String? = nil, list: String? = nil
    /// Arguments of a write that go in its query string, not its body.
    var query: [String] = []
    /// The argument that is a write's whole body, for a route that takes the user's own object rather than fields.
    var body: String? = nil
    /// A new write field on an existing endpoint must be advertised before the control is offered.
    var bodyField: String? = nil

    static func named(_ name: String) -> APIRoute? { table[name] }

    // Every call the app makes, on the /api/v1 route that answers it.
    static let all: [APIRoute] = [
        // The token itself: revoking it signs this device out on the server (the iPhone app's Settings).
        .init(name: "revoke_token", method: "DELETE", path: "token"),
        // Personal connections and server sharing; all writes remain governed by the route catalog.
        .init(name: "my_github", method: "GET", path: "me/github"),
        .init(name: "connect_github", method: "PUT", path: "me/github"),
        .init(name: "disconnect_github", method: "DELETE", path: "me/github"),
        .init(name: "my_home_assistant", method: "GET", path: "me/home-assistant"),
        .init(name: "connect_home_assistant", method: "PUT", path: "me/home-assistant"),
        .init(name: "disconnect_home_assistant", method: "DELETE", path: "me/home-assistant"),
        .init(name: "users", method: "GET", path: "users"),
        .init(name: "shares", method: "GET", path: "settings/shares"),
        .init(name: "update_shares", method: "PUT", path: "settings/shares"),
        // Registered hosts push telemetry of their own.
        .init(name: "ssh_monitoring", method: "GET", path: "ssh/servers"),
        .init(name: "ssh_resources", method: "GET", path: "ssh/servers/{id}/resources"),
        .init(name: "ssh_monitor_token", method: "POST", path: "settings/ssh/servers/{id}/monitor-token"),
        .init(name: "revoke_ssh_monitor_token", method: "DELETE", path: "settings/ssh/servers/{id}/monitor-token"),
        // Projects
        .init(name: "projects", method: "GET", path: "projects"),
        .init(name: "branches", method: "GET", path: "branches"),
        .init(name: "runtimes", method: "GET", path: "runtimes"),
        // The providers sessions start on, with every account's login and quota (`fresh` reads them again).
        .init(name: "providers", method: "GET", path: "providers"),
        // Whether the server can transcribe voice notes.
        .init(name: "transcribe_status", method: "GET", path: "transcribe"),
        .init(name: "usage", method: "GET", path: "usage"),
        .init(name: "usage_all", method: "GET", path: "usage/all"),   // every project's spend; a filter given as an array repeats
        // What the machine is spending on Briareus: the server's own figures, disks and last hour (StatsLogic.swift).
        .init(name: "server_stats", method: "GET", path: "stats/server"),
        // Observed GitHub checks across the token's projects: totals and trends, and the runs one page at a time (CILogic.swift).
        .init(name: "ci_stats", method: "GET", path: "stats/ci"),
        .init(name: "ci_runs", method: "GET", path: "ci/runs"),
        .init(name: "actions", method: "GET", path: "actions"),
        .init(name: "action", method: "POST", path: "actions"),       // an errand on a pull request, named in `action`
        // Pull requests
        .init(name: "pulls", method: "GET", path: "pulls"),
        .init(name: "pull", method: "GET", path: "pulls/{pr}"),
        .init(name: "pull_description", method: "GET", path: "pulls/{pr}/description"),
        .init(name: "pull_files", method: "GET", path: "pulls/{pr}/files"),
        .init(name: "pull_commits", method: "GET", path: "pulls/{pr}/commits"),
        .init(name: "pull_checks", method: "GET", path: "pulls/{pr}/checks"),
        .init(name: "pull_comments", method: "GET", path: "pulls/{pr}/comments"),
        .init(name: "pull_reviews", method: "GET", path: "pulls/{pr}/reviews"),
        .init(name: "pull_review_comments", method: "GET", path: "pulls/{pr}/review-comments"),
        // The code reviews Briareus sessions ran on it, newest first, each with its findings and their verdicts (CodeReviewLogic.swift).
        .init(name: "code_reviews", method: "GET", path: "pulls/{pr}/code-reviews"),
        // Its rounds and outcome alone, which the Security screen reads for each open pull request (ReviewSecurityLogic.swift).
        .init(name: "code_review_rounds", method: "GET", path: "pulls/{pr}/code-review-rounds"),
        // A person marks a stored review handled or reopens it (`handlingStatus`), or overrules a finding's `shouldFix` with
        // its `comments` (CodeReviewLogic.swift).
        .init(name: "update_code_review", method: "PATCH", path: "pulls/{pr}/code-reviews/{reviewId}"),
        .init(name: "update_code_review_finding", method: "PATCH", path: "pulls/{pr}/code-reviews/{reviewId}/findings/{findingId}"),
        // The verdict standing on each claim, which outlives the review that gave it, and a person ruling on one directly
        // (CodeReviewDecisions.swift).
        .init(name: "code_review_decisions", method: "GET", path: "pulls/{pr}/code-review-decisions"),
        .init(name: "update_code_review_decision", method: "PATCH", path: "pulls/{pr}/code-review-decisions/{decisionId}"),
        // How the project's code reviews have gone over a window (ReviewQualityLogic.swift).
        .init(name: "review_quality", method: "GET", path: "review-quality"),
        // A person records their approval of the reviewed head (`headSha`, an optional `note`) or withdraws one of theirs;
        // each answers the requirement and the outcome computed after it (ReviewApprovalsLogic.swift).
        .init(name: "approve_pull", method: "POST", path: "pulls/{pr}/approvals"),
        .init(name: "withdraw_pull_approval", method: "POST", path: "pulls/{pr}/approvals/{approvalId}/withdraw"),
        .init(name: "merge_pull", method: "POST", path: "pulls/{pr}/merge"),
        .init(name: "update_pull", method: "PATCH", path: "pulls/{pr}"),   // its `title`, `body`, `labels` and `assignees`; a list replaces the old one
        .init(name: "update_pull_branch", method: "POST", path: "pulls/{pr}/update-branch"),   // merges its base into it, at the `headSha` and `baseRef` read
        .init(name: "serve_pull", method: "POST", path: "pulls/{prNumber}/serve"),
        .init(name: "commit", method: "GET", path: "commits/{sha}"),
        // The repository at a branch, for the Files tab: every path (pinned to the commit `sha` it answers), and one file's
        // text at a `ref`, or only its size when it is binary or over 1 MB.
        .init(name: "repo_tree", method: "GET", path: "repo/tree"),
        .init(name: "repo_file", method: "GET", path: "repo/file"),
        // The repository at a commit as a gzipped tarball, downloaded to a file (`APIClient.download`) for the local index.
        .init(name: "repo_archive", method: "GET", path: "repo/archive"),
        // Issues
        // The board's open issues a page at a time past the 100 it lists (`offset`, `limit`; IssuePages.swift).
        .init(name: "issues", method: "GET", path: "issues"),
        .init(name: "issue", method: "GET", path: "issues/{issue}"),
        .init(name: "issue_timeline", method: "GET", path: "issues/{issue}/timeline"),   // comments and events, 100 a `page`, oldest first
        .init(name: "close_issue", method: "POST", path: "issues/{issue}/close"),   // `reason` completed or not_planned, and an optional `comment`
        .init(name: "update_issue", method: "PATCH", path: "issues/{issue}"),   // its `title`, `body`, `labels` and `assignees`, as update_pull
        // The project's GitHub Projects board as its view groups it (`fresh` skips the cache), and a card moved to another
        // column: `itemId`, and `columnId` (null for "No <field>").
        .init(name: "project_board", method: "GET", path: "project-board"),
        .init(name: "project_board_move", method: "POST", path: "project-board/move"),
        // Sessions. The list has no project parameter: a `repo` argument cuts the answer down here instead.
        .init(name: "live_voice", method: "POST", path: "live-voice"),
        .init(name: "sessions", method: "GET", path: "sessions", filter: "repo", list: "sessions"),
        .init(name: "start_session", method: "POST", path: "sessions"),
        .init(name: "qa", method: "POST", path: "sessions", set: "qa"),
        .init(name: "session", method: "GET", path: "sessions/{sessionId}"),
        // One session followed live (an event stream): transcript lines as they are written, and its record on change.
        .init(name: "session_events", method: "GET", path: "sessions/{sessionId}/events"),
        // Every session of the token's projects followed on one connection (an event stream).
        .init(name: "events", method: "GET", path: "events"),
        .init(name: "pin", method: "PATCH", path: "sessions/{sessionId}", bodyField: "pinned"),
        .init(name: "rename", method: "PATCH", path: "sessions/{sessionId}"),
        .init(name: "delete", method: "DELETE", path: "sessions/{sessionId}"),
        .init(name: "message", method: "POST", path: "sessions/{sessionId}/messages"),
        .init(name: "drop_message", method: "DELETE", path: "sessions/{sessionId}/queue/{index}"),
        .init(name: "cancel", method: "POST", path: "sessions/{sessionId}/cancel"),
        .init(name: "close", method: "POST", path: "sessions/{sessionId}/close"),
        .init(name: "reopen", method: "POST", path: "sessions/{sessionId}/reopen"),
        .init(name: "serve", method: "POST", path: "sessions/{sessionId}/serve"),
        .init(name: "compact", method: "POST", path: "sessions/{sessionId}/compact"),
        .init(name: "clear", method: "POST", path: "sessions/{sessionId}/clear"),
        .init(name: "link_pr", method: "POST", path: "sessions/{sessionId}/link-pr"),
        // The session's shared browser: its state, switched on and off, acted in, and watched (EventStream.swift).
        .init(name: "browser", method: "GET", path: "sessions/{sessionId}/browser"),
        .init(name: "browser_on", method: "POST", path: "sessions/{sessionId}/browser"),
        .init(name: "browser_off", method: "DELETE", path: "sessions/{sessionId}/browser"),
        .init(name: "browser_input", method: "POST", path: "sessions/{sessionId}/browser/input"),
        .init(name: "browser_stream", method: "GET", path: "sessions/{sessionId}/browser/stream"),
        // A PNG of the tab in view (read by BrowserScreenshot through APIClient.serverFile).
        .init(name: "browser_screenshot", method: "GET", path: "sessions/{sessionId}/browser/screenshot"),
        // A session's webhook, for an admin token: its settings, URLs and keys, changed, and its keys replaced.
        .init(name: "session_webhook", method: "GET", path: "sessions/{sessionId}/webhook"),
        .init(name: "set_session_webhook", method: "PUT", path: "sessions/{sessionId}/webhook"),
        .init(name: "rotate_session_webhook", method: "POST", path: "sessions/{sessionId}/webhook/rotate"),
        // A session's mail wake rules, for an admin token: which new mail in a connected mailbox wakes it, and its caps.
        .init(name: "session_mail_wake", method: "GET", path: "sessions/{sessionId}/mail-wake"),
        .init(name: "set_session_mail_wake", method: "PUT", path: "sessions/{sessionId}/mail-wake"),
        // What the session's tools reach (SessionToolsLogic.swift): a side question the agent never sees, the alarms that wake it later, a file published for
        // download (raw bytes, up to 500 MiB) and where its preview is served.
        .init(name: "side_question", method: "POST", path: "sessions/{sessionId}/btw"),
        .init(name: "session_alarms", method: "GET", path: "sessions/{sessionId}/alarms"),
        .init(name: "create_session_alarm", method: "POST", path: "sessions/{sessionId}/alarms"),
        .init(name: "delete_session_alarm", method: "DELETE", path: "sessions/{sessionId}/alarms/{alarmId}"),
        .init(name: "publish_file", method: "POST", path: "sessions/{sessionId}/files"),
        .init(name: "session_preview", method: "GET", path: "sessions/{sessionId}/preview"),
        // The user's own Home Assistant, relayed: its state, entities and actions, an action run and an event fired.
        // `data` is the body itself (HomeAssistantLogic.swift).
        .init(name: "home_assistant", method: "GET", path: "home-assistant"),
        .init(name: "home_assistant_entities", method: "GET", path: "home-assistant/entities"),
        .init(name: "home_assistant_entity", method: "GET", path: "home-assistant/entities/{id}"),
        .init(name: "home_assistant_services", method: "GET", path: "home-assistant/services"),
        .init(name: "home_assistant_action", method: "POST", path: "home-assistant/services/{domain}/{service}", query: ["returnResponse"], body: "data"),
        .init(name: "home_assistant_event", method: "POST", path: "home-assistant/events/{type}", body: "data"),
        // The Cloudflare Access service token the Run tab's browser sends to ▶ Run preview hosts; a manage token.
        .init(name: "preview_access", method: "GET", path: "preview/access"),
        // What an interrupted session left in its workspace, and resuming it from that report (by its fingerprint).
        .init(name: "session_recovery", method: "GET", path: "sessions/{sessionId}/recovery"),
        .init(name: "resume_session", method: "POST", path: "sessions/{sessionId}/recovery"),
        // A task's history, an Admin token's: every session filed under it (review, fix and QA rounds) and what they
        // cost together.
        .init(name: "task", method: "GET", path: "tasks/{id}"),
        // Feedback on a session's preview page: a comment on a marked spot, with the uploaded screenshot, sent to its agent.
        .init(name: "preview_feedback", method: "POST", path: "sessions/{sessionId}/preview/feedback"),
        // A video a test run recorded, as its links name it; read with the token by openWebURL (ServerVideo).
        .init(name: "video", method: "GET", path: "videos/{file}"),
        // What waits on the operator, an Admin token's: questions, failures, paused webhooks, and the SSH commands and Slack
        // messages agents ask approval for, each approved or denied.
        .init(name: "attention", method: "GET", path: "attention"),
        .init(name: "ssh_requests", method: "GET", path: "ssh/requests"),
        .init(name: "ssh_decision", method: "POST", path: "ssh/requests/{id}/decision"),
        .init(name: "slack_requests", method: "GET", path: "slack/requests"),
        .init(name: "slack_decision", method: "POST", path: "slack/requests/{id}/decision"),
        // A project's memories, what its agents remember between sessions; and for an Admin token their health (what
        // needs verifying, what looks duplicated), verify, archive or restore, and a merge of two.
        .init(name: "memories", method: "GET", path: "memories"),
        .init(name: "create_memory", method: "POST", path: "memories"),
        .init(name: "update_memory", method: "PUT", path: "memories/{id}"),
        .init(name: "delete_memory", method: "DELETE", path: "memories/{id}"),
        .init(name: "memories_health", method: "GET", path: "memories/health"),
        .init(name: "memory_policy", method: "POST", path: "memories/{id}/policy"),
        .init(name: "memories_merge", method: "POST", path: "memories/merge"),
        // The prompts kept for the composer: a project's own (`repo`) and those offered everywhere.
        .init(name: "prompts", method: "GET", path: "prompts"),
        .init(name: "create_prompt", method: "POST", path: "prompts"),
        .init(name: "update_prompt", method: "PUT", path: "prompts/{id}"),
        .init(name: "delete_prompt", method: "DELETE", path: "prompts/{id}"),
        // The server, an Admin token's: draining it for maintenance, its workspace clone slots (cleaned or set up afresh
        // when idle), the prompt templates its agents are briefed with, and a project's local checkout's own update.
        .init(name: "maintenance", method: "GET", path: "maintenance"),
        .init(name: "set_maintenance", method: "POST", path: "maintenance"),
        .init(name: "settings_workspaces", method: "GET", path: "settings/workspaces"),
        .init(name: "clean_workspace", method: "POST", path: "settings/workspaces/{slot}/clean"),
        .init(name: "reset_workspace_setup", method: "POST", path: "settings/workspaces/{slot}/reset-setup"),
        .init(name: "settings_templates", method: "GET", path: "settings/templates"),
        .init(name: "set_templates", method: "PUT", path: "settings/templates"),
        .init(name: "project_update", method: "GET", path: "settings/projects/{id}/update"),
        .init(name: "run_project_update", method: "POST", path: "settings/projects/{id}/update"),
        // What each CI runner group costs an hour, and a project's main database backed up to R2 (ServerAdminLogic.swift).
        .init(name: "ci_rates", method: "GET", path: "settings/ci-rates"),
        .init(name: "set_ci_rates", method: "PUT", path: "settings/ci-rates"),
        .init(name: "project_backup", method: "GET", path: "settings/projects/{id}/backup"),
        .init(name: "run_project_backup", method: "POST", path: "settings/projects/{id}/backup"),
        // A project's deployments through a GitHub workflow, an Admin token's (`repo` in the query): what GitHub records,
        // the workflow's settings, a plan (the commit and its checks), running it, and acknowledging the last request.
        .init(name: "deployments", method: "GET", path: "deployments"),
        .init(name: "configure_deployments", method: "POST", path: "deployments/config", query: ["repo"]),
        .init(name: "plan_deployment", method: "POST", path: "deployments/plan", query: ["repo"]),
        .init(name: "dispatch_deployment", method: "POST", path: "deployments/dispatch", query: ["repo"]),
        .init(name: "acknowledge_deployment", method: "POST", path: "deployments/acknowledge", query: ["repo"]),
        // Composer. These two send raw bytes (upload, transcribe); the entries say whether the server has them.
        .init(name: "upload", method: "POST", path: "uploads"),
        .init(name: "transcribe", method: "POST", path: "transcribe"),
        // Settings, for an admin token: every project with all its settings, and the values a new one starts from.
        .init(name: "settings_projects", method: "GET", path: "settings/projects"),
        .init(name: "create_project", method: "POST", path: "settings/projects"),
        .init(name: "update_project", method: "PUT", path: "settings/projects/{id}"),
        .init(name: "delete_project", method: "DELETE", path: "settings/projects/{id}"),
        .init(name: "order_projects", method: "PUT", path: "settings/projects/order"),
        // The providers sessions start on: every row, its connection and quota, its login, and a probe of an endpoint.
        .init(name: "settings_providers", method: "GET", path: "settings/providers"),
        .init(name: "create_provider", method: "POST", path: "settings/providers"),
        .init(name: "update_provider", method: "PUT", path: "settings/providers/{id}"),
        .init(name: "delete_provider", method: "DELETE", path: "settings/providers/{id}"),
        .init(name: "test_provider", method: "POST", path: "settings/providers/test"),
        .init(name: "provider_status", method: "GET", path: "settings/providers/{id}/status"),
        .init(name: "provider_login", method: "POST", path: "settings/providers/{id}/login"),
        .init(name: "provider_login_start", method: "POST", path: "settings/providers/{id}/login/start"),
        .init(name: "provider_login_finish", method: "POST", path: "settings/providers/{id}/login/finish"),
        // The SSH servers agents may run commands on, each held to one project; also for an admin token.
        .init(name: "settings_ssh_servers", method: "GET", path: "settings/ssh/servers"),
        .init(name: "create_ssh_server", method: "POST", path: "settings/ssh/servers"),
        .init(name: "update_ssh_server", method: "PUT", path: "settings/ssh/servers/{id}"),
        .init(name: "delete_ssh_server", method: "DELETE", path: "settings/ssh/servers/{id}"),
        // The database login stored with one, opened, for a tunnel over it to its database.
        .init(name: "ssh_server_db_credentials", method: "GET", path: "settings/ssh/servers/{id}/db-credentials"),
        // The GitHub accounts projects read and write GitHub with (core #317): a label, a token (write-only) GitHub verified,
        // and the projects each serves, one account a project; admin as well.
        .init(name: "settings_github_accounts", method: "GET", path: "settings/github/accounts"),
        .init(name: "create_github_account", method: "POST", path: "settings/github/accounts"),
        .init(name: "update_github_account", method: "PUT", path: "settings/github/accounts/{id}"),
        .init(name: "delete_github_account", method: "DELETE", path: "settings/github/accounts/{id}"),
        // The server GitHub account a project uses (any token held to the project), and an admin's check of its health.
        .init(name: "github_account", method: "GET", path: "github/account"),
        .init(name: "settings_github_health", method: "GET", path: "settings/github/health"),
        // The Laravel Forge accounts: an organization, its token (write-only) and the projects it serves; admin as well.
        .init(name: "settings_forge_accounts", method: "GET", path: "settings/forge/accounts"),
        .init(name: "create_forge_account", method: "POST", path: "settings/forge/accounts"),
        .init(name: "update_forge_account", method: "PUT", path: "settings/forge/accounts/{id}"),
        .init(name: "delete_forge_account", method: "DELETE", path: "settings/forge/accounts/{id}"),
        // The Slack workspaces sessions send messages through: a user token and signing secret (write-only), and the
        // projects it serves with their channels; admin as well.
        .init(name: "settings_slack_workspaces", method: "GET", path: "settings/slack/workspaces"),
        // Mailboxes the server keeps synced from Gmail and Outlook, an Admin token's: connected with the provider's sign-in
        // (started here, finished by the server or with the address it ended on), their settings, a sync, a disconnect.
        .init(name: "settings_mail_accounts", method: "GET", path: "settings/mail/accounts"),
        .init(name: "connect_mail_account", method: "POST", path: "settings/mail/accounts/connect"),
        .init(name: "finish_mail_account", method: "POST", path: "settings/mail/accounts/connect/finish"),
        .init(name: "update_mail_account", method: "PUT", path: "settings/mail/accounts/{id}"),
        .init(name: "delete_mail_account", method: "DELETE", path: "settings/mail/accounts/{id}"),
        .init(name: "sync_mail_account", method: "POST", path: "settings/mail/accounts/{id}/sync"),
        // The MCP servers whose tools sessions get beside Briareus's own: checked on save, and signed in to with OAuth in the
        // browser (`connect` starts a sign-in; a loopback one is finished with the address it ended on).
        .init(name: "settings_mcp_servers", method: "GET", path: "settings/mcp/servers"),
        .init(name: "create_mcp_server", method: "POST", path: "settings/mcp/servers"),
        .init(name: "update_mcp_server", method: "PUT", path: "settings/mcp/servers/{id}"),
        .init(name: "delete_mcp_server", method: "DELETE", path: "settings/mcp/servers/{id}"),
        .init(name: "connect_mcp_server", method: "POST", path: "settings/mcp/servers/{id}/connect"),
        .init(name: "finish_mcp_sign_in", method: "POST", path: "settings/mcp/servers/{id}/finish-sign-in"),
        // Laravel Envoyer accounts, an Admin token's, each with its token and the one project that may use it; and that
        // project's view of them: its Envoyer projects, servers and deployments, and a deployment started (`repo` names it).
        .init(name: "settings_envoyer_accounts", method: "GET", path: "settings/envoyer/accounts"),
        .init(name: "create_envoyer_account", method: "POST", path: "settings/envoyer/accounts"),
        .init(name: "update_envoyer_account", method: "PUT", path: "settings/envoyer/accounts/{id}"),
        .init(name: "delete_envoyer_account", method: "DELETE", path: "settings/envoyer/accounts/{id}"),
        .init(name: "envoyer_accounts", method: "GET", path: "envoyer/accounts"),
        .init(name: "envoyer_projects", method: "GET", path: "envoyer/accounts/{id}/projects"),
        .init(name: "envoyer_servers", method: "GET", path: "envoyer/accounts/{id}/projects/{project}/servers"),
        .init(name: "envoyer_deployments", method: "GET", path: "envoyer/accounts/{id}/projects/{project}/deployments"),
        .init(name: "envoyer_deployment", method: "GET", path: "envoyer/accounts/{id}/projects/{project}/deployments/{deployment}"),
        .init(name: "envoyer_deploy", method: "POST", path: "envoyer/accounts/{id}/projects/{project}/deployments"),
        .init(name: "create_slack_workspace", method: "POST", path: "settings/slack/workspaces"),
        .init(name: "update_slack_workspace", method: "PUT", path: "settings/slack/workspaces/{id}"),
        .init(name: "delete_slack_workspace", method: "DELETE", path: "settings/slack/workspaces/{id}"),
        // ▶ Run on a branch, the default one when `branch` is absent: the board's Run tab.
        .init(name: "serve_branch", method: "POST", path: "branches/serve"),
        // Laravel Forge itself, read by the server with an account's token: its servers and their sites, 100 to a page.
        .init(name: "forge_servers", method: "GET", path: "forge/accounts/{account}/servers"),
        .init(name: "forge_sites", method: "GET", path: "forge/accounts/{account}/servers/{server}/sites"),
        .init(name: "forge_site", method: "GET", path: "forge/accounts/{account}/servers/{server}/sites/{site}"),
        // A site's deploy script (`content`, `autoSource`: run with its .env loaded) and its .env, read and replaced whole.
        .init(name: "forge_deploy_script", method: "GET", path: "forge/accounts/{account}/servers/{server}/sites/{site}/deployment-script"),
        .init(name: "set_forge_deploy_script", method: "PUT", path: "forge/accounts/{account}/servers/{server}/sites/{site}/deployment-script"),
        .init(name: "forge_env", method: "GET", path: "forge/accounts/{account}/servers/{server}/sites/{site}/env"),
        .init(name: "set_forge_env", method: "PUT", path: "forge/accounts/{account}/servers/{server}/sites/{site}/env"),
    ]
    private static let table: [String: APIRoute] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
}

// MARK: - Transport

struct HTTPResponse: Sendable {
    var status: Int
    var contentType: String?
    var retryAfter: String?
    var body: Data
    var date: String? = nil
}

/// One round trip. Throws only when nothing was received, with the reason as the error's message.
protocol HTTPTransport: Sendable {
    func send(method: String, url: URL, headers: [String: String], body: Data?, timeout: TimeInterval) async throws -> HTTPResponse
    /// A GET whose body goes to a temporary file instead of memory; `body` is empty and the file is the caller's to move.
    func download(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (response: HTTPResponse, file: URL)
}

extension HTTPTransport {
    /// For a transport with no file downloads of its own (the tests'): the body read whole, then written out.
    func download(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (response: HTTPResponse, file: URL) {
        var r = try await send(method: "GET", url: url, headers: headers, body: nil, timeout: timeout)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try r.body.write(to: file)
        r.body = Data()
        return (r, file)
    }
}

/// URLSession with no cookies, no cache, no stored credentials and no redirects.
final class URLSessionTransport: NSObject, HTTPTransport, URLSessionTaskDelegate, @unchecked Sendable {
    /// The one every client shares. A URLSession holds its delegate until it is invalidated, so a transport made per
    /// client (each connect, restore or failed pairing) was never freed, along with its session and connection pool.
    static let shared = URLSessionTransport()

    /// Made in `init`, not lazily: every client's requests share it from many threads, and two first uses of a `lazy`
    /// property at once could each make (and leak) a session.
    private var session: URLSession!

    override init() {
        super.init()
        session = Self.makeSession(delegate: self)
    }

    private static func makeSession(delegate: URLSessionTaskDelegate) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCredentialStorage = nil
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.httpAdditionalHeaders = ["User-Agent": "Briareus-Mac/1.0"]
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func send(method: String, url: URL, headers: [String: String], body: Data?, timeout: TimeInterval) async throws -> HTTPResponse {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        request.httpBody = body
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError(.network, message: "The server could not be reached.") }
            return HTTPResponse(status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"),
                                retryAfter: http.value(forHTTPHeaderField: "Retry-After"), body: data,
                                date: http.value(forHTTPHeaderField: "Date"))
        } catch let error as URLError {
            if error.code == .cancelled { throw APIError(.cancelled) }
            throw URLSessionTransport.failure(error)
        }
    }

    func download(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (response: HTTPResponse, file: URL) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpShouldHandleCookies = false
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        do {
            let (temp, response) = try await session.download(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError(.network, message: "The server could not be reached.") }
            // URLSession deletes its file once this returns; it is moved somewhere that lasts.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: temp, to: file)
            return (HTTPResponse(status: http.statusCode, contentType: http.value(forHTTPHeaderField: "Content-Type"),
                                 retryAfter: http.value(forHTTPHeaderField: "Retry-After"), body: Data()), file)
        } catch let error as URLError {
            if error.code == .cancelled { throw APIError(.cancelled) }
            throw URLSessionTransport.failure(error)
        }
    }

    /// A request that got no answer, with the reason the user is told and the one the retry rule reads.
    static func failure(_ error: URLError) -> APIError {
        var e = APIError(.network, message: text(error))
        e.networkCode = error.code.rawValue
        return e
    }

    static func text(_ error: URLError) -> String {
        switch error.code {
        case .timedOut: return "The request timed out."
        case .cannotConnectToHost: return "Could not connect to the server."
        case .cannotFindHost, .dnsLookupFailed: return "The server address could not be found."
        case .networkConnectionLost: return "The connection with the server was interrupted."
        case .notConnectedToInternet: return "This Mac is not connected to the internet."
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
             .secureConnectionFailed: return "The server’s certificate could not be verified."
        case .cancelled: return "The request was cancelled."
        default: return error.localizedDescription
        }
    }
}

// MARK: - Client

final class APIClient: @unchecked Sendable {
    static let requestTimeout: TimeInterval = 30
    static let maxRequestBytes = 1_048_576
    static let uploadLimit = 500 * 1024 * 1024

    let address: ServerAddress
    private let token: String
    var transport: HTTPTransport

    private let clockLock = NSLock()
    private var clockReference: ServerTimeReference?
    /// GETs under way, shared by identical ones.
    let reads = SingleFlight<JSON>()
    /// Bumped as every write starts and ends, so a read asked for after one never joins a read that began before it
    /// ended and answers from before what the write changed.
    private var writes = 0
    private var writeEpoch: Int { clockLock.lock(); defer { clockLock.unlock() }; return writes }
    private func wrote() { clockLock.lock(); writes += 1; clockLock.unlock() }
    /// Scales the waits between a read's retries; the tests set it to 0.
    var retryScale: Double = 1

    /// Server time advanced by a continuous clock, independent of device clock skew or clock changes.
    var serverNow: Date? {
        clockLock.lock(); defer { clockLock.unlock() }
        return clockReference?.now()
    }

    private func observeServerTime(_ header: String?) {
        guard let reference = ServerTimeReference(header) else { return }
        clockLock.lock(); defer { clockLock.unlock() }
        clockReference = reference
    }

    /// The Authorization header's value, for a stream opened outside `send` (EventStream.swift).
    var authorization: String { "Bearer \(token)" }

    /// Fails with `.invalidToken` unless the token has the token shape.
    init(address: ServerAddress, token: String, transport: HTTPTransport = URLSessionTransport.shared) throws {
        guard apiTokenValid(token) else { throw APIError(.invalidToken) }
        self.address = address; self.token = token; self.transport = transport
    }

    private func send(method: String, url: String, contentType: String?, body: Data?, timeout: TimeInterval) async throws -> JSON {
        guard let u = URL(string: url) else { throw APIError(.invalidAddress) }
        var headers = ["Authorization": "Bearer \(token)", "Accept": "application/json"]
        if let contentType { headers["Content-Type"] = contentType }
        // No retries here: only `call` tries a GET again, and a write that got no answer may have gone through.
        let r = try await transport.send(method: method, url: u, headers: headers, body: body, timeout: timeout)
        observeServerTime(r.date)
        if r.status >= 300 && r.status < 400 { throw APIError(.redirected, status: r.status) }
        let type = r.contentType?.lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) }
        let isJSON = type == "application/json"
        if r.status < 200 || r.status >= 300 {
            let payload = isJSON ? JSON.parse(r.body) : nil
            throw APIError(.http, status: r.status, message: payload?["error"].nonEmpty ?? APIError.statusText(r.status),
                           retryAfter: retryAfterSeconds(r.retryAfter), code: payload?["code"].nonEmpty)
        }
        guard isJSON, let json = JSON.parse(r.body) else { throw APIError(.nonJSON, status: r.status) }
        return json
    }

    private func request(_ path: String, method: String, body: JSON?, timeout: TimeInterval) async throws -> JSON {
        var data: Data?
        if let body {
            data = body.data
            if data!.count > APIClient.maxRequestBytes { throw APIError(.oversizedRequest) }
        }
        return try await send(method: method, url: address.baseURL + path, contentType: body != nil ? "application/json" : nil, body: data, timeout: timeout)
    }

    /// A file this server serves under its API that needs the token: its bytes, up to `limit`. Nil when `url` is not under
    /// this server's API at `prefix`.
    func serverFile(_ url: String, under prefix: String, limit: Int = 512 * 1024 * 1024) async throws -> Data? {
        guard url.hasPrefix(address.baseURL + prefix), let u = URL(string: url) else { return nil }
        let r = try await transport.send(method: "GET", url: u, headers: ["Authorization": "Bearer \(token)"], body: nil, timeout: 300)
        if r.status < 200 || r.status >= 300 { throw APIError(.http, status: r.status, message: APIError.statusText(r.status)) }
        if r.body.count > limit { throw APIError(.http, status: 413, message: "The file is too large to open here.") }
        return r.body
    }

    /// `GET /`: the token's own record and what the server can do.
    func discovery() async throws -> Discovery {
        let j = try await request("", method: "GET", body: nil, timeout: APIClient.requestTimeout)
        guard let d = Discovery(j) else { throw APIError(.nonJSON) }
        if d.version != 1 { throw APIError(.incompatibleVersion) }
        return d
    }
    /// `GET /openapi.json`, read into the routes the server has and who may call each.
    func catalog() async throws -> [Route] {
        let j = try await request("openapi.json", method: "GET", body: nil, timeout: APIClient.requestTimeout)
        guard let routes = Route.parse(j) else { throw APIError(.nonJSON) }
        return routes
    }

    /// The path and remaining arguments of a call, or a 400 before any network call.
    static func resolve(_ route: APIRoute, _ arguments: JSON) throws -> (path: String, rest: [String: JSON]) {
        var rest = arguments.object ?? [:]
        var path = ""
        var p = Substring(route.path)
        while let open = p.firstIndex(of: "{") {
            path += p[..<open]
            let close = p[open...].firstIndex(of: "}")!
            let arg = String(p[p.index(after: open)..<close])
            guard let value = urlValue(rest[arg] ?? .null, inPath: true) else {
                throw APIError(.http, status: 400, message: "Missing argument: \(arg)")
            }
            path += value
            rest.removeValue(forKey: arg)
            p = p[p.index(after: close)...]
        }
        path += p
        return (path, rest)
    }

    /// One call by name, on its route. `timeout` is for a call that answers only once its work is done; nil leaves the
    /// 30-second default. A name not in the table, or a missing path argument, is refused with a 400 before any network call.
    func call(_ name: String, _ arguments: JSON = [:], timeout: TimeInterval? = nil) async throws -> JSON {
        guard let route = APIRoute.named(name) else { throw APIError(.http, status: 400, message: "Unknown call") }
        var (path, rest) = try APIClient.resolve(route, arguments)
        var kept: String?
        if let filter = route.filter {
            kept = rest[filter]?.string
            rest.removeValue(forKey: filter)
        }
        let t = timeout ?? APIClient.requestTimeout
        var result: JSON
        if route.method == "GET" {
            path += APIClient.query(rest)
            let p = path
            result = try await reads.run("\(writeEpoch) \(t) \(p)") { [self] in try await read(p, timeout: t) }
        } else if route.method == "DELETE" {
            wrote(); defer { wrote() }
            path += APIClient.query(rest)
            result = try await request(path, method: route.method, body: nil, timeout: t)
        } else {
            wrote(); defer { wrote() }
            var sep = "?"
            for key in route.query {
                guard let arg = rest.removeValue(forKey: key), let value = APIClient.urlValue(arg, inPath: false) else { continue }
                path += "\(sep)\(APIClient.encode(key))=\(value)"
                sep = "&"
            }
            if let set = route.set { rest[set] = .bool(true) }
            result = try await request(path, method: route.method, body: route.body.map { rest[$0] ?? [:] } ?? .object(rest), timeout: t)
        }
        if let kept, let list = route.list, let filter = route.filter {
            result[list] = .array(result[list].items.filter { $0[filter].string == kept })
        }
        return result
    }

    /// A GET, tried again after a dropped or stalled link as `readRetryDelay` says.
    private func read(_ path: String, timeout: TimeInterval) async throws -> JSON {
        var attempt = 0
        while true {
            do { return try await request(path, method: "GET", body: nil, timeout: timeout) } catch let e as APIError {
                guard !Task.isCancelled, let wait = readRetryDelay(after: e, attempt: attempt) else { throw e }
                attempt += 1
                do { try await Task.sleep(nanoseconds: UInt64(max(wait * retryScale, 0) * 1_000_000_000)) } catch { throw APIError(.cancelled) }
            }
        }
    }

    /// A GET's arguments as a query string, "" when there are none. An array is a repeatable parameter: `project=a&project=b`.
    static func query(_ arguments: [String: JSON]) -> String {
        var out = "", sep = "?"
        for key in arguments.keys.sorted() {
            let arg = arguments[key]!
            for v in arg.array ?? [arg] {
                guard let value = APIClient.urlValue(v, inPath: false) else { continue }
                out += "\(sep)\(APIClient.encode(key))=\(value)"
                sep = "&"
            }
        }
        return out
    }

    /// A GET whose answer is a file (`repo_archive`), downloaded to a temporary file the caller then owns. A refusal
    /// throws as `call` does, with the server's `error` when it sent one.
    func download(_ name: String, _ arguments: JSON = [:], timeout: TimeInterval) async throws -> URL {
        guard let route = APIRoute.named(name), route.method == "GET" else { throw APIError(.http, status: 400, message: "Unknown call") }
        let (path, rest) = try APIClient.resolve(route, arguments)
        guard let u = URL(string: address.baseURL + path + APIClient.query(rest)) else { throw APIError(.invalidAddress) }
        let (r, file) = try await transport.download(url: u, headers: ["Authorization": "Bearer \(token)"], timeout: timeout)
        if r.status >= 200 && r.status < 300 { return file }
        defer { try? FileManager.default.removeItem(at: file) }
        if r.status >= 300 && r.status < 400 { throw APIError(.redirected, status: r.status) }
        let payload = (try? Data(contentsOf: file)).flatMap { JSON.parse($0) }
        throw APIError(.http, status: r.status, message: payload?["error"].nonEmpty ?? APIError.statusText(r.status),
                       retryAfter: retryAfterSeconds(r.retryAfter), code: payload?["code"].nonEmpty)
    }

    /// The text of a recorded voice note, sent with the content type it was recorded in.
    func transcribe(_ audio: Data, contentType: String = "audio/mp4") async throws -> String {
        // The server allows the transcription two minutes.
        let j = try await send(method: "POST", url: address.baseURL + "transcribe", contentType: contentType, body: audio, timeout: 150)
        guard let text = j["text"].string else { throw APIError(.nonJSON) }
        return text
    }

    /// Stores a file to attach to a message, as the Windows client's composer does: the bytes are the body and the name rides in the
    /// query. The answer is the id a message takes in `attachments`.
    func upload(name: String, bytes: Data) async throws -> String {
        let j = try await sendFile("upload", name: name, bytes: bytes, timeout: 120)
        guard let id = j["file"]["id"].nonEmpty else { throw APIError(.nonJSON) }
        return id
    }
    /// Publishes a file for a session: the answer's link downloads it without a token.
    func publish(session id: String, name: String, bytes: Data) async throws -> PublishedFile {
        let j = try await sendFile("publish_file", ["sessionId": .string(id)], name: name, bytes: bytes, timeout: 600)
        guard let file = PublishedFile(j) else { throw APIError(.nonJSON) }
        return file
    }
    private func sendFile(_ call: String, _ arguments: JSON = [:], name: String, bytes: Data, timeout: TimeInterval) async throws -> JSON {
        if bytes.count > APIClient.uploadLimit { throw APIError(.http, status: 413, message: "The file exceeds the server’s 500 MiB limit.") }
        guard let route = APIRoute.named(call) else { throw APIError(.http, status: 400, message: "Unknown call") }
        wrote(); defer { wrote() }
        let url = address.baseURL + (try APIClient.resolve(route, arguments).path) + "?name=" + APIClient.encode(name.isEmpty ? "file" : name)
        // Always octet-stream, whatever the file is: the server reads the raw body.
        return try await send(method: "POST", url: url, contentType: "application/octet-stream", body: bytes, timeout: timeout)
    }

    static func encode(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            let c = Character(UnicodeScalar(b))
            if (b < 0x80 && (c.isLetter || c.isNumber)) || "-_.~".contains(c) { out.append(c) }
            else { out += String(format: "%%%02X", b) }
        }
        return out
    }
    /// A string or number as it goes in a URL, or nil for anything else (and for an empty string in a path).
    static func urlValue(_ v: JSON, inPath: Bool) -> String? {
        switch v {
        case .string(let s): return inPath && s.isEmpty ? nil : encode(s)
        case .number(let n):
            guard n.isFinite else { return nil }
            if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
            return inPath ? nil : String(n)
        case .bool(let b): return inPath ? nil : (b ? "1" : "0")
        default: return nil
        }
    }
}
