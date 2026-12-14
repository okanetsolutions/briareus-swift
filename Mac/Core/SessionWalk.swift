// A spoken tour of the sessions. Only the current walk's snapshots are compared, never a saved list from another day.
import Foundation

/// What the walk screen shows and when an automatic update may take the floor.
enum WalkPhase: Equatable, Sendable {
    case idle, starting, listening, speaking, ending

    var label: String {
        switch self {
        case .idle: return "Escucha un resumen y los cambios de tus sesiones, incluso con el iPhone bloqueado. El micrófono permanece activo durante el paseo. Los comandos se reconocen en el iPhone y el audio no se guarda ni se envía."
        case .starting: return "Preparando el micrófono…"
        case .listening: return "Te escucho"
        case .speaking: return "Leyendo novedades"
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

enum WalkCommand: Equatable, Sendable {
    case overview, waiting, working, failed, next, repeatLast, stop, find(String)

    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// Recognize the end of an utterance even if the recognizer picked up conversation earlier in the walk.
    init?(_ text: String) {
        let words = " " + Self.normalize(text)
        func ends(_ phrases: String...) -> Bool { phrases.contains { words.hasSuffix(" " + $0) } }
        if ends("terminar paseo", "termina el paseo", "fin del paseo", "detener paseo") { self = .stop }
        else if ends("como vamos", "como va todo", "resumen", "ponme al dia") { self = .overview }
        else if ends("quien me necesita", "quien espera", "pendientes") { self = .waiting }
        else if ends("en marcha", "quien esta trabajando", "quienes estan trabajando") { self = .working }
        else if ends("que fallo", "que ha fallado", "fallos") { self = .failed }
        else if ends("siguiente", "dime mas") { self = .next }
        else if ends("repite", "repetir") { self = .repeatLast }
        else if let range = words.range(of: " como va ", options: .backwards) {
            let query = words[range.upperBound...].split(separator: " ")
                .drop { ["la", "el", "de", "sesion", "proyecto"].contains(String($0)) }.joined(separator: " ")
            guard !query.isEmpty else { return nil }
            self = .find(query)
        } else { return nil }
    }
}

struct SessionWalk {
    private var sessions: [Session]?
    private var projects: [Project] = []
    private var remaining: [String] = []
    private var last = ""
    private(set) var unavailable = false

    /// One warning per outage. Keep the baseline for changes on reconnection, but never speak it as current.
    mutating func lostConnection() -> String? {
        guard !unavailable else { return nil }
        unavailable = true
        return "No puedo actualizar las sesiones. Te aviso cuando vuelva la conexión."
    }

    mutating func update(_ all: [Session], projects: [Project]) -> String? {
        self.projects = projects
        let current = all.filter { $0.parentId == nil }
        let recovered = unavailable
        unavailable = false
        defer { sessions = current }
        guard let previous = sessions else { return overview(current) }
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

    private static func priority(_ s: Session) -> Int {
        switch s.state {
        case .waiting: return 0
        case .failed: return 1
        case .ready: return 2
        case .working: return 3
        case .closed: return 4
        }
    }

    mutating func reply(_ command: WalkCommand) -> String {
        if command != .stop {
            if unavailable { return "Sigo sin poder actualizar las sesiones." }
            if self.sessions == nil { return "Estoy consultando las sesiones." }
        }
        let sessions = self.sessions ?? []
        switch command {
        case .overview: return overview(sessions)
        case .waiting: return page(SessionOverview(sessions).needingYou, empty: "Nadie espera tu respuesta.")
        case .working: return page(SessionOverview(sessions).working, empty: "No hay sesiones en marcha.")
        case .failed: return page(sessions.filter { $0.state == .failed }, empty: "No hay sesiones fallidas.")
        case .repeatLast: return last
        case .next:
            let wanted = Set(remaining)
            let rows = sessions.filter { wanted.contains($0.id) }
            let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return page(remaining.compactMap { byID[$0] }, empty: "No hay más sesiones en esta lista.")
        case .find(let query):
            let matches = sessions.filter { s in
                !s.isClosed && WalkCommand.normalize("\(project(s)) \(s.displayTitle)").contains(query)
            }
            return page(matches, empty: "No encuentro esa sesión.")
        case .stop: return "Paseo terminado."
        }
    }

    private mutating func overview(_ list: [Session]) -> String {
        let o = SessionOverview(list)
        let failed = list.filter { $0.state == .failed }
        let totals = "En marcha, \(o.workingCount). Esperando tu respuesta, \(o.needsYouCount). Con errores, \(failed.count). Listas, \(o.ready)."
        return page(o.needingYou + o.working + failed, intro: totals)
    }

    /// Keep each spoken turn short. The next page resolves IDs against the latest successful read.
    private mutating func page(_ rows: [Session], intro: String = "", empty: String = "") -> String {
        remaining = rows.dropFirst(3).map(\.id)
        var lines = [intro]
        if rows.isEmpty { lines.append(empty) }
        lines += rows.prefix(3).map(line)
        if !remaining.isEmpty { lines.append("Quedan \(remaining.count). Di siguiente para continuar.") }
        last = lines.filter { !$0.isEmpty }.joined(separator: " ")
        return last
    }

    private func project(_ s: Session) -> String {
        if let name = projects.first(where: { $0.repo == s.repo })?.label, !name.isEmpty { return name }
        return s.repo?.split(separator: "/").last.map(String.init) ?? ""
    }

    private func line(_ s: Session) -> String {
        let name = [project(s), s.displayTitle].filter { !$0.isEmpty }
            .map { String(CarText.inline(String($0.prefix(140))).prefix(58)) }.joined(separator: ", ")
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
