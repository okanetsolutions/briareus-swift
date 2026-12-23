// Downloading a repository at a commit as one .tar.gz (`GET /repo/archive`), from the Files tab and a pull request's files.
import AppKit
import SwiftUI

struct RepoArchiveButton: View {
    let repo: String
    /// The commit on show, so the archive matches it.
    let ref: String
    @ObservedObject private var store = Store.shared
    @State private var downloading = false

    var body: some View {
        if store.supports("repo_archive") {
            Button { save() } label: {
                Label(downloading ? "Downloading\u{2026}" : "Archive", systemImage: "arrow.down.circle").font(Theme.caption)
            }
            .buttonStyle(.plain).foregroundStyle(Theme.muted).handCursor(!downloading).disabled(downloading)
            .help("Download the repository at this commit as a .tar.gz")
        }
    }

    /// Asks where first, then downloads and moves it there.
    private func save() {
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
