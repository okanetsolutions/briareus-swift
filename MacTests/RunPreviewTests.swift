// A ▶ Run page that is not up yet: which answers are tried again, until when, and what ends the tries.
import XCTest
@testable import BriareusMacCore

final class RunPreviewTests: XCTestCase {
    private let served = "https://pr-7.preview.example.com"
    private let bad = PreviewAnswer.response(status: 502, fromCloudflare: true)
    private let ok = PreviewAnswer.response(status: 200, fromCloudflare: false)
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func verdict(_ status: Int, cloudflare: Bool = false) -> PreviewVerdict {
        previewVerdict(.response(status: status, fromCloudflare: cloudflare), served: true, isGet: true, waited: 0)
    }

    // MARK: The decision

    func testGatewayFailuresAreTriedAgainAndTheAppsOwnAnswersShow() {
        for status in [502, 504] + Array(520...530) { XCTAssertEqual(verdict(status), .retry, "\(status)") }
        for status in [200, 304, 401, 403, 404, 419, 500, 501, 505, 519, 531] { XCTAssertEqual(verdict(status), .show, "\(status)") }
    }

    func testA503IsTheAppsUnlessCloudflareWroteIt() {
        XCTAssertEqual(verdict(503), .show)
        XCTAssertEqual(verdict(503, cloudflare: true), .retry)
        XCTAssertEqual(PreviewAnswer.response(status: 503) { $0 == "cf-error-type" ? "1102" : nil }, .response(status: 503, fromCloudflare: true))
        XCTAssertEqual(PreviewAnswer.response(status: 503) { $0 == "cf-error-origin" ? "edge" : nil }, .response(status: 503, fromCloudflare: true))
        // What Cloudflare adds to every answer it passes on says nothing.
        XCTAssertEqual(PreviewAnswer.response(status: 503) { ["server": "cloudflare", "cf-ray": "1-MIA"][$0] }, .response(status: 503, fromCloudflare: false))
    }

    func testConnectionAndNameFailuresAreTriedAgain() {
        func failed(_ code: URLError.Code) -> PreviewVerdict {
            previewVerdict(.unreachable(code: code.rawValue), served: true, isGet: true, waited: 0)
        }
        for code in [URLError.Code.cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .networkConnectionLost, .timedOut,
                     .notConnectedToInternet, .secureConnectionFailed] { XCTAssertEqual(failed(code), .retry, "\(code)") }
        for code in [URLError.Code.serverCertificateUntrusted, .unsupportedURL, .httpTooManyRedirects] { XCTAssertEqual(failed(code), .show, "\(code)") }
    }

    func testOnlyTheServedHostAGetAndTheTimeAllowed() {
        XCTAssertEqual(previewVerdict(bad, served: false, isGet: true, waited: 0), .show)
        XCTAssertEqual(previewVerdict(bad, served: true, isGet: false, waited: 0), .stop(.notRepeated))
        XCTAssertEqual(previewVerdict(bad, served: true, isGet: true, waited: RunPreview.limit - 1), .retry)
        XCTAssertEqual(previewVerdict(bad, served: true, isGet: true, waited: RunPreview.limit), .stop(.timedOut))
    }

    func testServedHost() {
        XCTAssertTrue(previewServes("https://PR-7.preview.example.com:443/login?x=1#a", served: served))
        XCTAssertFalse(previewServes("https://pr-8.preview.example.com/", served: served))
        XCTAssertFalse(previewServes("https://pr-7.preview.example.com.evil.example/", served: served))
        XCTAssertFalse(previewServes("https://pr-7.preview.example.com:8443/", served: served))
        XCTAssertFalse(previewServes("about:blank", served: served))
        XCTAssertFalse(previewServes(nil, served: served))
    }

    // MARK: A series of tries

    /// A preview on show whose first load just failed.
    private func failing() -> RunPreview {
        var p = RunPreview(served: served)
        XCTAssertNil(p.watch(true, now: start))
        p.navigating(to: served + "/", method: "GET")
        XCTAssertEqual(p.ended(bad, at: served + "/", now: start), .retry)
        return p
    }

    func testTriesUntilItAnswers() {
        var p = failing()
        XCTAssertEqual(p.state, .retrying(bad))
        XCTAssertEqual(p.due(now: start + 4), served + "/")
        XCTAssertNil(p.due(now: start + 5))   // one try at a time
        XCTAssertEqual(p.ended(ok, at: served + "/", now: start + 4), .show)
        XCTAssertEqual(p.state, .clear)
        XCTAssertNil(p.due())
    }

