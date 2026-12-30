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

/// Whether a navigation only gave way to another or to the app's own refusal of it, which is no failure to speak of.
func navigationGaveWay(_ error: Error) -> Bool {
    let e = error as NSError
    // 102: the frame's load was interrupted by a policy change.
    return (e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled) || (e.domain == "WebKitErrorDomain" && e.code == 102)
}

enum PreviewVerdict: Equatable, Sendable {
    /// The browser shows what it got, as any page.
    case show
    case retry
    case stop(PreviewStop)
}

/// What a main-frame load that ended means. Only the run's own host counts (`served`), only a GET is tried again, and
/// only until `waited`, the time since the first failure, reaches the limit.
func previewVerdict(_ answer: PreviewAnswer, served: Bool, isGet: Bool, waited: TimeInterval, limit: TimeInterval = RunPreview.limit) -> PreviewVerdict {
    guard served, answer.isNotUp else { return .show }
    guard isGet else { return .stop(.notRepeated) }
    return waited < limit ? .retry : .stop(.timedOut)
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

/// What a try opens. WebKit takes an address that differs only by its `#fragment` from the page still loaded under the
/// message as a move within that page: it sends no request and reports nothing. Without the fragment it always asks the
/// server, so the fragment is put back once the page is in.
struct PreviewTry: Equatable, Sendable {
    let address: String
    /// The fragment left out, with its `#`.
    var fragment: String?

    init(_ address: String, over page: String?) {
        let (base, fragment) = PreviewTry.split(address)
        let within = fragment != nil && page.map { PreviewTry.split($0).base } == base
        self.address = within ? base : address
        self.fragment = within ? fragment : nil
    }

    /// The script that puts the fragment back, with no step of its own in the history, if `page`, just loaded, is the one
    /// asked for and not one it was redirected to. It names the whole address, because a fragment alone is resolved against
    /// the page's `<base>`, and checks the page is still at it, so that it can only move within that page.
    func restoringScript(on page: String?) -> String? {
        guard let fragment, page == address, let here = PreviewTry.literal(address),
              let target = PreviewTry.literal(address + fragment) else { return nil }
        return "if (location.href.split(\"#\")[0] === \(here)) location.replace(\(target))"
    }

    /// `text` as a string of a script, which nothing in it can end.
    private static func literal(_ text: String) -> String? {
        (try? JSONEncoder().encode(text)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// An address without its fragment, a bare host taking the `/` WebKit gives it, and the fragment.
    static func split(_ address: String) -> (base: String, fragment: String?) {
        let hash = address.firstIndex(of: "#")
        var base = String(address[..<(hash ?? address.endIndex)])
        if let scheme = base.range(of: "://"), !base[scheme.upperBound...].contains(where: { $0 == "/" || $0 == "?" }) { base += "/" }
        return (base, hash.map { String(address[$0...]) })
    }
}

/// A run's page as its tab follows it.
struct RunPreview: Equatable, Sendable {
    enum State: Equatable, Sendable {
        /// Nothing is wrong: the browser's own page shows.
        case clear
        case retrying(PreviewAnswer)
        case stopped(PreviewAnswer, PreviewStop)
    }
    /// What the tab waits for while it is on show and trying.
    enum Pending: Equatable, Sendable {
        /// The interval to pass, for the next try.
        case nextTry
        /// The try that is out, which is dropped at this time if it has not ended.
        case end(Date)
    }

    /// How long a preview that does not answer is tried for, counted from its first failure.
    static let limit: TimeInterval = 120
    /// The wait between a failure and the next try.
    static let interval: TimeInterval = 4
    /// How long one try may hang before the next takes its turn. Long enough for an app's slow first page.
    static let tryLimit: TimeInterval = 40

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
    /// When the first failure of the series was, and when the try that is out began.
    private var began: Date?, tried: Date?
    private let limit: TimeInterval, tryLimit: TimeInterval

    init(served: String, limit: TimeInterval = RunPreview.limit, tryLimit: TimeInterval = RunPreview.tryLimit) {
        self.served = served; self.limit = limit; self.tryLimit = tryLimit
    }

    /// Nil when nothing is being tried, or the tab is not on show.
    var pending: Pending? {
        guard watched, case .retrying = state, let began else { return nil }
        return loading ? .end(min(began + limit, (tried ?? began) + tryLimit)) : .nextTry
    }

    /// The main frame asks for `url`: a try, a link, a form, or a redirect of one.
    mutating func navigating(to url: String?, method: String?) {
        requested = url
        isGet = (method ?? "GET").uppercased() == "GET"
    }

    /// The main frame's load ended at `url`. `.show` leaves it to the browser.
    mutating func ended(_ answer: PreviewAnswer, at url: String?, now: Date = Date()) -> PreviewVerdict {
        let verdict = previewVerdict(answer, served: previewServes(url ?? requested, served: served), isGet: isGet,
                                     waited: began.map { now.timeIntervalSince($0) } ?? 0, limit: limit)
        loading = false
        switch verdict {
        case .show: left()
        case .retry:
            began = began ?? now
            target = asked(at: url)
            state = .retrying(answer)
        case .stop(let why):
            target = why == .timedOut ? asked(at: url) : nil
            state = .stopped(answer, why)
        }
        return verdict
    }

    /// The address a load that ended was for. A try leaves out the fragment, which is kept for the next one.
    private func asked(at url: String?) -> String? {
        guard let address = requested ?? url else { return nil }
        if let target, PreviewTry.split(target).base == address { return target }   // `address` has no fragment then.
        return address
    }

    /// The browser goes to another page: whatever was being tried is over.
    mutating func left() {
        state = .clear
        loading = false; target = nil; began = nil
    }

    /// The interval passed: the address to open, unless the tries ended meanwhile or their time did.
    mutating func due(now: Date = Date()) -> String? {
        guard pending == .nextTry, !expire(now: now) else { return nil }
        loading = true; tried = now
        return target ?? served
    }

    /// The try that is out has had its time: it is dropped, and the series stops when its own time is up too. True when
    /// the browser should stop loading.
    mutating func drop(now: Date = Date()) -> Bool {
        if expire(now: now) { return true }
        guard loading, case .retrying = state, let tried, now.timeIntervalSince(tried) >= tryLimit else { return false }
        loading = false
        return true
    }

    /// Stops when the time is up, a try being out or not; true when it did.
    mutating func expire(now: Date = Date()) -> Bool {
        guard case .retrying(let answer) = state, let began, now.timeIntervalSince(began) >= limit else { return false }
        state = .stopped(answer, .timedOut); loading = false
        return true
    }

    /// Starts over with the whole time ahead, and returns the address to open; nil when nothing is wrong. After a form
    /// that was not repeated that is the served address.
    mutating func again(now: Date = Date()) -> String? {
        switch state {
        case .clear: return nil
        case .retrying(let answer), .stopped(let answer, _): state = .retrying(answer)
        }
        began = now; tried = now; loading = true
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
    /// It is being tried, as against stopped.
    var isRetrying: Bool {
        if case .retrying = self { return true }
        return false
    }
    /// Whether the page shows, `ready` being that one has loaded, rather than the tab saying why it does not.
    func showsPage(ready: Bool) -> Bool { ready && self == .clear }
    /// Whether there is something to reload: a page, a run that does not answer, or an address that `failed`.
    func canReload(ready: Bool, failed: Bool) -> Bool { ready || failed || self != .clear }
    /// Whether to offer going back to the page that is still loaded under the message.
    func offersPage(pageBelow: Bool) -> Bool { self != .clear && pageBelow }
    /// Whether to offer starting over. A form that was not repeated is left to the page it was sent from, when there is one.
    func offersRetry(pageBelow: Bool) -> Bool {
        switch self {
        case .clear, .retrying: return false
        case .stopped(_, .timedOut): return true
        case .stopped(_, .notRepeated): return !pageBelow
        }
    }
}

/// Times a run's tries for the app's browser, which opens the addresses it is given.
@MainActor
final class PreviewRetrier {
    private(set) var preview: RunPreview
    /// Opens an address with a GET in the browser's main frame.
    var open: ((String) -> Void)?
    /// Drops the try that is out.
    var stop: (() -> Void)?
    /// Told the state each time it changes.
    var changed: ((RunPreview.State) -> Void)?
    private let interval: TimeInterval
    private var timer: Task<Void, Never>?
    /// What the timer is set for.
    private var scheduled: RunPreview.Pending?

    init(served: String, interval: TimeInterval = RunPreview.interval, limit: TimeInterval = RunPreview.limit,
         tryLimit: TimeInterval = RunPreview.tryLimit) {
        preview = RunPreview(served: served, limit: limit, tryLimit: tryLimit)
        self.interval = interval
    }

    func navigating(to url: String?, method: String?) { update { $0.navigating(to: url, method: method) } }
    /// True when the browser should show what it got (or say itself why it failed).
    func ended(_ answer: PreviewAnswer, at url: String?) -> Bool { update { $0.ended(answer, at: url) } == .show }
    /// The main frame's load failed; `loaded` when its page had begun to show, which is never tried again by itself. True
    /// when the browser should say why.
    func failed(_ error: Error, loaded: Bool) -> Bool {
        let e = error as NSError
        guard !loaded, e.domain == NSURLErrorDomain else { left(); return true }
        return ended(.unreachable(code: e.code), at: (e.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString)
    }
    func left() { update { $0.left() } }
    func watch(_ on: Bool) { go(update { $0.watch(on) }) }
    /// Starts over; false when nothing is wrong, so there is a page to reload instead.
    func again() -> Bool {
        guard let address = update({ $0.again() }) else { return false }
        go(address)
        return true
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
        if preview.pending != scheduled { schedule(preview.pending) }
        return result
    }
    private func schedule(_ pending: RunPreview.Pending?) {
        timer?.cancel()
        timer = nil; scheduled = pending
        let delay: TimeInterval
        switch pending {
        case nil: return
        case .nextTry: delay = interval
        case .end(let at): delay = max(0, at.timeIntervalSinceNow)
        }
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !Task.isCancelled { self?.fire() }
        }
    }
    private func fire() {
        let was = scheduled
        timer = nil; scheduled = nil
        if was == .nextTry { go(update { $0.due() }) } else if update({ $0.drop() }) { stop?() }
    }
    private func go(_ address: String?) { if let address { open?(address) } }
}
