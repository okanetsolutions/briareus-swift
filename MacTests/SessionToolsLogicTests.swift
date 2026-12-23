// A session's alarms, published files, linked pull request and preview, and which changes to a pinned one notify.
import XCTest
@testable import BriareusMacCore

final class SessionToolsLogicTests: XCTestCase {
    func testAlarmsParseTheirSchedules() throws {
        let alarms = try XCTUnwrap(SessionAlarm.parse(j(#"""
        {"alarms":[{"id":"a","prompt":"Check the deploy","schedule":{"type":"once","at":"2026-12-24T09:00:00.000Z"},"enabled":true},
                   {"id":"b","prompt":"Digest","schedule":{"type":"daily","time":"09:30","timeZone":"Europe/Madrid"},"enabled":true,"pendingAt":"2026-12-23T08:30:00.000Z"},
                   {"id":"c","prompt":"x","schedule":{"type":"weekly"}}]}
        """#)))
        XCTAssertEqual(alarms.map(\.id), ["a", "b"])
        XCTAssertEqual(alarms[1].schedule, .daily(time: "09:30", timeZone: "Europe/Madrid"))
        XCTAssertTrue(alarms[1].timing().contains("Europe/Madrid"))
        XCTAssertNotNil(alarms[1].pendingAt)
        XCTAssertNil(SessionAlarm.parse(j("{}")))
    }

    func testAnAlarmIsSentInTheComputersTimeZone() {
        let zone = TimeZone(identifier: "America/Caracas")!
        let at = attentionDate("2026-12-24T13:05:00Z")!
        var draft = AlarmDraft(prompt: "  Check it ", date: at)
        XCTAssertEqual(draft.arguments(session: "s", timeZone: zone)["schedule"], ["type": "once", "at": "2026-12-24T13:05:00Z"])
        XCTAssertEqual(draft.arguments(session: "s")["prompt"].string, "Check it")
        draft.daily = true
        XCTAssertEqual(draft.arguments(session: "s", timeZone: zone)["schedule"], ["type": "daily", "time": "09:05", "timeZone": "America/Caracas"])
    }

    func testAnAlarmNeedsAnInstructionAndATimeAhead() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(AlarmDraft(prompt: " ", date: now + 60).canSave(now: now))
        XCTAssertTrue(AlarmDraft(prompt: "x", date: now + 60).canSave(now: now))
        XCTAssertFalse(AlarmDraft(prompt: "x", date: now - 60).canSave(now: now))
        XCTAssertTrue(AlarmDraft(prompt: "x", daily: true, date: now - 60).canSave(now: now))
        XCTAssertFalse(AlarmDraft(prompt: String(repeating: "x", count: 10_001), date: now + 60).canSave(now: now))
    }

    func testAPullRequestIsNamedByNumberOrPage() {
        XCTAssertEqual(linkedPullReference(" 12 "), "12")
        XCTAssertEqual(linkedPullReference("#12"), "12")
        XCTAssertEqual(linkedPullReference("https://github.com/o/r/pull/12/files"), "https://github.com/o/r/pull/12/files")
        for bad in ["", "0", "-3", "#", "twelve", "https://github.com/o/r/issues/12", "http://github.com/o/r/pull/12", "https://github.com/o/r/pull/x"] {
            XCTAssertNil(linkedPullReference(bad), bad)
        }
    }

    func testThePreviewIsItsFirstSafeLink() {
        XCTAssertEqual(previewLink(j(#"{"title":"App","links":[{"url":"http://10.0.0.2"},{},{"url":"https://a.preview.dev"},{"url":"https://b.dev"}]}"#)), "https://a.preview.dev")
        XCTAssertNil(previewLink(j(#"{"links":[]}"#)))
    }

    func testAPublishedFileIsSentRawUnderItsName() async throws {
        let rec = Recorder(#"{"name":"a b.pdf","size":3,"url":"https://files.example/a"}"#)
        let client = try APIClient(address: ServerAddress("https://example.com")!, token: "brm_" + String(repeating: "a", count: 43), transport: rec)
        let file = try await client.publish(session: "s 1", name: "a b.pdf", bytes: Data([1, 2, 3]))
        XCTAssertEqual(file.url, "https://files.example/a")
        XCTAssertEqual(rec.url?.absoluteString, "https://example.com/api/v1/sessions/s%201/files?name=a%20b.pdf")
        XCTAssertEqual(rec.body, Data([1, 2, 3]))
        XCTAssertNil(PublishedFile(j(#"{"name":"a","url":"http://files.example/a"}"#)))
    }

    func testAHomeActionSendsTheTypedObjectAsItsBody() async throws {
        let rec = Recorder(#"{"entities":[]}"#)
        let client = try APIClient(address: ServerAddress("https://example.com")!, token: "brm_" + String(repeating: "a", count: 43), transport: rec)
        _ = try await client.call("home_assistant_action", ["domain": "light", "service": "turn_on", "returnResponse": 1, "data": ["domain": "x"]])
        XCTAssertEqual(rec.url?.absoluteString, "https://example.com/api/v1/home-assistant/services/light/turn_on?returnResponse=1")
        XCTAssertEqual(rec.body.flatMap { JSON.parse($0) }, ["domain": "x"])
    }

    func testASideAnswerSaysWhetherItFailed() {
        XCTAssertEqual(SideAnswer(j(#"{"id":"b1","text":"Yes","isError":false}"#))?.failed, false)
        XCTAssertEqual(SideAnswer(j(#"{"id":"b1","text":"No","isError":true}"#))?.failed, true)
        XCTAssertNil(SideAnswer(j(#"{"session":{}}"#)))
    }

    // MARK: - Notices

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

private final class Recorder: HTTPTransport, @unchecked Sendable {
    var url: URL?, body: Data?
    let response: String
    init(_ response: String) { self.response = response }
    func send(method: String, url: URL, headers: [String: String], body: Data?, timeout: TimeInterval) async throws -> HTTPResponse {
        self.url = url; self.body = body
        return HTTPResponse(status: 200, contentType: "application/json", retryAfter: nil, body: Data(response.utf8))
    }
}
