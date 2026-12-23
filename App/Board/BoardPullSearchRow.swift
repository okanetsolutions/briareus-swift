// The search over a phone board's pull requests, a row above them: Core's PullListing does the narrowing, and what is typed
// goes with the screen.
import SwiftUI

struct BoardPullSearchRow: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Title, number, branch, author or label", text: $text)
                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                .accessibilityLabel("Search pull requests")
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Clear the search")
            }
        }
        .font(.subheadline)
    }
}
