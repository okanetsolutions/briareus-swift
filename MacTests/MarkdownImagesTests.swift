// Images in a reply's text: which links preview as images and how a block's text splits around them.
import XCTest
@testable import BriareusMacCore

final class MarkdownImagesTests: XCTestCase {
    /// Pieces written out as text or <img url|alt>, so a split reads as one expectation.
    private func pieces(_ text: String) -> [String] {
        Markdown.pieces(text).map {
            switch $0 {
            case .text(let spans): return spans.map(\.text).joined()
            case .image(let url, let alt): return "<img \(url)|\(alt)>"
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

    func testPinchStaysWithinTheLimitsAndFitRecentres() {
        let fit = ImageZoom()
        XCTAssertFalse(fit.isZoomed)
        XCTAssertEqual(fit.scaled(by: 0.3, width: 400, height: 800), fit)
        XCTAssertEqual(fit.scaled(by: 100, width: 400, height: 800).scale, ImageZoom.maxScale)
        XCTAssertFalse(fit.scaled(by: 100, width: 400, height: 800).canZoomIn)
        XCTAssertEqual(fit.scaled(by: .nan, width: 400, height: 800), fit)
        let moved = fit.scaled(by: 3, width: 400, height: 800).moved(byX: 100, y: -50, width: 400, height: 800)
        XCTAssertEqual(moved.scaled(by: 1 / 3, width: 400, height: 800), fit)
    }

    func testAZoomedImageMovesOnlyAsFarAsItCovers() {
        let fit = ImageZoom()
        XCTAssertEqual(fit.moved(byX: 50, y: 50, width: 400, height: 800), fit)
        let zoomed = fit.scaled(by: 2, width: 400, height: 800)
        let far = zoomed.moved(byX: 1_000, y: -1_000, width: 400, height: 800)
        XCTAssertEqual(far.x, 200)
        XCTAssertEqual(far.y, -400)
        let near = zoomed.moved(byX: 30, y: 40, width: 400, height: 800)
        XCTAssertEqual([near.x, near.y], [30, 40])
        // Zooming back out pulls the image back in.
        let out = far.scaled(by: 0.75, width: 400, height: 800)
        XCTAssertEqual([out.x, out.y], [100, -200])
    }

    func testDoubleTapAndButtonsZoomInAndBack() {
        let fit = ImageZoom()
        let tapped = fit.toggled()
        XCTAssertTrue(tapped.isZoomed)
        XCTAssertEqual(tapped.scale, ImageZoom.doubleTapScale)
        XCTAssertEqual(tapped.moved(byX: 40, y: 0, width: 400, height: 800).toggled(), fit)
        let inOnce = fit.zoomedIn(width: 400, height: 800)
        XCTAssertEqual(inOnce.scale, ImageZoom.step)
        XCTAssertEqual(inOnce.zoomedOut(width: 400, height: 800), fit)
        XCTAssertEqual(fit.zoomedOut(width: 400, height: 800), fit)
    }

    func testOnlyAFittedImageDraggedFarDownCloses() {
        let fit = ImageZoom()
        XCTAssertTrue(fit.closes(afterDragDown: ImageZoom.closeDistance + 1))
        XCTAssertFalse(fit.closes(afterDragDown: ImageZoom.closeDistance - 1))
        XCTAssertFalse(fit.closes(afterDragDown: -500))
        XCTAssertFalse(fit.toggled().closes(afterDragDown: 1_000))
    }
}
