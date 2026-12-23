// The search over the board's pull requests, on top of its pickers, and the code review button a row shows.
import XCTest
@testable import BriareusMacCore

final class PullSearchTests: XCTestCase {
    private let pulls = PullSummary.parseList(j(#"""
    [{"number":12,"title":"Guest checkout","branch":"feat/guest","author":"Ana","labels":["needs review"]},
     {"number":123,"title":"FacturaciÓn","branch":"fix/totals","author":"luis"},
     {"number":7,"title":"Checkout totals"}]
    """#))
    private func found(_ query: String) -> [Int] { pulls.filter { pullSearchMatches($0, query) }.map(\.number) }

    func testKeepsThePullsHoldingEveryWord() {
        XCTAssertEqual(found(""), [12, 123, 7])
        XCTAssertEqual(found("  "), [12, 123, 7])
        XCTAssertEqual(found("CHECKOUT"), [12, 7])
        XCTAssertEqual(found("facturación"), [123])
        // By number, with or without its #.
        XCTAssertEqual(found("#12"), [12, 123])
        XCTAssertEqual(found("#7"), [7])
        // Branch, author and label; the words need not be in one field, nor in order.
        XCTAssertEqual(found("feat/"), [12])
        XCTAssertEqual(found("LUIS"), [123])
        XCTAssertEqual(found("needs review"), [12])
        XCTAssertEqual(found("ana  checkout"), [12])
        XCTAssertEqual(found("ana totals"), [])
    }

    func testNarrowsWhatThePickersShow() {
        var filter = BoardFilter()
        XCTAssertFalse(PullListing(pulls, filter: filter, query: " ").narrowed)
        filter[.author] = "ana"
        let both = PullListing(pulls, filter: filter, query: "checkout")
        XCTAssertEqual(both.shown.map(\.number), [12])
        XCTAssertEqual(both.total, 3)
        XCTAssertTrue(both.narrowed)
        let texts = [PullListing([], filter: filter, query: "x"), PullListing(pulls, filter: filter, query: "luis"),
                     PullListing(pulls, filter: filter, query: "")].map(\.emptyText)
        XCTAssertEqual(Set(texts).count, 3)
    }

    // MARK: - The code review button

    private func action(_ id: String) -> BoardAction { BoardAction.offered(catalog: .null, pull: nil, failedChecks: 1).first { $0.id == id }! }

    func testTheReviewButtonFollowsTheReview() {
        let running = Session.parseList(j(#"[{"id":"a","status":"running","activity":"review","startedOnPr":7}]"#))!
        let runs = BoardPullRuns.byPull(running)[7]!
        XCTAssertEqual(ReviewPill(action("review"), starting: false, runs: BoardPullRuns()), .offer)
        XCTAssertEqual(ReviewPill(action("review"), starting: true, runs: BoardPullRuns()), .starting)
        XCTAssertEqual(ReviewPill(action("review"), starting: false, runs: runs), .reviewing)
        XCTAssertNil(ReviewPill(action("fix-checks"), starting: true, runs: runs))
    }

    func testOnlyAnActiveReviewCountsAsReviewing() {
        let sessions = Session.parseList(j(#"""
        [{"id":"a","status":"idle","activity":"review","startedOnPr":7},{"id":"b","status":"running","activity":"fix","startedOnPr":7}]
        """#))!
        XCTAssertFalse(BoardPullRuns(sessions, number: 7).reviewing)
        XCTAssertEqual(BoardPullRuns.byPull(sessions)[7], BoardPullRuns(sessions, number: 7))
    }

    func testAStartedSessionJoinsTheListOnce() {
        let sessions = Session.parseList(j(#"[{"id":"a","status":"idle"},{"id":"b","status":"idle"}]"#))!
        let next = sessionsAdding(j(#"{"id":"a","status":"queued"}"#), to: sessions)
        XCTAssertEqual(next.map(\.id), ["b", "a"])
        XCTAssertEqual(next.last?.status, "queued")
        XCTAssertEqual(sessionsAdding(.null, to: sessions), sessions)
    }
}
