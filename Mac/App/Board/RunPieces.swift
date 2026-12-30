// What the two Run tabs share (a pull request's RunArea and the default branch's ProjectRunTab): the setup's log and what
// is said while a preview does not answer; and the watch that lets the branch's be tried again only while it is on show
// (a pull request's tab moves between windows, so its PullModel does that). The iPhone's twin is App/Board/RunPieces.swift;
// Core's RunPreview decides.
import SwiftUI

/// The setup as it happens, its latest lines filling what is left of the area, as a terminal does.
struct RunLogBox: View {
    var lines: [RunLog.Line]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(l.text).font(Theme.monoSmall).foregroundStyle(l.isError ? Theme.danger : Theme.muted)
                        .lineLimit(1).truncationMode(.tail).frame(height: 17, alignment: .leading)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.sunken))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.md).strokeBorder(Theme.line, lineWidth: 1))
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// In place of a page that is not up: that it is being tried again, or why that stopped and how to go on.
struct RunWaitingNote: View {
    @ObservedObject var browser: Browser
    /// The page the default browser opens instead.
    var address: String?

    var body: some View {
        let state = browser.waiting
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if state.isRetrying { ProgressView().controlSize(.small) }
                Text(state.message ?? "").font(Theme.body).foregroundStyle(state.isRetrying ? Theme.muted : Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.offersRetry(pageBelow: browser.ready) { Button("Try again") { browser.reload() }.dashButton(.bordered) }
            if state.offersPage(pageBelow: browser.ready) { Button("Back to the page") { browser.showPage() }.dashButton(.bordered) }
            Button("Open in your browser instead ↗") { openWebURL(address) }.buttonStyle(.plain).font(Theme.body).foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension View {
    /// Tells the run's browser whether its tab is on show with the run served, the only time a preview is tried again.
    func watchesPreview(_ browser: Browser?, serving: Bool) -> some View { modifier(PreviewWatch(browser: browser, serving: serving)) }
}

private struct PreviewWatch: ViewModifier {
    var browser: Browser?
    var serving: Bool
    @State private var shown = false

    private struct Key: Equatable { var browser: ObjectIdentifier?, on: Bool }

    func body(content: Content) -> some View {
        content
            .onAppear { shown = true }
            .onDisappear { shown = false; browser?.watch(false) }
            .onChange(of: Key(browser: browser.map { ObjectIdentifier($0) }, on: shown && serving), initial: true) { _, key in browser?.watch(key.on) }
    }
}