    func testStopsWhenTimeRunsOutAndStartsOver() {
        var p = failing()
        _ = p.due(now: start + 4)
        XCTAssertEqual(p.ended(bad, at: nil, now: start + RunPreview.limit), .stop(.timedOut))
        XCTAssertEqual(p.state, .stopped(bad, .timedOut))
        XCTAssertNil(p.due())
        XCTAssertTrue(p.state.offersRetry(pageBelow: false))
        XCTAssertTrue(p.state.offersRetry(pageBelow: true))
        XCTAssertTrue(p.state.message?.contains("502") == true)
        XCTAssertEqual(p.again(now: start + 500), served + "/")
        XCTAssertEqual(p.ended(bad, at: nil, now: start + 510), .retry)
    }

    func testARedirectsOrALinksOwnAddressIsTheOneTriedAgain() {
        var p = RunPreview(served: served)
        _ = p.watch(true)
        p.navigating(to: served + "/", method: "GET")
        p.navigating(to: served + "/login", method: "GET")
        XCTAssertEqual(p.ended(bad, at: served + "/login"), .retry)
        // A script of the page underneath does not change it.
        p.navigating(to: served + "/other", method: "GET")
        XCTAssertEqual(p.due(), served + "/login")
    }

    func testAFormIsNeverSentAgain() {
        var p = RunPreview(served: served)
        _ = p.watch(true)
        p.navigating(to: served + "/orders", method: "POST")
        XCTAssertEqual(p.ended(bad, at: served + "/orders"), .stop(.notRepeated))
        XCTAssertNil(p.due())
        XCTAssertFalse(p.state.offersRetry(pageBelow: true))
        XCTAssertTrue(p.state.offersRetry(pageBelow: false))
        XCTAssertNil(p.watch(false))
        XCTAssertNil(p.watch(true))
        // Starting over opens the served address, not the form's.
        XCTAssertEqual(p.again(), served)
    }

    func testNothingIsTriedOffShowAndComingBackStartsOver() {
        var p = failing()
        XCTAssertNil(p.watch(false))
        XCTAssertNil(p.due())
        XCTAssertEqual(p.watch(true, now: start + 1000), served + "/")
        XCTAssertNil(p.watch(true, now: start + 1001))
        XCTAssertEqual(p.ended(bad, at: nil, now: start + 1005), .retry)
    }

    func testARestartsReloadIsTheOnlyTryWhenTheTabIsWatchedAgain() {
        var p = failing()
        XCTAssertNil(p.watch(false))
        XCTAssertEqual(p.again(now: start + 100), served + "/")
        XCTAssertNil(p.pending)
        XCTAssertNil(p.watch(true, now: start + 101))
        XCTAssertEqual(p.pending, .end(start + 100 + RunPreview.tryLimit))
    }

    func testALoadedPageIsNeverOpenedAgain() {
        var p = RunPreview(served: served)
        _ = p.watch(true)
        p.navigating(to: served, method: "GET")
        XCTAssertEqual(p.ended(ok, at: served), .show)
        XCTAssertNil(p.watch(false))
        XCTAssertNil(p.watch(true))
        XCTAssertNil(p.again())
        XCTAssertNil(p.due())
    }

    func testGoingElsewhereEndsTheTries() {
        var p = failing()
        p.left()
        XCTAssertEqual(p.state, .clear)
        XCTAssertNil(p.due())
        p.navigating(to: "https://other.example/", method: "GET")
        XCTAssertEqual(p.ended(bad, at: "https://other.example/"), .show)
    }

    // MARK: What a try asks for

    func testATryOverItsOwnPageLeavesTheFragmentOut() {
        let orders = served + "/#/orders"
        // The page under the message may have moved to another fragment since.
        for page in [orders, served + "/#/other", served + "/"] {
            let next = PreviewTry(orders, over: page)
            XCTAssertEqual(next.address, served + "/")
            XCTAssertEqual(next.fragment, "#/orders")
            XCTAssertNotNil(next.restoringScript(on: served + "/"))
            // Redirected, be it only to another fragment, the page is left where it is.
            XCTAssertNil(next.restoringScript(on: served + "/login"))
            XCTAssertNil(next.restoringScript(on: served + "/#/login"))
            XCTAssertNil(next.restoringScript(on: nil))
        }
        XCTAssertEqual(PreviewTry(served + "#a", over: served + "/").address, served + "/")
        // Over another page, or none, WebKit asks the server for the whole address.
        for page in [served + "/reports#/orders", served + "/?a=1", nil] {
            XCTAssertEqual(PreviewTry(orders, over: page).address, orders)
            XCTAssertNil(PreviewTry(orders, over: page).fragment)
        }
        XCTAssertEqual(PreviewTry(served + "/", over: served + "/").address, served + "/")
    }

