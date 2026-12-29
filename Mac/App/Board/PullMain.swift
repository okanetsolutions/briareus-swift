// The pull request screen's main column (PullScreen): the open tab's contents. The description with its commits, GitHub's
// timeline, the code reviews (PullCodeReviewsTab.swift) and the conversations already run on it; the files and the Run tab
// take the whole width and are drawn by the screen.
import SwiftUI

/// The main column: what the selected tab holds.
struct PullMain: View {
    @ObservedObject var model: PullModel
    let tab: PullTab

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.pr.isNull {
                if tab == .sessions { RunsList(model: model) }
                else if model.error == nil { LoadingNote() }
            } else {
                switch tab {
                case .conversation: ConversationTab(model: model)
                case .codeReviews: PullCodeReviewsTab(model: model.codeReviews, openSession: model.openReviewSession)
                case .sessions: RunsList(model: model)
                default:
                    Description(model: model)
                    if PullCommitsModel.offered {
                        PullCommitsList(repo: model.repo, number: model.number, headSha: model.record.headSha).padding(.top, 16)
                    }
                }
            }
        }
    }
}

/// A timeline comment's box: the header strip, then the contents 16px in. The issue page draws its comments in it too.
struct CommentBox<Content: View>: View {
    var head: CommentHead
    var url: String? = nil
    var bottom: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let url, safeWebURL(url) { head.contentShape(Rectangle()).onTapGesture { openWebURL(url) }.handCursor() } else { head }
            }
            .padding(1)
            // A review that only carries its verdict ends with its header.
            if bottom > 0 {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, bottom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.lg).fill(Theme.raise))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.lg).strokeBorder(Theme.line, lineWidth: 1))
    }
}

