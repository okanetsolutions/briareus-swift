// A security pass in full, a stored review's own, and the passes of many pull requests ranked worst first.
import XCTest
@testable import BriareusMacCore

final class ReviewSecurityLogicTests: XCTestCase {
    private let full = #"""
    {"policy":"advisory","result":"failed","requiredByRisk":"high","stage":"completed","headSha":"1a2b3c4d5e","stale":true,
     "counts":{"findings":3,"fix":1,"dismissed":2},
     "coverage":{"findings":4,"widened":["app/Auth","routes"],
       "categories":[{"id":"untrusted_input","applicable":true,"findings":1,"assessment":"Reads the query"},{"id":"secrets","applicable":false},{"id":"isolation","applicable":true}],
       "entries":[{"title":"Injection","severity":"high","filePath":"app/x.php","startLine":12,"claim":"f-3"},{"severity":"low"},{"title":"Open","filePath":"b.php"}],
       "claims":[{"findingRef":"f-1","status":"fixed","evidence":"Guard added"},{"findingRef":"f-3","status":"stands"},{"status":"fixed"}]}}
    """#

    func testTheWholePassIsRead() throws {
        let s = try XCTUnwrap(ReviewSecurity(j(full)))
        XCTAssertTrue(s.riskNote?.contains("high") == true)
        XCTAssertTrue(s.scopeLine?.contains("1a2b3c4") == true)
        XCTAssertFalse(s.scopeLine?.contains("1a2b3c4d") == true)
        // Only the counts that are not zero are said.
        XCTAssertEqual(s.findingsLine?.components(separatedBy: " \u{00B7} ").count, 3)
        XCTAssertEqual(s.claimsLine?.components(separatedBy: " \u{00B7} ").count, 2)
        let coverage = try XCTUnwrap(s.coverage)
        XCTAssertEqual(coverage.categories.map(\.tone), [.warn, .muted, .ok])
        XCTAssertEqual(coverage.categories[0].title, "Untrusted input")
        XCTAssertEqual(coverage.entries.map(\.location), ["app/x.php:12", "b.php"])
        XCTAssertEqual(coverage.entries.first?.claim, "f-3")
        XCTAssertEqual(coverage.recorded, 4)
        XCTAssertEqual(coverage.claims.map(\.tone), [.ok, .warn])
        XCTAssertEqual(coverage.widened, "app/Auth, routes")
        XCTAssertTrue(coverage.examined)
    }

    func testAPassThatHasNotRunSaysNothingOfFindings() throws {
        let s = try XCTUnwrap(ReviewSecurity(j(#"{"policy":"required","result":"not_run"}"#)))
        XCTAssertNil(s.findingsLine); XCTAssertNil(s.scopeLine); XCTAssertNil(s.claimsLine); XCTAssertNil(s.riskNote); XCTAssertNil(s.coverage)
        // One that completed with none says so.
        XCTAssertNotNil(ReviewSecurity(j(#"{"result":"passed","coverage":{}}"#))?.findingsLine)
    }

    func testAReviewHasItsOwnPassOnlyWhenItRanOne() {
        XCTAssertNil(ReviewSecurity(ofReview: j(#"{"id":1}"#)))
        XCTAssertNil(ReviewSecurity(ofReview: j(#"{"security":{"result":"not_required"}}"#)))
        XCTAssertNotNil(ReviewSecurity(ofReview: j(#"{"security":{"result":"not_required","stage":"completed"}}"#)))
        XCTAssertEqual(CodeReview(j(#"{"id":1,"security":{"result":"failed"}}"#))?.security?.result, "failed")
    }

    func testPullRequestsAreListedWorstFirst() {
        func pull(_ repo: String, _ number: Int, _ result: String?, read: Bool = true) -> SecurityPull {
            SecurityPull(repo: repo, number: number, title: "", read: read, security: result.flatMap { ReviewSecurity(["result": .string($0)]) })
        }
        let pulls = [pull("o/b", 1, "passed"), pull("o/a", 9, nil, read: false), pull("o/b", 2, "failed"), pull("o/a", 3, "not_required"),
                     pull("o/a", 4, "failed"), pull("o/a", 5, nil), pull("o/a", 2, "odd")]
        XCTAssertEqual(SecurityPull.listed(pulls).map(\.id), ["o/a#4", "o/b#2", "o/a#5", "o/a#2", "o/b#1", "o/a#9"])
        XCTAssertEqual(SecurityPull.summary(pulls)?.components(separatedBy: " \u{00B7} ").first?.hasPrefix("2 "), true)
        XCTAssertEqual(SecurityPull.summary(pulls)?.components(separatedBy: " \u{00B7} ").count, 5)
        XCTAssertNil(SecurityPull.summary([pull("o/a", 9, nil, read: false)]))
    }

    func testAPullRequestSaysWhatHoldsItBackOrWhyItHasNoResult() {
        var pull = SecurityPull(repo: "o/a", number: 1, title: "")
        let unread = pull.missing
        pull.read = true
        let unanswered = pull.missing
        pull.error = "refused"
        XCTAssertEqual(pull.missing, "refused")
        XCTAssertEqual(Set([unread, unanswered, pull.missing].compactMap { $0 }).count, 3)
        XCTAssertNil(pull.blocker)
        // A note holds nothing back, so the reason after it is the one said.
        pull.security = ReviewSecurity(j(#"{"result":"failed","reasons":[{"code":"late","effect":"note"},{"code":"open_claim","effect":"failed"}]}"#))
        XCTAssertNil(pull.missing)
        XCTAssertEqual(pull.blocker?.code, "open_claim")
    }
}