    /// The whole address, since a page's `<base>` would send a fragment alone elsewhere, and nothing in it ends its string.
    func testTheScriptNamesTheWholeAddressAndChecksThePageIsAtIt() throws {
        func string(_ literal: Substring) throws -> String { try JSONDecoder().decode(String.self, from: Data(literal.utf8)) }
        for page in ["/", "/shop/1", "/shop?q=a%20b&sort=\"up\"", "/a\")alert(1);(\"\\"] {
            for fragment in ["#reviews", "#/orders?id=7&x='y'", "#a\");alert(1);(\"\\"] {
                let address = served + page
                let script = try XCTUnwrap(PreviewTry(address + fragment, over: address).restoringScript(on: address))
                let check = "if (location.href.split(\"#\")[0] === ", move = ") location.replace("
                XCTAssertTrue(script.hasPrefix(check) && script.hasSuffix(")"))
                let between = try XCTUnwrap(script.range(of: move))
                XCTAssertEqual(try string(script[..<between.lowerBound].dropFirst(check.count)), address)
                XCTAssertEqual(try string(script[between.upperBound...].dropLast()), address + fragment)
            }
        }
    }

    func testTheFragmentLastsThroughEveryTry() {
        let orders = served + "/#/orders"
        var p = RunPreview(served: served)
        _ = p.watch(true, now: start)
        p.navigating(to: orders, method: "GET")
        XCTAssertEqual(p.ended(bad, at: orders, now: start), .retry)
        for i in 1...3 {
            let now = start + Double(i) * 5
            XCTAssertEqual(p.due(now: now), orders)
            p.navigating(to: served + "/", method: "GET")
            XCTAssertEqual(p.ended(bad, at: served + "/", now: now), .retry)
        }
        XCTAssertEqual(p.again(now: start + 20), orders)
        p.navigating(to: served + "/", method: "GET")
        p.navigating(to: served + "/login", method: "GET")
        XCTAssertEqual(p.ended(bad, at: served + "/login", now: start + 21), .retry)
        XCTAssertEqual(p.due(now: start + 25), served + "/login")
    }

    // MARK: A try that hangs

    func testAHungTryGivesItsTurnToTheNext() {
        var p = failing()
        XCTAssertNotNil(p.due(now: start + 4))
        XCTAssertEqual(p.pending, .end(start + 4 + RunPreview.tryLimit))
        XCTAssertFalse(p.drop(now: start + 10))
        XCTAssertTrue(p.drop(now: start + 4 + RunPreview.tryLimit))
        XCTAssertTrue(p.state.isRetrying)
        XCTAssertEqual(p.pending, .nextTry)
        XCTAssertNotNil(p.due(now: start + 50))
        // Trying again by hand takes the place of the one that hangs, with the whole time ahead.
        XCTAssertNotNil(p.again(now: start + 60))
        XCTAssertEqual(p.pending, .end(start + 60 + RunPreview.tryLimit))
        // The last one ends with the series.
        XCTAssertTrue(p.drop(now: start + 60 + RunPreview.tryLimit))
        XCTAssertNotNil(p.due(now: start + 170))
        XCTAssertEqual(p.pending, .end(start + 60 + RunPreview.limit))
        XCTAssertTrue(p.drop(now: start + 60 + RunPreview.limit))
        XCTAssertEqual(p.state, .stopped(bad, .timedOut))
    }

    // MARK: What the tab shows

    func testWhatShowsAndWhatCanBeReloaded() {
        let failed = RunPreview.State.stopped(bad, .timedOut)
        XCTAssertTrue(RunPreview.State.clear.showsPage(ready: true))
        XCTAssertFalse(RunPreview.State.clear.showsPage(ready: false))
        XCTAssertFalse(failed.showsPage(ready: true))
        XCTAssertFalse(RunPreview.State.retrying(bad).showsPage(ready: true))
        XCTAssertFalse(RunPreview.State.clear.canReload(ready: false, failed: false))
        XCTAssertTrue(RunPreview.State.clear.canReload(ready: true, failed: false))
        XCTAssertTrue(RunPreview.State.clear.canReload(ready: false, failed: true))
        XCTAssertTrue(failed.canReload(ready: false, failed: false))
        XCTAssertTrue(RunPreview.State.retrying(bad).canReload(ready: false, failed: false))
    }

    func testAMessageNamesTheConnectionsCode() {
        let gone = PreviewAnswer.unreachable(code: URLError.Code.cannotFindHost.rawValue)
        for state in [RunPreview.State.retrying(gone), .stopped(gone, .timedOut), .stopped(gone, .notRepeated)] {
            XCTAssertTrue(state.message?.contains("-1003") == true)
        }
    }

    // MARK: The timer

