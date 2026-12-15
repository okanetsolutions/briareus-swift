// A spoken tour of the sessions. Only the current walk's snapshots are compared, never a saved list from another day.
import Foundation

/// What the walk screen shows and when an automatic update may take the floor.
enum WalkPhase: Equatable, Sendable {
    case idle, starting, listening, speaking, ending

    var label: String {
        switch self {
        case .idle: return "Habla en español con GPT-Live, incluso con el iPhone bloqueado. OpenAI recibe el audio, los estados de tus sesiones y, al pedir detalles, fragmentos de las respuestas. Se cobra el uso de la API mientras dure la llamada."
        case .starting: return "Conectando con GPT-Live…"
        case .listening: return "GPT-Live · Te escucho"
        case .speaking: return "GPT-Live · Hablando"
        case .ending: return "Terminando el paseo…"
        }
    }

    var symbol: String? {
        switch self {
        case .listening: return "mic.fill"
        case .speaking: return "speaker.wave.2.fill"
        default: return nil
        }
    }

    var tone: RowTone? { self == .listening ? .accent : nil }

    /// Reserve time for a voice command after each announcement, even on a busy server.
    func mayAnnounce(after lastSpeech: ContinuousClock.Instant?, now: ContinuousClock.Instant) -> Bool {
        self == .listening && (lastSpeech.map { now >= $0.advanced(by: .seconds(5)) } ?? true)
    }
}

struct SessionWalk {
    private var sessions: [Session]?
    var needsOverview: Bool { sessions == nil }
    private var projects: [Project] = []
    private(set) var unavailable = false

    /// One warning per outage. Keep the baseline for changes on reconnection, but never speak it as current.
    mutating func lostConnection() -> String? {
        guard !unavailable else { return nil }
        unavailable = true
        return "No puedo actualizar las sesiones. Te aviso cuando vuelva la conexión."
    }

    mutating func update(_ all: [Session], projects: [Project], requested: Bool = false) -> String? {
        self.projects = projects
        let current = all.filter { $0.parentId == nil }
        let recovered = unavailable
        unavailable = false
        defer { sessions = current }
        guard let previous = sessions, !requested else { return overview(current) }
        let changes = Self.changes(from: previous, to: current)
        guard !changes.isEmpty else {
            return recovered ? "Conexión recuperada. Sin cambios." : nil
        }
        let intro = recovered ? "Conexión recuperada. Novedades." : "Novedades."
        return page(changes, intro: intro)
    }

    /// A fast turn may have already ended between polls. A missing row is never evidence of completion.
    static func changes(from previous: [Session], to current: [Session]) -> [Session] {
        var before: [String: Session] = [:]
        for s in previous { before[s.id] = s }
        return current.filter { s in
            guard let old = before[s.id] else { return s.state != .closed }
            if old.state != s.state { return true }
            guard s.state != .working, s.state != .closed, let end = s.raw["endedAt"].nonEmpty else { return false }
            return end != old.raw["endedAt"].nonEmpty
        }.sorted { priority($0) < priority($1) }
    }

    static func priority(_ s: Session) -> Int {
        switch s.state {
        case .waiting: return 0
        case .failed: return 1
        case .ready: return 2
        case .working: return 3
        case .closed: return 4
        }
    }

    private func overview(_ list: [Session]) -> String {
        let o = SessionOverview(list)
        let failed = list.filter { $0.state == .failed }
        let totals = "En marcha, \(o.workingCount). Esperando tu respuesta, \(o.needsYouCount). Con errores, \(failed.count). Listas, \(o.ready)."
        return page(o.needingYou + o.working + failed, intro: totals)
    }

    private func page(_ rows: [Session], intro: String) -> String {
        var lines = [intro]
        lines += rows.prefix(3).map(line)
        if rows.count > 3 { lines.append("Hay otras \(rows.count - 3).") }
        return lines.joined(separator: " ")
    }

    private func project(_ s: Session) -> String {
        if let name = projects.first(where: { $0.repo == s.repo })?.label, !name.isEmpty { return name }
        return s.repo?.split(separator: "/").last.map(String.init) ?? ""
    }

    private func line(_ s: Session) -> String {
        let name = [project(s), s.displayTitle].filter { !$0.isEmpty }
            .map { String(CarText.inline(String($0.prefix(140))).prefix(36)) }.joined(separator: ", ")
        let state: String
        switch s.state {
        case .working:
            if s.status == "queued" { state = "en cola" }
            else if let tool = s.raw["lastTool"].nonEmpty, s.status == "running" {
                state = "en marcha. Última herramienta, \(tool.prefix(32))"
            } else { state = "en marcha" }
        case .waiting: state = "espera tu respuesta"
        case .failed: state = "ha fallado"
        case .ready: state = "terminó su turno"
        case .closed: state = s.isClosed ? "se cerró" : "se detuvo"
        }
        return "\(name), \(state)."
    }
}
