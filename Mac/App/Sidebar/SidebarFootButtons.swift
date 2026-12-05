// The buttons along the sidebar's foot (SidebarFooter.swift): Settings, SSH servers and Sign out as symbols, and Select
// with its name, each drawn as the strip's buttons at the top of the sidebar are (StripButton).
import SwiftUI

/// One of the foot's icon buttons, drawn as the strip's at the top of the sidebar and named for its tip and VoiceOver.
struct FootIcon: View {
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        StripButton(active: false, action: action) { Image(systemName: symbol).font(Theme.subheadline).foregroundStyle(Theme.ink) }
            .frame(width: SidebarFooter.buttonSize, height: SidebarFooter.buttonSize)
            .help(label).accessibilityLabel(label)
    }
}

/// Select: the accent while on. It turns ☑ Select on and off inside a project; on the projects list it is drawn dimmed and does nothing.
struct SelectToggle: View {
    var sessions: SidebarSessions?
    var body: some View {
        if let sessions { Observed(model: sessions) } else { Self.button(on: false, action: {}).disabled(true).opacity(0.5) }
    }
    private struct Observed: View {
        @ObservedObject var model: SidebarSessions
        var body: some View { SelectToggle.button(on: model.selectMode) { model.toggleSelectMode() } }
    }
    private static func button(on: Bool, action: @escaping () -> Void) -> some View {
        StripButton(active: on, action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark.square.fill" : "checkmark.square")
                Text("Select")
            }
            .font(Theme.footnote).foregroundStyle(on ? Theme.accent : Theme.ink).lineLimit(1).padding(.horizontal, 8)
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(height: SidebarFooter.buttonSize)
        .help("Select conversations to close or delete")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
