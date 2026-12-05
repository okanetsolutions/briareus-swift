// An image a reply's preview opens over the whole screen, the way Photos shows one: fitted on black, pinched or
// double-tapped to zoom, dragged to move once zoomed and dragged down to close while fitted. Core's `ImageZoom` keeps
// the zoom. The Mac's twin is Mac/App/Shared/ImageViewer.swift.
import SwiftUI

/// An image a preview asks to open: the image it already loaded, its link and the link's text.
struct ViewedImage: Identifiable {
    let id = UUID()
    let image: Image
    let url: String
    let alt: String
}

extension View {
    /// Opens the images the previews below it ask for from here instead of from the preview, so a preview a lazy list
    /// unloads (a transcript growing under the viewer) does not close it.
    func hostsImageViewer() -> some View { modifier(ImageViewerHost()) }
}

private struct ImageViewerHost: ViewModifier {
    @State private var viewing: ViewedImage?

    func body(content: Content) -> some View {
        content
            .environment(\.openImage, OpenImage { viewing = $0 })
            .fullScreenCover(item: $viewing) { ImageViewer(image: $0.image, url: $0.url, alt: $0.alt) }
    }
}

/// What a preview calls to open its image in the nearest `hostsImageViewer()`.
struct OpenImage {
    let open: (ViewedImage) -> Void
    func callAsFunction(_ image: ViewedImage) { open(image) }
}

private struct OpenImageKey: EnvironmentKey {
    static let defaultValue: OpenImage? = nil
}

extension EnvironmentValues {
    /// The viewer host above a preview; without one the preview opens the viewer itself.
    var openImage: OpenImage? {
        get { self[OpenImageKey.self] }
        set { self[OpenImageKey.self] = newValue }
    }
}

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
                .background(Color.black, ignoresSafeAreaEdges: .all)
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
    /// The image's size fitted to the viewer, which bounds how far it moves once zoomed.
    @State private var fitted = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            let fit = ImageFit(width: geo.size.width, height: geo.size.height, imageWidth: fitted.width, imageHeight: fitted.height)
            let zoom = settled.during(pinch: pinch, dx: dx, dy: dy, in: fit)
            // A fitted image dragged down follows the finger and fades, closing past `ImageZoom.closeDistance`.
            let pull = zoom.pull(afterDragDown: dy)
            image.resizable().scaledToFit()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { fitted = $0 }
                .frame(width: fit.width, height: fit.height)
                .scaleEffect(zoom.scale)
                .offset(x: zoom.x, y: zoom.y + pull)
                .opacity(1 - min(pull, 300) / 600)
                .contentShape(Rectangle())
                .gesture(magnify(fit).simultaneously(with: drag(fit)))
                .onTapGesture(count: 2) { toggle() }
                .accessibilityLabel(alt.isEmpty ? "Image" : alt)
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: "Zoom") { toggle() }
        }
    }

    private func magnify(_ fit: ImageFit) -> some Gesture {
        MagnifyGesture()
            .onChanged { pinch = $0.magnification }
            .onEnded { _ in
                settled = settled.scaled(by: pinch, in: fit)
                pinch = 1
            }
    }

    private func drag(_ fit: ImageFit) -> some Gesture {
        DragGesture()
            .onChanged { dx = $0.translation.width; dy = $0.translation.height }
            .onEnded { v in
                if settled.during(pinch: pinch, dx: dx, dy: dy, in: fit).closes(afterDragDown: v.translation.height) { close(); return }
                settled = settled.moved(byX: dx, y: dy, in: fit)
                withAnimation(.spring(duration: 0.25)) { dx = 0; dy = 0 }
            }
    }

    private func toggle() {
        withAnimation(.spring(duration: 0.3)) { settled = settled.toggled() }
    }
}
