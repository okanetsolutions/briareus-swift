import AppKit

@main
enum PullTabMountCheck {
    @MainActor
    static func main() {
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
    }
}
