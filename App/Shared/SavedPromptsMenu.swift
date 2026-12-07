// The saved prompts as the phone's composers offer them, as the Mac's 📚 does: a round button beside 📎 in a conversation
// and a new conversation, whose menu lists the project's prompts and the ones offered everywhere; choosing one adds it to
// the box. The errand sheet lists the same rows under its own label.
import SwiftUI

/// 📚 beside 📎: the project's saved prompts, read when the composer appears, as a menu that adds the chosen one.
struct SavedPromptsButton: View {
    let repo: String?
    var enabled = true
    let choose: (SavedPrompt) -> Void

    var body: some View {
        // A new project is a new list: keyed on it, the button starts over on its own model.
        SavedPromptsLoadedMenu(repo: repo, enabled: enabled, choose: choose).id(repo ?? "")
    }
}

private struct SavedPromptsLoadedMenu: View {
    let enabled: Bool
    let choose: (SavedPrompt) -> Void
    @StateObject private var prompts: SavedPromptsModel

    init(repo: String?, enabled: Bool, choose: @escaping (SavedPrompt) -> Void) {
        self.enabled = enabled; self.choose = choose
        _prompts = StateObject(wrappedValue: SavedPromptsModel(repo: repo))
    }

    var body: some View {
        Menu {
            if prompts.loading {
                Text("Loading saved prompts\u{2026}")
            } else if prompts.error != nil {
                Button("Retry saved prompts", systemImage: "arrow.clockwise") { Task { await prompts.load() } }
            } else if prompts.prompts.isEmpty {
                Text("No saved prompts yet")
            } else {
                SavedPromptItems(prompts: prompts.prompts, choose: choose)
            }
        } label: {
            Image(systemName: "books.vertical").font(.footnote.weight(.semibold)).foregroundStyle(.primary)
                .frame(width: 32, height: 32).background(Theme.field, in: Circle())
        }
        .disabled(!enabled)
        .accessibilityLabel("Saved prompts")
        .task { await prompts.load() }
    }
}

/// One row per saved prompt, in Core's order; the ones offered on every project carry a globe.
struct SavedPromptItems: View {
    let prompts: [SavedPrompt]
    let choose: (SavedPrompt) -> Void

    var body: some View {
        ForEach(prompts) { p in
            Button { choose(p) } label: {
                if p.everywhere { Label(p.title, systemImage: "globe") } else { Text(p.title) }
            }
        }
    }
}
