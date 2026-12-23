// Which changes to a pinned conversation notify.
import XCTest
@testable import BriareusMacCore

final class SessionNoticesTests: XCTestCase {
    private func session(_ status: String, awaiting: Bool = false, ended: String? = nil, pinned: Bool = true) -> Session {
        Session(raw: ["id": "s1", "status": .string(status), "awaitingAnswer": .bool(awaiting), "endedAt": JSON(ended), "pinnedAt": pinned ? "2026" : .null])
    }

    func testOnlyNewOutcomesAfterTheFirstLookNotify() {
        let running = session("running"), waiting = session("idle", awaiting: true, ended: "1"), ready = session("idle", ended: "2")
        XCTAssertNil(SessionNotices.status(from: nil, to: waiting))
        XCTAssertNil(SessionNotices.status(from: running, to: running))
        XCTAssertNotNil(SessionNotices.status(from: running, to: waiting))
        XCTAssertNil(SessionNotices.status(from: waiting, to: waiting))
        XCTAssertNotEqual(SessionNotices.status(from: running, to: session("idle")), SessionNotices.status(from: running, to: waiting))
        XCTAssertNil(SessionNotices.status(from: ready, to: ready))
        // A turn that began and ended between two looks.
        XCTAssertNotNil(SessionNotices.status(from: ready, to: session("idle", ended: "3")))
        XCTAssertNotNil(SessionNotices.status(from: running, to: session("failed")))
        XCTAssertNil(SessionNotices.status(from: running, to: session("closed")))
    }

    func testOnlyPinnedConversationsAreFollowed() {
        var notices = SessionNotices()
        XCTAssertFalse(notices.follows)
        XCTAssertTrue(notices.observe([session("running")]).isEmpty)
        XCTAssertTrue(notices.follows)
        XCTAssertEqual(notices.observe([session("idle")]).map(\.session.id), ["s1"])
        XCTAssertTrue(notices.observe([session("running", pinned: false)]).isEmpty)
        XCTAssertFalse(notices.follows)
        // Pinned again, it starts over from where it stands.
        XCTAssertTrue(notices.observe([session("idle")]).isEmpty)
    }
}
