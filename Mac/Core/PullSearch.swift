// The search over the board's open pull requests: which rows it keeps and what the list says of them. It narrows what the
// pickers show; both apps keep what is typed only while the board is open.
import Foundation

/// Keeps a pull request whose title, `#number`, branch, author or labels hold every word of `query` between them,
/// folding case. A blank query keeps them all.
func pullSearchMatches(_ pull: PullSummary, _ query: String) -> Bool {
    let words = query.lowercased().split(whereSeparator: \.isWhitespace)
    if words.isEmpty { return true }
    let text = (["#\(pull.number)", pull.title, pull.branch, pull.author ?? ""] + pull.labels.map(\.name))
        .joined(separator: "\n").lowercased()
    return words.allSatisfy { text.contains($0) }
}

/// The pull requests the pickers and the search leave, and the words around them.
struct PullListing: Equatable, Sendable {
    let shown: [PullSummary]
    let total: Int
    /// Something narrows the list, so it says how many it shows.
    let narrowed: Bool
    private let searching: Bool

    init(_ pulls: [PullSummary], filter: BoardFilter, query: String) {
        searching = !query.allSatisfy(\.isWhitespace)
        shown = pulls.filter { filter.passes(BoardRow($0)) && pullSearchMatches($0, query) }
        total = pulls.count
        narrowed = filter.isOn || searching
    }

    var countLine: String { "Showing \(shown.count) of \(total)" }
    /// Why no row is shown.
    var emptyText: String {
        if total == 0 { return "No open pull requests." }
        return searching ? "No pull requests match your search and the filters." : "No pull requests match the filters."
    }
}
