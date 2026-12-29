// Pages in windows of their own (the Windows client's detached.c): a conversation, Usage, Status or WhatsApp
// pops out of the main window's detail, as it is, into a window over where it was, so several can sit side by side; the
// window's dock button puts it back. Each window has a navigator of its own, so what a page there opens stays there, and
// picking a page that already has a window brings that window forward.
import AppKit
import SwiftUI

@MainActor
final class DetachedWindows: NSObject, NSWindowDelegate {
    static let shared = DetachedWindows()
    private struct Entry {
        let window: NSWindow
        let navigator: Navigator
        let pullTab: PullTabWindow?
    }

    private var entries: [Entry] = []

    /// The pages that can have a window of their own.
    static func detachable(_ screen: Screen) -> Bool {
        switch screen {
        case .conversation, .usage, .status, .webApp: return true
        default: return false
        }
    }

    /// The navigator of the window in front, when it is one of these.
    var keyNavigator: Navigator? {
        guard let key = NSApp.keyWindow else { return nil }
        return entries.first { $0.window === key }?.navigator
    }
    func owns(_ window: NSWindow) -> Bool { entries.contains { $0.window === window } }
    func hasPullTab(_ navigator: Navigator) -> Bool {
        entries.contains { $0.navigator === navigator && $0.pullTab != nil }
    }
    var navigators: [Navigator] { entries.map(\.navigator) }

    /// A page asked for in one window that another already shows: that window comes forward and keeps it. A window's own
    /// page asked for from deeper in that window goes back to it there.
    func bringForward(_ screen: Screen, from asking: Navigator) -> Bool {
        if asking.detached && asking.root == screen {
            asking.popToRoot()
            return true
        }
        if let e = entries.first(where: { $0.pullTab == nil && $0.navigator !== asking && $0.navigator.root == screen }) {
            front(e.window)
            return true
        }
        if asking.detached && Navigator.main.root == screen, let main = BrowserWindows.mainWindow {
            front(main)
            return true
        }
        return false
    }

    /// Opens a window on `stack`, over the main window's detail.
    func open(_ stack: [Screen], panel: JSON?) {
        open(stack, panel: panel, pullTab: nil)
    }

    func show(_ workspace: PullWorkspace, tab: PullTab) -> Bool {
        guard let entry = entries.first(where: { $0.pullTab?.workspace === workspace && $0.pullTab?.tab == tab }) else { return false }
        entry.navigator.popToRoot()
        front(entry.window)
        return true
    }

    func open(_ workspace: PullWorkspace, tab: PullTab, from origin: Navigator, openMain: @escaping () -> Void) {
        if show(workspace, tab: tab) { return }
        let screen = Screen.pull(repo: workspace.model.repo, number: workspace.model.number, stack: nil, summary: nil)
        workspace.detach(tab)
        open([screen], panel: nil, pullTab: PullTabWindow(workspace: workspace, tab: tab, origin: origin, openMain: openMain))
    }

    private func open(_ stack: [Screen], panel: JSON?, pullTab: PullTabWindow?) {
        let nav = Navigator(stack: stack, detached: true)
        nav.panelSession = panel
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.tabbingMode = .disallowed
        w.minSize = NSSize(width: 420, height: 360)
        w.title = pullTab?.title ?? Self.title(stack.first ?? .placeholder)
        w.delegate = self
        if let main = BrowserWindows.mainWindow {
            // Over the detail it left, a little down and to the right so it reads as a new window.
            let f = main.frame
            let x = f.minX + Theme.sidebarWidth + 24
            var frame = NSRect(x: x, y: f.minY + 24, width: max(f.width - Theme.sidebarWidth - 48, 600), height: max(f.height - 48, 480))
            if let area = (main.screen ?? NSScreen.main)?.visibleFrame {
                frame.size.width = min(frame.width, area.width); frame.size.height = min(frame.height, area.height)
                frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
                frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
            }
            w.setFrame(frame, display: false)
        } else {
            w.center()
        }
        if pullTab != nil, let previous = entries.last(where: { $0.pullTab != nil })?.window,
           previous.screen == w.screen, let area = previous.screen?.visibleFrame {
            let next = previous.frame.offsetBy(dx: 24, dy: -24)
            if area.contains(next) { w.setFrameOrigin(next.origin) }
        }
        entries.append(Entry(window: w, navigator: nav, pullTab: pullTab))
        // In front before its page is built, so the page's own reads of the navigator find this window's.
        w.makeKeyAndOrderFront(nil)
        w.contentView = NSHostingView(rootView: DetachedWindowView(pullTab: pullTab).withConnectivityBanner()
            .environmentObject(Store.shared).environmentObject(nav)
            .frame(minWidth: 420, minHeight: 360).noWritingTools())
    }

