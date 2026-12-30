// Stand-ins for server calls and unrelated app views in the native PR tab regression check.
import AppKit
import SwiftUI
import WebKit

@MainActor final class Navigator {
    static let shared = Navigator()
    func push(_ screen: Screen) {}
}

enum Screen {
    case pull(repo: String, number: Int, stack: String?, summary: String?)
    case conversation(id: String, session: String?)
    var id: String { "pull" }
}

struct StackPosition {}
struct PullSummary {}
struct Session { let id = ""; let raw = "" }
struct APIError {}
struct PreviewLog {
    struct Line {
        let text: String
        let isError: Bool
    }

    var lines: [Line] = []
}

@MainActor enum BoardModels {
    static func model<T>(_ id: String, make: () -> T) -> T { make() }
}

@MainActor final class DetachedWindows {
    static let shared = DetachedWindows()
    func show(_ workspace: PullWorkspace, tab: PullTab) -> Bool { false }
}

@MainActor final class Store: ObservableObject { static let shared = Store() }
@MainActor final class PullFilesSelection: ObservableObject {}
@MainActor final class PreviewFeedback: ObservableObject {}

@MainActor final class Browser {
    let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    let error: String? = nil
    let showing = true
    let waiting = PreviewState.clear
}

enum PreviewState { case clear, retrying }

@MainActor final class PullModel: ObservableObject {
    struct Serve {
        var busy = false
        var needsServing = false
    }

    @Published var detachedTabs: Set<PullTab> = []
    @Published var browser: Browser? = Browser()
    @Published var serve = Serve()
    @Published var runURL: String? = "https://example.test/"
    var runPending = false
    var runBusy: Bool { serve.busy }
    let repo: String
    let number: Int
    let files = 0
    let busy = false, merging = false, editing = false, updatingBranch = false, dialogOpen = false
    let runError: String? = nil, serveError: String? = nil, runAsked: String? = nil, runSession: String? = nil
    var pageURL: String? { runURL }
    var log = PreviewLog()
    var runForgotten: (() -> Void)?

    init(repo: String = "owner/repo", number: Int = 42, stack: StackPosition? = nil, summary: PullSummary? = nil) {
        self.repo = repo
        self.number = number
    }

    func serverDeletedRun() {
        runURL = nil
        browser = nil
        serve.needsServing = true
        runForgotten?()
    }

    /// The tabs last said to be on show, which decide whether a preview is tried again.
    private(set) var shownTabs: Set<PullTab> = []
    func showTabs(_ tabs: Set<PullTab>) { shownTabs = tabs }
    func prepare(_ tab: PullTab) { if tab == .run && serve.needsServing { runStart() } }
    func runStart() { serve = Serve(busy: true, needsServing: false) }
    func ensureBrowser() {}
    func runLogTick() async {}
    func load() async -> APIError? { nil }
}

@MainActor func poll(every: TimeInterval, _ read: @MainActor () async -> APIError?) async {}
func openWebURL(_ url: String?) {}

enum Theme {
    static let footnote = Font.body, body = Font.body, canvas = Color.clear, ink = Color.primary
    static let danger = Color.red, accent = Color.accentColor, muted = Color.secondary, sunken = Color.clear, line = Color.clear
    static let monoSmall = Font.caption
    static let paneMargin: CGFloat = 16
}

enum BriareusRadius { static let md: CGFloat = 4 }
let pullScrollSpace = "pullScroll"
enum ButtonKind { case bordered }

extension View {
    func dashButton(_ kind: ButtonKind) -> some View { buttonStyle(.bordered) }
    func noWritingTools() -> some View { self }
}

struct BrowserView: NSViewRepresentable {
    let browser: Browser
    func makeNSView(context: Context) -> WKWebView { browser.webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

struct EmptyNote: View {
    let title: String
    var body: some View { Text(title) }
}

struct Notice: View {
    let message: String
    var body: some View { Text(message) }
}

struct RunBrowserBar: View {
    let browser: Browser?
    let url: String?
    let session: String?
    let feedback: PreviewFeedback
    var body: some View { EmptyView() }
}

struct RunWaitingNote: View {
    let browser: Browser
    let address: String?
    var body: some View { EmptyView() }
}

struct RunLogBox: View {
    let lines: [PreviewLog.Line]
    var body: some View { EmptyView() }
}

struct PreviewFeedbackLayer: View {
    let feedback: PreviewFeedback
    let browser: Browser
    let session: String
    var body: some View { EmptyView() }
}

struct PullFilesView: View {
    let model: Int
    let selection: PullFilesSelection
    let width: CGFloat
    let viewHeight: CGFloat
    var body: some View { EmptyView() }
}

struct PullMain: View {
    let model: PullModel
    let tab: PullTab
    var body: some View { EmptyView() }
}
