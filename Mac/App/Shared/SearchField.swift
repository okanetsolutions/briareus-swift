// The box that narrows a list as it is typed in: a magnifying glass, the words, and a ✕ that clears them, as Escape does.
import SwiftUI

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    /// Whether the box has the keyboard, for a screen that takes it back when something is picked; its own otherwise.
    private let given: FocusState<Bool>.Binding?
    @FocusState private var own: Bool
    private var focused: FocusState<Bool>.Binding { given ?? $own }
    /// Enter, for a list whose first row it opens.
    private let submit: () -> Void

    init(_ prompt: String, text: Binding<String>, focused: FocusState<Bool>.Binding? = nil, submit: @escaping () -> Void = {}) {
        self.prompt = prompt; _text = text; given = focused; self.submit = submit
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(Theme.caption).foregroundStyle(Theme.muted).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain).font(Theme.footnote).foregroundStyle(Theme.ink)
                .focused(focused)
                .onSubmit(submit)
                .onExitCommand { text = ""; focused.wrappedValue = false }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(Theme.caption) }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted).handCursor()
                    .help("Clear the search").accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.field))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.md).strokeBorder(focused.wrappedValue ? Theme.accentDim : Theme.line, lineWidth: 1))
    }
}
