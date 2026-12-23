// Images and videos in a reply's text: which links are drawn as one and how a block's text splits around them.
import XCTest
@testable import BriareusMacCore

final class MarkdownImagesTests: XCTestCase {
    /// Pieces written out as text, <img url|alt> or <video url|name>, so a split reads as one expectation.
    private func pieces(_ text: String) -> [String] {
        Markdown.pieces(text).map {
            switch $0 {
            case .text(let spans): return spans.map(\.text).joined()
            case .image(let url, let alt): return "<img \(url)|\(alt)>"
            case .video(let url, let name): return "<video \(url)|\(name)>"
            }
        }
    }

    func testImageSyntaxIsMarkedOnItsSpans() {
        let spans = Markdown.inline("![a **b**](https://x.example/d) [l](https://x.example/d)")
        XCTAssertEqual(spans.map { $0.flags.contains(.image) }, [true, true, false, false])
    }

    func testWhichLinksAreImages() {
        XCTAssertTrue(Markdown.isImage(url: "https://x.example/a/shot.PNG"))
        XCTAssertTrue(Markdown.isImage(url: "https://x.example/a.jpeg?size=2#top"))
        XCTAssertFalse(Markdown.isImage(url: "https://x.example/page"))
        XCTAssertFalse(Markdown.isImage(url: "https://x.example/page?f=a.png"))
        XCTAssertTrue(Markdown.isImage(url: "https://github.com/user-attachments/assets/1234", written: true))
        XCTAssertFalse(Markdown.isImage(url: "file:///tmp/a.png"))
        XCTAssertFalse(Markdown.isImage(url: "u.png", written: true))
    }

    func testWhichLinksAreVideos() {
        for ext in ["mp4", "m4v", "webm", "MOV", "ogv"] { XCTAssertTrue(Markdown.isVideo(url: "https://x.example/a/run.\(ext)?t=1#s"), ext) }
        for url in ["http://x.example/a.mp4", "https://me@x.example/a.mp4", "https://x.example/page?f=a.mp4", "https://x.example/a.mp3", "a.mp4"] {
            XCTAssertFalse(Markdown.isVideo(url: url), url)
        }
    }

    func testAVideoLinkIsOfferedByItsTextOrItsFileName() {
        XCTAssertEqual(pieces("Recorded: https://x.example/a/run%201.mp4. Done"),
                       ["Recorded:", "<video https://x.example/a/run%201.mp4|run 1.mp4>", "Done"])
        XCTAssertEqual(pieces("[the **demo**](https://x.example/a.webm)"), ["<video https://x.example/a.webm|the demo>"])
        XCTAssertEqual(pieces("![shot](https://x.example/a.png) ![clip](https://x.example/a.mov)"),
                       ["<img https://x.example/a.png|shot>", "<video https://x.example/a.mov|clip>"])
    }

    func testTheVideosAddressCannotLeaveItsAttribute() {
        let page = Markdown.videoPage(url: "https://x.example/a.mp4?a=1&b=\"><script>")
        XCTAssertTrue(page.contains("src=\"https://x.example/a.mp4?a=1&amp;b=&quot;&gt;&lt;script&gt;\""))
        XCTAssertFalse(page.contains("<script>"))
    }

    func testABareImageURLBecomesAnImage() {
        XCTAssertEqual(pieces("Here: https://x.example/s.png"), ["Here:", "<img https://x.example/s.png|>"])
    }

    func testImageSyntaxKeepsItsAltText() {
        XCTAssertEqual(pieces("![a **diagram**](https://x.example/d)"), ["<img https://x.example/d|a diagram>"])
    }

    func testTextAroundImagesStaysAndBlankTextBetweenIsDropped() {
        XCTAssertEqual(pieces("Before\nhttps://x.example/1.gif\nhttps://x.example/2.gif\nafter"),
                       ["Before", "<img https://x.example/1.gif|>", "<img https://x.example/2.gif|>", "after"])
    }

    func testTextWithoutImagesIsOnePieceWithItsSpans() {
        let text = "see [docs](https://x.example/page) and **this**"
        XCTAssertEqual(Markdown.pieces(text), [.text(Markdown.inline(text))])
        XCTAssertEqual(Markdown.pieces(""), [])
    }

    func testPunctuationAroundAnImageGoesWithIt() {
        XCTAssertEqual(pieces("See https://x.example/a.png."), ["See", "<img https://x.example/a.png|>"])
        XCTAssertEqual(pieces("A shot (https://x.example/a.png), then more."),
                       ["A shot", "<img https://x.example/a.png|>", "then more."])
        XCTAssertEqual(pieces("<https://x.example/a.png>!"), ["<img https://x.example/a.png|>"])
    }

