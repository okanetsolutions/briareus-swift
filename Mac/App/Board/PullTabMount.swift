// Mounts an existing AppKit view while a PR tab moves between its pane and a window.
import AppKit
import SwiftUI

/// Hosts are owned by the workspace. A disappearing mount can remove only its own child.
struct PullTabMount: NSViewRepresentable {
    let host: NSView
    var canMount: () -> Bool = { true }

    func makeNSView(context: Context) -> Container { Container() }

    func updateNSView(_ container: Container, context: Context) {
        if canMount() { container.mount(host) } else { container.unmount() }
    }

    static func dismantleNSView(_ container: Container, coordinator: ()) { container.unmount() }

    final class Container: NSView {
        private static let responders = NSMapTable<NSView, NSView>.weakToWeakObjects()

        func mount(_ host: NSView) {
            guard host.superview !== self else { return }
            unmount()
            if let source = host.superview as? Container { source.unmount() }
            else { host.removeFromSuperview() }
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            addSubview(host)
            restoreFocus()
        }

        func unmount() {
            rememberFocus()
            subviews.forEach { $0.removeFromSuperview() }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow !== window { rememberFocus() }
            super.viewWillMove(toWindow: newWindow)
        }

        private func rememberFocus() {
            guard let host = subviews.first, let responder = window?.firstResponder as? NSView,
                  responder === host || responder.isDescendant(of: host) else { return }
            Self.responders.setObject(responder, forKey: host)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            restoreFocus()
        }

        private func restoreFocus() {
            guard let window, let host = subviews.first, let responder = Self.responders.object(forKey: host),
                  responder === host || responder.isDescendant(of: host) else { return }
            if window.makeFirstResponder(responder) { Self.responders.removeObject(forKey: host) }
        }
    }
}

/// Waits for SwiftUI's scene to produce an on-screen destination while the caller retains the source.
@MainActor
enum PullTabHandoff {
    static func waitForWindow(_ destination: () -> NSWindow?, while valid: () -> Bool,
                              timeout: Duration = .seconds(5)) async -> NSWindow? {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !Task.isCancelled && valid() {
            if let window = destination(), window.isVisible && !window.isMiniaturized { return window }
            guard clock.now < deadline else { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
}
