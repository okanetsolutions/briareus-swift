// The live voice protocol and the data boundary for its delegated tools.
import XCTest
@testable import BriareusMacCore

final class WalkLiveTests: XCTestCase {
    func testStartRoute() {
        XCTAssertEqual(APIRoute.named("live_voice")?.path, "live-voice")
        XCTAssertEqual(APIRoute.named("live_voice")?.method, "POST")
    }

    func testDelegationHandlesOnlyCompletedFunctionsAndReturnsCorrelatedOutput() throws {
        func call(_ name: String, _ arguments: String) -> WalkToolCall? {
            let item: JSON = ["type": "function_call", "name": .string(name), "arguments": .string(arguments), "call_id": "abc"]
            return WalkToolCall(["type": "response.event", "event": ["type": "response.output_item.done", "item": item]])
        }
        XCTAssertNil(WalkToolCall(["type": "response.event", "event": ["type": "response.completed"]]))
        let list = try XCTUnwrap(call("list_sessions", #"{"state":"working","query":"shop","offset":10}"#))
        XCTAssertEqual(list.action, .list(query: "shop", state: "working", offset: 10))
        XCTAssertEqual(call("session_progress", #"{"id":"123"}"#)?.action, .progress("123"))
        XCTAssertEqual(call("end_walk", "{}")?.action, .end)
        XCTAssertEqual(call("end_walk", "bad")?.action, .invalid)
        XCTAssertEqual(call("message", "{}")?.action, .invalid)
        XCTAssertEqual(call("session_progress", "{}")?.action, .invalid)
        let reply = list.response(["matches": 3])
        XCTAssertEqual(reply.map { $0["type"].string }, ["response.item.create", "response.create"])
        XCTAssertEqual(reply[0]["item"]["call_id"].string, list.id)
        XCTAssertEqual(reply[0]["item"]["type"].string, "function_call_output")
        XCTAssertEqual(JSON.parse(try XCTUnwrap(reply[0]["item"]["output"].string))?["matches"].int, 3)
        XCTAssertEqual(WalkToolCall.commentary("status"), ["type":"session.commentary.append","delegation_id":.null,"content":"status"])
    }

    func testListScopesByNameAndStatusAndOnlyPagesTopLevelMetadata() {
        var rows = (0..<12).map { i in
            Session(raw: ["id": .string("s\(i)"), "repo": "o/a", "status": "running", "lastText": "private"])
        }
        rows.append(Session(raw: ["id":"hidden","repo":"o/a","status":"running","parentId":"s1"]))
        rows.append(Session(raw: ["id":"outside","repo":"o/b","status":"running"]))
        let sessions = WalkSessions(rows, projects: [Project(repo:"o/a", label:"Shop")])
        let first = sessions.list(query: "shop", state: "working", offset: 0)
        XCTAssertEqual(first["matches"].int, 12)
        XCTAssertEqual(first["sessions"].count, 10)
        XCTAssertEqual(first["nextOffset"].int, 10)
        XCTAssertFalse(first.serialized().contains("private"))
        let last = sessions.list(query: "shop", state: "working", offset: 10)
        XCTAssertEqual(last["sessions"].count, 2)
        XCTAssertTrue(last["nextOffset"].isNull)
        XCTAssertEqual(sessions.list(query:"", state:"waiting", offset:0)["matches"].int, 0)
        XCTAssertNotNil(sessions.progress("hidden", detail: .null)["error"].nonEmpty)
    }

    func testDetailFiltersPrivateFieldsAndMismatchedTranscripts() {
        let row = Session(raw: ["id":"a","title":"Checkout","status":"idle","awaitingAnswer":true])
        let sessions = WalkSessions([row], projects: [])
        var detail: JSON = ["session": row.raw, "events": [
            ["kind":"user","seq":1,"text":"private"], ["kind":"tool","seq":2,"summary":"private"],
            ["kind":"text","seq":3,"text":"latest"], ["kind":"ask","seq":4,"question":"waiting","options":[["label":"yes"]]]
        ]]
        let answer = sessions.progress("a", detail: detail)
        XCTAssertEqual(answer["latestAgentText"].string, "latest")
        XCTAssertEqual(answer["question"].string, "waiting")
        XCTAssertEqual(answer["options"].strings, ["yes"])
        XCTAssertFalse(answer.serialized().contains("private"))
        detail["session"]["id"] = "b"
        XCTAssertNil(sessions.progress("a", detail: detail)["latestAgentText"].string)
    }
}
