// How the backup of a project's main database last went, and Back up now, at the top of the Project tab of its settings
// (ProjectSettingsScreen): read every 30 seconds, every 2 while one runs.
import Combine
import SwiftUI

@MainActor
final class ProjectBackupModel: ObservableObject {
    @Published private(set) var status: ProjectRunStatus?
    @Published private(set) var error: String?
    @Published private(set) var starting = false

    static var offered: Bool { Store.shared.isAdmin && Store.shared.supports("project_backup") }
    var starts: Bool { Store.shared.supports("run_project_backup") }
    var busy: Bool { starting || status?.isRunning == true }

    func load(project id: Double) async {
        if let answer = await boardCall("project_backup", ["id": .number(id)]).value { status = ProjectRunStatus(answer["status"]) }
    }
    func run(project id: Double) {
        guard starts, !busy, Dialogs.confirm("Back up the main database?",
                                             "The server will create a backup of this project's main database and upload it to R2.",
                                             continueLabel: "Back up") else { return }
        starting = true; error = nil
        Task {
            defer { starting = false }
            switch await boardCall("run_project_backup", ["id": .number(id)]) {
            case .success(let answer): status = ProjectRunStatus(answer["status"]) ?? status
            case .failure(let e): if e.kind != .cancelled { error = e.description }
            }
        }
    }
}

struct ProjectBackupRow: View {
    let projectID: Double
    @StateObject private var model = ProjectBackupModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Main database backup").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                Text(model.status?.line() ?? "has not run yet").font(Theme.footnote)
                    .foregroundStyle(model.status?.failed == true ? Theme.danger : Theme.muted).lineLimit(1).truncationMode(.tail)
                    .help(model.status?.line() ?? "")
                Spacer()
                if model.starts {
                    Button(model.busy ? "Backing up\u{2026}" : "Back up now") { model.run(project: projectID) }.dashButton(.bordered).disabled(model.busy)
                }
            }
            if let error = model.error { Notice(message: error) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.md).fill(Theme.raise))
        .padding(.bottom, 16)
        .task(id: projectID) {
            while !Task.isCancelled {
                await model.load(project: projectID)
                try? await Task.sleep(nanoseconds: (model.busy ? 2 : 30) * 1_000_000_000)
            }
        }
    }
}
