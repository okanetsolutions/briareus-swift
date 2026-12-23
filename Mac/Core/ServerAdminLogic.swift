// The forms an Admin token has for the server itself: what each CI runner group costs an hour (`/settings/ci-rates`), which
// prices the CI/CD statistics, and a project's main database backup (`/settings/projects/{id}/backup`). No UI here.
import Foundation

/// The rates being edited: every runner group seen in the statistics or already priced, each with its text.
struct CIRatesForm: Equatable, Sendable {
    struct Row: Equatable, Sendable, Identifiable {
        var group: String
        /// The cost of a runner-hour as typed; blank leaves the group unpriced, 0 makes it free.
        var text: String
        var id: String { group }

        /// Nil while the text is not a rate; a blank one is none.
        var isValid: Bool { text.cTrimmed.isEmpty || rate != nil }
        /// The number typed, with a comma or a point for the decimals.
        var rate: Double? {
            Double(text.cTrimmed.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        }
    }
    let currency: String
    var rows: [Row]
    private let saved: [Row]

    /// `rates` is the `ci_rates` answer and `stats` the CI statistics naming the groups that ran; nil when it is not one.
    init?(rates: JSON, stats: JSON) {
        guard rates["groups"].isObject, let currency = rates["currency"].nonEmpty else { return nil }
        self.currency = currency
        let seen = stats["runnerGroups"].items.compactMap { $0["runnerGroup"].nonEmpty }
        rows = Set(seen + rates["groups"].keys).sorted().map { group in
            Row(group: group, text: rates["groups"][group].number.map(Self.text) ?? "")
        }
        saved = rows
    }
    private static func text(_ rate: Double) -> String {
        rate == rate.rounded() && abs(rate) < 1e9 ? String(Int(rate)) : String(rate)
    }

    var isDirty: Bool { rows != saved }
    /// The first group whose text is not a rate.
    var invalidGroup: String? { rows.first { !$0.isValid }?.group }
    var canSave: Bool { isDirty && invalidGroup == nil }
    /// Every rate, since saving replaces them all.
    var arguments: JSON {
        var groups: JSON = [:]
        for row in rows { if let rate = row.rate { groups[row.group] = .number(rate) } }
        return ["currency": .string(currency), "groups": groups]
    }
}

/// How a server job over a project (its checkout's update, its database's backup) last went.
struct ProjectRunStatus: Equatable, Sendable {
    let state: String
    private let reason: String?
    private let finishedAt: Date?

    /// Nil when it has never run.
    init?(_ j: JSON) {
        guard let state = j["state"].nonEmpty else { return nil }
        self.state = state
        reason = j["error"].nonEmpty ?? j["reason"].nonEmpty
        finishedAt = j["finishedAt"].number.map { Date(timeIntervalSince1970: $0 / 1000) } ?? j["finishedAt"].string.flatMap(attentionDate)
    }
    var isRunning: Bool { state == "running" || state == "waiting" }
    var failed: Bool { state == "failed" }
    /// "failed · mysqldump: access denied · 2h ago".
    func line(now: Date = Date()) -> String {
        [state, reason, finishedAt.map { formatRelative($0, now: now) }].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }
}
