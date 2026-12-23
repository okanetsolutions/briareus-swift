// A pull request's checks and commits as their routes answer them, and its project's review quality.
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
        XCTAssertEqual(commits.commits[1].subject, "Commit")
        XCTAssertNil(commits.arguments(repo: "o/r", number: 5))
        XCTAssertFalse(commits.take(j(#"{"commits":[]}"#)))
    }

    func testReviewQualityReadsTheWindow() throws {
        let quality = try XCTUnwrap(ReviewQuality(j(#"""
        {"quality":{"since":"2026-11-10T12:00:00Z","until":"2026-12-10T12:00:00Z",
         "reviews":{"total":20},"rounds":{"perPull":{"1":5,"2":3,"3":2,"4+":1}},
         "dispositions":{"claims":14,"unruled":2,"byVerdict":{"fix":7,"optional":4,"dismiss":1}},
         "repeats":{"findings":15,"byReconciliation":{"adopted":2,"suppressed":3,"revisit":4}},
         "cost":{"usd":12.34,"estimated":true},
         "waiting":{"verdicts":{"medianMs":120000},"approvals":{"medianMs":null},"now":{"forApproval":{"count":8}}},
         "caveats":["Two reviews without a price"]}}
        """#)))
        XCTAssertEqual(quality.lines.count, 6)
        XCTAssertTrue(quality.lines[0].hasPrefix("2026-11-10 to 2026-12-10"))
        for (line, values) in zip(quality.lines, [["20"], ["14", "7", "4", "1", "2"], ["5", "3", "2", "1"], ["15", "2", "3", "4"], ["12.34"], ["2m 0s", "\u{2014}", "8"]]) {
            for value in values { XCTAssertTrue(line.contains(value), line) }
        }
        XCTAssertEqual(quality.caveats, ["Two reviews without a price"])
        XCTAssertNil(ReviewQuality(j("{}")))
    }

    func testAnArchiveIsNamedAfterItsRepositoryAndCommit() {
        XCTAssertEqual(repoArchiveName(repo: "o/briareus", ref: String(repeating: "a1b2c3d4", count: 5)), "briareus-a1b2c3d.tar.gz")
        XCTAssertEqual(repoArchiveName(repo: "o/briareus", ref: "feat/x:y"), "briareus-feat_x_y.tar.gz")
    }
}
