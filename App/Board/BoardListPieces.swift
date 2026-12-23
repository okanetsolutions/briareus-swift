// What a board's list opens with on a phone: the picker of its three lists, and the row that says how many of one the search
// and the filters leave.
import SwiftUI

struct BoardTabPicker: View {
    @Binding var tab: BoardListTab
    let pulls: Int
    let issues: Int
    /// The pull requests waiting on the user's review.
    let review: Int

    var body: some View {
        Picker("Show", selection: $tab) {
            Text("PRs (\(pulls))").tag(BoardListTab.pulls)
            Text("Issues (\(issues))").tag(BoardListTab.issues)
            Text("Review List (\(review))").tag(BoardListTab.review)
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}

/// Clear filters shows while a filter is on; the search box clears itself.
struct BoardNarrowedRow: View {
    let line: String
    @Binding var filter: BoardFilter
    /// The filter changed: it is kept for this repository.
    let picked: () -> Void

    var body: some View {
        HStack {
            Text(line).font(.footnote).foregroundStyle(.secondary)
            Spacer()
            if filter.isOn {
                Button("Clear filters") { filter = BoardFilter(); picked() }.font(.footnote).buttonStyle(.borderless)
            }
        }
        .listRowBackground(Color.clear)
    }
}