    /// The window's page, as it is, goes back to the main window's detail, and the window closes. A form with unsaved
    /// changes asks first, the window's own before the one it would replace: refusing either leaves both as they are.
    func dock(_ nav: Navigator) {
        guard let i = entries.firstIndex(where: { $0.navigator === nav }), nav.formsAgree() else { return }
        if let pullTab = entries[i].pullTab {
            let source = entries.first { $0.navigator === pullTab.origin && $0.pullTab?.workspace !== pullTab.workspace }
            let destination = source?.navigator ?? Navigator.main
            let screen = nav.root
            // Keep the destination's existing stack, including any form underneath this PR.
            if destination.top == screen {
                destination.narrowShowsDetail = true
            } else {
                destination.push(screen)
            }
            pullTab.workspace.model.tab = pullTab.tab
            entries[i].window.close()
            if let window = source?.window ?? BrowserWindows.mainWindow { front(window) }
            else { pullTab.openMain() }
            return
        }
        guard Navigator.main.formsAgree() else { return }
        let w = entries[i].window, stack = nav.stack, panel = nav.panelSession
        entries.remove(at: i)
        w.contentView = nil
        w.close()
        // A step later, so the page's views (a web page's own view among them) have left the closed window. Its models
        // are checked only once the main window has taken the page, so they live on through the move.
        DispatchQueue.main.async {
            Navigator.main.adopt(stack, panel: panel)
            Navigator.stacksChanged.send()
            self.bringMainForward()
        }
    }

    /// The main window in front of the others, out of the Dock when it was there.
    func bringMainForward() {
        if let main = BrowserWindows.mainWindow { front(main) }
    }

    /// Signing out: every window goes.
    func closeAll() { for e in entries { e.window.close() } }

    /// Closing the window drops its page, so a form there with unsaved changes asks first.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        entries.first { $0.window === sender }?.navigator.formsAgree() ?? true
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, let i = entries.firstIndex(where: { $0.window === w }) else { return }
        let entry = entries.remove(at: i)
        if let pullTab = entry.pullTab {
            pullTab.workspace.attach(pullTab.tab)
            BoardModels.release(pullTab.workspace.model.id)
        }
        // The page goes with its window, and its polling with it.
        w.contentView = nil
        Navigator.stacksChanged.send()
    }

    private func front(_ w: NSWindow) {
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
    }

    static func title(_ screen: Screen) -> String {
        switch screen {
        case .conversation(_, let session): return session.flatMap { Session($0) }?.displayTitle ?? "Conversation"
        case .usage: return "Usage"
        case .status: return "Status"
        case .webApp(let app): return app.name
        default: return "Briareus"
        }
    }
}

/// A window's page: the detail pane on its navigator, and beside a conversation, its pull request column.
private struct DetachedWindowView: View {
    let pullTab: PullTabWindow?
    @EnvironmentObject private var navigator: Navigator

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let pullTab, navigator.stack.count == 1, navigator.root.id == pullTab.workspace.model.id {
                    DetachedPullTabView(workspace: pullTab.workspace, tab: pullTab.tab)
                } else {
                    DetailPane()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let session = navigator.panelSession {
                SessionPanel(session: session)
                    .id(session["id"].string ?? "")
                    .frame(width: Theme.panelWidth)
                    .frame(maxHeight: .infinity)
                    .background(Theme.sidebar)
                    .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
            }
        }
        .background(Theme.canvas)
        .foregroundStyle(Theme.ink)
    }
}

@MainActor
private struct PullTabWindow {
    let workspace: PullWorkspace
    let tab: PullTab
    weak var origin: Navigator?
    let openMain: () -> Void

    var title: String { "\(workspace.model.repo) #\(workspace.model.number) · \(tab.title)" }
}

private struct DetachedPullTabView: View {
    let workspace: PullWorkspace
    let tab: PullTab
    @EnvironmentObject private var navigator: Navigator
    @ObservedObject private var model: PullModel

    init(workspace: PullWorkspace, tab: PullTab) {
        self.workspace = workspace
        self.tab = tab
        model = workspace.model
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if tab == .run {
                    if model.serve.needsServing && !model.runPending {
                        Button("Run") { model.prepare(.run) }
                    }
                    if !model.profiles.isEmpty { Button("Run · \(model.shownProfile ?? "")") { model.pickProfile() } }
                    if let id = model.runTarget, Store.shared.supports("delete") {
                        TrashButton(deleting: model.deletingRun == id, enabled: model.deletingRun == nil) { model.deleteServed() }
                    }
                }
                Spacer()
                Button { DetachedWindows.shared.dock(navigator) } label: {
                    Label("Reattach Tab", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .keyboardShortcut("d", modifiers: [.command, .option])
            }
            .padding(12)
            if let error = model.error { Notice(message: error).padding(.horizontal, Theme.paneMargin) }
            PullTabMount(host: workspace.host(for: tab)).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(NotificationCenter.default.publisher(for: .refreshScreen)) { _ in
            if Navigator.shared === navigator { model.refresh(tab: tab) }
        }
    }
}
