// Header and controls for the PR tab shown in a detached AppKit window.
import SwiftUI

struct DetachedPullTabView: View {
    let workspace: PullWorkspace
    let pane: PullPaneState
    let tab: PullTab
    @EnvironmentObject private var navigator: Navigator
    @ObservedObject private var model: PullModel

    init(workspace: PullWorkspace, pane: PullPaneState, tab: PullTab) {
        self.workspace = workspace
        self.pane = pane
        self.tab = tab
        model = workspace.model
    }

    private func reattach() { DetachedWindows.shared.dock(navigator) }

    private var buttons: [HeaderButton] {
        var buttons: [HeaderButton] = []
        if tab == .run {
            if !model.profiles.isEmpty {
                buttons.append(HeaderButton(glyph: "slider.horizontal.3", label: "Run · \(model.shownProfile ?? "")") { model.pickProfile() })
            }
            if let id = model.runTarget, Store.shared.supports("delete") {
                buttons.append(HeaderButton(glyph: "trash", tip: "Delete Run", enabled: model.deletingRun == nil,
                                            destructive: true, loading: model.deletingRun == id) { model.deleteServed() })
            }
        }
        buttons.append(HeaderButton(glyph: "rectangle.portrait.and.arrow.right", label: "Reattach Tab",
                                    tip: "Reattach Tab (⌃⇧⌘T)", action: reattach))
        return buttons
    }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(title: tab.title, subtitle: "\(model.repo) #\(model.number)", buttons: buttons)
            if let error = model.error { Notice(message: error).padding(.horizontal, Theme.paneMargin) }
            PullTabMount(host: workspace.host(for: tab, in: pane)) { workspace.isDetached(tab, from: pane) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Button("Reattach Tab", action: reattach)
                .keyboardShortcut("t", modifiers: [.control, .shift, .command])
                .opacity(0).accessibilityHidden(true)
        }
        .onAppear { if tab == .run { workspace.coverRun(false) } }
        .onDisappear { if tab == .run { workspace.coverRun(true) } }
        .onReceive(NotificationCenter.default.publisher(for: .refreshScreen)) { _ in
            if Navigator.shared === navigator { model.refresh(tab: tab) }
        }
    }
}
