// A project board's pull request row and its errand, merge and run buttons.
import SwiftUI

struct BoardPullListRow: View {
    @ObservedObject var model: BoardModel
    let pull: PullSummary
    let stack: StackPosition?
    var open: () -> Void

    var body: some View {
        PullRow(pull: pull, stack: stack, repo: model.repo, running: model.runActiveOn(pull.number),
                issueStatus: model.issueStatus.statuses(pull), action: open) {
            BoardPullRowButtons(model: model, pull: pull)
        }
    }
}

private struct BoardPullRowButtons: View {
    @ObservedObject var model: BoardModel
    let pull: PullSummary

    var body: some View {
        let actions = model.rowActions(for: pull)
        let runs = model.runsOn(pull.number)
        if !actions.errands.isEmpty || runs > 0 || actions.canMerge {
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(actions.errands, id: \.id) { action in
                    let starting = model.busy && model.startingNumber == pull.number && model.startingID == action.id
                    let pill = ErrandPill(action, starting: starting, runs: model.pullRuns[pull.number] ?? BoardPullRuns())
                    if pill == .reviewing {
                        // One review at a time: its button leads to the one under way.
                        Button(pill.label ?? action.label) { model.openRuns(pull) }
                            .dashButton(.plain).help("A code review of this pull request is under way")
                    } else {
                        Button { model.act(pull, action) } label: {
                            if let label = pill.label { Text(label) } else { ErrandLabel(id: action.id, label: action.label) }
                        }
                        .dashButton(action.isSuggested(for: pull) ? .prominent : .bordered)
                        .disabled(model.busy || model.uncertain)
                        .help(action.hint)
                    }
                }
                if actions.canMerge {
                    Button(model.mergingNumber == pull.number ? "Merging…" : "↳ Merge") { model.merge(pull) }
                        .dashButton(.bordered)
                        .disabled(model.mergingNumber != 0 || model.busy)
                        .help("Squash-merge this pull request on GitHub")
                }
                if runs > 0 {
                    Button(String("\(runs) run\(runs == 1 ? "" : "s") ›")) { model.openRuns(pull) }.dashButton(.plain)
                }
            }
            .padding(.top, 8)
        }
    }
}
