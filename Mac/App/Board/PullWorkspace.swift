// Shares PR data and reads across windows while keeping each pane’s tab selection and hosted views.
import Combine
import AppKit
import SwiftUI

enum PullTab: Int {
    case body, conversation, sessions, files, codeReviews, run

    var title: String {
        switch self {
        case .body: return "PR Body"
        case .conversation: return "Conversation"
        case .sessions: return "Sessions"
        case .files: return "Files changed"
        case .codeReviews: return "Code reviews"
        case .run: return "Run"
        }
    }
}

/// One docked pane's selection and view state. A detached window temporarily holds one of these hosts.
@MainActor
final class PullPaneState: ObservableObject {
    weak var navigator: Navigator?
    @Published var tab = PullTab.body
    var hosts: [PullTab: NSView] = [:]

    init(_ navigator: Navigator) { self.navigator = navigator }
}

@MainActor
final class PullWorkspace: ObservableObject {
    let model: PullModel
    private var panes: [ObjectIdentifier: PullPaneState] = [:]
    private var detachedPanes: [PullTab: PullPaneState] = [:]
    /// The detached Run tab's window has another page over it.
    private var runCovered = false
    private var visible: [ObjectIdentifier] = []
    private weak var requestedRunPane: PullPaneState?
    @Published private(set) var runPane: PullPaneState?
    private var runHost: NSView?
    private var reads: Task<Void, Never>?
    private var runLog: Task<Void, Never>?
    private var runWatch: AnyCancellable?

    init(model: PullModel) {
        self.model = model
        model.runForgotten = { [weak self] in
            guard let self, !self.model.detachedTabs.contains(.run) else { return }
            for pane in self.panes.values where pane.tab == .run { pane.tab = .body }
            self.updateActivity()
        }
    }

    static func obtain(repo: String, number: Int, stack: StackPosition?, summary: PullSummary?) -> PullWorkspace {
        BoardModels.model(Screen.pull(repo: repo, number: number, stack: nil, summary: nil).id) {
            PullWorkspace(model: PullModel(repo: repo, number: number, stack: stack, summary: summary))
        }
    }

    static func open(_ screen: Screen, tab: PullTab, stack: StackPosition? = nil, summary: PullSummary? = nil) {
        guard case let .pull(repo, number, _, _) = screen else { return }
        let workspace = obtain(repo: repo, number: number, stack: stack, summary: summary)
        let navigator = Navigator.shared
        if workspace.showDetached(tab) { return }
        workspace.select(tab, in: workspace.pane(for: navigator))
        navigator.push(screen)
    }

    func pane(for navigator: Navigator) -> PullPaneState {
        panes = panes.filter { $0.value.navigator != nil }
        let key = ObjectIdentifier(navigator)
        if let pane = panes[key] { return pane }
        let pane = PullPaneState(navigator)
        panes[key] = pane
        return pane
    }

    func host(for tab: PullTab, in pane: PullPaneState) -> NSView {
        if let host = tab == .run ? runHost : pane.hosts[tab] { return host }
        let host = NSHostingView(rootView: PullTabContent(model: model, tab: tab)
            .environmentObject(Store.shared).foregroundStyle(Theme.ink).background(Theme.canvas).noWritingTools())
        host.sizingOptions = []
        if tab == .run { runHost = host } else { pane.hosts[tab] = host }
        return host
    }

    func shows(_ tab: PullTab, in pane: PullPaneState) -> Bool {
        !isDetached(tab, from: pane) && (tab != .run || runPane === pane)
    }

    func isDetached(_ tab: PullTab, from pane: PullPaneState) -> Bool {
        guard let source = detachedPanes[tab] else { return false }
        return tab == .run || source === pane
    }

    func canMount(_ host: NSView, tab: PullTab, in pane: PullPaneState) -> Bool {
        pane.tab == tab && shows(tab, in: pane) && (tab == .run ? runHost : pane.hosts[tab]) === host
    }

    func showDetached(_ tab: PullTab) -> Bool {
        guard DetachedWindows.shared.show(self, tab: tab) else { return false }
        if tab == .run { model.prepare(tab) }
        return true
    }

    func select(_ tab: PullTab, in pane: PullPaneState) {
        if isDetached(tab, from: pane), showDetached(tab) { return }
        if tab == .run { requestRun(in: pane) }
        else if requestedRunPane === pane { requestedRunPane = nil }
        pane.tab = tab
        updateActivity()
        model.prepare(tab)
    }

