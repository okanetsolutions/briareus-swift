// GPT-Live delegates to Responses. Only the fixed tools below can reach Briareus, all via the phone's scoped reads.
import Foundation

struct WalkToolCall: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case list(query: String, state: String, offset: Int)
        case progress(String)
        case end
        case invalid
    }

    let id: String
    let action: Action

    /// Completed function items arrive inside response.event. The response.completed snapshot omits the items.
    init?(_ envelope: JSON) {
        let event = envelope["event"], item = event["item"]
        guard envelope["type"].string == "response.event", event["type"].string == "response.output_item.done",
              item["type"].string == "function_call", let id = item["call_id"].nonEmpty else { return nil }
        self.id = id
        guard let text = item["arguments"].string, let args = JSON.parse(text), args.isObject else {
            action = .invalid
            return
        }
        switch item["name"].string {
        case "list_sessions":
            let state = args["state"].string ?? "all"
            guard state == "all" || SessionState(rawValue: state) != nil else { action = .invalid; return }
            action = .list(query: args["query"].string ?? "", state: state, offset: max(0, args["offset"].int32 ?? 0))
        case "session_progress":
            action = args["id"].nonEmpty.map(Action.progress) ?? .invalid
        case "end_walk": action = args.keys.isEmpty ? .end : .invalid
        default: action = .invalid
        }
    }

    /// One client function at a time (parallel_tool_calls is disabled on the server).
    func response(_ result: JSON) -> [JSON] {
        [["type": "response.item.create", "item": ["type": "function_call_output",
          "call_id": .string(id), "output": .string(result.serialized())]], ["type": "response.create"]]
    }

    static func commentary(_ report: String) -> JSON {
        ["type": "session.commentary.append", "delegation_id": .null, "content": .string(report)]
    }
}

/// Each tool uses a new list. Tool arguments never determine the operation, URL or a session outside this list.
struct WalkSessions {
    let rows: [Session]
    let projects: [Project]

    init(_ sessions: [Session], projects: [Project]) {
        rows = sessions.filter { $0.parentId == nil }
        self.projects = projects
    }

    private func name(_ session: Session) -> String {
        projects.first { $0.repo == session.repo }?.title ?? session.repo ?? ""
    }

    private func summary(_ s: Session) -> JSON {
        ["id": .string(s.id), "project": .string(String(name(s).prefix(80))),
         "title": .string(String(s.displayTitle.prefix(120))), "state": .string(s.state.rawValue),
         "status": .string(s.status), "endedAt": JSON(s.raw["endedAt"].string),
         "lastTool": JSON(s.raw["lastTool"].string.map { String($0.prefix(60)) })]
    }

    func list(query: String, state: String, offset: Int) -> JSON {
        let matched = rows.filter { s in
            query.isEmpty || "\(name(s)) \(s.repo ?? "") \(s.displayTitle)".localizedStandardContains(query)
        }
        let overview = SessionOverview(matched)
        let selected = matched.filter { state == "all" || $0.state.rawValue == state }
            .sorted { SessionWalk.priority($0) < SessionWalk.priority($1) }
        let start = min(max(offset, 0), selected.count)
        let page = selected.dropFirst(start).prefix(10)
        let next = start + page.count
        return ["totals": ["working": JSON(overview.workingCount), "waiting": JSON(overview.needsYouCount),
                           "ready": JSON(overview.ready), "failed": JSON(matched.filter { $0.state == .failed }.count)],
                "matches": JSON(selected.count), "sessions": .array(page.map(summary)),
                "nextOffset": next < selected.count ? JSON(next) : .null]
    }

    /// Only the latest assistant text and an unanswered question. Never forward a raw record, user turn or tool log.
    func progress(_ id: String, detail: JSON) -> JSON {
        guard let row = rows.first(where: { $0.id == id }) else { return ["error": "Session unavailable"] }
        let current = Session(detail["session"]).flatMap { $0.id == id ? $0 : nil }
        let s = current ?? row
        var result = summary(s)
        var transcript = Transcript()
        if current != nil { transcript.append(detail["events"]) }
        if let text = transcript.events.last(where: { $0.kind == "text" && $0.text != nil })?.text
            ?? s.raw["lastText"].nonEmpty {
            result["latestAgentText"] = .string(String(text.prefix(1000)))
        }
        if s.state == .waiting, let question = transcript.pendingQuestion {
            result["question"] = .string(String(question.text.prefix(500)))
            result["options"] = JSON(question.options.prefix(5).map { String($0.prefix(80)) })
        }
        if let number = s.pullNumber { result["pull"] = JSON(number) }
        return result
    }
}
