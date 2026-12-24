// A pull request's checks and commits as their routes answer them.
import XCTest
@testable import BriareusMacCore

final class PullDetailsLogicTests: XCTestCase {
    func testChecksLeadWithTheFailedThenTheRunning() throws {
        let checks = try XCTUnwrap(PullChecks(j(#"""
        {"checks":[{"name":"lint","status":"completed","conclusion":"success","startedAt":"2026-12-01T10:00:00Z","completedAt":"2026-12-01T10:01:20Z","url":"https://github.com/o/r/runs/1"},
                   {"name":"e2e","status":"in_progress"},
                   {"name":"unit","status":"completed","conclusion":"timed_out","failed":true,"url":"http://insecure.example"},
                   {"status":"queued"}],
         "warnings":["Legacy statuses were not read",""]}
        """#)))
        XCTAssertEqual(checks.checks.map(\.name), ["unit", "e2e", "lint"])
        XCTAssertEqual(checks.checks.map(\.tone), [.danger, .running, .ok])
        XCTAssertEqual(checks.checks.map(\.durationMs), [nil, nil, 80_000])
        XCTAssertEqual(checks.checks.map { $0.url != nil }, [false, false, true])
        XCTAssertEqual(checks.checks[0].detail, "timed out")
        XCTAssertTrue(checks.checks[2].detail.contains(formatDurationMs(80_000)))
        XCTAssertEqual(checks.warnings.count, 1)
        XCTAssertNil(PullChecks(j(#"{"error":"x"}"#)))
    }

    func testCommitPagesStayOnTheHeadTheFirstOneAnswered() throws {
        var commits = PullCommits(headSha: "h1")
        XCTAssertEqual(commits.arguments(repo: "o/r", number: 5), ["repo": "o/r", "pr": 5, "page": 1, "headSha": "h1"])
        XCTAssertTrue(commits.take(j(#"""
        {"pr":{"headSha":"h2","baseSha":"b1"},"nextPage":2,
         "commits":[{"sha":"abcdef0123","message":"Fix totals\n\nLong text","author":"ana","date":"2026-12-01T10:00:00Z","url":"https://github.com/o/r/commit/abcdef0123"},{"message":"no sha"}]}
        """#)))
        XCTAssertEqual(commits.commits.map(\.subject), ["Fix totals"])
        XCTAssertEqual(commits.commits[0].shortSha, "abcdef0")
        XCTAssertEqual(commits.arguments(repo: "o/r", number: 5), ["repo": "o/r", "pr": 5, "page": 2, "headSha": "h2", "baseSha": "b1"])
        // A repeated commit is listed once, and a page that names itself again ends the list.
        XCTAssertTrue(commits.take(j(#"{"commits":[{"sha":"abcdef0123"},{"sha":"ffff"}],"nextPage":2}"#)))
        XCTAssertEqual(commits.commits.map(\.sha), ["abcdef0123", "ffff"])
        XCTAssertFalse(commits.commits[1].subject.isEmpty)
        XCTAssertNil(commits.arguments(repo: "o/r", number: 5))
        XCTAssertFalse(commits.take(j(#"{"commits":[]}"#)))
    }
}
