// How a project's code reviews have gone over a window (`GET /review-quality`): the verdicts, the rounds pull requests took,
// repeated findings, cost and how long reviews waited on people. Parsed here and worded as the lines the Review List shows.
import Foundation

struct ReviewQuality: Equatable, Sendable {
    /// The summary, a line per subject.
    var lines: [String]
    /// What the numbers do not say, in the server's words.
    var caveats: [String]

    init?(_ answer: JSON) {
        let q = answer["quality"]
        guard let since = q["since"].nonEmpty, let until = q["until"].nonEmpty else { return nil }
        func n(_ j: JSON) -> Int { j.int32 ?? 0 }
        func wait(_ j: JSON) -> String { j["medianMs"].number.map(formatDurationMs) ?? "\u{2014}" }
        let rulings = q["dispositions"], verdicts = rulings["byVerdict"], rounds = q["rounds"]["perPull"]
        let repeats = q["repeats"], kinds = repeats["byReconciliation"], cost = q["cost"], waiting = q["waiting"]
        let dot = " \u{00B7} "
        lines = [
            ["\(since.prefix(10)) to \(until.prefix(10))", "\(n(q["reviews"]["total"])) reviews"],
            ["\(n(rulings["claims"])) claims", "\(n(verdicts["fix"])) fix", "\(n(verdicts["optional"])) optional",
             "\(n(verdicts["dismiss"])) dismissed", "\(n(rulings["unruled"])) unruled"],
            ["Pull requests by rounds", "1: \(n(rounds["1"]))", "2: \(n(rounds["2"]))", "3: \(n(rounds["3"]))", "4+: \(n(rounds["4+"]))"],
            ["\(n(repeats["findings"])) findings", "\(n(kinds["adopted"])) adopted", "\(n(kinds["suppressed"])) suppressed",
             "\(n(kinds["revisit"])) revisited"],
            ["Review cost \(formatCost(cost["usd"].number ?? 0))" + (cost["estimated"].is(true) ? " (partly estimated)" : "")],
            ["Median wait", "verdict \(wait(waiting["verdicts"]))", "approval \(wait(waiting["approvals"]))",
             "\(n(waiting["now"]["forApproval"]["count"])) awaiting approval"],
        ].map { $0.joined(separator: dot) }
        caveats = q["caveats"].strings.filter { !$0.isEmpty }
    }
}
