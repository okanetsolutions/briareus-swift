// What a pull request's code review amounts to, as the server computes it (`reviewOutcome` and `reviewRounds` in the
// `GET /pulls/{number}/code-reviews` answer, and `reviewOutcome` again in a verdict save's answer): the outcome and why,
// whether it is stale or ready, the rounds used, the security pass (ReviewSecurityLogic.swift) and the approvals the change's
// risk asks for (with every approval on record, ReviewApprovalsLogic.swift). Both apps' Code reviews tab draw it above the
// reviews. No UI here.
import Foundation

/// The outcome itself: never read from a label or an approval, only from the server's own records.
enum ReviewOutcomeKind: String, Equatable, Sendable {
    case pending, incomplete, changesRequired = "changes_required", passed

    var title: String {
        switch self {
        case .pending: return "Pending"
        case .incomplete: return "Incomplete"
        case .changesRequired: return "Changes required"
        case .passed: return "Passed"
        }
    }
    var tone: RowTone {
        switch self {
        case .pending: return .running
        case .incomplete: return .warn
        case .changesRequired: return .danger
        case .passed: return .ok
        }
    }
    /// The SF Symbol before it, the same on both apps.
    var symbol: String {
        switch self {
        case .pending: return "clock"
        case .incomplete: return "exclamationmark.triangle"
        case .changesRequired: return "xmark.octagon"
        case .passed: return "checkmark.seal"
        }
    }
}

/// One reason the server gives for an outcome, a security result or an approval requirement: `{ code, effect, message }`.
struct ReviewReason: Equatable, Sendable, Identifiable {
    var code: String
    /// The outcome this reason alone leads to (`pending`, `incomplete`, `changes_required`, `failed`), or `note`.
    var effect: String
    var message: String
    /// Reasons are listed in the server's order; the index keeps two with the same code apart.
    var id: String

    init?(_ j: JSON, index: Int) {
        guard let code = j["code"].nonEmpty else { return nil }
        self.code = code
        effect = j["effect"].nonEmpty ?? "note"
        message = j["message"].nonEmpty ?? code.replacingOccurrences(of: "_", with: " ")
        id = "\(index):\(code)"
    }
    var isNote: Bool { effect == "note" }
    var tone: RowTone {
        switch effect {
        case "changes_required", "failed": return .danger
        case "incomplete": return .warn
        case "pending": return .running
        default: return .muted
        }
    }
    static func list(_ j: JSON) -> [ReviewReason] { j.items.enumerated().compactMap { ReviewReason($1, index: $0) } }
}

/// Whether the people the change's risk calls for approved the reviewed revision: a result of its own, apart from the outcome.
struct ReviewApprovals: Equatable, Sendable {
    var enabled: Bool
    /// `not_required`, `pending` or `satisfied`.
    var result: String
    /// `low`, `medium` or `high`; nil without a policy.
    var tier: String?
    var required: Int
    var valid: Int
    var missing: Int
    /// The server's own account of the requirement, shown as it is.
    var explanation: String?
    /// The head the requirement is for, which an approval names; and whether a review that has ended covers it.
    var headSha: String?
    var reviewCurrent: Bool
    /// What set the tier (ReviewApprovalsLogic.swift), why the requirement stands as it does, and every approval on record.
    var riskReasons: [RiskReason]
    var reasons: [ReviewReason]
    var approvals: [ReviewApproval]

    init?(_ j: JSON) {
        guard j.isObject, let result = j["result"].nonEmpty else { return nil }
        enabled = j["enabled"].is(true)
        self.result = result
        tier = j["tier"].nonEmpty
        required = j["required"].truncatedInt ?? 0
        valid = j["valid"].truncatedInt ?? 0
        missing = j["missing"].truncatedInt ?? 0
        explanation = j["explanation"].nonEmpty
        headSha = j["headSha"].nonEmpty
        reviewCurrent = j["reviewCurrent"].is(true)
        riskReasons = RiskReason.list(j["risk"]["reasons"])
        reasons = ReviewReason.list(j["reasons"])
        approvals = j["approvals"].items.compactMap(ReviewApproval.init)
    }
    /// Shown while a policy is on and the change's tier asks for approvals, or approvals are on record: a push that
    /// lowered the tier leaves the earlier ones listed.
    var shown: Bool { enabled && (result != "not_required" || !approvals.isEmpty) }
    /// "1 of 2 approvals · high risk", or "None needed · low risk" when the tier asks for none.
    var line: String {
        var parts = [result == "not_required" ? "None needed" : "\(valid) of \(required) approval\(required == 1 ? "" : "s")"]
        if let tier { parts.append("\(tier) risk") }
        return parts.joined(separator: " \u{00B7} ")
    }
    var tone: RowTone { result == "satisfied" ? .ok : result == "not_required" ? .muted : .warn }
}

/// The review rounds the pull request has used; the server puts no limit on them.
struct ReviewRounds: Equatable, Sendable {
    var used: Int

