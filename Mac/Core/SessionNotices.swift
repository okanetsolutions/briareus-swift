// Which changes to a pinned conversation are worth a notification: it needs an answer, its turn finished or it failed. The
// first time a conversation is seen only sets where it stood, so opening the app or pinning one says nothing.
import Foundation

struct SessionNotice: Equatable, Sendable {
    var session: Session
    /// "Needs your answer", "Turn finished" or "Session failed".
    var status: String
}

struct SessionNotices: Sendable {
    /// The pinned conversations as last seen, by id.
    private var seen: [String: Session] = [:]

    init() {}

    /// There is a pinned conversation that can still change: closed, it takes no turns until it is reopened.
    var follows: Bool { seen.values.contains { !$0.isClosed } }
    /// A followed conversation as last seen.
    func session(_ id: String) -> Session? { seen[id] }

    /// What changed since the last list; conversations no longer pinned or listed are forgotten.
    mutating func observe(_ sessions: [Session]) -> [SessionNotice] {
        let pinned = sessions.filter(\.isPinned)
        let notices = pinned.compactMap { next in
            Self.status(from: seen[next.id], to: next).map { SessionNotice(session: next, status: $0) }
        }
        seen = Dictionary(pinned.map { ($0.id, $0) }) { $1 }
        return notices
    }

    /// The words for a change; a turn quicker than two looks still shows, by the time it ended.
    static func status(from previous: Session?, to next: Session) -> String? {
        guard let previous else { return nil }
        let before = previous.state, after = next.state
        let ended = next.raw["endedAt"].nonEmpty.map { $0 != previous.raw["endedAt"].string } ?? false
        switch after {
        case .waiting where before != .waiting || ended: return "Needs your answer"
        case .ready where before == .working || ended: return "Turn finished"
        case .failed where before != .failed: return "Session failed"
        default: return nil
        }
    }
}
