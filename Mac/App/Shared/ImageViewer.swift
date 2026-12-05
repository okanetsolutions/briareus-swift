// An image a reply's preview opens in a window of its own, the way Preview shows one: fitted to the window, zoomed with
// a pinch, a double click or ⌘+ / ⌘- / ⌘0, dragged to move once zoomed, and closed with Esc or ⌘W. Core's `ImageZoom`
// keeps the zoom. The iPhone's twin is App/Shared/ImageViewer.swift.
import AppKit
import SwiftUI

/// The open image windows, one per image: clicking a preview whose image is already open brings its window forward.
@MainActor
final class ImageWindows: NSObject, NSWindowDelegate {
    static let shared = ImageWindows()
    private var windows: [String: NSWindow] = [:]

    func owns(_ window: NSWindow) -> Bool { windows.values.contains { $0 === window } }

    /// Opens `image`, as the preview already loaded it, in a window over the one in front.
    func open(_ image: Image, url: String, alt: String) {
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
        w.title = alt.isEmpty ? (URL(string: url)?.lastPathComponent ?? "Image") : alt
        w.contentView = NSHostingView(rootView: ImageViewer(image: image, url: url, alt: alt) { [weak w] in w?.close() }
            .foregroundStyle(Theme.ink).noWritingTools())
        w.delegate = self
        if let area = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame {
            w.setContentSize(NSSize(width: min(960, area.width * 0.85), height: min(720, area.height * 0.85)))
        }
        w.center()
        windows[url] = w
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow, let url = windows.first(where: { $0.value === w })?.key else { return }
        windows[url] = nil
        w.contentView = nil
    }
}

/// The window's page: the zoom buttons and Open in Browser over the image.
struct ImageViewer: View {
    let image: Image
    let url: String
    /// The link's text, read out by VoiceOver.
    let alt: String
    let close: () -> Void
    /// The zoom between gestures, which the buttons change.
    @State private var zoom = ImageZoom()
    /// The image area's size, which bounds how far a zoomed image moves.
    @State private var size = CGSize.zero

    var body: some View {
        VStack(spacing: 0) {
            ImageViewerBar(zoom: zoom, url: url,
                           zoomOut: { set(zoom.zoomedOut(width: size.width, height: size.height)) },
                           fit: { set(ImageZoom()) },
                           zoomIn: { set(zoom.zoomedIn(width: size.width, height: size.height)) })
            Divider().overlay(Theme.line)
            GeometryReader { geo in
                ZoomableImage(image: image, alt: alt, settled: $zoom, width: geo.size.width, height: geo.size.height)
                    .onAppear { size = geo.size }
                    .onChange(of: geo.size) { _, s in size = s }
            }
            .clipped()
        }
        .background(Theme.canvas)
        .onExitCommand(perform: close)
    }

    private func set(_ z: ImageZoom) { withAnimation(.easeOut(duration: 0.2)) { zoom = z } }
}

/// The bar over the image: zoom out, fit and zoom in with their shortcuts, then Open in Browser.
private struct ImageViewerBar: View {
    let zoom: ImageZoom
    let url: String
    let zoomOut: () -> Void
    let fit: () -> Void
    let zoomIn: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: zoomOut) { Image(systemName: "minus.magnifyingglass") }
                .buttonStyle(IconButtonStyle(size: 28)).disabled(!zoom.isZoomed)
                .keyboardShortcut("-", modifiers: .command).help("Zoom Out (⌘-)").accessibilityLabel("Zoom out")
            Button(action: fit) { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                .buttonStyle(IconButtonStyle(size: 28)).disabled(!zoom.isZoomed)
                .keyboardShortcut("0", modifiers: .command).help("Fit to Window (⌘0)").accessibilityLabel("Fit to window")
            Button(action: zoomIn) { Image(systemName: "plus.magnifyingglass") }
                .buttonStyle(IconButtonStyle(size: 28)).disabled(!zoom.canZoomIn)
                .keyboardShortcut("=", modifiers: .command).help("Zoom In (⌘+)").accessibilityLabel("Zoom in")
            Text("\(Int((zoom.scale * 100).rounded()))%").font(Theme.footnote).foregroundStyle(Theme.muted).monospacedDigit()
            Spacer()
            GlyphButton(glyph: "safari", title: "Open in Browser") { openWebURL(url) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

/// The image fitted to `width` by `height`, zoomed and moved by a pinch, a drag and a double click.
private struct ZoomableImage: View {
    let image: Image
    let alt: String
    @Binding var settled: ImageZoom
    let width: Double
    let height: Double
    /// The running pinch's magnification and the running drag's translation, back to 1 and 0 when they end.
    @State private var pinch = 1.0
    @State private var dx = 0.0
    @State private var dy = 0.0

    var body: some View {
        let zoom = settled.scaled(by: pinch, width: width, height: height).moved(byX: dx, y: dy, width: width, height: height)
        image.resizable().scaledToFit()
            .frame(width: width, height: height)
            .scaleEffect(zoom.scale)
            .offset(x: zoom.x, y: zoom.y)
            .contentShape(Rectangle())
            .gesture(MagnifyGesture()
                .onChanged { pinch = $0.magnification }
                .onEnded { _ in settled = settled.scaled(by: pinch, width: width, height: height); pinch = 1 })
            .simultaneousGesture(DragGesture()
                .onChanged { dx = $0.translation.width; dy = $0.translation.height }
                .onEnded { _ in settled = settled.moved(byX: dx, y: dy, width: width, height: height); dx = 0; dy = 0 })
            .onTapGesture(count: 2) { withAnimation(.easeOut(duration: 0.2)) { settled = settled.toggled() } }
            .accessibilityLabel(alt.isEmpty ? "Image" : alt)
            .accessibilityAddTraits(.isImage)
    }
}
