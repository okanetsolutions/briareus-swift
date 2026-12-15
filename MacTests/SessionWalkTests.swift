// The spoken tour uses current session records, not the transcript or credentials.
import XCTest
@testable import BriareusMacCore

final class SessionWalkTests: XCTestCase {
    private func sessions(_ text: String) -> [Session] { Session.parseList(j(text)) ?? [] }

    func testListeningAndSpeakingHaveDistinctPresentations() {
        XCTAssertEqual(WalkPhase.listening.symbol, "mic.fill")
        XCTAssertEqual(WalkPhase.listening.tone, .accent)
        XCTAssertEqual(WalkPhase.speaking.symbol, "speaker.wave.2.fill")
        XCTAssertNil(WalkPhase.speaking.tone)
        for phase in [WalkPhase.idle, .starting, .ending] {
            XCTAssertNil(phase.symbol)
            XCTAssertNil(phase.tone)
        }
    }

    func testLongSpeechAlwaysLeavesRoomForCommands() {
        let end = ContinuousClock.now
        let later = end.advanced(by: .seconds(60))
        for phase in [WalkPhase.idle, .starting, .speaking, .ending] {
            XCTAssertFalse(phase.mayAnnounce(after: end, now: later))
        }
        XCTAssertTrue(WalkPhase.listening.mayAnnounce(after: nil, now: end))
        XCTAssertFalse(WalkPhase.listening.mayAnnounce(after: end, now: end.advanced(by: .seconds(4))))
        XCTAssertTrue(WalkPhase.listening.mayAnnounce(after: end, now: later))
    }

    func testShortOverviewIgnoreWorkersAndNeverReadMessages() throws {
        var walk = SessionWalk()
        let rows = sessions(#"""
        [{"id":"a","status":"running","title":"Alfa","lastTool":"XCTest"},
         {"id":"b","status":"running","title":"Beta"},
         {"id":"d","status":"running","title":"Delta"},
         {"id":"w","status":"idle","repo":"org/mobile","title":"Zeta","awaitingAnswer":true,"lastText":"Private"},
         {"id":"c","status":"failed","title":"Worker","parentId":"a"}]
        """#)
        let first = try XCTUnwrap(walk.update(rows, projects: [Project(repo: "org/mobile", label: "Móvil")]))
        for name in ["Zeta", "Móvil", "Alfa", "XCTest", "Beta"] { XCTAssertTrue(first.contains(name)) }
        for name in ["Worker", "Delta", "Private"] { XCTAssertFalse(first.contains(name)) }
        XCTAssertNil(walk.update(rows, projects: []))
    }

    func testRequestedOverviewRepeatsEvenWhenSessionsHaveNotChanged() throws {
        var walk = SessionWalk()
        let rows = sessions(#"[{"id":"a","title":"Invoices","status":"running"}]"#)
        let initial = try XCTUnwrap(walk.update(rows, projects: []))
        XCTAssertNil(walk.update(rows, projects: []))
        XCTAssertEqual(walk.update(rows, projects: [], requested: true), initial)
        XCTAssertNil(walk.update(rows, projects: []))
    }

    func testChangesReportFailedQueuedAndClosedRowsWithRepositoryFallback() throws {
        var walk = SessionWalk()
        let before = sessions(#"""
        [{"id":"closed","status":"running"}, {"id":"queued","status":"idle"}, {"id":"failed","status":"running"}]
        """#)
        let after = sessions(#"""
        [{"id":"closed","status":"closed","title":"Release"},
         {"id":"queued","status":"queued","title":"Checkout","repo":"org/mobile","lastTool":"PreviousTool"},
         {"id":"failed","status":"failed","title":"Invoices"}]
        """#)
        let projects = [Project(repo: "org/mobile", label: "")]
        _ = walk.update(before, projects: projects)
        let report = try XCTUnwrap(walk.update(after, projects: projects))
        let failed = try XCTUnwrap(report.range(of: "Invoices"))
        let queued = try XCTUnwrap(report.range(of: "mobile, Checkout"))
        let closed = try XCTUnwrap(report.range(of: "Release"))
        XCTAssertLessThan(failed.lowerBound, queued.lowerBound)
        XCTAssertLessThan(queued.lowerBound, closed.lowerBound)
        XCTAssertFalse(report.contains("org/mobile"))
        XCTAssertFalse(report.contains("PreviousTool"))
    }

    func testOnlyTransitionsAndFastCompletedTurnsAnnounce() {
        let before = sessions(#"""
        [{"id":"a","status":"running","lastTool":"Read"},
         {"id":"b","status":"running"},{"id":"c","status":"idle","endedAt":"1"},
         {"id":"d","status":"queued"},{"id":"e","status":"running"},{"id":"f","status":"idle"}]
        """#)
        let after = sessions(#"""
        [{"id":"a","status":"running","lastTool":"Write"},
         {"id":"b","status":"failed"},{"id":"c","status":"idle","endedAt":"2"},
         {"id":"d","status":"running"},{"id":"e","status":"idle","awaitingAnswer":true},
         {"id":"g","status":"running"},{"id":"h","status":"closed"}]
        """#)
        XCTAssertEqual(SessionWalk.changes(from: before, to: after).map(\.id), ["e", "b", "c", "g"])
        XCTAssertTrue(SessionWalk.changes(from: after, to: after).isEmpty)
    }

    func testOutageNeverReportsStaleDataAndRecoveryIsAnnouncedOnce() {
        var walk = SessionWalk()
        let rows = sessions(#"[{"id":"a","title":"Invoices","status":"running"}]"#)
        XCTAssertNotNil(walk.update(rows, projects: []))
        XCTAssertNotNil(walk.lostConnection())
        XCTAssertNil(walk.lostConnection())
        XCTAssertTrue(walk.unavailable)
        XCTAssertNotNil(walk.update(rows, projects: []))
        XCTAssertNil(walk.update(rows, projects: []))
        XCTAssertNotNil(walk.lostConnection())
        let finished = sessions(#"[{"id":"a","title":"Invoices","status":"idle"}]"#)
        XCTAssertTrue(walk.update(finished, projects: [])?.contains("Invoices") == true)
        XCTAssertNil(walk.update(finished, projects: []))
    }
}
