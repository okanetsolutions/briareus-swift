// A project's Envoyer deployments: each as the list shows it, and one in full (`GET
// /envoyer/accounts/{id}/projects/{project}/deployments/{deployment}`), its facts and how each step went on each server.
// The server passes Envoyer's own fields through.
import Foundation

/// A deployment as a row of the list shows it. Older servers spelled its fields in camel case.
struct EnvoyerDeploymentSummary: Equatable, Sendable {
    /// What opens it in full; nil when the server named none.
    let id: Int?
    let status: String
    /// The commit's first 8 digits.
    let commit: String
    let message: String
    let branch: String
    let created: String
    var tone: RowTone { EnvoyerDeployment.tone(status) }

    init(_ j: JSON) {
        func text(_ keys: String...) -> String { keys.lazy.compactMap { j[$0].nonEmpty }.first ?? "" }
        id = j["id"].int.flatMap { $0 > 0 ? $0 : nil }
        status = text("status")
        commit = String(text("commit_hash", "commitHash").prefix(8))
        message = text("commit_message", "commitMessage")
        branch = text("commit_branch", "branch")
        created = text("created_at", "createdAt")
    }
}

struct EnvoyerDeployment: Equatable, Sendable, Identifiable {
    struct Fact: Equatable, Sendable { var label: String; var value: String }
    struct Step: Equatable, Sendable {
        /// "Install Composer Dependencies · web-1".
        var title: String
        var status: String
        var tone: RowTone { EnvoyerDeployment.tone(status) }
    }
    var id: Int
    var facts: [Fact]
    var steps: [Step]

    init?(_ j: JSON) {
        guard let id = j["id"].int, id > 0 else { return nil }
        self.id = id
        facts = [("Status", "status"), ("Branch", "commit_branch"), ("Commit", "commit_hash"), ("Author", "commit_author"),
                 ("Message", "commit_message"), ("Created", "created_at"), ("Updated", "updated_at")].compactMap { label, key in
            j[key].nonEmpty.map { Fact(label: label, value: $0) }
        }
        steps = j["processes"].items.compactMap { step in
            guard let name = step["name"].nonEmpty else { return nil }
            return Step(title: [name, step["server_name"].nonEmpty].compactMap { $0 }.joined(separator: " \u{00B7} "), status: step["status"].string ?? "")
        }
    }
    static func tone(_ status: String) -> RowTone {
        switch status {
        case "finished": return .ok
        case "failed", "error": return .danger
        case "running", "pending": return .running
        default: return .muted
        }
    }
}
