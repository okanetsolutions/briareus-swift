// A ▶ Run page that is not up yet, the same on the iPhone and the Mac: often the app or its Cloudflare tunnel starts
// after the tab opens, and the address answers with a gateway error meanwhile. `previewVerdict` decides what a load that
// ended means (show it, try again, stop); `RunPreview` keeps the series of tries and `PreviewRetrier` times them. Each
// app's browser reports its main frame's navigations here and opens the addresses it is given.
import Foundation

/// How a main-frame load ended.
enum PreviewAnswer: Equatable, Sendable {
    /// An HTTP answer, and whether Cloudflare wrote it itself rather than passing on the app's.
    case response(status: Int, fromCloudflare: Bool)
    /// No answer at all: an `NSURLErrorDomain` code.
    case unreachable(code: Int)

    /// An HTTP answer, read with its headers. Cloudflare sends `cf-error-type` and `cf-error-origin` only with the error
    /// pages it generates, never with one it forwards.
    static func response(status: Int, header: (String) -> String?) -> PreviewAnswer {
        .response(status: status, fromCloudflare: header("cf-error-type") != nil || header("cf-error-origin") != nil)
    }

    /// The app or its tunnel is not up, as against an answer of the app's own. A 503 is the app's (Laravel's maintenance
    /// mode) unless Cloudflare says it wrote it.
    var isNotUp: Bool {
        switch self {
        case .response(let status, let fromCloudflare):
            return status == 502 || status == 504 || (520...530).contains(status) || (status == 503 && fromCloudflare)
        case .unreachable(let code):
            // A tunnel's host may not take a TLS connection until its certificate is out.
            return transientNetworkFailure(URLError.Code(rawValue: code)) || code == URLError.Code.secureConnectionFailed.rawValue
        }
    }

    /// The code the tab names.
    var code: String {
        switch self {
        case .response(let status, _): return "\(status)"
        case .unreachable(let code): return "network error \(code)"
        }
    }
}

/// Why the tab stopped trying.
enum PreviewStop: Equatable, Sendable {
    /// It did not answer in `RunPreview.limit`.
    case timedOut
    /// The navigation sent something (a form's POST), which is never sent again by itself.
    case notRepeated
}

enum PreviewVerdict: Equatable, Sendable {
    /// The browser shows what it got, as any page.
    case show
    case retry
    case stop(PreviewStop)
}

/// What a main-frame load that ended means. Only the run's own host counts (`served`), only a GET is tried again, and
/// only until `waited`, the time since the first failure, reaches the limit.
func previewVerdict(_ answer: PreviewAnswer, served: Bool, isGet: Bool, waited: TimeInterval) -> PreviewVerdict {
    guard served, answer.isNotUp else { return .show }
    guard isGet else { return .stop(.notRepeated) }
    return waited < RunPreview.limit ? .retry : .stop(.timedOut)
}

/// Whether `url` is on the host the run is served at.
func previewServes(_ url: String?, served: String) -> Bool {
    func place(_ address: String?) -> (host: String, port: Int?)? {
        guard let parts = address.flatMap({ URLComponents(string: $0) }), let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        return (host, parts.port == 443 ? nil : parts.port)
    }
    guard let a = place(url), let b = place(served) else { return false }
    return a.host == b.host && a.port == b.port
}

