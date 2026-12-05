// An image a reply's preview opens over the whole screen, the way Photos shows one: fitted on black, pinched or
// double-tapped to zoom, dragged to move once zoomed and dragged down to close while fitted. Core's `ImageZoom` keeps
// the zoom. The Mac's twin is Mac/App/Shared/ImageViewer.swift.
import SwiftUI

struct ImageViewer: View {
    /// The image as the preview already loaded it, so it opens without fetching again.
    let image: Image
    let url: String
    /// The link's text, read out by VoiceOver and shown as the title.
    let alt: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ZoomableImage(image: image, alt: alt) { dismiss() }
                .ignoresSafeArea()
                .navigationTitle(alt)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Color.black, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar { toolbar }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Close")
        }
        if let link = URL(string: url) {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: link)
                Button { openURL(link) } label: { Image(systemName: "safari") }
                    .accessibilityLabel("Open in browser")
            }
        }
    }
}

/// The image fitted to the space it is given, zoomed and moved by its gestures. `close` runs when it is dragged down
/// while fitted.
private struct ZoomableImage: View {
    let image: Image
    let alt: String
    let close: () -> Void
    /// The zoom between gestures; a running pinch and drag apply on top of it.
    @State private var settled = ImageZoom()
    /// The running pinch's magnification and the running drag's translation, back to 1 and 0 when they end.
    @State private var pinch = 1.0
    @State private var dx = 0.0
    @State private var dy = 0.0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let zoom = current(w, h)
            // A fitted image dragged down follows the finger and fades, closing past `ImageZoom.closeDistance`.
            let pull = zoom.isZoomed ? 0 : max(0, dy)
            image.resizable().scaledToFit()
                .frame(width: w, height: h)
                .scaleEffect(zoom.scale)
                .offset(x: zoom.x, y: zoom.y + pull)
                .opacity(1 - min(pull, 300) / 600)
                .contentShape(Rectangle())
                .gesture(magnify(w, h).simultaneously(with: drag(w, h)))
                .onTapGesture(count: 2) { toggle() }
                .accessibilityLabel(alt.isEmpty ? "Image" : alt)
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: "Zoom") { toggle() }
        }
        .background(Color.black)
    }

    private func current(_ w: Double, _ h: Double) -> ImageZoom {
        settled.scaled(by: pinch, width: w, height: h).moved(byX: dx, y: dy, width: w, height: h)
    }

    private func magnify(_ w: Double, _ h: Double) -> some Gesture {
        MagnifyGesture()
            .onChanged { pinch = $0.magnification }
            .onEnded { _ in
                settled = settled.scaled(by: pinch, width: w, height: h)
                pinch = 1
            }
    }

    private func drag(_ w: Double, _ h: Double) -> some Gesture {
        DragGesture()
            .onChanged { dx = $0.translation.width; dy = $0.translation.height }
            .onEnded { v in
                if current(w, h).closes(afterDragDown: v.translation.height) { close(); return }
                settled = settled.moved(byX: dx, y: dy, width: w, height: h)
                withAnimation(.spring(duration: 0.25)) { dx = 0; dy = 0 }
            }
    }

    private func toggle() {
        withAnimation(.spring(duration: 0.3)) { settled = settled.toggled() }
    }
}
