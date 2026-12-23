// The parts of a pull request read on their own: each check on its head commit (`GET /pulls/{number}/checks`) and its
// commits, a page at a time (`GET /pulls/{number}/commits`). Parsed here with the words their rows show.
import Foundation

/// A check run or commit status on the pull request's head.
struct PullCheck: Equatable, Sendable {
    var name: String
    var status: String
    var conclusion: String?
    var failed: Bool
    /// Its details page, when it is one a browser may open.
    var url: String?
    var durationMs: Double?

    init?(_ j: JSON) {
        guard let name = j["name"].nonEmpty else { return nil }
        self.name = name
        status = j["status"].string ?? ""
        conclusion = j["conclusion"].nonEmpty
        failed = j["failed"].is(true)
        url = j["url"].string.flatMap { safeWebURL($0) ? $0 : nil }
        if let start = boardDateParse(j["startedAt"].string), let end = boardDateParse(j["completedAt"].string), end >= start {
            durationMs = end.timeIntervalSince(start) * 1000
        }
    }

    /// "success · 1m 20s", or how far along it is.
    var detail: String {
        let state = (conclusion ?? status).replacingOccurrences(of: "_", with: " ")
        return durationMs.map { "\(state) \u{00B7} \(formatDurationMs($0))" } ?? state
    }
    var tone: RowTone {
        if failed { return .danger }
        if conclusion == nil { return .running }
        return conclusion == "success" ? .ok : .muted
    }
}

/// The head's checks and what the server could not read of them. The failed ones lead, then those still running.
struct PullChecks: Equatable, Sendable {
    var checks: [PullCheck]
    var warnings: [String]

    init?(_ answer: JSON) {
        guard answer["checks"].isArray else { return nil }
        let all = answer["checks"].items.compactMap(PullCheck.init)
        let running = all.filter { !$0.failed && $0.conclusion == nil }
        checks = all.filter(\.failed) + running + all.filter { !$0.failed && $0.conclusion != nil }
        warnings = answer["warnings"].strings.filter { !$0.isEmpty }
    }
}

struct PullCommit: Equatable, Sendable, Identifiable {
    var sha: String
    var message: String
    var author: String
    var date: Date?
    var url: String?
    var id: String { sha }

    init?(_ j: JSON) {
        guard let sha = j["sha"].nonEmpty else { return nil }
        self.sha = sha
        message = j["message"].string ?? ""
        author = j["author"].string ?? ""
        date = boardDateParse(j["date"].string)
        url = j["url"].string.flatMap { safeWebURL($0) ? $0 : nil }
    }
    /// The message's first line.
    var subject: String { message.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Commit" }
    var shortSha: String { String(sha.prefix(7)) }
    /// "ana · Dec 3, 10:15".
    func detail(now: Date = Date()) -> String {
        [author.isEmpty ? nil : author, date.map { formatEventTime($0, now: now) }].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }
}

/// The commits read so far. The later pages are pinned to the head and base the first one answered for, so a push
/// meanwhile is refused instead of mixing two histories.
struct PullCommits: Equatable, Sendable {
    private(set) var commits: [PullCommit] = []
    private(set) var nextPage: Int? = 1
    private var headSha: String?
    private var baseSha: String?

    /// Starts at the head the pull request was read at.
    init(headSha: String?) { self.headSha = headSha }

    /// What the next page is asked with; nil once every page is read.
    func arguments(repo: String, number: Int) -> JSON? {
        guard let nextPage else { return nil }
        var args: JSON = ["repo": .string(repo), "pr": JSON(number), "page": JSON(nextPage)]
        if let headSha { args["headSha"] = .string(headSha) }
        if let baseSha { args["baseSha"] = .string(baseSha) }
        return args
    }
    /// Adds the page just read; false when the answer is not one.
    mutating func take(_ answer: JSON) -> Bool {
        guard answer["commits"].isArray, let page = nextPage else { return false }
        let known = Set(commits.map(\.sha))
        commits += answer["commits"].items.compactMap(PullCommit.init).filter { !known.contains($0.sha) }
        nextPage = answer["nextPage"].int32.flatMap { $0 > page ? $0 : nil }
        headSha = answer["pr"]["headSha"].nonEmpty ?? headSha
        baseSha = answer["pr"]["baseSha"].nonEmpty ?? baseSha
        return true
    }
}
