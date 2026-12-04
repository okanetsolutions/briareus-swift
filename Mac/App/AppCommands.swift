// The menu bar's commands: File's New Session (⌘N) in the place of the system's New Window, as the app keeps one main
// window, and Reload (⌘R) in the View menu.
import SwiftUI

struct AppCommands: Commands {
    /// Whether the app is paired with a server: there is no session to start before it is.
    var connected: Bool

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Session") { NewSessionModel.openOnCurrentProject() }
                .keyboardShortcut("n")
                .disabled(!connected)
        }
        // Into the system's View menu: a CommandMenu("View") would add a second one beside it.
        CommandGroup(before: .toolbar) {
            Button("Reload") { NotificationCenter.default.post(name: .refreshScreen, object: nil) }.keyboardShortcut("r")
            Divider()
        }
    }
}
