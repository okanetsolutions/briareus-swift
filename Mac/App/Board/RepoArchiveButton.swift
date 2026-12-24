// Downloading a repository at a commit as one .tar.gz (`GET /repo/archive`), from the Files tab and a pull request's files.
import AppKit
import SwiftUI

@MainActor
final class RepoArchiveModel: ObservableObject {
    @Published private(set) var downloading = false

    static var offered: Bool { Store.shared.supports("repo_archive") }

    /// Asks where first, then downloads and moves it there.
    func save(repo: String, ref: String) {
        guard !downloading else { return }
        let panel = NSSavePanel()
        panel.title = "Save repository archive"
        panel.nameFieldStringValue = repoArchiveName(repo: repo, ref: ref)
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        downloading = true
        Task {
            defer { downloading = false }
            do {
                let file = try await Store.shared.download("repo_archive", ["repo": .string(repo), "ref": .string(ref)], timeout: 900)
                defer { try? FileManager.default.removeItem(at: file) }
                // The panel already asked before replacing a file of that name.
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: file, to: destination)
            } catch { if !error.isCancellation { Dialogs.alert("The archive could not be saved", errorText(error)) } }
        }
    }
}

struct RepoArchiveButton: View {
    let repo: String
    /// The commit on show, so the archive matches it.
    let ref: String
    @StateObject private var model = RepoArchiveModel()
    @ObservedObject private var store = Store.shared

    var body: some View {
        if RepoArchiveModel.offered {
            Button { model.save(repo: repo, ref: ref) } label: {
                Label(model.downloading ? "Downloading\u{2026}" : "Archive", systemImage: "arrow.down.circle").font(Theme.caption)
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).handCursor(!model.downloading).disabled(model.downloading)
            .help("Download the repository at this commit as a .tar.gz")
        }
    }
}
