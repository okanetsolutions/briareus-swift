// A project's review quality over its window.
import XCTest
@testable import BriareusMacCore

final class ReviewQualityLogicTests: XCTestCase {
    func testReviewQualityReadsTheWindow() throws {
        let quality = try XCTUnwrap(ReviewQuality(j(#"""
        {"quality":{"since":"2026-11-10T12:00:00Z","until":"2026-12-10T12:00:00Z",
         "reviews":{"total":20},"rounds":{"perPull":{"1":5,"2":3,"3":2,"4+":1}},
         "dispositions":{"claims":14,"unruled":2,"byVerdict":{"fix":7,"optional":4,"dismiss":1}},
         "repeats":{"findings":15,"byReconciliation":{"adopted":2,"suppressed":3,"revisit":4}},
         "cost":{"usd":12.34,"estimated":true},
         "waiting":{"verdicts":{"medianMs":120000},"approvals":{"medianMs":null},"now":{"forApproval":{"count":8}}},
         "caveats":["Two reviews without a price"]}}
        """#)))
        XCTAssertEqual(quality.lines.count, 6)
        XCTAssertTrue(quality.lines[0].hasPrefix("2026-11-10 to 2026-12-10"))
        for (line, values) in zip(quality.lines, [["20"], ["14", "7", "4", "1", "2"], ["5", "3", "2", "1"], ["15", "2", "3", "4"], ["12.34"], ["2m 0s", "\u{2014}", "8"]]) {
            for value in values { XCTAssertTrue(line.contains(value), line) }
        }
        XCTAssertEqual(quality.caveats, ["Two reviews without a price"])
        XCTAssertNil(ReviewQuality(j("{}")))
    }
}
