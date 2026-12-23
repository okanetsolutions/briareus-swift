// The server's resource stats: its answer parsed, and the tiles and charts both apps draw from it.
import XCTest
@testable import BriareusMacCore

final class StatsLogicTests: XCTestCase {
    func testOnlyTheServersStatsAreRead() {
        XCTAssertEqual(APIRoute.named("server_stats")?.path, "stats/server")
        // The core no longer keeps figures per session.
        XCTAssertNil(APIRoute.named("sessions_stats"))
        XCTAssertNil(APIRoute.named("session_stats"))
    }

    func testServerStatsTilesDisksAndCharts() throws {
        let server = try XCTUnwrap(ServerStats(j(#"""
        {"host":{"cpus":4,"loadAverage":[3.8,2,1],"memoryBytes":1000,"freeMemoryBytes":50,"intervalMs":1000,"cpuPercent":80,"uptimeSeconds":90000},
         "process":{"cpuPercent":40,"memoryBytes":300,"heapUsedBytes":10,"heapTotalBytes":20,"uptimeSeconds":3700,"nodeVersion":"22.1.0"},
         "disks":[{"label":"workspaces","totalBytes":100,"freeBytes":20,"usedBytes":80},{"label":"files","totalBytes":100,"freeBytes":90}],
         "history":[{"at":1000,"cpuPercent":40,"memoryBytes":300,"hostCpuPercent":null,"freeMemoryBytes":100,"loadAverage":1},
                    {"at":2000,"cpuPercent":80,"memoryBytes":310,"hostCpuPercent":60,"freeMemoryBytes":50,"loadAverage":2}]}
        """#)))
        XCTAssertEqual(server.tiles.map(\.id), ["host-cpu", "host-memory", "load", "uptime", "process"])
        XCTAssertEqual(server.tiles.map(\.tone), [.warn, .danger, .danger, .muted, .ok])
        XCTAssertEqual(server.tiles[3].value, "1d 1h")
        // A disk without usedBytes is its total less what is free.
        XCTAssertEqual(server.diskTiles.map(\.fraction), [0.8, 0.1])
        XCTAssertEqual(server.disks.map(\.label), ["workspaces", "files"])

        let cpu = server.charts[0].series, memory = server.charts[1].series
        XCTAssertEqual(cpu.map { $0.points.count }, [1, 2])
        // The process's percent of one core is scaled to the machine's axis (four cores).
        XCTAssertEqual(cpu[1].points.map(\.value), [10, 20])
        XCTAssertEqual(memory[0].points.map(\.value), [900, 950])
        XCTAssertEqual(memory[1].latest, "310 B")
    }

    func testFormats() {
        XCTAssertEqual(StatsFormat.bytes(0), "0 B")
        XCTAssertEqual(StatsFormat.bytes(1023), "1023 B")
        XCTAssertEqual(StatsFormat.bytes(1536), "1.5 KB")
        XCTAssertEqual(StatsFormat.bytes(10 * 1024 * 1024 - 1), "10 MB")
        XCTAssertEqual(StatsFormat.bytes(24 * 1024 * 1024 * 1024), "24 GB")
        XCTAssertEqual(StatsFormat.percent(nil), "\u{2014}")
        XCTAssertEqual(StatsFormat.percent(0), "0%")
        XCTAssertEqual(StatsFormat.percent(0.42), "0.4%")
        XCTAssertEqual(StatsFormat.percent(12.6), "13%")
        XCTAssertEqual(StatsFormat.uptime(40), "40s")
        XCTAssertEqual(StatsFormat.uptime(3720), "1h 2m")
        XCTAssertEqual(StatsFormat.load([]), "\u{2014}")
    }

    func testToneAndShare() {
        XCTAssertEqual([nil, 0.1, 0.75, 0.95].map(statsTone), [.muted, .ok, .warn, .danger])
        XCTAssertNil(statsShare(5, of: 0))
        XCTAssertNil(statsShare(nil, of: 10))
        XCTAssertEqual(statsShare(20, of: 10), 1)
    }

    func testPollFollowsTheSamplingInterval() {
        XCTAssertEqual(statsPollSeconds(nil), 5)
        XCTAssertEqual(statsPollSeconds(HostStats(j(#"{"intervalMs":500}"#))), 2)
        XCTAssertEqual(statsPollSeconds(HostStats(j(#"{"intervalMs":10000}"#))), 10)
    }
}
