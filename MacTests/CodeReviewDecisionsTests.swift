// The verdicts standing on a pull request's claims, and what ruling on one directly needs and sends.
import XCTest
@testable import BriareusMacCore

final class CodeReviewDecisionsTests: XCTestCase {
    private let decisions = CodeReviewDecision.parse(j(#"""
    {"decisions":[
      {"id":1,"findingRef":"F1","threadId":"T1","title":"Null total","filePath":"src/a.ts","line":40,"verdict":"fix","verification":"confirmed","rationale":"It crashes"},
      {"id":2,"findingRef":"F2","filePath":"src/b.ts","verdict":null,"supersededBy":"T9"},
      {"findingRef":"F3"},{"id":4}]}
    """#))!

    func testParsesWhatStandsOnEachClaim() {
        XCTAssertEqual(decisions.map(\.id), [1, 2])
        XCTAssertEqual(decisions.map(\.title), ["Null total", "F2"])
        XCTAssertEqual(decisions.map(\.location), ["src/a.ts:40", "src/b.ts"])
        XCTAssertEqual(decisions.map(\.superseded), [false, true])
        XCTAssertEqual(decisions[0].verdict, .fix)
        XCTAssertNil(decisions[1].verdict)
        XCTAssertNil(CodeReviewDecision.parse(j(#"{"error":"x"}"#)))
    }

    func testLeavingAClaimUnfixedAsksForEvidenceAndAReasonOfItsOwn() {
        var edit = CodeReviewDecisionEdit(decisions[0])
        XCTAssertFalse(edit.canSave)
        edit.verdict = .dismiss
        // The reason standing argued for fixing it.
        XCTAssertFalse(edit.canSave)
        XCTAssertNotNil(edit.hint)
        edit.rationale = "The total is never null here"
        XCTAssertTrue(edit.canSave)
        XCTAssertNil(edit.hint)
        edit.verification = .plausible
        XCTAssertFalse(edit.canSave)
        edit.verdict = .optional
        XCTAssertTrue(edit.canSave)
        edit.verification = nil
        XCTAssertFalse(edit.canSave)
        edit.verdict = .fix; edit.rationale = ""
        XCTAssertTrue(edit.canSave)
        edit.verdict = nil
        XCTAssertFalse(edit.canSave)
        edit.verdict = .fix; edit.rationale = String(repeating: "x", count: CodeReviewDecisionEdit.rationaleLimit + 1)
        XCTAssertFalse(edit.canSave)
    }

    func testTheRulingCarriesTheClaimsFindingInTheGoverningReview() {
        var edit = CodeReviewDecisionEdit(decisions[0])
        edit.verdict = .optional; edit.verification = .plausible; edit.rationale = " Later "
        func send(_ reviews: String, governing: Int? = nil) -> JSON? {
            edit.arguments(repo: "o/r", number: 5, decisions: decisions, reviews: j(reviews), governing: governing)
        }
        let base: JSON = ["repo": "o/r", "pr": 5, "decisionId": 1, "verdict": "optional", "verification": "plausible", "rationale": "Later"]
        XCTAssertEqual(send("[]"), base)
        var withFinding = base
        withFinding["findingId"] = 77
        // By its reference, by its thread, or by the earlier thread a suppressed finding stands for.
        for finding in [#"{"id":77,"findingRef":"F1"}"#, #"{"id":77,"threadId":"T1"}"#, #"{"id":77,"reconciliation":"suppressed","priorThreadId":"T1"}"#] {
            XCTAssertEqual(send(#"[{"id":9,"status":"completed","findings":[{"id":1,"findingRef":"F8"},\#(finding)]}]"#), withFinding, finding)
        }
        XCTAssertEqual(send(#"[{"id":9,"status":"completed","findings":[{"id":77,"reconciliation":"new","priorThreadId":"T1"}]}]"#), base)
        // The review the outcome was computed from counts, not the newest; while it runs it still owns its findings.
        let two = #"[{"id":10,"status":"running","findings":[{"id":77,"findingRef":"F1"}]},{"id":9,"status":"completed","findings":[]}]"#
        XCTAssertNil(send(two))
        XCTAssertEqual(send(two, governing: 9), base)
    }
}
