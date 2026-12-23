// The Checks item of a pull request's sidebar (PullSidebar): how many passed, failed or are running, as the pull request
// carries them, then each check with how long it took, opening its page. The list is read on its own (`pull_checks`) and
// again when the head or the counts change.
import Combine
import SwiftUI

@MainActor
final class PullChecksModel: ObservableObject {
    @Published private(set) var checks: PullChecks?
    @Published private(set) var error: String?

    static var offered: Bool { Store.shared.supports("pull_checks") }

    func load(repo: String, number: Int, headSha: String?) async {
        guard Self.offered else { return }
        var args: JSON = ["repo": .string(repo), "pr": JSON(number)]
        if let headSha { args["headSha"] = .string(headSha) }
        switch await boardCall("pull_checks", args) {
        case .success(let answer):
            checks = PullChecks(answer)
            error = checks == nil ? APIError(.nonJSON).description : nil
        case .failure(let e): if e.kind != .cancelled { error = e.description }
        }
    }
}

struct PullChecksItem: View {
    let repo: String
    let number: Int
    /// The pull request as read: its head and the counts of its checks.
    let pr: JSON
    @StateObject private var model = PullChecksModel()

    var body: some View {
        let counts = pr["checks"]
        let passed = counts["passed"].int32 ?? 0, pending = counts["pending"].int32 ?? 0, failed = counts["failed"].int32 ?? 0
        VStack(alignment: .leading, spacing: 0) {
            Text("Checks").font(Theme.captionSemibold).foregroundStyle(Theme.muted).lineLimit(1).padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 4) {
                if counts["runs"].count == 0 { Text("No checks reported").font(Theme.caption).foregroundStyle(Theme.muted) }
                else { CheckCounts(passed: passed, pending: pending, failed: failed) }
                if let error = model.error { Notice(message: error) }
                if let list = model.checks {
                    ForEach(Array(list.checks.enumerated()), id: \.offset) { _, check in PullCheckRow(check: check) }
                    ForEach(list.warnings, id: \.self) { warning in
                        Text(warning).font(Theme.caption).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(pr["headSha"].string ?? "") \(passed) \(pending) \(failed)") {
            await model.load(repo: repo, number: number, headSha: pr["headSha"].nonEmpty)
        }
    }
}

/// One check: a dot in its tone, its name, and how it ended under it.
private struct PullCheckRow: View {
    let check: PullCheck

    var body: some View {
        if let url = check.url {
            Button { openWebURL(url) } label: { row.contentShape(Rectangle()) }.buttonStyle(.plain).handCursor().help("Open \(check.name)")
        } else { row }
    }

    private var row: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(Theme.color(check.tone)).frame(width: 7, height: 7).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(check.name).font(Theme.footnote).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                Text(check.detail).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
