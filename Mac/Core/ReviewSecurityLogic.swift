// A code review's security pass (the server's `SecurityReview`): the pull request's in `reviewOutcome.security` and each
// stored review's own in its `security`. Its result under the project's policy and why, and in full, the risk tier that
// asked for it, what it covered, how its findings stand, what it examined and the earlier claims it checked. Then the
// passes of many pull requests side by side, worst first, for the Mac's Security screen. No UI here.
import Foundation

struct ReviewSecurity: Equatable, Sendable {
    /// `off`, `advisory` or `required`.
    var policy: String
    /// `not_required`, `not_run`, `pending`, `incomplete`, `failed` or `passed`.
    var result: String
    /// Whether it keeps the outcome from passing: a required pass that has not passed.
    var blocking: Bool
    var reasons: [ReviewReason]
    /// The change's risk tier, when that and not the project's policy made the pass required.
    var requiredByRisk: String?
    /// `pending`, `running`, `completed` or `failed`, and the head it covered.
    var stage: String?
    var headSha: String?
    /// The pull request moved on from that head.
    var stale: Bool
    var counts: Counts
    /// What a completed pass left on record; nil before one.
    var coverage: Coverage?

    /// The security findings and how they stand.
    struct Counts: Equatable, Sendable {
        var findings: Int, fix: Int, optional: Int, dismissed: Int, suppressed: Int, unverified: Int
        init(_ j: JSON) {
            func count(_ key: String) -> Int { j[key].truncatedInt ?? 0 }
            findings = count("findings"); fix = count("fix"); optional = count("optional")
            dismissed = count("dismissed"); suppressed = count("suppressed"); unverified = count("unverified")
        }
    }
    struct Coverage: Equatable, Sendable {
        var categories: [Category]
        var entries: [Entry]
        /// How many findings it recorded; the server may list fewer.
        var recorded: Int
        var claims: [Claim]
        /// What an incremental pass widened to.
        var widened: String?

        init?(_ j: JSON) {
            guard j.isObject else { return nil }
            categories = j["categories"].items.compactMap(Category.init)
            entries = j["entries"].items.enumerated().compactMap { Entry($1, index: $0) }
            recorded = max(j["findings"].truncatedInt ?? 0, entries.count)
            claims = j["claims"].items.enumerated().compactMap { Claim($1, index: $0) }
            let parts = j["widened"].items.compactMap(\.nonEmpty)
            widened = j["widened"].nonEmpty ?? (parts.isEmpty ? nil : parts.joined(separator: ", "))
        }
        /// Anything beyond the findings, for the part that opens under them.
        var examined: Bool { !categories.isEmpty || !claims.isEmpty || widened != nil }
    }
    /// A kind of risk the pass looked at.
    struct Category: Equatable, Sendable, Identifiable {
        var id: String
        var assessment: String?
        var applicable: Bool
        var findings: Int
        init?(_ j: JSON) {
            guard let id = j["id"].nonEmpty else { return nil }
            self.id = id
            assessment = j["assessment"].nonEmpty
            applicable = j["applicable"].is(true)
            findings = j["findings"].truncatedInt ?? 0
        }
        /// "Untrusted input".
        var title: String {
            let words = id.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
        var line: String {
            !applicable ? "Does not apply" : findings == 0 ? "Applies" : "Applies \u{00B7} \(findings) finding\(findings == 1 ? "" : "s")"
        }
        var tone: RowTone { !applicable ? .muted : findings == 0 ? .ok : .warn }
    }
    /// A finding the pass recorded.
    struct Entry: Equatable, Sendable, Identifiable {
        var id: Int
        var title: String
        var severity: String?
        /// "app/x.php:12", or the file alone.
        var location: String?
        /// The earlier claim it raises again.
        var claim: String?
        init?(_ j: JSON, index: Int) {
            guard let title = j["title"].nonEmpty else { return nil }
            id = index
            self.title = title
            severity = j["severity"].nonEmpty
            let line = j["startLine"].truncatedInt ?? 0
            location = j["filePath"].nonEmpty.map { line > 0 ? "\($0):\(line)" : $0 }
            claim = j["claim"].nonEmpty
        }
    }
    /// An earlier claim the pass checked again: `fixed` or `stands`, and what shows it.
    struct Claim: Equatable, Sendable, Identifiable {
        var id: Int
        var finding: String
        var status: String?
        var evidence: String?
        init?(_ j: JSON, index: Int) {
            guard let finding = j["findingRef"].nonEmpty else { return nil }
            id = index
            self.finding = finding
            status = j["status"].nonEmpty; evidence = j["evidence"].nonEmpty
        }
        /// "f-12: fixed · Guard added".
        var line: String { "\(finding): \(status ?? "unchecked")" + (evidence.map { " \u{00B7} \($0)" } ?? "") }
        var tone: RowTone { status == "stands" ? .warn : status == "fixed" ? .ok : .muted }
    }

    init?(_ j: JSON) {
        guard j.isObject, let result = j["result"].nonEmpty else { return nil }
        policy = j["policy"].nonEmpty ?? "off"
        self.result = result
        blocking = j["blocking"].is(true)
        reasons = ReviewReason.list(j["reasons"])
        requiredByRisk = j["requiredByRisk"].nonEmpty
        stage = j["stage"].nonEmpty
        headSha = j["headSha"].nonEmpty
        stale = j["stale"].is(true)
        counts = Counts(j["counts"])
        coverage = Coverage(j["coverage"])
    }
    /// A stored review's own pass; nil when it has nothing of its own to show, as when the policy ran none in it.
    init?(ofReview review: JSON) {
        self.init(review["security"])
        if result == "not_required" && stage == nil { return nil }
    }

