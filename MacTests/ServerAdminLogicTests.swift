// The server's CI rates form and how a project's jobs went.
import XCTest
@testable import BriareusMacCore

final class ServerAdminLogicTests: XCTestCase {
    func testRatesListEveryGroupAndSendOnlyThePriced() throws {
        var form = try XCTUnwrap(CIRatesForm(rates: j(#"{"currency":"EUR","groups":{"linux":0.25,"old":0}}"#),
                                             stats: j(#"{"runnerGroups":[{"runnerGroup":"mac"},{"runnerGroup":"linux"},{"runnerGroup":null}]}"#)))
        XCTAssertEqual(form.rows.map(\.group), ["linux", "mac", "old"])
        XCTAssertEqual(form.rows.map(\.text), ["0.25", "", "0"])
        XCTAssertFalse(form.canSave)
        form.type(" 1,5 ", for: "mac")
        form.type("", for: "linux")
        form.type("9", for: "windows")
        XCTAssertEqual(form.text(of: "mac"), " 1,5 "); XCTAssertEqual(form.text(of: "windows"), "")
        XCTAssertTrue(form.canSave)
        XCTAssertEqual(form.arguments, ["currency": "EUR", "groups": ["mac": 1.5, "old": 0]])
        for bad in ["x", "-1", "inf"] {
            form.type(bad, for: "mac")
            XCTAssertEqual(form.invalidGroup, "mac", bad)
            XCTAssertFalse(form.canSave)
        }
        XCTAssertNil(CIRatesForm(rates: j(#"{"error":"x"}"#), stats: .null))
    }

    func testAProjectJobSaysHowItWent() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let failed = try XCTUnwrap(ProjectRunStatus(j(#"{"state":"failed","error":"access denied","finishedAt":2800000}"#)))
        XCTAssertTrue(failed.failed)
        XCTAssertEqual(failed.line(now: now), "failed \u{00B7} access denied \u{00B7} 2h ago")
        XCTAssertTrue(try XCTUnwrap(ProjectRunStatus(j(#"{"state":"running","startedAt":1}"#))).isRunning)
        XCTAssertNil(ProjectRunStatus(.null))
    }

    func testARunningJobSaysNothingOfTheOneBefore() throws {
        let now = try XCTUnwrap(ProjectRunStatus(j(#"{"state":"running","startedAt":9,"error":"access denied","reason":"skipped","finishedAt":2800000}"#)))
        XCTAssertEqual(now.line(), "running")
        // One that waits says what for, since only the reader can close it.
        let waiting = try XCTUnwrap(ProjectRunStatus(j(#"{"state":"waiting","startedAt":9,"finishedAt":null,"reason":"a session is open"}"#)))
        XCTAssertTrue(waiting.isRunning)
        XCTAssertTrue(waiting.line().contains("a session is open"))
    }

    func testAnUpdateNamesItsBranchAndTheCommitsItMovedBetween() throws {
        let now = Date(timeIntervalSince1970: 10_000)
        let moved = try XCTUnwrap(ProjectRunStatus(j(#"{"state":"updated","branch":"main","from":"1a2b3c4d5e","to":"5d6e7f8a9b","finishedAt":2800000,"output":"Done"}"#)))
        XCTAssertEqual(moved.line(now: now), "updated \u{00B7} main \u{00B7} 1a2b3c4 \u{2192} 5d6e7f8 \u{00B7} 2h ago")
        XCTAssertEqual(moved.output, "Done")
        // One that found nothing new names no commits.
        let same = try XCTUnwrap(ProjectRunStatus(j(#"{"state":"updated","branch":"main","from":"1a2b3c4d5e","to":"1a2b3c4d5e","output":""}"#)))
        XCTAssertEqual(same.line(now: now), "updated \u{00B7} main")
        XCTAssertNil(same.output)
    }

    func testEachJobReadsAndRunsItsOwnRoute() {
        let calls = ProjectJob.allCases.flatMap { [$0.statusCall, $0.runCall] }
        XCTAssertEqual(Set(calls).count, 4)
        XCTAssertTrue(calls.allSatisfy { APIRoute.named($0) != nil })
        XCTAssertNil(ProjectJob.update.confirmation)
        XCTAssertNotNil(ProjectJob.backup.confirmation)
    }
}
