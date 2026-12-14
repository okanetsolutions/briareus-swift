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

    func testCommandsRecognizeSpanishBetweenUtterances() {
        XCTAssertEqual(WalkCommand("Hola, ¿cómo vamos?"), .overview)
        XCTAssertEqual(WalkCommand("¿Cómo va todo?"), .overview)
        XCTAssertEqual(WalkCommand("¿QUIÉN ME NECESITA?"), .waiting)
        XCTAssertEqual(WalkCommand("En marcha"), .working)
        XCTAssertEqual(WalkCommand("¿Qué falló?"), .failed)
        XCTAssertEqual(WalkCommand("¿Cómo va la sesión de Facturación?"), .find("facturacion"))
        XCTAssertEqual(WalkCommand("Siguiente"), .next)
        XCTAssertEqual(WalkCommand("repite"), .repeatLast)
        XCTAssertEqual(WalkCommand("Termina el paseo"), .stop)
        XCTAssertNil(WalkCommand("Manda un mensaje"))
        XCTAssertNil(WalkCommand("¿cómo va?"))
    }

    func testShortOverviewAndPagingIgnoreWorkersAndNeverReadMessages() throws {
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
        XCTAssertEqual(walk.reply(.repeatLast), first)
        XCTAssertTrue(walk.reply(.next).contains("Delta"))
        XCTAssertFalse(walk.reply(.next).contains("Delta"))
        XCTAssertTrue(walk.reply(.find("movil")).contains("Zeta"))
        XCTAssertFalse(walk.reply(.waiting).contains("Alfa"))
        XCTAssertFalse(walk.reply(.working).contains("Zeta"))
        XCTAssertFalse(walk.reply(.failed).contains("Worker"))
        XCTAssertNil(walk.update(rows, projects: []))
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
        XCTAssertFalse(walk.reply(.repeatLast).contains("Invoices"))
        XCTAssertNotNil(walk.update(rows, projects: []))
        XCTAssertNil(walk.update(rows, projects: []))
        XCTAssertNotNil(walk.lostConnection())
        let finished = sessions(#"[{"id":"a","title":"Invoices","status":"idle"}]"#)
        XCTAssertTrue(walk.update(finished, projects: [])?.contains("Invoices") == true)
        XCTAssertNil(walk.update(finished, projects: []))
    }
}
