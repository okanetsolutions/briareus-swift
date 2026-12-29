// The Run tab’s preview, browser toolbar, and workspace progress or idle state.
import SwiftUI

/// The Run tab: the browser's area under its address bar, down to the bottom of the pane, with what is happening written
/// in it until the page is up.
@MainActor
struct RunArea: View {
    @ObservedObject var model: PullModel
    @StateObject private var feedback = PreviewFeedback()

    var body: some View {
        let browser = model.browser
        let page = model.runURL != nil && !model.runBusy && browser != nil && browser?.error == nil
        VStack(alignment: .leading, spacing: 0) {
            if let e = model.runError { Notice(message: e).padding(.horizontal, 4).padding(.bottom, 10) }
            if page, let e = model.serveError {
                Text(e).font(Theme.footnote).foregroundStyle(Theme.danger).lineLimit(1).truncationMode(.tail).padding(.horizontal, 4).padding(.bottom, 10)
            }
            if model.runURL != nil && !model.runBusy { RunBrowserBar(browser: browser, url: model.runURL, session: model.runSession, feedback: feedback) }
            ZStack(alignment: .topLeading) {
                if let browser, page {
                    BrowserView(browser: browser).opacity(browser.ready ? 1 : 0)
                    if let s = model.runSession { PreviewFeedbackLayer(feedback: feedback, browser: browser, session: s) }
                }
                if !(page && browser?.ready == true) { status }
            }
            .frame(maxWidth: .infinity, minHeight: 320, maxHeight: .infinity, alignment: .topLeading)
        }
        .task(id: "\(model.runURL ?? "")|\(model.runBusy)|\(browser == nil)") { model.ensureBrowser() }
    }

    /// The message and action rendered together when the preview has no workspace.
    struct IdlePresentation {
        let message = "No workspace is serving this pull request."
        let buttonTitle = "Run"
        let start: @MainActor () -> Void
    }

    var idlePresentation: IdlePresentation? {
        guard model.serve.needsServing && !model.runPending else { return nil }
        return IdlePresentation { model.prepare(.run) }
    }

    private func statusText(_ error: String?) -> String? {
        if let error { return error }
        if model.runBusy && model.runURL != nil { return model.runAsked.map { "Restarting with profile \($0)…" } ?? "Serving it again…" }
        if model.runURL != nil { return "Starting the browser…" }
        if model.runBusy && model.runSession != nil { return "Serving it…" }
        // Once the setup's console has lines it says what is happening; until then, a line saying what is coming.
        if (model.runBusy || model.runPending) && model.log.lines.isEmpty { return "Preparing a workspace for this pull request and serving it with the project’s run commands. This can take a few minutes…" }
        return nil
    }

    @ViewBuilder private var status: some View {
        let browser = model.browser
        let error: String? = model.runBusy ? nil : model.runURL == nil ? model.serveError : browser?.error
        let text = statusText(error)
        VStack(alignment: .leading, spacing: 0) {
            if let idlePresentation {
                EmptyNote(title: idlePresentation.message)
                Button(idlePresentation.buttonTitle) { idlePresentation.start() }.dashButton(.bordered).padding(.leading, 8)
            } else if let text {
                Text(text).font(Theme.body).foregroundStyle(error != nil ? Theme.danger : Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if model.runURL == nil && model.serveError != nil && !model.runBusy {
                Button("▶ Try again") { model.runStart() }.dashButton(.bordered).padding(.top, 10)
            } else if error != nil && model.runURL != nil {
                Button("Open in your browser instead ↗") { openWebURL(model.pageURL) }.buttonStyle(.plain).font(Theme.body).foregroundStyle(Theme.accent).padding(.top, 8)
            }
            // The setup as it happens, its latest lines filling what is left of the area, as a terminal does.
            if !model.log.lines.isEmpty && (model.runBusy || model.runURL == nil) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(model.log.lines.enumerated()), id: \.offset) { _, l in
                            Text(l.text).font(Theme.monoSmall).foregroundStyle(l.isError ? Theme.danger : Theme.muted)
                                .lineLimit(1).truncationMode(.tail).frame(height: 17, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.sunken))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.line, lineWidth: 1))
                .padding(.top, 12)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
