// The composer's own state: what is typed, and the drafts of conversations left for a screen pushed over them.
import SwiftUI

/// What is typed, kept apart from the conversation so a keystroke does not lay the transcript out again.
@MainActor
final class ComposerState: ObservableObject {
    @Published var text = ""
    @Published var lines = 1
    @Published var focused = false
    @Published var focus = FocusRequest()
    var trimmedEmpty: Bool { text.cTrimmed.isEmpty }
    func focusNow() { focus.tick += 1 }
}

/// Text typed into a conversation that was left for a screen pushed over it, until it comes back.
@MainActor
enum ConversationDrafts { static var text: [String: String] = [:] }