    /// Shown only when the project asks for a pass at all.
    var shown: Bool { result != "not_required" }
    /// "Passed", "Failed", "Not run", …, then "required" or "advisory".
    var line: String {
        let said: String
        switch result {
        case "passed": said = "Passed"
        case "failed": said = "Failed"
        case "not_run": said = "Not run"
        case "incomplete": said = "Incomplete"
        default: said = "Pending"
        }
        let held = policy == "required" || blocking ? "required" : policy == "off" ? "off" : "advisory"
        return "\(said) \u{00B7} \(held)"
    }
    /// Why the pass stands as it does, for showing under it: an advisory pass's reasons reach no outcome reason.
    var listedReasons: [ReviewReason] { reasons.filter { !$0.isNote } + reasons.filter(\.isNote) }
    var tone: RowTone {
        switch result {
        case "passed": return .ok
        case "failed": return .danger
        case "incomplete", "not_run": return .warn
        default: return .running
        }
    }

    // MARK: In full

    var riskNote: String? { requiredByRisk.map { "Required by this change's \($0) risk tier." } }
    /// "Pass completed on 1a2b3c4 · out of date"; nil when the server says neither the stage nor the head.
    var scopeLine: String? {
        let said: String?
        switch stage {
        case "completed": said = "Pass completed"
        case "running": said = "Pass running"
        case "failed": said = "Pass failed"
        case "pending": said = "Pass waiting to run"
        default: said = nil
        }
        guard said != nil || headSha != nil else { return nil }
        return (said ?? "No security pass ran") + (headSha.map { " on \($0.prefix(7))" } ?? "") + (stale ? " \u{00B7} out of date" : "")
    }
    /// "3 findings · 1 to fix · 1 dismissed", or that there are none once a pass completed; nil before one.
    var findingsLine: String? {
        guard counts.findings > 0 else { return coverage == nil ? nil : "No security findings" }
        let parts = [(counts.fix, "to fix"), (counts.optional, "optional"), (counts.dismissed, "dismissed"),
                     (counts.suppressed, "suppressed"), (counts.unverified, "unverified")]
        return (["\(counts.findings) finding\(counts.findings == 1 ? "" : "s")"] + parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" })
            .joined(separator: " \u{00B7} ")
    }
    /// "Earlier claims: 2 fixed · 1 still stands"; nil when the pass checked none.
    var claimsLine: String? {
        let claims = coverage?.claims ?? []
        let fixed = claims.filter { $0.status == "fixed" }.count, standing = claims.filter { $0.status == "stands" }.count
        let parts = [fixed > 0 ? "\(fixed) fixed" : nil, standing > 0 ? "\(standing) still stand\(standing == 1 ? "s" : "")" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : "Earlier claims: " + parts.joined(separator: " \u{00B7} ")
    }
}

// MARK: - Across pull requests

/// Where a pull request's security pass stands, worst first.
enum SecurityRank: Int, CaseIterable, Comparable, Sendable {
    case failed, unread, incomplete, notRun, pending, passed, off

    /// No result at all is not the same as a pass nobody asks for.
    init(_ security: ReviewSecurity?) {
        switch security?.result {
        case nil: self = .unread
        case "not_required": self = .off
        case "failed": self = .failed
        case "incomplete": self = .incomplete
        case "not_run": self = .notRun
        case "passed": self = .passed
        default: self = .pending
        }
    }
    var words: String {
        switch self {
        case .failed: return "failed"
        case .unread: return "could not be read"
        case .incomplete: return "incomplete"
        case .notRun: return "not run"
        case .pending: return "pending"
        case .passed: return "passed"
        case .off: return "not asked"
        }
    }
    static func < (a: SecurityRank, b: SecurityRank) -> Bool { a.rawValue < b.rawValue }
}

/// An open pull request on the Security screen, and what reading its pass answered.
struct SecurityPull: Equatable, Sendable, Identifiable {
    var repo: String
    var number: Int
    var title: String
    /// Its pass was asked for and answered, or refused with `error`.
    var read = false
    var security: ReviewSecurity?
    var error: String?
    var id: String { "\(repo)#\(number)" }
    var rank: SecurityRank { SecurityRank(security) }
    /// The first reason that holds its pass back.
    var blocker: ReviewReason? { security?.reasons.first { !$0.isNote } }
    /// Why there is no result to show; nil when there is one.
    var missing: String? { security != nil ? nil : !read ? "Not read yet" : error ?? "No review outcome from this server." }

    /// How many pull requests one look reads, each a request of its own.
    static let limit = 100

    /// Those to list, worst first and by project within a result, the ones not read yet last. One whose project asks for no
    /// pass is only counted.
    static func listed(_ pulls: [SecurityPull]) -> [SecurityPull] {
        pulls.filter { !$0.read || $0.rank != .off }.sorted { a, b in
            if a.read != b.read { return a.read }
            if a.read && a.rank != b.rank { return a.rank < b.rank }
            return a.repo != b.repo ? a.repo < b.repo : a.number < b.number
        }
    }
    /// "2 failed · 1 not run · 10 passed" of those read; nil while none is.
    static func summary(_ pulls: [SecurityPull]) -> String? {
        let read = pulls.filter(\.read)
        let parts = SecurityRank.allCases.compactMap { rank -> String? in
            let n = read.filter { $0.rank == rank }.count
            return n > 0 ? "\(n) \(rank.words)" : nil
        }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }
}
