// The server's CI rates form, a project job's status, an Envoyer deployment and the relayed Home Assistant.
import XCTest
@testable import BriareusMacCore

final class ServerAdminLogicTests: XCTestCase {
    func testRatesListEveryGroupAndSendOnlyThePriced() throws {
        var form = try XCTUnwrap(CIRatesForm(rates: j(#"{"currency":"EUR","groups":{"linux":0.25,"old":0}}"#),
                                             stats: j(#"{"runnerGroups":[{"runnerGroup":"mac"},{"runnerGroup":"linux"},{"runnerGroup":null}]}"#)))
        XCTAssertEqual(form.rows.map(\.group), ["linux", "mac", "old"])
        XCTAssertEqual(form.rows.map(\.text), ["0.25", "", "0"])
        XCTAssertFalse(form.canSave)
        form.rows[1].text = " 1,5 "
        form.rows[0].text = ""
        XCTAssertTrue(form.canSave)
        XCTAssertEqual(form.arguments, ["currency": "EUR", "groups": ["mac": 1.5, "old": 0]])
        for bad in ["x", "-1", "inf"] {
            form.rows[1].text = bad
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

    func testAnEnvoyerDeploymentListsItsFactsAndSteps() throws {
        let d = try XCTUnwrap(EnvoyerDeployment(j(#"""
        {"id":88,"status":"failed","commit_branch":"main","commit_hash":"","commit_message":"Fix",
         "processes":[{"name":"Clone","server_name":"web-1","status":"finished"},{"name":"Activate","status":"failed"},{"status":"x"}]}
        """#)))
        XCTAssertEqual(d.facts.map(\.value), ["failed", "main", "Fix"])
        XCTAssertEqual(d.steps.map(\.title), ["Clone \u{00B7} web-1", "Activate"])
        XCTAssertEqual(d.steps.map(\.tone), [.ok, .danger])
        XCTAssertNil(EnvoyerDeployment(j(#"{"status":"x"}"#)))
    }

    // MARK: - Home Assistant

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
