// What the Mac's session tools send and read: the alarms that wake a session later (`/sessions/{id}/alarms`), the answer to
// a side question (`POST /sessions/{id}/btw`), a file published from this computer (`POST /sessions/{id}/files`), the pull
// request attached by hand (`link-pr`) and where its preview is served (`GET /sessions/{id}/preview`). No UI here.
import Foundation

// MARK: - Alarms

enum AlarmSchedule: Equatable, Sendable {
    /// The moment, as the server wrote it.
    case once(String)
    case daily(time: String, timeZone: String)

    init?(_ j: JSON) {
        switch j["type"].string {
        case "once": guard let at = j["at"].nonEmpty else { return nil }; self = .once(at)
        case "daily":
            guard let time = j["time"].nonEmpty, let zone = j["timeZone"].nonEmpty else { return nil }
            self = .daily(time: time, timeZone: zone)
        default: return nil
        }
    }
}

/// A saved instruction the session is woken with, once or every day.
struct SessionAlarm: Equatable, Sendable, Identifiable {
    var id: String
    var prompt: String
    var schedule: AlarmSchedule
    /// False once a one-time alarm has started, or its session closed.
    var enabled: Bool
    /// When it was due, while it waits for the session to be free.
    var pendingAt: String?

    init?(_ j: JSON) {
        guard let id = j["id"].nonEmpty, let prompt = j["prompt"].string, let schedule = AlarmSchedule(j["schedule"]) else { return nil }
        self.id = id; self.prompt = prompt; self.schedule = schedule
        enabled = j["enabled"].is(true)
        pendingAt = j["pendingAt"].nonEmpty
    }
    /// The `session_alarms` answer; nil when it is not one.
    static func parse(_ answer: JSON) -> [SessionAlarm]? { answer["alarms"].array.map { $0.compactMap(SessionAlarm.init) } }

    /// "Once, Dec 3, 10:15", "Every day at 09:30 · Europe/Madrid", then what holds or stopped it.
    func timing(now: Date = Date()) -> String {
        func when(_ iso: String) -> String { attentionDate(iso).map { formatEventTime($0, now: now) } ?? iso }
        var parts: [String]
        switch schedule {
        case .once(let at): parts = ["Once, \(when(at))"]
        case .daily(let time, let zone): parts = ["Every day at \(time)", zone]
        }
        if let pendingAt { parts.append("waiting since \(when(pendingAt))") } else if !enabled { parts.append("inactive") }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// An alarm being written: what to tell the agent, and the moment or the time of day, in this computer's time zone.
struct AlarmDraft: Equatable, Sendable {
    var prompt = ""
    var daily = false
    var date: Date

    /// The server keeps at most this much of an instruction.
    static let promptLimit = 10_000

    /// A one-time alarm has to be ahead; a daily one only takes the time of day from `date`.
    func canSave(now: Date = Date()) -> Bool {
        let said = prompt.cTrimmed
        return !said.isEmpty && said.utf16.count <= Self.promptLimit && (daily || date > now)
    }
    func arguments(session id: String, timeZone: TimeZone = .current) -> JSON {
        let schedule: JSON
        if daily {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let at = calendar.dateComponents([.hour, .minute], from: date)
            schedule = ["type": "daily", "time": .string(String(format: "%02d:%02d", at.hour ?? 0, at.minute ?? 0)),
                        "timeZone": .string(timeZone.identifier)]
        } else {
            schedule = ["type": "once", "at": .string(ISO8601DateFormatter().string(from: date))]
        }
        return ["sessionId": .string(id), "prompt": .string(prompt.cTrimmed), "schedule": schedule]
    }
}

// MARK: - Side questions

/// The answer to a side question (/btw), which also lands in the transcript.
struct SideAnswer: Equatable, Sendable {
    var text: String
    /// It could not be answered, and `text` says why.
    var failed: Bool
    init?(_ j: JSON) {
        guard j["id"].nonEmpty != nil, let text = j["text"].string else { return nil }
        self.text = text; failed = j["isError"].is(true)
    }
    /// The server waits for the answer, up to about five minutes.
    static let timeout: TimeInterval = 330
}

// MARK: - Published files

/// A file the server published for the session. Whoever holds its link downloads it without a token.
struct PublishedFile: Equatable, Sendable {
    var name: String
    var url: String
    init?(_ j: JSON) {
        guard let name = j["name"].nonEmpty, let url = j["url"].nonEmpty, safeWebURL(url) else { return nil }
        self.name = name; self.url = url
    }
}

// MARK: - Linked pull request

/// The pull request typed to attach to a session, as the server takes it: its number (with or without #) or its page on
/// GitHub. Nil for anything else.
func linkedPullReference(_ text: String) -> String? {
    let said = text.cTrimmed
    let digits = said.hasPrefix("#") ? String(said.dropFirst()) : said
    if let n = Int(digits), n > 0, digits.allSatisfy(\.isNumber) { return String(n) }
    guard safeWebURL(said), let parts = URL(string: said)?.pathComponents, let i = parts.firstIndex(of: "pull"),
          i + 1 < parts.count, let n = Int(parts[i + 1]), n > 0 else { return nil }
    return said
}

// MARK: - Preview

/// The first address in a session's preview record that a browser may open; nil while nothing is served.
func previewLink(_ record: JSON) -> String? {
    record["links"].items.lazy.compactMap { $0["url"].string }.first { safeWebURL($0) }
}
