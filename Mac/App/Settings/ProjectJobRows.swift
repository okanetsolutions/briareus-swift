// The jobs the server runs over a project (Core's ProjectJob), at the top of the Project tab of its settings
// (ProjectSettingsScreen): how its local checkout last updated itself after a merge and how its main database's backup
// last went, each with its button to run it now. Read every 30 seconds, every 2 while one runs.
import Combine
import SwiftUI

@MainActor
final class ProjectJobModel: ObservableObject {
    let job: ProjectJob
    private let project: Double
    /// Nil until it is read, and while the job has never run (`read` tells them apart).
    @Published private(set) var status: ProjectRunStatus?
    @Published private(set) var read = false
    @Published private(set) var starting = false
    @Published private var runError: String?
    @Published private var readError: String?
    /// A read that a start overtook may predate it.
    private var writes = WriteMarks()

    init(job: ProjectJob, project: Double) { self.job = job; self.project = project }

    static func offered(_ job: ProjectJob, hasCheckout: Bool) -> Bool {
        Store.shared.isAdmin && Store.shared.supports(job.statusCall) && (job != .update || hasCheckout)
    }
    var starts: Bool { Store.shared.supports(job.runCall) }
    var running: Bool { status?.isRunning == true }
    var busy: Bool { starting || running }
    var error: String? { runError ?? readError }
    /// How it last went, that it never ran, or that it is still being read; nil when it could not be, which `error` says.
    var line: String? { status?.line() ?? (read ? job.neverRun : readError == nil ? "Reading\u{2026}" : nil) }

    /// Follows it until the row goes; the row asks again, at the other pace, when it starts or stops running.
    func follow() async { await poll(every: running ? 2 : 30) { await self.load() } }
    private func load() async -> APIError? {
        let mark = writes.mark
        switch await boardCall(job.statusCall, ["id": .number(project)]) {
        case .success(let answer):
            guard writes.holds(mark) else { return nil }
            status = ProjectRunStatus(answer["status"]); read = true; readError = nil
            return nil
        case .failure(let e):
            if e.kind != .cancelled { readError = e.description }
            return e
        }
    }
    func run() {
        guard starts, !busy else { return }
        if let ask = job.confirmation, !Dialogs.confirm(ask.title, ask.detail, continueLabel: ask.button) { return }
        starting = true; runError = nil
        writes.begin()
        Task {
            let started = await boardCall(job.runCall, ["id": .number(project)])
            writes.end(); starting = false
            switch started {
            case .success(let answer): if let now = ProjectRunStatus(answer["status"]) { status = now; read = true }
            case .failure(let e): if e.kind != .cancelled { runError = e.description }
            }
        }
    }
}

/// The project's checkout, when it has one, and its database.
struct ProjectJobRows: View {
    let id: Double
    let hasCheckout: Bool
    @ObservedObject private var store = Store.shared

    var body: some View {
        ForEach(ProjectJob.allCases.filter { ProjectJobModel.offered($0, hasCheckout: hasCheckout) }) { job in
            ProjectJobRow(job: job, project: id).id("\(job) \(id)")
        }
    }
}

private struct ProjectJobRow: View {
    @StateObject private var model: ProjectJobModel
    @State private var showOutput = false

    init(job: ProjectJob, project: Double) { _model = StateObject(wrappedValue: ProjectJobModel(job: job, project: project)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(model.job.title).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                if let line = model.line {
                    Text(line).font(Theme.footnote).foregroundStyle(model.status?.failed == true ? Theme.danger : Theme.muted)
                        .lineLimit(1).truncationMode(.tail).help(line)
                }
                Spacer()
                if model.status?.output != nil {
                    Button(showOutput ? "Hide output" : "Output") { showOutput.toggle() }.buttonStyle(.plain).font(Theme.footnote).foregroundStyle(Theme.accent)
                }
                if model.starts {
                    Button(model.busy ? model.job.runningTitle : model.job.runTitle) { model.run() }.dashButton(.bordered).disabled(model.busy)
                        .help(model.job.hint)
                }
            }
            if let error = model.error { Notice(message: error) }
            if showOutput, let output = model.status?.output {
                ScrollView { Text(output).font(Theme.monoSmall).foregroundStyle(Theme.muted).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 180).padding(8).background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.sunken))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.raise))
        .padding(.bottom, 16)
        .task(id: model.running) { await model.follow() }
    }
}
