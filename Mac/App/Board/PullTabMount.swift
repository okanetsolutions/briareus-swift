import AppKit
import SwiftUI

/// Hosts are owned by the workspace. A disappearing mount can remove only its own child.
struct PullTabMount: NSViewRepresentable {
    let host: NSView

    func makeNSView(context: Context) -> Container { Container() }

    func updateNSView(_ container: Container, context: Context) { container.mount(host) }

    static func dismantleNSView(_ container: Container, coordinator: ()) { container.unmount() }

    final class Container: NSView {
        func mount(_ host: NSView) {
            guard host.superview !== self else { return }
            unmount()
            host.removeFromSuperview()
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            addSubview(host)
        }

        func unmount() { subviews.forEach { $0.removeFromSuperview() } }
    }
}
