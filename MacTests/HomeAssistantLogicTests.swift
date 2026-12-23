// The relayed Home Assistant: its devices, the actions it offers, what one sends and what comes back.
import XCTest
@testable import BriareusMacCore

final class HomeAssistantLogicTests: XCTestCase {
    func testEntitiesAreNarrowedByDomainAndWords() throws {
        let all = try XCTUnwrap(HomeAssistant.entities(j(#"""
        {"entities":[{"id":"light.kitchen","name":"Kitchen","state":"on"},{"id":"vacuum.robi","name":"","state":""},{"id":"light.attic","name":"Attic"},{}]}
        """#)))
        XCTAssertEqual(all.map(\.id), ["light.attic", "light.kitchen", "vacuum.robi"])
        XCTAssertEqual(all.last?.state, "unknown")
        XCTAssertEqual(all.map(\.isKnown), [false, true, false])
        XCTAssertEqual(HomeAssistant.domains(all), ["light", "vacuum"])
        XCTAssertEqual(HomeAssistant.matching(all, domain: "light", query: "KIT").map(\.id), ["light.kitchen"])
        XCTAssertEqual(HomeAssistant.matching(all, domain: nil, query: " ").count, 3)
        XCTAssertNil(HomeAssistant.entities(j("{}")))
    }

    func testActionsComeFromEachDomainsServices() throws {
        let actions = try XCTUnwrap(HomeAction.parse(j(#"""
        {"services":[{"domain":"light","services":{"turn_on":{"name":"Turn on","fields":{"brightness":{}}},"toggle":{}}},
                     {"domain":"weather","services":{"get_forecasts":{"response":{"optional":false}},"ask":{"response":{"optional":true}}}},{"services":{"x":{}}}]}
        """#)))
        XCTAssertEqual(actions.map(\.id), ["light.toggle", "light.turn_on", "weather.ask", "weather.get_forecasts"])
        XCTAssertEqual(actions.map(\.response), [.none, .none, .optional, .required])
        XCTAssertEqual(actions[1].fields, ["brightness"])
    }

    func testAnActionAsksForDataOnlyWhenItHasSome() throws {
        func action(_ definition: String) -> HomeAction { HomeAction(domain: "weather", service: "ask", j(definition)) }
        let none = action("{}"), optional = action(#"{"response":{"optional":true}}"#), required = action(#"{"response":{"optional":false}}"#)
        XCTAssertEqual(none.arguments(data: ["a": 1], wantsResponse: true), ["domain": "weather", "service": "ask", "returnResponse": 0, "data": ["a": 1]])
        XCTAssertEqual(optional.arguments(data: [:], wantsResponse: false)["returnResponse"], 0)
        XCTAssertEqual(optional.arguments(data: [:], wantsResponse: true)["returnResponse"], 1)
        XCTAssertEqual(required.arguments(data: [:], wantsResponse: false)["returnResponse"], 1)
        XCTAssertEqual(HomeAction.matching([none], domain: "weather", query: "ASK").count, 1)
        XCTAssertTrue(HomeAction.matching([none], domain: "light", query: "").isEmpty)
        XCTAssertTrue(HomeAction.matching([none], domain: nil, query: "ask turn").isEmpty)
    }

    func testOnlyAListOfDevicesIsAReceipt() throws {
        let plain = try XCTUnwrap(HomeAssistant.receipt(j(#"{"entities":[{"id":"light.attic","state":"on"}],"response":null}"#)))
        XCTAssertEqual(plain.changed.map(\.state), ["on"])
        XCTAssertNil(plain.response)
        XCTAssertEqual(HomeAssistant.receipt(j(#"{"entities":[],"response":{"a":1}}"#))?.response.flatMap { JSON.parse($0) }, ["a": 1])
        XCTAssertNil(HomeAssistant.receipt(j(#"{"ok":true}"#)))
    }

    func testOnlyAnObjectIsSentAsData() {
        XCTAssertEqual(HomeAssistant.data(" "), [:])
        XCTAssertEqual(HomeAssistant.data(#"{"a":1}"#), ["a": 1])
        XCTAssertNil(HomeAssistant.data("[1]"))
        XCTAssertNil(HomeAssistant.data("{"))
        let entity = HomeEntity(j(#"{"id":"light.kitchen"}"#))!
        XCTAssertEqual(HomeAssistant.data(HomeAssistant.draft(for: entity)), ["entity_id": "light.kitchen"])
        XCTAssertEqual(HomeAssistant.data(HomeAssistant.draft(for: nil)), [:])
    }

    func testTheLinkSaysWhatIsMissing() {
        XCTAssertEqual(HomeAssistant.Link(j(#"{"configured":false,"connected":false}"#)), .unconfigured)
        XCTAssertEqual(HomeAssistant.Link(j(#"{"configured":true,"connected":false}"#)), .disconnected)
        XCTAssertEqual(HomeAssistant.Link(j(#"{"configured":true,"connected":true}"#)), .connected)
    }
}
