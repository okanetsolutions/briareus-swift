// What the two Run screens share (a pull request's PullRunArea and the default branch's BranchRunScreen): the setup's log,
// what is said while a preview does not answer, and the watch that lets it be tried again only while it is on show. The
// Mac's twin is Mac/App/Board/RunPieces.swift; Core's RunPreview decides.
import SwiftUI

/// The setup as it happens, its latest lines at the bottom, as a terminal shows them.
struct RunLogBox: View {
    let lines: [RunLog.Line]
    private let shape = RoundedRectangle(cornerRadius: BriareusRadius.xxl, style: .continuous)

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(l.text).font(.caption2.monospaced()).foregroundStyle(l.isError ? Theme.danger : .secondary)
                        .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(10)
            .textSelection(.enabled)
        }
        .defaultScrollAnchor(.bottom)
        .background(Theme.sunken, in: shape)
        .overlay(shape.stroke(Theme.line, lineWidth: 0.5))
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// In place of a page that is not up: that it is being tried again, or why that stopped and how to go on.
struct RunWaitingNote: View {
    @ObservedObject var browser: RunBrowser
    /// The page Safari opens instead.
    let address: String?

    var body: some View {
        let state = browser.waiting
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if state.isRetrying { ProgressView() }
                Text(state.message ?? "").font(.callout).foregroundStyle(state.isRetrying ? .secondary : Theme.danger)
            }
            if state.offersRetry(pageBelow: browser.ready) { Button("Try again") { browser.reload() }.buttonStyle(.bordered) }
            if state.offersPage(pageBelow: browser.ready) { Button("Back to the page") { browser.showPage() }.buttonStyle(.bordered) }
            Button { boardOpenWeb(address) } label: { Label("Open in Safari instead", systemImage: "safari") }
        }
        .padding(.horizontal, 16).padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension View {
    /// Tells the run's browser whether its screen is on show with the run served, the only time a preview is tried again.
    func watchesPreview(_ browser: RunBrowser?, serving: Bool) -> some View { modifier(PreviewWatch(browser: browser, serving: serving)) }
}

private struct PreviewWatch: ViewModifier {
    let browser: RunBrowser?
    let serving: Bool
    @Environment(\.scenePhase) private var phase
    @State private var shown = false

    private struct Key: Equatable { var browser: ObjectIdentifier?, on: Bool }
    private var on: Bool { shown && serving && phase != .background }

    func body(content: Content) -> some View {
        content
            .onAppear { shown = true }
            .onDisappear { shown = false; browser?.watch(false) }
            .onChange(of: Key(browser: browser.map { ObjectIdentifier($0) }, on: on), initial: true) { _, key in browser?.watch(key.on) }
    }
}