    func show(in navigator: Navigator) {
        let pane = pane(for: navigator)
        let key = ObjectIdentifier(navigator)
        visible.removeAll { $0 == key }
        visible.append(key)
        if requestedRunPane === pane {
            requestedRunPane = nil
            if pane.tab == .run { runPane = pane }
        }
        updateActivity()
    }

    func hide(in navigator: Navigator) {
        let key = ObjectIdentifier(navigator)
        visible.removeAll { $0 == key }
        if requestedRunPane === panes[key] { requestedRunPane = nil }
        updateActivity()
    }

    /// The Run tab left its detached window's view for a page opened over it, or is back in it.
    func coverRun(_ covered: Bool) {
        guard model.detachedTabs.contains(.run), covered != runCovered else { return }
        runCovered = covered
        updateActivity()
    }

    func detach(_ tab: PullTab, from pane: PullPaneState) {
        if tab == .run { runCovered = false }
        detachedPanes[tab] = pane
        model.detachedTabs.insert(tab)
        updateActivity()
        if tab != pane.tab || tab == .run { model.prepare(tab) }
    }

    func attach(_ tab: PullTab, from source: PullPaneState, to destination: PullPaneState?) {
        guard detachedPanes[tab] === source else { return }
        if let destination {
            if tab == .run {
                requestRun(in: destination)
            } else if source !== destination {
                // The moved tab takes the destination slot. Keep its previous view in the source slot.
                let displaced = destination.hosts[tab]
                destination.hosts[tab] = source.hosts[tab]
                source.hosts[tab] = displaced
            }
            destination.tab = tab
        } else if tab == .run, source.tab == .run, let navigator = source.navigator,
                  visible.contains(ObjectIdentifier(navigator)) {
            requestRun(in: source)
        }
        detachedPanes.removeValue(forKey: tab)
        if tab == .run { runCovered = false }
        model.detachedTabs.remove(tab)
        updateActivity()
    }

    private func requestRun(in pane: PullPaneState) {
        if let navigator = pane.navigator, visible.contains(ObjectIdentifier(navigator)) {
            requestedRunPane = nil
            runPane = pane
        } else {
            requestedRunPane = pane
        }
    }

    private func updateActivity() {
        let visiblePanes = visible.compactMap { panes[$0] }
        let runPanes = model.detachedTabs.contains(.run) ? [] : visiblePanes.filter { $0.tab == .run }
        let owner = runPanes.first { $0 === runPane } ?? runPanes.last
        if runPane !== owner { runPane = owner }
        let tabs = visiblePanes.filter { shows($0.tab, in: $0) }.map(\.tab)
        model.showTabs(Set(tabs).union(runCovered ? model.detachedTabs.subtracting([.run]) : model.detachedTabs))
        updateReads()
    }

    private func updateReads() {
        if visible.isEmpty && model.detachedTabs.isEmpty {
            reads?.cancel()
            reads = nil
            runWatch = nil
            runLog?.cancel()
            runLog = nil
            return
        }
        guard reads == nil else { return }
        reads = Task { [model] in
            await poll(every: 30) {
                if model.busy || model.merging || model.editing || model.updatingBranch || model.dialogOpen { return nil }
                return await model.load()
            }
        }
        runWatch = model.$serve.map(\.busy).removeDuplicates().sink { [weak self] busy in
            MainActor.assumeIsolated { self?.watchRun(busy) }
        }
    }

    private func watchRun(_ busy: Bool) {
        runLog?.cancel()
        runLog = nil
        guard busy else { return }
        runLog = Task { [model] in
            while model.runBusy && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1500))
                if Task.isCancelled { return }
                await model.runLogTick()
            }
        }
    }
}

private struct PullTabContent: View {
    @ObservedObject var model: PullModel
    @StateObject private var fileSelection = PullFilesSelection()
    let tab: PullTab

    var body: some View {
        if tab == .run {
            RunArea(model: model)
                .padding(.horizontal, Theme.paneMargin)
                .padding(.bottom, 12)
        } else {
            GeometryReader { geo in
                ScrollView {
                    Group {
                        if tab == .files {
                            PullFilesView(model: model.files, selection: fileSelection, width: geo.size.width - 2 * Theme.paneMargin,
                                          viewHeight: geo.size.height)
                        } else {
                            PullMain(model: model, tab: tab)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.horizontal, Theme.paneMargin)
                    .padding(.bottom, 16)
                }
                .coordinateSpace(name: pullScrollSpace)
            }
        }
    }
}

extension PullModel {
    /// These links follow the navigator of the window displaying the tab.
    func openReviewSession(_ id: String) { Navigator.shared.push(.conversation(id: id, session: nil)) }
    func openRun(_ session: Session) { Navigator.shared.push(.conversation(id: session.id, session: session.raw)) }
}
