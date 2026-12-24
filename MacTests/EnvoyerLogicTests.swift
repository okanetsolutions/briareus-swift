// A project's Envoyer deployments: the list's rows, and one with its facts and steps.
import XCTest
@testable import BriareusMacCore

final class EnvoyerLogicTests: XCTestCase {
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

    func testADeploymentsRowReadsEitherSpelling() {
        let snake = EnvoyerDeploymentSummary(j(#"{"id":88,"status":"failed","commit_hash":"abcdef0123456","commit_message":"Fix","commit_branch":"main","created_at":"2026-12-01"}"#))
        XCTAssertEqual(snake, EnvoyerDeploymentSummary(j(#"{"id":88,"status":"failed","commitHash":"abcdef0123456","commitMessage":"Fix","branch":"main","createdAt":"2026-12-01"}"#)))
        XCTAssertEqual([snake.commit, snake.message, snake.branch, snake.created], ["abcdef01", "Fix", "main", "2026-12-01"])
        XCTAssertEqual(snake.id, 88)
        XCTAssertEqual(snake.tone, .danger)
        // One without an id is listed and cannot be opened.
        XCTAssertNil(EnvoyerDeploymentSummary(j(#"{"id":0,"status":"finished"}"#)).id)
        XCTAssertNil(EnvoyerDeploymentSummary(.null).id)
    }
}
