// AppKit regression checks for independent hosts and asynchronous PR tab handoff.
import AppKit

@main
enum PullTabMountCheck {
    @MainActor
    static func main() async {
        _ = NSApplication.shared
        let dock = PullTabMount.Container()
        let filesWindow = NSWindow()
        let reviewsWindow = NSWindow()
        let filesMount = PullTabMount.Container()
        let reviewsMount = PullTabMount.Container()
        filesWindow.contentView = filesMount
        reviewsWindow.contentView = reviewsMount

        let files = NSTextField(string: "Selected file on PR A")
        let reviews = NSTextField(string: "Edited review on PR A")
        let otherPull = NSTextField(string: "PR B")
        dock.mount(files)
        filesMount.mount(files)
        dock.mount(reviews)
        reviewsMount.mount(reviews)
        dock.mount(otherPull)

        precondition(files.window === filesWindow && reviews.window === reviewsWindow)
        precondition(dock.subviews == [otherPull])

        // Closing the detached mount after reattaching must not steal the moved view.
        dock.mount(files)
        filesMount.unmount()
        precondition(dock.subviews == [files] && files.stringValue == "Selected file on PR A")
        precondition(reviews.window === reviewsWindow && reviews.stringValue == "Edited review on PR A")

        reviewsMount.unmount()
        precondition(reviews.superview == nil)
        dock.mount(reviews)
        precondition(dock.subviews == [reviews] && reviews.stringValue == "Edited review on PR A")

        // The same tab in another docked pane keeps a separate host and state.
        let anotherPane = PullTabMount.Container()
        let otherFiles = NSTextField(string: "Another selected file on PR A")
        anotherPane.mount(otherFiles)
        dock.mount(files)
        filesMount.mount(files)
        precondition(anotherPane.subviews == [otherFiles] && files.window === filesWindow)

        // Requesting a destination does not release the source while the new scene is still hidden.
        let mainWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                                  styleMask: [.titled], backing: .buffered, defer: false)
        filesWindow.orderFront(nil)
        let invisible = await PullTabHandoff.waitForWindow({ mainWindow }, while: { true }, timeout: .zero)
        precondition(invisible == nil && files.window === filesWindow)

        let showing = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(25))
            mainWindow.orderFront(nil)
        }
        let ready = await PullTabHandoff.waitForWindow({ mainWindow }, while: { true })
        await showing.value
        precondition(ready === mainWindow && mainWindow.isVisible && files.window === filesWindow)
        let navigationChanged = await PullTabHandoff.waitForWindow({ mainWindow }, while: { false })
        precondition(navigationChanged == nil && files.window === filesWindow)
        let cancelled = Task { @MainActor in
            await PullTabHandoff.waitForWindow({ mainWindow }, while: { true })
        }
        cancelled.cancel()
        let result = await cancelled.value
        precondition(result == nil && files.window === filesWindow)
    }
}
