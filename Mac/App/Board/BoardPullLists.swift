// The board's two lists of pull requests: the open ones, narrowed by the header's pickers and by a search over them, and
// the Review List's. The search is kept while the board is open, not on disk.
import SwiftUI

struct BoardPullList: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        let listing = PullListing(model.pulls, filter: model.pullFilter, query: model.pullQuery)
        SearchField("Search pull requests by title, number, branch, author or label", text: $model.pullQuery).padding(.bottom, 8)
        if listing.narrowed {
            BoardNarrowedLine(text: listing.countLine, clear: model.pullFilter.isOn ? { model.clearFilters() } : nil)
        }
        BoardPullRows(model: model, pulls: listing.shown, empty: listing.emptyText)
    }
}

/// The pull requests waiting on the user's review: labelled requires-dev-review and not theirs, stacked or not, or labelled
/// feedback-implemented on one they review; then how the project's code reviews went.
struct BoardReviewList: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        BoardPullRows(model: model, pulls: model.reviewPulls,
                      empty: model.reviewer == nil ? "Set your GitHub login to see the pull requests waiting on your review." : "Nothing is waiting on your review.")
        if ReviewQualityModel.offered { ReviewQualityCard(repo: model.repo, refreshes: model.refreshes).padding(.vertical, 8) }
    }
}

/// How many rows are shown, with Clear filters when the pickers narrow them.
struct BoardNarrowedLine: View {
    let text: String
    let clear: (() -> Void)?

    var body: some View {
        HStack {
            Text(verbatim: text).font(Theme.caption).foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            if let clear { Button("Clear filters", action: clear).buttonStyle(.plain).font(Theme.caption).foregroundStyle(Theme.accent).handCursor() }
        }
        .frame(height: 20).padding(.bottom, 8)
    }
}

/// The rows, or why there are none once the board has been read.
private struct BoardPullRows: View {
    @ObservedObject var model: BoardModel
    let pulls: [PullSummary]
    let empty: String

    var body: some View {
        ForEach(pulls, id: \.number) { pull in
            BoardPullListRow(model: model, pull: pull, stack: model.stack(of: pull)) { model.openPull(pull) }
                .padding(.bottom, 8)
        }
        if pulls.isEmpty && model.error == nil && !boardShowsLoading(loaded: model.loaded, refreshing: model.refreshing) {
            Text(empty).font(Theme.footnote).foregroundStyle(Theme.muted)
        }
    }
}
