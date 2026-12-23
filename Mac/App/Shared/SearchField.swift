// The box that narrows a list as it is typed in: a magnifying glass, the words, and a ✕ that clears them, as Escape does.
import SwiftUI

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    /// Enter, for a list whose first row it opens; the box then lets go of the keyboard.
    var submit: (() -> Void)?
    @FocusState private var focused: Bool

    init(_ prompt: String, text: Binding<String>, submit: (() -> Void)? = nil) {
        self.prompt = prompt; _text = text; self.submit = submit
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(Theme.caption).foregroundStyle(Theme.muted).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain).font(Theme.footnote).foregroundStyle(Theme.ink)
                .focused($focused)
                .onSubmit { if let submit { submit(); focused = false } }
                .onExitCommand { text = ""; focused = false }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(Theme.caption) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted).handCursor()
                    .help("Clear the search").accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.field))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.md).strokeBorder(focused ? Theme.accentDim : Theme.line, lineWidth: 1))
    }
}