    func testHTMLImageTagsAreImages() {
        XCTAssertEqual(pieces(#"<img width="300" alt="Login screen" src="https://x.example/assets/1"> after"#),
                       ["<img https://x.example/assets/1|Login screen>", "after"])
        XCTAssertEqual(pieces("<IMG src='https://x.example/a.png'/>"), ["<img https://x.example/a.png|>"])
        XCTAssertEqual(pieces("<img src=https://x.example/a.png>"), ["<img https://x.example/a.png|>"])
        let tag = Markdown.inline(#"<img src="https://x.example/a.png">"#)
        XCTAssertEqual(tag.map(\.flags), [[.link, .image]])
    }

    func testOtherTagsAndRelativeImagesStayText() {
        XCTAssertEqual(pieces(#"<img src="docs/a.png"> and <imgx src="https://x.example/page">"#).count, 1)
        XCTAssertEqual(Markdown.plain(#"`<img src="https://x.example/a.png">`"#), #"<img src="https://x.example/a.png">"#)
    }

    // MARK: The viewer's zoom

    /// A 400 by 800 viewer showing a square image, fitted at 400 by 400.
    private let fit = ImageFit(width: 400, height: 800, imageWidth: 400, imageHeight: 400)

    func testPinchStaysWithinTheLimitsAndFitRecentres() {
        let none = ImageZoom()
        XCTAssertFalse(none.isZoomed)
        XCTAssertEqual(none.scaled(by: 0.3, in: fit), none)
        XCTAssertEqual(none.scaled(by: 100, in: fit).scale, ImageZoom.maxScale)
        XCTAssertFalse(none.scaled(by: 100, in: fit).canZoomIn)
        XCTAssertEqual(none.scaled(by: .nan, in: fit), none)
        let moved = none.scaled(by: 3, in: fit).moved(byX: 100, y: -50, in: fit)
        XCTAssertEqual(moved.scaled(by: 1 / 3, in: fit), none)
    }

    func testAZoomedImageMovesOnlyUntilItsEdgeMeetsTheViewers() {
        let none = ImageZoom()
        XCTAssertEqual(none.moved(byX: 50, y: 50, in: fit), none)
        // At 3 the image is 1200 square: 400 to spare on each side across, 200 above and below.
        let zoomed = none.scaled(by: 3, in: fit)
        let far = zoomed.moved(byX: 1_000, y: -1_000, in: fit)
        XCTAssertEqual([far.x, far.y], [400, -200])
        let near = zoomed.moved(byX: 30, y: 40, in: fit)
        XCTAssertEqual([near.x, near.y], [30, 40])
        // At 1.5 it is 600 square: it still moves across but stays centred down the taller viewer.
        let out = far.scaled(by: 0.5, in: fit)
        XCTAssertEqual([out.x, out.y], [100, 0])
        XCTAssertEqual(none.scaled(by: 1.5, in: fit).moved(byX: 0, y: 500, in: fit).y, 0)
    }

    func testDoubleTapAndButtonsZoomInAndBack() {
        let none = ImageZoom()
        let tapped = none.toggled()
        XCTAssertTrue(tapped.isZoomed)
        XCTAssertEqual(tapped.scale, ImageZoom.doubleTapScale)
        XCTAssertEqual(tapped.moved(byX: 40, y: 0, in: fit).toggled(), none)
        let inOnce = none.zoomedIn(in: fit)
        XCTAssertEqual(inOnce.scale, ImageZoom.step)
        XCTAssertEqual(inOnce.zoomedOut(in: fit), none)
        XCTAssertEqual(none.zoomedOut(in: fit), none)
    }

    func testOnlyAFittedImageDraggedFarDownCloses() {
        let none = ImageZoom()
        XCTAssertTrue(none.closes(afterDragDown: ImageZoom.closeDistance + 1))
        XCTAssertFalse(none.closes(afterDragDown: ImageZoom.closeDistance - 1))
        XCTAssertFalse(none.closes(afterDragDown: -500))
        XCTAssertFalse(none.toggled().closes(afterDragDown: 1_000))
    }

    func testADragAfterTheViewerNarrowsSettlesWhereItIsDrawn() {
        let portrait = ImageFit(width: 820, height: 1180, imageWidth: 820, imageHeight: 820)
        let landscape = ImageFit(width: 1180, height: 820, imageWidth: 820, imageHeight: 820)
        let zoom = ImageZoom().scaled(by: 3, in: portrait).moved(byX: 2000, y: 0, in: portrait)
        XCTAssertEqual(zoom.x, 820)
        let released = zoom.moved(byX: -300, y: 0, in: landscape)
        XCTAssertEqual(released, zoom.during(pinch: 1, dx: -300, dy: 0, in: landscape))
        XCTAssertEqual(released.x, 340)
    }

    func testARunningGestureIsDrawnOverTheSettledZoom() {
        let none = ImageZoom()
        XCTAssertEqual(none.during(pinch: 1, dx: 80, dy: 80, in: fit), none)
        let live = none.during(pinch: 3, dx: 80, dy: 1_000, in: fit)
        XCTAssertEqual([live.scale, live.x, live.y], [3, 80, 200])
        XCTAssertEqual(none.pull(afterDragDown: 90), 90)
        XCTAssertEqual(none.pull(afterDragDown: -90), 0)
        XCTAssertEqual(live.pull(afterDragDown: 90), 0)
    }
}
