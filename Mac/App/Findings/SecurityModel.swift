// The Security screen's state: the token's projects, each one's open pull requests, then each pull request's security pass,
// one request at a time while the screen shows, as the server lists no results across pull requests. Leaving the screen
// stops the reads where they stand and coming back goes on from there; the ranking and words are ReviewSecurityLogic's.
import Combine
import Foundation

@MainActor
final class SecurityModel: ObservableObject {
    @Published private(set) var pulls: [SecurityPull] = []
    /// Why the projects could not be read, which ends the look.
    @Published private(set) var error: String?
    /// The projects whose pull requests could not be read.
    @Published private(set) var skipped: [String] = []
    /// There are more open pull requests than one look reads.
    @Published private(set) var capped = false
    /// The projects still to list; nil before the projects are read.
    @Published private var remaining: [String]?
    /// Goes up with Refresh, which starts over on a new task.
    @Published private(set) var look = 0
    /// Refresh asks GitHub, not the server's own cache.
    private var fresh = false

    /// Kept while Security is on the stack, so a pull request opened from it does not start the look over.
    private static let keeper = FDKit.Keeper<SecurityModel>(.security)
    static func kept() -> SecurityModel { keeper.obtain(SecurityModel.init) { _ in } }

    static var offered: Bool { ["projects", "pulls", "code_review_rounds"].allSatisfy(Store.shared.supports) }

    var readCount: Int { pulls.filter(\.read).count }
    var done: Bool { remaining?.isEmpty == true && readCount == pulls.count }
    /// What is being read now; nil once done or stopped by an error.
    var progress: String? {
        if done || error != nil { return nil }
        return remaining?.isEmpty == true ? "Reading the security review of \(readCount + 1) of \(pulls.count) pull requests\u{2026}"
            : "Listing open pull requests\u{2026}"
    }

    func refresh() {
        pulls = []; error = nil; skipped = []; capped = false; remaining = nil
        fresh = true
        look += 1
    }

    /// Goes on from where the look stands, until it is done or the task is cancelled: nothing is marked read before its
    /// answer is in, so what was under way is asked again.
    func run() async {
        guard Self.offered, error == nil else { return }
        if remaining == nil { await listProjects() }
        let mine = look
        while let repo = remaining?.first, await ready(), mine == look { await listPulls(repo) }
        while remaining?.isEmpty == true, await ready(), mine == look, let i = pulls.firstIndex(where: { !$0.read }) { await readPass(i) }
    }
    /// The app is in front with a way out to the server, and this look still wanted.
    private func ready() async -> Bool { await untilActive(); return !Task.isCancelled }

    private func listProjects() async {
        let mine = look
        guard await ready() else { return }
        let answer = await boardCall("projects")
        guard !Task.isCancelled, mine == look else { return }
        if let projects = answer.value.flatMap(Project.parseList) { remaining = projects.map(\.repo) }
        else { error = (answer.error ?? APIError(.nonJSON)).description }
    }
    private func listPulls(_ repo: String) async {
        let mine = look
        // Nil while GitHub's own limit holds the board's reads of that repository.
        let answer = await PullsGate.read(repo, fresh: fresh)
        guard !Task.isCancelled, mine == look else { return }
        if let rows = answer?.value?["pulls"], rows.isArray {
            let found = rows.items.compactMap(PullSummary.init).map { SecurityPull(repo: repo, number: $0.number, title: $0.title) }
            let room = SecurityPull.limit - pulls.count
            pulls += found.prefix(room)
            capped = found.count > room
        } else { skipped.append(repo) }
        remaining = capped ? [] : remaining.map { Array($0.dropFirst()) }
    }
    private func readPass(_ i: Int) async {
        let mine = look
        let answer = await boardCall("code_review_rounds", ["repo": .string(pulls[i].repo), "pr": JSON(pulls[i].number)])
        // A Refresh meanwhile emptied the list this row was in.
        guard !Task.isCancelled, mine == look else { return }
        pulls[i].read = true
        pulls[i].security = answer.value.flatMap { ReviewOutcome(ReviewOutcome.state($0)) }?.security
        pulls[i].error = answer.error?.description
    }

    /// Opens the pull request on its Code reviews tab.
    func open(_ pull: SecurityPull) {
        let screen = Screen.pull(repo: pull.repo, number: pull.number, stack: nil, summary: nil)
        let model = PullModel(repo: pull.repo, number: pull.number, stack: nil, summary: nil)
        model.tab = .codeReviews
        BoardModels.adopt(screen.id, model)
        Navigator.shared.push(screen)
    }
}
