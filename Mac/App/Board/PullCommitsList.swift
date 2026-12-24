// The commits of a pull request, under its description: a page at a time with Load more, each opening on GitHub. A new head
// starts the list over (Core's PullCommits keeps the pages on one history).
import Combine
import SwiftUI

@MainActor
final class PullCommitsModel: ObservableObject {
    @Published private(set) var commits = PullCommits(headSha: nil)
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    private var generation = 0

    static var offered: Bool { Store.shared.supports("pull_commits") }

    func start(repo: String, number: Int, headSha: String?) async {
        generation += 1
        commits = PullCommits(headSha: headSha); loading = false
        await more(repo: repo, number: number)
    }
    func more(repo: String, number: Int) async {
        guard !loading, let args = commits.arguments(repo: repo, number: number) else { return }
        let generation = generation
        loading = true; error = nil
        let answer = await boardCall("pull_commits", args)
        guard generation == self.generation else { return }
        loading = false
        switch answer {
        case .success(let page): if !commits.take(page) { error = APIError(.nonJSON).description }
        case .failure(let e): if e.kind != .cancelled { error = e.description }
        }
    }
}

struct PullCommitsList: View {
    let repo: String
    let number: Int
    let headSha: String?
    @StateObject private var model = PullCommitsModel()

    var body: some View {
        BoardBox(padding: 12) {
            Text("Commits").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink).padding(.bottom, 4)
            ForEach(model.commits.commits) { commit in
                BoardRule().padding(.vertical, 6)
                PullCommitRow(commit: commit)
            }
            if let error = model.error { Notice(message: error).padding(.top, 8) }
            if model.loading && model.commits.commits.isEmpty { LoadingNote(text: "Loading commits\u{2026}") }
            else if model.commits.nextPage != nil {
                Button(model.loading ? "Loading\u{2026}" : model.error == nil ? "Load more" : "Retry") {
                    Task { await model.more(repo: repo, number: number) }
                }
                .dashButton(.bordered).disabled(model.loading).padding(.top, 8)
            } else if model.commits.commits.isEmpty { Text("No commits.").font(Theme.footnote).foregroundStyle(Theme.muted) }
        }
        .task(id: headSha) { await model.start(repo: repo, number: number, headSha: headSha) }
    }
}

private struct PullCommitRow: View {
    let commit: PullCommit

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(commit.subject).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
                Text(commit.detail()).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .help(commit.message)
            Spacer(minLength: 8)
            if let url = commit.url {
                Button(commit.shortSha) { openWebURL(url) }
                    .buttonStyle(.plain).font(Theme.monoSmall).foregroundStyle(Theme.accent).handCursor().help("Open the commit on GitHub")
            } else { Text(commit.shortSha).font(Theme.monoSmall).foregroundStyle(Theme.muted) }
        }
    }
}
