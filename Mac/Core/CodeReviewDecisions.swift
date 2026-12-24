// The verdicts standing on a pull request's claims (`GET /pulls/{number}/code-review-decisions`), kept by the server past
// the review that gave them, and a person ruling on one directly (`PATCH .../code-review-decisions/{decisionId}`): the way
// to settle a claim no finding stands for any more. The words and evidence rules are the findings' (CodeReviewLogic.swift).
import Foundation

struct CodeReviewDecision: Equatable, Sendable, Identifiable {
    var id: Int
    /// The claim's reference, as its findings carry it.
    var findingRef: String
    /// The GitHub review thread it was raised in; nil for a finding that had none.
    var threadId: String?
    var title: String
    /// "src/app.ts:40", when the claim names a file.
    var location: String?
    var verdict: CodeReviewVerdict?
    var verification: CodeReviewVerification?
    var rationale: String?
    /// A later thread rules on the claim now, so this one is only history.
    var superseded: Bool

    init?(_ j: JSON) {
        guard let id = j["id"].truncatedInt, id > 0, let ref = j["findingRef"].nonEmpty else { return nil }
        self.id = id
        findingRef = ref
        threadId = j["threadId"].nonEmpty
        title = j["title"].nonEmpty ?? ref
        location = j["filePath"].nonEmpty.map { path in j["line"].truncatedInt.map { "\(path):\($0)" } ?? path }
        verdict = j["verdict"].string.flatMap(CodeReviewVerdict.init)
        verification = j["verification"].string.flatMap(CodeReviewVerification.init)
        rationale = j["rationale"].nonEmpty
        superseded = j["supersededBy"].nonEmpty != nil
    }
    /// The `code_review_decisions` answer; nil when it is not one.
    static func parse(_ answer: JSON) -> [CodeReviewDecision]? {
        answer["decisions"].array.map { $0.compactMap(CodeReviewDecision.init) }
    }

    /// The id of the claim's finding in `review`, as the server lists it, when it has one. A suppressed finding can stand
    /// for the thread an earlier round raised without having one of its own.
    func finding(in review: JSON, among decisions: [CodeReviewDecision]) -> Int? {
        let threads = Set(decisions.filter { $0.findingRef == findingRef }.compactMap(\.threadId))
        return review["findings"].items.first { finding in
            if finding["findingRef"].string == findingRef { return true }
            let thread = finding["threadId"].nonEmpty
                ?? (finding["reconciliation"].string == "suppressed" ? finding["priorThreadId"].nonEmpty : nil)
            return thread.map(threads.contains) ?? false
        }?["id"].truncatedInt
    }
}

/// A person ruling on one claim: the verdict, how well it is established and why.
struct CodeReviewDecisionEdit: Equatable, Sendable, Identifiable {
    let decision: CodeReviewDecision
    var id: Int { decision.id }
    var verdict: CodeReviewVerdict?
    var verification: CodeReviewVerification?
    var rationale: String

    init(_ decision: CodeReviewDecision) {
        self.decision = decision
        verdict = decision.verdict
        verification = decision.verification
        rationale = decision.rationale ?? ""
    }

    /// The server keeps at most this much of a reason.
    static let rationaleLimit = 10_000

    /// The reason standing argued for the verdict it came with, so another verdict asks for one of its own.
    private var hasReason: Bool {
        let said = rationale.cTrimmed
        return !said.isEmpty && (verdict == decision.verdict || said != (decision.rationale ?? "").cTrimmed)
    }
    var isDirty: Bool {
        verdict != decision.verdict || verification != decision.verification || rationale.cTrimmed != (decision.rationale ?? "").cTrimmed
    }
    /// Not fixing a claim says why and on what evidence; a decision always carries a verdict.
    var canSave: Bool {
        guard let verdict, isDirty, rationale.cTrimmed.utf16.count <= Self.rationaleLimit else { return false }
        return verdict == .fix || (hasReason && CodeReviewVerification.settles(verdict, verification))
    }
    /// What it still lacks, in a line; nil when nothing.
    var hint: String? {
        if let verdict, !CodeReviewVerification.settles(verdict, verification) {
            return verdict == .dismiss ? "A dismissed claim has to be confirmed refuted." : "Say how well it is established."
        }
        if verdict == .optional || verdict == .dismiss, !hasReason { return "A claim left unfixed says why." }
        return nil
    }

    /// `reviews` is the `code_reviews` list and `governing` the review the outcome was computed from (else the newest).
    /// The claim's finding there goes with the ruling. Nil while that review is still running and holds the claim: its own
    /// verify step has not finished with it.
    func arguments(repo: String, number: Int, decisions: [CodeReviewDecision], reviews: JSON, governing: Int?) -> JSON? {
        guard let verdict else { return nil }
        let review = governing.map { id in reviews.items.first { $0["id"].truncatedInt == id } ?? .null } ?? reviews[0]
        var args: JSON = ["repo": .string(repo), "pr": JSON(number), "decisionId": JSON(id), "verdict": .string(verdict.rawValue),
                          "verification": JSON(verification?.rawValue)]
        if let finding = decision.finding(in: review, among: decisions) {
            guard review["status"].string == "completed" else { return nil }
            args["findingId"] = JSON(finding)
        }
        let said = rationale.cTrimmed
        args["rationale"] = said.isEmpty ? .null : .string(said)
        return args
    }
}
