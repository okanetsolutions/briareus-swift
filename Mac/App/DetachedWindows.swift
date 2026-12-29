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
    weak var mainSceneWindow: NSWindow?
    private var reattach: Task<Void, Never>?
    private weak var reattachingWindow: NSWindow?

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
        let pane = workspace.pane(for: origin)
        workspace.detach(tab, from: pane)
        open([screen], panel: nil, pullTab: PullTabWindow(workspace: workspace, tab: tab, pane: pane, openMain: openMain))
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
        guard let source = entries.first(where: { $0.navigator === nav }), nav.formsAgree(), owns(source.window) else { return }
        if let pullTab = source.pullTab {
            dock(pullTab, from: source)
            return
        }
        guard Navigator.main.formsAgree(), let i = entries.firstIndex(where: { $0.window === source.window }) else { return }
        let w = source.window, stack = nav.stack, panel = nav.panelSession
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

    private func dock(_ pullTab: PullTabWindow, from source: Entry) {
        cancelReattach()
        let origin = entries.first { $0.navigator === pullTab.pane.navigator && $0.pullTab?.workspace !== pullTab.workspace }
        let destination = origin?.navigator ?? Navigator.main
        let sourceRevision = source.navigator.revision
        let destinationRevision = destination.revision
        if let window = origin?.window ?? mainSceneWindow, window.isVisible || window.isMiniaturized {
            front(window)
            if window.isVisible && !window.isMiniaturized {
                finishDock(pullTab, source: source, destination: destination, window: window,
                           revision: destinationRevision, sourceRevision: sourceRevision)
                return
            }
        } else {
            pullTab.openMain()
        }

        reattachingWindow = source.window
        reattach = Task { [weak self] in
            // A scene request can be delayed or cancelled. Keep the detached tab live throughout the wait.
            guard let self else { return }
            defer { if !Task.isCancelled { self.cancelReattach() } }
            guard let window = await PullTabHandoff.waitForWindow({
                origin?.window ?? self.mainSceneWindow
            }, while: {
                Store.shared.connected &&
                self.entries.contains { $0.window === source.window } &&
                source.navigator.revision == sourceRevision && destination.revision == destinationRevision
            }) else { return }
            self.finishDock(pullTab, source: source, destination: destination, window: window,
                            revision: destinationRevision, sourceRevision: sourceRevision)
        }
    }

    private func finishDock(_ pullTab: PullTabWindow, source: Entry, destination: Navigator, window: NSWindow,
                            revision: Int, sourceRevision: Int) {
        guard !Task.isCancelled, Store.shared.connected, source.navigator.revision == sourceRevision, owns(source.window),
              window.isVisible, !window.isMiniaturized,
              destination.receivePullTab(source.navigator.root, at: revision, while: {
                  !Task.isCancelled && Store.shared.connected && source.navigator.revision == sourceRevision && owns(source.window) &&
                  window.isVisible && !window.isMiniaturized
              }),
              source.navigator.revision == sourceRevision, owns(source.window),
              window.isVisible, !window.isMiniaturized else { return }
        front(window)
        guard window.isVisible && !window.isMiniaturized else { return }
        pullTab.workspace.attach(pullTab.tab, from: pullTab.pane, to: pullTab.workspace.pane(for: destination))
        source.window.close()
    }

    private func cancelReattach() {
        reattach?.cancel()
        reattach = nil
        reattachingWindow = nil
    }

    /// The main window in front of the others, out of the Dock when it was there.
    func bringMainForward() {
        if let main = BrowserWindows.mainWindow { front(main) }
    }

    /// Signing out: every window goes.
    func closeAll() {
        cancelReattach()
        for e in entries { e.window.close() }
    }

    /// Closing the window drops its page, so a form there with unsaved changes asks first.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        entries.first { $0.window === sender }?.navigator.formsAgree() ?? true
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, let i = entries.firstIndex(where: { $0.window === w }) else { return }
        if reattachingWindow === w { cancelReattach() }
        let entry = entries.remove(at: i)
        if let pullTab = entry.pullTab {
            pullTab.workspace.attach(pullTab.tab, from: pullTab.pane, to: nil)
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
                    DetachedPullTabView(workspace: pullTab.workspace, pane: pullTab.pane, tab: pullTab.tab)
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
    let pane: PullPaneState
    let openMain: () -> Void

    var title: String { "\(workspace.model.repo) #\(workspace.model.number) · \(tab.title)" }
}


/// Registers the actual SwiftUI main scene as soon as AppKit gives it a window.
struct MainWindowReference: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { DetachedWindows.shared.mainSceneWindow = window }
        }
    }
}
