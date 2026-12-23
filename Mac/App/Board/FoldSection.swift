// A line that opens what is under it: a small chevron, what the line says, and its contents indented to it. A finding, a
// security pass, what set the risk and an Envoyer deployment fold this way.
import SwiftUI

struct FoldSection<Heading: View, Content: View>: View {
    @Binding var open: Bool
    /// What the line is called aloud.
    let name: String
    @ViewBuilder let heading: Heading
    /// Built only while open.
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(Theme.caption2).foregroundStyle(Theme.muted).frame(width: 16)
                    heading
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).handCursor()
            .accessibilityLabel("\(name), \(open ? "collapse" : "expand")")
            if open { VStack(alignment: .leading, spacing: 6) { content() }.padding(.leading, 22) }
        }
    }
}