/// The opening comment: the pull request's description as GitHub shows it.
private struct Description: View {
    @ObservedObject var model: PullModel
    @ObservedObject private var store = Store.shared
    var body: some View {
        let body = model.pr["body"].string ?? model.descriptionBody
        let loading = body == nil && !model.bodyRead && store.supports("pull_description")
        if body != nil || loading {
            let author = model.author
            let when: String = {
                let did = author != nil ? "commented" : "Description"
                if let at = model.boardRow?.updatedAt { return "\(did) · updated \(formatRelative(at))" }
                return did
            }()
            CommentBox(head: CommentHead(author: author, when: when), bottom: 16) {
                if let body {
                    let t = visibleMarkdown(body)
                    if t.isEmpty { Text("No description provided.").font(Theme.callout.italic()).foregroundStyle(Theme.muted) }
                    else { MarkdownView(source: t, size: .callout) }
                } else {
                    Text("Loading the description…").font(Theme.callout).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

// MARK: Conversation

/// GitHub's timeline of conversation comments, reviews and the line comments they carry.
private struct ConversationTab: View {
    @ObservedObject var model: PullModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let e = model.conv.compactMap(\.error).first { Notice(message: e).padding(.bottom, 12) }
            if !model.convRead {
                LoadingNote(text: "Loading the conversation…")
            } else {
                let comments = model.convComments, reviews = model.convReviews, lines = model.convLines
                let entries = convTimeline(comments: comments, reviews: reviews, lines: lines)
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, e in entry(e, comments, reviews, lines) }
                }
                if entries.isEmpty { Text("No comments yet").font(Theme.callout).foregroundStyle(Theme.muted) }
            }
        }
    }

    private func head(_ v: JSON, _ did: String, _ field: String, glyph: String? = nil, color: Color = Theme.muted) -> CommentHead {
        let at = convTime(v, field)
        let when = at != 0 ? "\(did) · \(formatRelative(Date(timeIntervalSince1970: TimeInterval(at))))" : did
        return CommentHead(author: v["author"].string ?? "Someone", when: when, glyph: glyph, glyphColor: color)
    }

    @ViewBuilder private func entry(_ e: ConvEntry, _ comments: JSON, _ reviews: JSON, _ lines: JSON) -> some View {
        switch e.feed {
        case .comments:
            let v = comments[e.index]
            CommentBox(head: head(v, "commented", "createdAt"), url: v["url"].string) {
                let t = visibleMarkdown(v["body"].string ?? "")
                if t.isEmpty { Text("No description provided.").font(Theme.callout.italic()).foregroundStyle(Theme.muted) }
                else { MarkdownView(source: t, size: .callout) }
            }
        case .reviews:
            let v = reviews[e.index]
            let verdict = ReviewVerdict(v)
            let g: (UInt32, Color) = verdict == .approved ? (0xE73E, Theme.ok) : verdict == .changesRequested ? (0xE7BA, Theme.danger)
                : verdict == .dismissed ? (0xE711, Theme.muted) : (0xE8BD, Theme.muted)
            let t = visibleMarkdown(v["body"].string ?? "")
            let threads = convReviewThreads(reviews: reviews, lines: lines, review: e.index)
            let any = !t.isEmpty || !threads.isEmpty
            CommentBox(head: head(v, verdict?.words ?? "reviewed", "submittedAt", glyph: Glyph.symbol(g.0), color: g.1), url: v["url"].string, bottom: any ? 14 : 0) {
                if any {
                    VStack(alignment: .leading, spacing: 10) {
                        if !t.isEmpty { MarkdownView(source: t, size: .callout) }
                        ForEach(threads, id: \.self) { ThreadBox(lines: lines, root: $0) }
                    }
                }
            }
        case .reviewComments:
            let v = lines[e.index]
            CommentBox(head: head(v, "commented on a line", "createdAt"), url: v["url"].string) {
                ThreadBox(lines: lines, root: e.index)
            }
        }
    }
}

/// A line comment thread: the file and line, then each comment in it with its author and time.
private struct ThreadBox: View {
    var lines: JSON
    var root: Int
    var body: some View {
        let first = lines[root]
        let path = first["path"].string ?? ""
        let line = first["line"].number ?? first["originalLine"].number
        VStack(alignment: .leading, spacing: 0) {
            Text(line.map { "\(path):\(Int($0))" } ?? path).font(Theme.monoSmall).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .onTapGesture { if safeWebURL(first["url"].string) { openWebURL(first["url"].string) } }
            BoardRule()
            ForEach(convThread(lines: lines, root: root), id: \.self) { i in
                let cm = lines[i]
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(cm["author"].string ?? "Someone").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink).lineLimit(1)
                        let at = convTime(cm, "createdAt")
                        if at != 0 { Text(formatRelative(Date(timeIntervalSince1970: TimeInterval(at)))).font(Theme.footnote).foregroundStyle(Theme.muted).lineLimit(1) }
                    }
                    .frame(height: 20)
                    let t = visibleMarkdown(cm["body"].string ?? "")
                    if !t.isEmpty { MarkdownView(source: t, size: .callout) }
                }
                .padding(.horizontal, 12).padding(.top, 10)
            }
            Spacer().frame(height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.canvas))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.md).strokeBorder(Theme.line, lineWidth: 1))
    }
}

// MARK: Sessions

/// The conversations already run on this pull request, each with a trash button.
private struct RunsList: View {
    @ObservedObject var model: PullModel
    @ObservedObject private var store = Store.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let e = model.runError { Notice(message: e).padding(.bottom, 2) }
            if model.runs.isEmpty {
                Text("No conversations on this pull request").font(Theme.callout).foregroundStyle(Theme.muted)
            }
            let deletable = store.supports("delete")
            ForEach(model.runs, id: \.id) { run in
                SessionRow(session: run, background: Theme.raise, trailing: deletable ? 36 : 0) { model.openRun(run) }
                    .overlay(alignment: .trailing) {
                        if deletable {
                            TrashButton(deleting: model.deletingRun == run.id, enabled: model.deletingRun == nil) { model.deleteRun(run) }
                                .padding(.trailing, 10)
                        }
                    }
            }
        }
    }
}