    @MainActor
    func testTheRetrierDropsAHungTryAndOpensTheNext() async throws {
        let retrier = PreviewRetrier(served: served, interval: 0.01, tryLimit: 0.05)
        var opened = 0, stopped = 0
        retrier.open = { _ in opened += 1 }
        retrier.stop = { stopped += 1 }
        retrier.watch(true)
        XCTAssertFalse(retrier.ended(bad, at: served))
        for _ in 0..<300 where opened < 3 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertGreaterThanOrEqual(opened, 3)
        XCTAssertGreaterThanOrEqual(stopped, 2)
        XCTAssertTrue(retrier.preview.state.isRetrying)
        retrier.watch(false)
    }

    @MainActor
    func testTheRetrierOpensTheAddressAgainUntilItAnswersOrTheTabGoes() async throws {
        let retrier = PreviewRetrier(served: served, interval: 0.01)
        var opened: [String] = [], states: [RunPreview.State] = []
        var answers = [bad, bad, ok]
        retrier.changed = { states.append($0) }
        retrier.open = { address in
            opened.append(address)
            retrier.navigating(to: address, method: "GET")
            _ = retrier.ended(answers.removeFirst(), at: address)
        }
        retrier.watch(true)
        retrier.navigating(to: served, method: "GET")
        XCTAssertFalse(retrier.ended(bad, at: served))
        for _ in 0..<200 where retrier.preview.state != .clear { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(opened, [served, served, served])
        XCTAssertEqual(states, [.retrying(bad), .clear])

        XCTAssertFalse(retrier.ended(bad, at: served))
        retrier.watch(false)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(opened.count, 3)
    }

    @MainActor
    func testATryThatNeverEndsIsDroppedWhenTimeIsUp() async throws {
        let retrier = PreviewRetrier(served: served, interval: 0.01, limit: 0.1)
        var opened = 0, stopped = 0
        retrier.open = { _ in opened += 1 }
        retrier.stop = { stopped += 1 }
        retrier.watch(true)
        XCTAssertFalse(retrier.ended(bad, at: served))
        for _ in 0..<200 where retrier.preview.state.isRetrying { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(retrier.preview.state, .stopped(bad, .timedOut))
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(stopped, 1)
        XCTAssertTrue(retrier.again())
        XCTAssertEqual(opened, 2)
        XCTAssertTrue(retrier.preview.state.isRetrying)
        retrier.watch(false)
    }

    @MainActor
    func testADeadPageIsReloadedOnlyWhenNothingIsBeingTried() async throws {
        let retrier = PreviewRetrier(served: served, interval: 0.01)
        var opened = 0
        retrier.open = { _ in opened += 1 }
        XCTAssertFalse(retrier.interrupted())
        retrier.watch(true)
        XCTAssertFalse(retrier.ended(bad, at: served))
        for _ in 0..<200 where opened < 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        // The try that was out died with it, so the next one is due.
        XCTAssertTrue(retrier.interrupted())
        for _ in 0..<200 where opened < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(opened, 2)
        retrier.watch(false)
    }

    @MainActor
    func testWhichFailuresTheBrowserSaysItself() {
        let retrier = PreviewRetrier(served: served)
        func error(_ code: Int, domain: String = NSURLErrorDomain, at url: String) -> NSError {
            NSError(domain: domain, code: code, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: url)!])
        }
        XCTAssertFalse(retrier.failed(error(NSURLErrorCannotFindHost, at: served), loaded: false))
        XCTAssertTrue(retrier.preview.state.isRetrying)
        XCTAssertTrue(retrier.failed(error(NSURLErrorNetworkConnectionLost, at: served), loaded: true))
        XCTAssertEqual(retrier.preview.state, .clear)
        XCTAssertTrue(retrier.failed(error(NSURLErrorCannotFindHost, at: "https://other.example/"), loaded: false))
        XCTAssertTrue(retrier.failed(error(1, domain: "Other", at: served), loaded: false))
        XCTAssertTrue(navigationGaveWay(error(NSURLErrorCancelled, at: served)))
        XCTAssertTrue(navigationGaveWay(error(102, domain: "WebKitErrorDomain", at: served)))
        XCTAssertFalse(navigationGaveWay(error(NSURLErrorTimedOut, at: served)))
    }

    func testTheLoadedPageCanAlwaysBeGoneBackTo() {
        XCTAssertTrue(RunPreview.State.retrying(bad).offersPage(pageBelow: true))
        XCTAssertTrue(RunPreview.State.stopped(bad, .timedOut).offersPage(pageBelow: true))
        XCTAssertFalse(RunPreview.State.stopped(bad, .timedOut).offersPage(pageBelow: false))
        XCTAssertFalse(RunPreview.State.clear.offersPage(pageBelow: true))
    }
}