    init?(_ j: JSON) {
        guard j.isObject, let used = j["used"].truncatedInt else { return nil }
        self.used = used
    }
    /// "1 round", "4 rounds".
    var line: String { "\(used) round\(used == 1 ? "" : "s")" }
}

/// A pull request's review outcome, with its rounds, security pass and approvals.
struct ReviewOutcome: Equatable, Sendable {
    var outcome: ReviewOutcomeKind
    var reasons: [ReviewReason]
    /// The pull request moved on from the reviewed revision; a stale outcome is never passed.
    var stale: Bool
    /// The outcome passed and the approvals are not pending.
    var ready: Bool
    /// The project publishes the outcome as a commit status (`enforceReviewOutcome`), and whether GitHub carries it yet.
    var enforced: Bool
    var published: Bool
    /// Why GitHub refused the commit status the last time, and whether it is tried again by itself.
    var statusError: String?
    var statusRetried: Bool
    var security: ReviewSecurity?
    var approvals: ReviewApprovals?
    var rounds: ReviewRounds?

    /// What `state(_:over:)` keeps; nil while the server has sent no outcome (an older server, or nothing read yet).
    init?(_ state: JSON) {
        let o = state["reviewOutcome"]
        guard o.isObject, let outcome = o["outcome"].string.flatMap(ReviewOutcomeKind.init) else { return nil }
        self.outcome = outcome
        reasons = ReviewReason.list(o["reasons"])
        stale = o["stale"].is(true)
        ready = o["ready"].is(true)
        enforced = o["enforced"].is(true)
        published = o["status"]["published"].is(true)
        statusError = o["status"]["error"].nonEmpty
        statusRetried = !o["status"]["retryAt"].isNull
        security = ReviewSecurity(o["security"])
        approvals = ReviewApprovals(o["approvals"])
        rounds = ReviewRounds(state["reviewRounds"])
    }

    /// Which answer the outcome is taken from, and so what it replaces.
    enum Source: Sendable {
        /// A read of the reviews, or the snapshot one left: it replaces both, and lacking one means there is none.
        case read
        /// A verdict save: its outcome replaces the kept one, and without one (the server could not compute it) the kept
        /// one no longer holds; the rounds are kept.
        case verdict
        /// An approval recorded or withdrawn: its outcome replaces the kept one, or, without one, its requirement replaces
        /// the kept outcome's approvals; the rounds are kept.
        case approval
        /// Any other save, which answers neither: both are kept.
        case other
    }

    /// What the answer to the write named `call` replaces of the kept outcome and rounds.
    static func source(after call: String) -> Source {
        switch call {
        case "update_code_review_finding", "update_code_review_decision": return .verdict
        case "approve_pull", "withdraw_pull_approval": return .approval
        default: return .other
        }
    }

    /// The outcome and rounds to keep after `answer` from `source`, over what `previous` kept.
    static func state(_ answer: JSON, from source: Source = .read, over previous: JSON = .null) -> JSON {
        func object(_ j: JSON) -> JSON { j.isObject ? j : .null }
        var kept: JSON = [:]
        switch source {
        case .read: kept["reviewOutcome"] = object(answer["reviewOutcome"]); kept["reviewRounds"] = object(answer["reviewRounds"])
        case .verdict: kept["reviewOutcome"] = object(answer["reviewOutcome"]); kept["reviewRounds"] = previous["reviewRounds"]
        case .approval:
            kept = previous.isObject ? previous : [:]
            if answer["reviewOutcome"].isObject {
                kept["reviewOutcome"] = answer["reviewOutcome"]
            } else if answer["approvals"].isObject, kept["reviewOutcome"].isObject {
                var outcome = kept["reviewOutcome"]
                outcome["approvals"] = answer["approvals"]
                kept["reviewOutcome"] = outcome
            }
        case .other: return previous
        }
        return kept["reviewOutcome"].isObject || kept["reviewRounds"].isObject ? kept : .null
    }

    /// What blocks or explains the outcome, the blocking ones first; the notes, which only inform, after them.
    var listedReasons: [ReviewReason] { reasons.filter { !$0.isNote } + reasons.filter(\.isNote) }
    /// Why the outcome is out of date, when it is.
    var staleNote: String? { stale ? "The pull request moved on from the reviewed revision." : nil }
    /// A project that enforces the outcome on GitHub, whose commit status GitHub does not carry: not yet, being retried
    /// after a refusal, or refused for good.
    var statusNote: String? {
        guard enforced, !published else { return nil }
        guard let statusError else { return "Not yet published to GitHub as the briareus/code-review status." }
        return statusRetried ? "Publishing the briareus/code-review status failed and is being retried: \(statusError)"
                             : "GitHub refused the briareus/code-review status, and it is not retried: \(statusError)"
    }
    /// Said once the review passed and the approvals it needs are in; CI and GitHub's own rules still apply to the merge.
    var readyNote: String? { ready ? "Review passed and the approvals it needs are in." : nil }
}
