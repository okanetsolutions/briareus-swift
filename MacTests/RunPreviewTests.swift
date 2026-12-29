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

    // MARK: The timer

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
