// Images and videos in a reply: a block's inline text split around the links that point at one, so each app draws a
// preview or a player's tile in their place instead of a link, and the zoom of the viewer an image opens. Both apps draw
// the same pieces.
import Foundation

/// A piece of a text block: inline text to lay out as before, an image to preview, or a video to offer to play.
enum MdPiece: Equatable, Sendable {
    case text([MdSpan])
    /// `alt` is the link's text, empty when it only repeated the URL.
    case image(url: String, alt: String)
    /// `name` is the link's text, or the file's name when it only repeated the URL. Nothing is fetched until it is played.
    case video(url: String, name: String)

    fileprivate var isMedia: Bool { if case .text = self { return false }; return true }
}

extension Markdown {
    /// The extensions a link's path ends in to count as an image when it was not written as one.
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff"]

    /// Whether a link opens an image: an http(s) URL, written as `![alt](url)` or whose path ends in an image extension.
    static func isImage(url: String, written image: Bool = false) -> Bool {
        guard let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
              scheme == "https" || scheme == "http", parts.host?.isEmpty == false else { return false }
        if image { return true }
        let ext = (parts.path as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    /// The extensions a link's path ends in to count as a video.
    static let videoExtensions: Set<String> = ["mp4", "m4v", "webm", "mov", "ogv"]

    /// Whether a link opens a video the apps offer to play: HTTPS, without credentials, its path ending in a video extension.
    static func isVideo(url: String) -> Bool {
        guard safeWebURL(url), let path = URLComponents(string: url)?.path else { return false }
        return videoExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// The page that plays a video fitted to its window.
    static func videoPage(url: String) -> String {
        let source = [("&", "&amp;"), ("\"", "&quot;"), ("<", "&lt;"), (">", "&gt;"), ("'", "&#39;")]
            .reduce(url) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        return """
        <!doctype html><html><body style="margin:0;height:100vh;background:black">
        <video src="\(source)" controls autoplay style="display:block;width:100%;height:100%;object-fit:contain"></video>
        </body></html>
        """
    }

    /// The piece a link to an image or a video is drawn as; nil for any other link.
    private static func media(url: String, written image: Bool, text: String) -> MdPiece? {
        if isVideo(url: url) {
            let file = URLComponents(string: url).map { ($0.path as NSString).lastPathComponent } ?? ""
            return .video(url: url, name: text.isEmpty || text == url ? file : text)
        }
        return isImage(url: url, written: image) ? .image(url: url, alt: text == url ? "" : text) : nil
    }

    /// A block's inline text with each image or video link taken out as a piece of its own. A link's consecutive spans (a
    /// label with bold in it) make one piece. Beside one, the spacing and brackets that wrapped its URL and the
    /// punctuation that ended its sentence go with it, and text left with nothing else is dropped. Text without either is
    /// one piece.
    static func pieces(_ text: String?) -> [MdPiece] {
        var out: [MdPiece] = []
        var run: [MdSpan] = []
        func flushRun(beforeMedia: Bool) {
            if out.last?.isMedia == true { trim(&run, fromStart: true, while: { $0.isWhitespace || closers.contains($0) }) }
            if beforeMedia { trim(&run, fromStart: false, while: { $0.isWhitespace || openers.contains($0) }) }
            if run.contains(where: { !$0.text.allSatisfy(\.isWhitespace) }) { out.append(.text(run)) }
            run = []
        }
        let spans = inline(text)
        var i = 0
        while i < spans.count {
            let span = spans[i]
            guard span.flags.contains(.link), let url = span.url else { run.append(span); i += 1; continue }
            var end = i, label = ""
            while end < spans.count, spans[end].url == url, spans[end].flags.contains(.link) { label += spans[end].text; end += 1 }
            guard let piece = media(url: url, written: span.flags.contains(.image), text: label) else {
                run.append(contentsOf: spans[i..<end]); i = end; continue
            }
            flushRun(beforeMedia: true)
            out.append(piece)
            i = end
        }
        flushRun(beforeMedia: false)
        return out
    }

    /// What wraps a URL on its left: the image or video takes them with it.
    private static let openers: Set<Character> = ["(", "[", "{", "\"", "'", "<"]
    /// What follows a URL on its right: its closing bracket and the sentence's punctuation.
    private static let closers: Set<Character> = [")", "]", "}", "\"", "'", ">", ".", ",", ";", ":", "!", "?"]

    /// Drops characters matching `drop` from one end of the spans, across spans, removing the spans it empties.
    private static func trim(_ spans: inout [MdSpan], fromStart: Bool, while drop: (Character) -> Bool) {
        while let k = fromStart ? spans.indices.first : spans.indices.last {
            let text = spans[k].text
            let kept = fromStart ? String(text.drop(while: drop)) : String(text.reversed().drop(while: drop).reversed())
            if kept.isEmpty { spans.remove(at: k); continue }
            spans[k].text = kept
            return
        }
    }
}

/// Where a viewer shows an image, in points: the viewer's size and the image's size fitted into it.
struct ImageFit: Equatable, Sendable {
    var width: Double
    var height: Double
    var imageWidth: Double
    var imageHeight: Double
}

/// How far an image opened from a preview is zoomed and moved. Both apps' viewers keep one, change it on a pinch, a
/// drag, a double tap or a zoom button, and draw the image fitted to the viewer, then scaled and offset by it. The
/// `ImageFit` bounds the move: a zoomed image wider or taller than the viewer moves until its edge meets the viewer's,
/// and along a side it does not fill it stays centred, so it cannot be dragged out of sight.
struct ImageZoom: Equatable, Sendable {
    static let minScale = 1.0
    static let maxScale = 6.0
    /// What a double tap zooms a fitted image to.
    static let doubleTapScale = 2.5
    /// The factor a zoom button multiplies or divides the scale by.
    static let step = 1.5
    /// How far down a fitted image is dragged to close the viewer, in points.
    static let closeDistance = 120.0

    /// 1 is the image fitted to the viewer.
    private(set) var scale = 1.0
    /// How far the image's centre is moved from the viewer's, in points.
    private(set) var x = 0.0
    private(set) var y = 0.0

    var isZoomed: Bool { scale > Self.minScale + 0.001 }
    var canZoomIn: Bool { scale < Self.maxScale - 0.001 }

    /// Scaled by `factor` from here (a pinch's magnification since it began) within the limits; back at fit it is centred.
    func scaled(by factor: Double, in fit: ImageFit) -> ImageZoom {
        guard factor.isFinite, factor > 0 else { return self }
        var z = self
        z.scale = min(max(scale * factor, Self.minScale), Self.maxScale)
        return z.clamped(to: fit)
    }

    /// A double tap: a zoomed image goes back to fit, a fitted one zooms in on its centre.
    func toggled() -> ImageZoom {
        isZoomed ? ImageZoom() : ImageZoom(scale: Self.doubleTapScale)
    }

    func zoomedIn(in fit: ImageFit) -> ImageZoom { scaled(by: Self.step, in: fit) }
    func zoomedOut(in fit: ImageFit) -> ImageZoom { scaled(by: 1 / Self.step, in: fit) }

    /// Moved by a drag's translation since it began, from where it is drawn in `fit` (a rotation or resize may have
    /// narrowed the limits since it settled). A fitted image does not move.
    func moved(byX dx: Double, y dy: Double, in fit: ImageFit) -> ImageZoom {
        guard isZoomed else { return self }
        var z = clamped(to: fit)
        z.x += dx
        z.y += dy
        return z.clamped(to: fit)
    }

    /// What is drawn while a pinch and a drag run: this zoom scaled by the pinch's magnification, then moved by the drag's
    /// translation, both since they began.
    func during(pinch: Double, dx: Double, dy: Double, in fit: ImageFit) -> ImageZoom {
        scaled(by: pinch, in: fit).moved(byX: dx, y: dy, in: fit)
    }

    /// How far down a fitted image follows a drag towards closing the viewer; a zoomed one moves instead.
    func pull(afterDragDown dy: Double) -> Double { isZoomed ? 0 : max(0, dy) }

    /// Whether a drag of the image ended far enough down to close the viewer: only while it is fitted.
    func closes(afterDragDown dy: Double) -> Bool { !isZoomed && dy > Self.closeDistance }

    /// Kept to the offsets that leave the scaled image's edges at or beyond the viewer's.
    private func clamped(to fit: ImageFit) -> ImageZoom {
        var z = self
        let maxX = max(0, (scale * fit.imageWidth - fit.width) / 2), maxY = max(0, (scale * fit.imageHeight - fit.height) / 2)
        z.x = min(max(x, -maxX), maxX)
        z.y = min(max(y, -maxY), maxY)
        if !z.isZoomed { z.scale = Self.minScale; z.x = 0; z.y = 0 }
        return z
    }
}
