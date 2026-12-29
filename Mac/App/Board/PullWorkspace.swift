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

/// A PR has one model and one hosting view per visited tab. Moving the host keeps SwiftUI state,
/// scroll views and the Run tab's WKWebView together.
@MainActor
final class PullWorkspace {
    let model: PullModel
    private var hosts: [PullTab: NSView] = [:]
    private var reads: Task<Void, Never>?
    private var runLog: Task<Void, Never>?
    private var runWatch: AnyCancellable?
    private var visible: Set<ObjectIdentifier> = []

    init(model: PullModel) { self.model = model }

    static func openRun(_ screen: Screen, stack: StackPosition?, summary: PullSummary) {
        guard case let .pull(repo, number, _, _) = screen else { return }
        let workspace = BoardModels.model(screen.id) {
            PullWorkspace(model: PullModel(repo: repo, number: number, stack: stack, summary: summary))
        }
        if DetachedWindows.shared.show(workspace, tab: .run) { return }
        workspace.model.select(.run)
        Navigator.shared.push(screen)
    }

    func host(for tab: PullTab) -> NSView {
        if let host = hosts[tab] { return host }
        let host = NSHostingView(rootView: PullTabContent(model: model, tab: tab)
            .environmentObject(Store.shared).foregroundStyle(Theme.ink).background(Theme.canvas).noWritingTools())
        host.sizingOptions = []
        hosts[tab] = host
        return host
    }

    func show(in navigator: Navigator) {
        visible.insert(ObjectIdentifier(navigator))
        model.appeared()
        updateReads()
    }

    func hide(in navigator: Navigator) {
        visible.remove(ObjectIdentifier(navigator))
        if visible.isEmpty { model.disappeared() }
        updateReads()
    }

    func detach(_ tab: PullTab) {
        model.detachedTabs.insert(tab)
        if tab != model.tab { model.prepare(tab) }
        updateReads()
    }

    func attach(_ tab: PullTab) {
        model.detachedTabs.remove(tab)
        if !model.shown { model.disappeared() }
        updateReads()
    }

    private func updateReads() {
        if !model.shown && model.detachedTabs.isEmpty {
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
                            PullFilesView(model: model.files, width: geo.size.width - 2 * Theme.paneMargin,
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
