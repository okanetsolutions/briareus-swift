// Security, opened from ◉ Status: every open pull request of the token's projects with how its security pass stands, worst
// first, each opening on its Code reviews tab (SecurityModel.swift).
import SwiftUI

struct SecurityScreen: View {
    @StateObject private var model = SecurityModel.kept()

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(title: "Security", subtitle: "Security review of open pull requests across your projects",
                       buttons: [HeaderButton(glyph: "arrow.clockwise", tip: "Read every pull request again") { model.refresh() }])
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if SecurityModel.offered { content }
                    else { EmptyNote(title: "This server does not list its pull requests' security reviews.") }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.paneMargin)
            }
        }
        .task(id: model.look) { await model.run() }
        .onReceive(NotificationCenter.default.publisher(for: .refreshScreen)) { _ in model.refresh() }
    }

    @ViewBuilder private var content: some View {
        let listed = SecurityPull.listed(model.pulls)
        if let error = model.error { NoticeBox(message: error) }
        if !model.skipped.isEmpty {
            NoticeBox(message: "The pull requests of \(model.skipped.joined(separator: ", ")) could not be read. Refresh to try again.")
        }
        if model.capped { Text("Showing the first \(SecurityPull.limit) open pull requests.").font(Theme.caption).foregroundStyle(Theme.muted) }
        if let summary = SecurityPull.summary(model.pulls) { Text(summary).font(Theme.subheadlineSemibold).foregroundStyle(Theme.ink) }
        if let progress = model.progress { LoadingNote(text: progress) }
        ForEach(listed) { pull in
            Button { model.open(pull) } label: { SecurityPullRow(pull: pull) }.buttonStyle(.plain).handCursor()
        }
        if model.done && listed.isEmpty && model.skipped.isEmpty {
            if model.pulls.isEmpty { EmptyNote(title: "No open pull requests") }
            else {
                EmptyNote(title: "None of these projects asks for a security review.",
                          detail: "Turn it on in a project's settings, \(ProjectTab.review.title) tab.")
            }
        }
    }
}

/// A pull request with its pass: the result, how its findings stand and the first reason that holds it back.
private struct SecurityPullRow: View {
    let pull: SecurityPull

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "\(pull.repo) #\(pull.number) \u{00B7} \(pull.title)").font(Theme.callout).foregroundStyle(Theme.ink)
                if let security = pull.security {
                    Text(security.line).font(Theme.footnoteSemibold).foregroundStyle(Theme.color(security.tone))
                    if let findings = security.findingsLine { Text(findings).font(Theme.footnote).foregroundStyle(Theme.ink) }
                    if let risk = security.riskNote { Text(risk).font(Theme.caption).foregroundStyle(Theme.muted) }
                    if let reason = security.reasons.first(where: { !$0.isNote }) {
                        Text(reason.message).font(Theme.caption).foregroundStyle(Theme.color(reason.tone))
                    }
                } else {
                    Text(!pull.read ? "Not read yet" : pull.error ?? "No review outcome from this server.")
                        .font(Theme.caption).foregroundStyle(Theme.muted)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .contentShape(Rectangle())
    }
}
