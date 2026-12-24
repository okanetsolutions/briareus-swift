// Exercise each app's real dashboard model with delayed, failed and cancelled reads; no network.
import Combine
import Foundation

@MainActor
final class Store {
    static let shared = Store()
    var offered: Set<String> = ["server_stats", "ssh_monitoring"]
    var calls: [String] = []
    var respond: (String) async throws -> JSON = { _ in [:] }
    func supports(_ name: String) -> Bool { offered.contains(name) }
    func call(_ name: String, _ args: JSON = [:]) async throws -> JSON {
        calls.append(name)
        return try await respond(name)
    }
}

func errorText(_ error: Error) -> String { String(describing: error) }
/// This harness's app is always in front.
@MainActor
func untilActive() async {}
extension Error {
    var isCancellation: Bool { self is CancellationError || (self as? APIError)?.kind == .cancelled }
}

@main
struct ServerDashboardCheck {
    @MainActor
    static func until(_ ready: () -> Bool) async {
        for _ in 0..<10_000 {
            if ready() { return }
            await Task.yield()
        }
        preconditionFailure("Dashboard did not settle")
    }

    @MainActor
    static func main() async throws {
        let store = Store.shared
        let server: JSON = ["host": ["cpus": 4, "intervalMs": 5000]]
        store.respond = { name in
            guard name == "server_stats" else { preconditionFailure("Overview waited for an auxiliary read") }
            return server
        }
        let model = ServerStatsModel()
        await model.load()
        precondition(model.server?.host.cpus == 4 && store.calls == ["server_stats"])

        for tab in [ServerDashboardTab.history, .disks] {
            model.tab = tab
            await model.load()
            precondition(store.calls.last == "server_stats" && model.charts.count == 2)
        }

        // A failed read keeps the figures already on screen, and the next good one clears it.
        store.respond = { _ in throw APIError(.network) }
        await model.load()
        precondition(model.error != nil && model.server?.host.cpus == 4)
        store.respond = { _ in server }
        await model.load()
        precondition(model.error == nil)

        // A late refresh must not replace a more recent answer.
        model.tab = .overview
        var release: CheckedContinuation<JSON, Error>?
        store.respond = { _ in try await withCheckedThrowingContinuation { release = $0 } }
        let slow = Task { await model.load() }
        await until { release != nil }
        store.respond = { _ in ["host": ["cpus": 9]] }
        await model.load()
        release?.resume(returning: server)
        await slow.value
        precondition(model.server?.host.cpus == 9)

        // Cancellation protects the last good reading even if the transport completes afterward.
        release = nil
        store.respond = { _ in try await withCheckedThrowingContinuation { release = $0 } }
        let cancelled = Task { await model.load() }
        await until { release != nil }
        cancelled.cancel()
        release?.resume(returning: server)
        await cancelled.value
        precondition(model.server?.host.cpus == 9 && model.error == nil)

        store.respond = { _ in server }
        let beforePoll = store.calls.count
        let following = Task { await model.follow() }
        await until { store.calls.count > beforePoll }
        following.cancel()
        await following.value
        let afterPoll = store.calls.count
        model.tab = .sshServers
        await model.follow()
        await model.load()
        precondition(store.calls.count == afterPoll)

        // A token with only remote monitoring can still use the dashboard.
        store.offered = ["ssh_monitoring"]
        model.tab = .overview
        await model.follow()
        precondition(model.tab == .sshServers && model.tabs == [.sshServers])
        await model.follow()
        precondition(store.calls.count == afterPoll)
        // A catalog change during a read discards the old panel and ends its polling loop.
        store.offered = ["server_stats", "ssh_monitoring"]
        model.tab = .overview
        model.monitoredServerID = 42
        store.respond = { _ in server }
        await model.load()
        precondition(model.server != nil && !model.charts.isEmpty)
        let beforeCatalogChange = store.calls.count
        store.respond = { _ in
            store.offered = ["ssh_monitoring"]
            return server
        }
        await model.follow()
        precondition(model.tab == .sshServers && model.server == nil && model.charts.isEmpty && model.error == nil)
        precondition(store.calls.count == beforeCatalogChange + 1)

        store.offered = []
        await model.follow()
        precondition(model.tabs.isEmpty)
        let withoutCatalog = store.calls.count
        await model.follow()
        precondition(store.calls.count == withoutCatalog)

        // Restoring a catalog resumes reads; changing panels leaves the chosen SSH host intact.
        store.offered = ["server_stats"]
        await model.follow()
        precondition(model.tab == .overview && model.monitoredServerID == 42)
        store.respond = { _ in server }
        await model.load()
        precondition(model.server?.host.cpus == 4 && store.calls.count == withoutCatalog + 1)

        print("Server dashboard loading, failures, cancellation and tab reads passed")
    }
}
