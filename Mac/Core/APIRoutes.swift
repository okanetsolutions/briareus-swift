// Every call the apps make to the server, by the name they use for it, and the /api/v1 route that answers it. APIClient
// (API.swift) sends them; `Route` (Connection.swift) says which of them this server and token offer.
import Foundation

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
