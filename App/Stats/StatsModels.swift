// The Server screen's state: the server's own stats (`server_stats`), read again as often as the server samples while its
// screen is open. What the figures say is StatsLogic's.
import Combine
import Foundation

@MainActor
final class ServerStatsModel: ObservableObject {
    @Published var tab: ServerDashboardTab = .overview
    @Published var monitoredServerID: Double?
    @Published private(set) var server: ServerStats?
    @Published private(set) var charts: [StatsChart] = []
    /// The last read failed; the figures already on screen stay.
    @Published private(set) var error: String?

    var tabs: [ServerDashboardTab] { ServerDashboardTab.available(supports: Store.shared.supports) }
    /// The read under way; an answer to an older one is dropped.
    private var request: UUID?

    /// Only a panel with a read of its own reads; the newest answer wins.
    func load() async {
        guard let operation = tab.operation, Store.shared.supports(operation), !Task.isCancelled else { return }
        let current = UUID()
        request = current
        defer { if request == current { request = nil } }
        do {
            let answer = try await Store.shared.call(operation)
            guard request == current, Store.shared.supports(operation), !Task.isCancelled else { return }
            guard let parsed = ServerStats(answer) else { throw APIError(.nonJSON) }
            server = parsed
            charts = parsed.charts
            error = nil
        } catch {
            guard request == current, Store.shared.supports(operation), !Task.isCancelled, !error.isCancellation else { return }
            self.error = errorText(error)
        }
    }

    func follow() async {
        while !Task.isCancelled {
            discardUnsupportedReadings()
            guard let supported = tab.resolved(in: tabs) else { return }
            if supported != tab { tab = supported; return }
            guard tab.operation != nil else { return }
            await untilActive()
            await load()
            guard tabs.contains(tab) else { continue }
            do { try await Task.sleep(for: .seconds(statsPollSeconds(server?.host))) }
            catch { return }
        }
    }

    private func discardUnsupportedReadings() {
        guard !Store.shared.supports("server_stats") else { return }
        request = nil
        server = nil
        charts = []
        error = nil
    }
}
