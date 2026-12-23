// GitHub's label colours on the apps' cards.
import XCTest
@testable import BriareusMacCore

final class ColorContrastTests: XCTestCase {
    func testALabelColourThatVanishesOnItsCardIsMixedTowardTheInkUntilItReads() {
        // One that already reads keeps its hue.
        XCTAssertEqual(readableColor(0xD73A4A, on: 0xFFFFFF, ink: 0x1F1F1F), 0xD73A4A)
        for (color, palette) in [("7fefef", BriareusPalette.light), ("3e1fb0", .dark)] {
            let drawn = PullLabel(name: "x", color: color).readableHex(on: palette)!
            XCTAssertNotEqual(drawn, PullLabel(name: "x", color: color).hex)
            XCTAssertGreaterThanOrEqual(contrastRatio(drawn, palette.raise), 3)
        }
        XCTAssertEqual(contrastRatio(0xFFFFFF, 0), 21, accuracy: 0.001)
        XCTAssertNil(PullLabel(name: "x").readableHex(on: .light))
    }
}
