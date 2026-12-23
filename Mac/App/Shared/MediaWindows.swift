// The windows an image or a video of a reply opens in: one per link, over the window it was opened from, closed with it on
// sign-out.
import AppKit
import SwiftUI

/// The open windows by link: clicking one whose window is already open brings it forward.
@MainActor
final class MediaWindows: NSObject, NSWindowDelegate {
    static let shared = MediaWindows()
    private var windows: [String: NSWindow] = [:]

    func owns(_ window: NSWindow) -> Bool { windows.values.contains { $0 === window } }

    /// Opens `page` for `url`; it is handed the action that closes its window.
    func open<Page: View>(url: String, title: String, @ViewBuilder page: (_ close: @escaping () -> Void) -> Page) {
        if let w = windows[url] {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.tabbingMode = .disallowed
        w.minSize = NSSize(width: 360, height: 280)
        w.title = title
        w.contentView = NSHostingView(rootView: page { [weak w] in w?.close() }.foregroundStyle(Theme.ink).noWritingTools())
        w.delegate = self
        // Centred on the screen of the window it was opened from.
        if let area = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame {
            w.setContentSize(NSSize(width: min(960, area.width * 0.85), height: min(720, area.height * 0.85)))
            w.setFrameOrigin(NSPoint(x: area.midX - w.frame.width / 2, y: area.midY - w.frame.height / 2))
        } else {
            w.center()
        }
        windows[url] = w
        w.makeKeyAndOrderFront(nil)
    }

    /// Signing out or a revoked token: they go with everything else.
    func closeAll() { for w in Array(windows.values) { w.close() } }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, let url = windows.first(where: { $0.value === w })?.key else { return }
        windows[url] = nil
        w.contentView = nil
    }
}
