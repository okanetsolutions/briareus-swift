// The forms an Admin token has for the server itself: what each CI runner group costs an hour (`/settings/ci-rates`), which
// prices the CI/CD statistics, and the jobs it runs over a project, its checkout's update and its main database's backup
// (`/settings/projects/{id}/update` and `/backup`). No UI here.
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
    private(set) var rows: [Row]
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

    func text(of group: String) -> String { rows.first { $0.group == group }?.text ?? "" }
    /// Takes what was typed for a group; one that is not listed is left out.
    mutating func type(_ text: String, for group: String) {
        if let i = rows.firstIndex(where: { $0.group == group }) { rows[i].text = text }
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

/// A job the server runs over a project, and what its row in the project's settings says.
enum ProjectJob: String, CaseIterable, Identifiable, Sendable {
    /// Its local checkout pulls its branch and runs its update commands, by itself after a merge.
    case update
    /// Its main database is dumped and uploaded, by itself once a day.
    case backup

    var id: String { rawValue }
    var statusCall: String { self == .update ? "project_update" : "project_backup" }
    var runCall: String { self == .update ? "run_project_update" : "run_project_backup" }
    var title: String { self == .update ? "Local checkout" : "Main database backup" }
    var neverRun: String { self == .update ? "has not updated itself yet" : "has not run yet" }
    var runTitle: String { self == .update ? "Update now" : "Back up now" }
    var runningTitle: String { self == .update ? "Updating\u{2026}" : "Backing up\u{2026}" }
    var hint: String {
        self == .update ? "Pull its branch and run its update commands" : "Back up the main database and upload it to R2"
    }
    /// What it asks before it starts; nil when it starts at once.
    var confirmation: (title: String, detail: String, button: String)? {
        guard self == .backup else { return nil }
        return ("Back up the main database?", "The server will create a backup of this project's main database and upload it to R2.", "Back up")
    }
}

/// How a job over a project last went, or how it is going.
struct ProjectRunStatus: Equatable, Sendable {
    let state: String
    /// What its commands printed.
    let output: String?
    /// The branch pulled, the commits it moved between and why it ended so, in the order the line says them.
    private let details: [String]
    private let finishedAt: Date?

    /// Nil when it has never run.
    init?(_ j: JSON) {
        guard let state = j["state"].nonEmpty else { return nil }
        self.state = state
        output = j["output"].nonEmpty
        var details = [j["branch"].nonEmpty].compactMap { $0 }
        if let from = j["from"].nonEmpty, let to = j["to"].nonEmpty, from != to { details.append("\(from.prefix(7)) \u{2192} \(to.prefix(7))") }
        // While a backup runs the server still sends how the one before ended; one that waits says what it waits for.
        if state != "running" {
            if let reason = j["error"].nonEmpty ?? j["reason"].nonEmpty { details.append(reason) }
            finishedAt = j["finishedAt"].number.map { Date(timeIntervalSince1970: $0 / 1000) } ?? j["finishedAt"].string.flatMap(attentionDate)
        } else { finishedAt = nil }
        self.details = details
    }
    var isRunning: Bool { state == "running" || state == "waiting" }
    var failed: Bool { state == "failed" }
    /// "failed · mysqldump: access denied · 2h ago", "updated · main · 1a2b3c4 → 5d6e7f8 · 5m ago".
    func line(now: Date = Date()) -> String {
        ([state] + details + [finishedAt.map { formatRelative($0, now: now) }].compactMap { $0 }).joined(separator: " \u{00B7} ")
    }
}