/// A run's page as its tab follows it.
struct RunPreview: Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// Nothing is wrong: the browser's own page shows.
        case clear
        case retrying(PreviewAnswer)
        case stopped(PreviewAnswer, PreviewStop)
    }

    /// How long a preview that does not answer is tried for, counted from its first failure.
    static let limit: TimeInterval = 120
    /// The wait between a failure and the next try.
    static let interval: TimeInterval = 4

    /// The address the run is served at.
    let served: String
    private(set) var state = State.clear
    /// The tab is on show and the run is not being restarted. Nothing is tried otherwise.
    private(set) var watched = false
    /// A try is out.
    private(set) var loading = false
    /// The main frame's latest request.
    private var requested: String?
    private var isGet = true
    /// What the next try opens.
    private var target: String?
    private var began: Date?

    init(served: String) { self.served = served }

    /// A try is due once the interval has passed.
    var waiting: Bool {
        if case .retrying = state { return watched && !loading }
        return false
    }

    /// The main frame asks for `url`: a try, a link, a form, or a redirect of one.
    mutating func navigating(to url: String?, method: String?) {
        requested = url
        isGet = (method ?? "GET").uppercased() == "GET"
    }

    /// The main frame's load ended at `url`. `.show` leaves it to the browser.
    mutating func ended(_ answer: PreviewAnswer, at url: String?, now: Date = Date()) -> PreviewVerdict {
        let verdict = previewVerdict(answer, served: previewServes(url ?? requested, served: served), isGet: isGet,
                                     waited: began.map { now.timeIntervalSince($0) } ?? 0)
        loading = false
        switch verdict {
        case .show: left()
        case .retry:
            began = began ?? now
            target = requested ?? url
            state = .retrying(answer)
        case .stop(let why):
            target = why == .timedOut ? requested ?? url : nil
            state = .stopped(answer, why)
        }
        return verdict
    }

    /// The browser goes to another page: whatever was being tried is over.
    mutating func left() {
        state = .clear
        loading = false; target = nil; began = nil
    }

    /// The interval passed: the address to open, unless the tries ended meanwhile.
    mutating func due() -> String? {
        guard waiting else { return nil }
        loading = true
        return target ?? served
    }

    /// Starts over with the whole time ahead, and returns the address to open; nil when nothing is wrong. After a form
    /// that was not repeated that is the served address.
    mutating func again(now: Date = Date()) -> String? {
        switch state {
        case .clear: return nil
        case .retrying(let answer), .stopped(let answer, _): state = .retrying(answer)
        }
        began = now; loading = true
        return target ?? served
    }

    /// The tab came on show (or its restart ended), or went. Coming back to a preview that was being tried starts over;
    /// returns the address to open then.
    mutating func watch(_ on: Bool, now: Date = Date()) -> String? {
        guard on != watched else { return nil }
        watched = on
        guard on, case .retrying = state else { return nil }
        if loading { began = now; return nil }
        return again(now: now)
    }

    /// The try that was out ended without an answer (the page's process died).
    mutating func interrupted() { loading = false }
}

extension RunPreview.State {
    /// What the tab says in place of the page; nil while there is nothing to say.
    var message: String? {
        switch self {
        case .clear: return nil
        case .retrying(let answer): return "The preview is not answering yet (\(answer.code)). Trying again…"
        case .stopped(let answer, .timedOut):
            return "The preview did not answer in \(Int(RunPreview.limit / 60)) minutes (\(answer.code)). Its app or its tunnel may not be running."
        case .stopped(let answer, .notRepeated):
            return "The preview did not answer (\(answer.code)). What you sent may not have arrived, and it was not sent again."
        }
    }
    /// The button that goes on from a stop; nil while there is none to offer.
    var actionTitle: String? {
        switch self {
        case .clear, .retrying: return nil
        case .stopped(_, .timedOut): return "Try again"
        case .stopped(_, .notRepeated): return "Back to the page"
        }
    }
}

/// Times a run's tries for the app's browser, which opens the addresses it is given.
@MainActor
final class PreviewRetrier {
    private(set) var preview: RunPreview
    /// Opens an address with a GET in the browser's main frame.
    var open: ((String) -> Void)?
    /// Told the state each time it changes.
    var changed: ((RunPreview.State) -> Void)?
    private let interval: TimeInterval
    private var timer: Task<Void, Never>?

    init(served: String, interval: TimeInterval = RunPreview.interval) {
        preview = RunPreview(served: served)
        self.interval = interval
    }

    func navigating(to url: String?, method: String?) { update { $0.navigating(to: url, method: method) } }
    /// True when the browser should show what it got (or say itself why it failed).
    func ended(_ answer: PreviewAnswer, at url: String?) -> Bool { update { $0.ended(answer, at: url) } == .show }
    func left() { update { $0.left() } }
    func watch(_ on: Bool) { go(update { $0.watch(on) }) }
    /// Starts over; false when nothing is wrong, so there is a page to reload instead.
    func again() -> Bool {
        guard let address = update({ $0.again() }) else { return false }
        go(address)
        return true
    }
    /// The button beside a stop: the page a form was sent from is still loaded under the message, so it shows again.
    func proceed(pageBelow: Bool) {
        if pageBelow, case .stopped(_, .notRepeated) = preview.state { left() } else { _ = again() }
    }
    /// The page's process died. False when there is a page to reload, as nothing was being tried.
    func interrupted() -> Bool {
        update { $0.interrupted() }
        return preview.state != .clear
    }

    @discardableResult
    private func update<T>(_ change: (inout RunPreview) -> T) -> T {
        let before = preview.state
        let result = change(&preview)
        if preview.state != before { changed?(preview.state) }
        if !preview.waiting { timer?.cancel(); timer = nil } else if timer == nil {
            timer = Task { [weak self, interval] in
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if !Task.isCancelled { self?.fire() }
            }
        }
        return result
    }
    private func fire() {
        timer = nil
        go(update { $0.due() })
    }
    private func go(_ address: String?) { if let address { open?(address) } }
}
