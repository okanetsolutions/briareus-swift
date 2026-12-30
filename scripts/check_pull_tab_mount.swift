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
        await checkRunPresentationAndOwnership()
        checkRunActivity()
    }

    /// A preview is tried again only while its tab is on show, in a pane or in a window of its own.
    @MainActor
    private static func checkRunActivity() {
        let workspace = PullWorkspace(model: PullModel())
        let navigator = Navigator()
        let pane = workspace.pane(for: navigator)
        var onShow: Bool { workspace.model.shownTabs.contains(.run) }
        workspace.show(in: navigator)
        precondition(!onShow)
        workspace.select(.run, in: pane)
        precondition(onShow)
        workspace.hide(in: navigator)
        precondition(!onShow)
        workspace.show(in: navigator)
        workspace.detach(.run, from: pane)
        workspace.hide(in: navigator)
        precondition(onShow)
        // Another page over it in its window hides it.
        workspace.coverRun(true)
        precondition(!onShow)
        workspace.coverRun(false)
        precondition(onShow)
        // Its window closes with no pane showing it; the closing view's own word comes late and changes nothing.
        workspace.attach(.run, from: pane, to: nil)
        workspace.coverRun(true)
        precondition(!onShow)
        workspace.show(in: navigator)
        precondition(onShow)
        workspace.select(.body, in: pane)
        precondition(!onShow)
    }

    @MainActor
    private static func checkRunPresentationAndOwnership() async {
        let workspace = PullWorkspace(model: PullModel())
        let main = Navigator(), secondary = Navigator()
        let mainPane = workspace.pane(for: main), secondaryPane = workspace.pane(for: secondary)
        workspace.show(in: main)
        workspace.select(.run, in: mainPane)
        let host = workspace.host(for: .run, in: mainPane)
        let webView = workspace.model.browser!.webView
        let (mainWindow, mainMount) = makePaneWindow()
        let (otherWindow, otherMount) = makePaneWindow()
        mainMount.mount(host)
        for _ in 0..<50 {
            host.layoutSubtreeIfNeeded()
            if webView.isDescendant(of: host) { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        precondition(webView.isDescendant(of: host))

        // The focus probe exercises AppKit responder restoration without relying on WebKit's private responder class.
        let focus = FocusProbe()
        host.addSubview(focus)
        precondition(mainWindow.makeFirstResponder(focus))
        workspace.show(in: secondary)
        workspace.select(.run, in: secondaryPane)
        precondition(!workspace.shows(.run, in: mainPane) && workspace.canMount(host, tab: .run, in: secondaryPane))
        precondition(workspace.host(for: .run, in: secondaryPane) === host)
        otherMount.mount(host)
        precondition(otherWindow.firstResponder === focus && webView.window === otherWindow)

        workspace.select(.body, in: secondaryPane)
        otherMount.unmount()
        precondition(workspace.canMount(host, tab: .run, in: mainPane))
        mainMount.mount(host)
        precondition(mainWindow.firstResponder === focus && webView.window === mainWindow)

        workspace.select(.run, in: secondaryPane)
        otherMount.mount(host)
        workspace.hide(in: secondary)
        otherWindow.contentView = nil
        otherWindow.close()
        precondition(workspace.canMount(host, tab: .run, in: mainPane))
        mainMount.mount(host)
        precondition(mainWindow.firstResponder === focus && webView.window === mainWindow)

        let (runWindow, runMount) = makePaneWindow()
        workspace.detach(.run, from: mainPane)
        runMount.mount(host)
        precondition(runWindow.firstResponder === focus && webView.window === runWindow)
        workspace.attach(.run, from: mainPane, to: mainPane)
        precondition(workspace.canMount(host, tab: .run, in: mainPane))
        mainMount.mount(host)
        precondition(mainWindow.firstResponder === focus && webView.window === mainWindow)

        workspace.detach(.run, from: mainPane)
        runMount.mount(host)
        let area = RunArea(model: workspace.model)
        precondition(area.idlePresentation == nil)
        workspace.model.serverDeletedRun()
        precondition(area.idlePresentation != nil)

        // Closing the detached pane returns its idle presentation and restart action.
        workspace.attach(.run, from: mainPane, to: nil)
        runMount.unmount()
        precondition(workspace.canMount(host, tab: .run, in: mainPane))
        mainMount.mount(host)
        guard let idle = area.idlePresentation else { preconditionFailure("Closing detached Run lost its idle presentation") }
        idle.start()
        precondition(workspace.model.runBusy && area.idlePresentation == nil)
    }

    @MainActor
    private static func makePaneWindow() -> (NSWindow, PullTabMount.Container) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let mount = PullTabMount.Container()
        window.contentView = mount
        window.orderFront(nil)
        return (window, mount)
    }

    private final class FocusProbe: NSView {
        override var acceptsFirstResponder: Bool { true }
    }
}
