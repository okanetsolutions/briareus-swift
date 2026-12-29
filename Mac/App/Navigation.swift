// The main window's columns and the navigation between them: the sidebar, the detail pane's stack of screens, and the
// column beside a conversation (the Windows client's pull request panel).
import Combine
import SwiftUI

@MainActor
final class Navigator: ObservableObject {
    /// The main window's.
    static let main = Navigator()
    /// The navigator of the window in front: a page popped out into a window of its own opens what it opens there.
    static var shared: Navigator { DetachedWindows.shared.keyNavigator ?? main }

    /// A window of its own (DetachedWindows), not the main window.
    let detached: Bool
    init(stack: [Screen] = [.placeholder], detached: Bool = false) {
        self.stack = stack
        self.detached = detached
    }

    enum SidebarMode { case projects, settings }

    /// The detail pane's stack: its root first.
    @Published private(set) var stack: [Screen] = [.placeholder] {
        didSet { revision += 1; Navigator.stacksChanged.send() }
    }
    private(set) var revision = 0
    /// Any window's stack changed, or a window closed.
    static let stacksChanged = PassthroughSubject<Void, Never>()
    /// Whether any window has the screen on its stack.
    static func anyHas(_ screen: Screen) -> Bool {
        main.stack.contains(screen) || DetachedWindows.shared.navigators.contains { $0.stack.contains(screen) }
    }
    @Published var sidebarMode: SidebarMode = .projects
    /// The session whose column shows beside its conversation; nil takes the column away.
    @Published var panelSession: JSON?
    /// In one column, whether the detail is the visible pane.
    @Published var narrowShowsDetail = false
    /// The window is below the Windows client's `lg` breakpoint, one column at a time (set by the main window).
    var isNarrow = false

    /// The forms with unsaved changes, by the page each is on: each answers whether that page may go (asking first).
    private var leaveGuards: [(page: String, mayLeave: @MainActor () -> Bool)] = []

    var root: Screen { stack.first ?? .placeholder }
    var top: Screen { stack.last ?? .placeholder }
    /// The project of the page on show: the topmost screen on the stack that belongs to one.
    var shownRepo: String? { stack.reversed().lazy.compactMap(\.repo).first { !$0.isEmpty } }
    /// The row the sidebar highlights: the detail pane's root screen id.
    var selectedID: String? { root == .placeholder ? nil : root.id }

    /// A form registers here whenever it holds unsaved changes, in place of what its page registered before.
    func guardLeaving(_ mayLeave: @escaping @MainActor () -> Bool) {
        leaveGuards.removeAll { $0.page == top.id }
        leaveGuards.append((top.id, mayLeave))
    }
    /// Asks the forms on the pages above the first `staying`, the last one opened first, whether they may go. They stay
    /// registered, for a move another window may still refuse.
    func formsAgree(staying count: Int = 0) -> Bool {
        let staying = stack.prefix(count).map(\.id)
        for form in leaveGuards.reversed() where !staying.contains(form.page) {
            guard form.mayLeave() else { return false }
        }
        return true
    }
    /// Asks them for pages that go now, and forgets those forms once they all agree.
    private func mayLeave(staying count: Int = 0) -> Bool {
        guard formsAgree(staying: count) else { return false }
        let staying = stack.prefix(count).map(\.id)
        leaveGuards.removeAll { !staying.contains($0.page) }
        return true
    }

    /// Shows a screen as the detail pane's root, unless one with the same id already is. A page already in another window
    /// brings that window forward instead.
    func show(_ screen: Screen) {
        if DetachedWindows.shared.hasPullTab(self) {
            if DetachedWindows.shared.bringForward(screen, from: self) { return }
            push(screen)
            return
        }
        if stack.count == 1 && root == screen { narrowShowsDetail = true; return }
        if DetachedWindows.shared.bringForward(screen, from: self) { return }
        guard mayLeave(staying: root == screen ? 1 : 0) else { return }
        panelSession = nil
        if !detached { BrowserDock.shared.detailChanged(to: screen) }
        stack = [screen]
        narrowShowsDetail = true
    }
    /// Pops the page out into a window of its own, as it is, leaving the detail empty (the main window's alone).
    func popOut() {
        guard !detached, DetachedWindows.detachable(root), mayLeave() else { return }
        let moved = stack, panel = panelSession
        panelSession = nil
        BrowserDock.shared.dock(nil)
        stack = [.placeholder]
        narrowShowsDetail = false
        DetachedWindows.shared.open(moved, panel: panel)
    }
    /// The main window takes a popped-out page back, as it is, once the forms of both agreed (DetachedWindows.dock).
    func adopt(_ moved: [Screen], panel: JSON?) {
        guard !detached else { return }
        leaveGuards = []
        BrowserDock.shared.detailChanged(to: moved.first ?? .placeholder)
        stack = moved.isEmpty ? [.placeholder] : moved
        panelSession = panel
        narrowShowsDetail = true
    }
    /// Back to the page at the bottom of the stack.
    func popToRoot() {
        guard stack.count > 1, mayLeave(staying: 1) else { narrowShowsDetail = true; return }
        if top.id.hasPrefix("conversation:") { panelSession = nil }
        stack = [root]
    }
    func push(_ screen: Screen) {
        if top == screen { return }
        stack.append(screen)
        narrowShowsDetail = true
    }
    /// Reveals an attached tab without discarding the pages already in this window.
    func receivePullTab(_ screen: Screen, at revision: Int, while valid: () -> Bool) -> Bool {
        guard self.revision == revision, formsAgree(), self.revision == revision, valid() else { return false }
        if stack == [.placeholder] {
            if !detached { BrowserDock.shared.detailChanged(to: screen) }
            panelSession = nil
            stack = [screen]
        } else if top != screen {
            push(screen)
        }
        narrowShowsDetail = true
        return top == screen
    }

    func pop() {
        if stack.count > 1 {
            // A pushed form with unsaved changes (⚡ Webhook, ✉ Mail wake) asks first.
            guard mayLeave(staying: stack.count - 1) else { return }
            if top.id.hasPrefix("conversation:") { panelSession = nil }
            stack.removeLast()
        } else { narrowShowsDetail = false }
    }
    /// Backspace, Escape or ⌥← in the detail pane (pane.c WM_KEYDOWN): a pushed screen goes back, and in one column the
    /// root goes back to the sidebar. False when there is nowhere to go.
    func goBack() -> Bool {
        if stack.count > 1 { pop(); return true }
        if isNarrow && narrowShowsDetail && root != .placeholder { narrowShowsDetail = false; return true }
        return false
    }
    /// Empties the detail pane after its conversation was deleted, unless a form there keeps its unsaved changes.
    func clear() {
        guard mayLeave() else { return }
        panelSession = nil
        BrowserDock.shared.dock(nil)
        stack = [.placeholder]
        narrowShowsDetail = false
    }
    /// Signing out or a revoked token: everything goes.
    func reset() {
        leaveGuards = []
        panelSession = nil
        BrowserDock.shared.reset()
        DetachedWindows.shared.closeAll()
        MediaWindows.shared.closeAll()
        stack = [.placeholder]
        BoardModels.reset()
        sidebarMode = .projects
        narrowShowsDetail = false
    }
}
