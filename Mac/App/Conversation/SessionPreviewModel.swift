// Where a session's preview is being served (`GET /sessions/{id}/preview`), for the link in its conversation's header.
import Combine
import Foundation

@MainActor
final class SessionPreviewModel: ObservableObject {
    /// The first address a browser may open; nil while nothing is served.
    @Published private(set) var link: String?

    /// A read that fails keeps the link shown: the server may only be out of reach.
    func load(session id: String) async {
        guard Store.shared.supports("session_preview"),
              let record = await boardCall("session_preview", ["sessionId": .string(id)]).value else { return }
        let next = previewLink(record)
        if next != link { link = next }
    }
}
