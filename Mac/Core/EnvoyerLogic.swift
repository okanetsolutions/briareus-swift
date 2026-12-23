// One Envoyer deployment in full (`GET /envoyer/accounts/{id}/projects/{project}/deployments/{deployment}`): its facts and
// how each step went on each server. The server passes Envoyer's own fields through.
import Foundation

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
