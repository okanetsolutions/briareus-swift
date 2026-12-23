// A video a reply links to: a tile in the text that fetches nothing until it is clicked, then a window of its own playing
// it in WebKit, which also plays the WebM recordings AVKit does not. A test run's recording on this server needs the
// device's token, so that one is fetched and opened in the Mac's player (openWebURL, ServerVideo).
import SwiftUI
import WebKit

/// The tile: ▶ and the video's name.
struct MarkdownVideo: View {
    let url: String
    let name: String

    var body: some View {
        Button(action: play) {
            HStack(spacing: 8) {
                Image(systemName: "play.circle.fill").font(Theme.title3).foregroundStyle(Theme.accent)
                Text(name).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: BriareusRadius.lg).fill(Theme.raise))
            .overlay(RoundedRectangle(cornerRadius: BriareusRadius.lg).strokeBorder(Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).handCursor()
        .help(url)
        .accessibilityLabel("Play \(name)")
    }

    private func play() {
        if ServerVideo.isHere(url) { openWebURL(url); return }
        MediaWindows.shared.open(url: url, title: name) { VideoViewer(url: url, close: $0) }
    }
}

/// The window's page: the video, fitted, under Open in Browser.
private struct VideoViewer: View {
    let url: String
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(URL(string: url)?.host ?? "").font(Theme.footnote).foregroundStyle(Theme.muted).lineLimit(1)
                Spacer()
                GlyphButton(glyph: "safari", title: "Open in Browser") { openWebURL(url) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().overlay(Theme.line)
            VideoPage(url: url)
        }
        .background(Theme.canvas)
        .background { Button("Close", action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }
}

/// WebKit's own player over Core's page, with nothing kept on disk and no script of the page's.
private struct VideoPage: NSViewRepresentable {
    let url: String

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.loadHTMLString(Markdown.videoPage(url: url), baseURL: nil)
        return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {}
    /// Closing the window ends the sound with it.
    static func dismantleNSView(_ view: WKWebView, coordinator: ()) { view.loadHTMLString("", baseURL: nil) }
}

/// A recording kept on this server.
@MainActor
enum ServerVideo {
    /// Whether an address is a recording this server keeps, which only the device's token can read.
    static func isHere(_ url: String) -> Bool {
        Store.shared.client.map { url.hasPrefix($0.address.baseURL + "videos/") } ?? false
    }
    /// Downloads the video into the caches, then opens it with the default player; a folder of them opens in the browser.
    static func open(_ url: String, client: APIClient) async {
        let name = URL(string: url)?.lastPathComponent ?? "video.webm"
        guard name.contains(".") else { if let u = URL(string: url) { NSWorkspace.shared.open(u) }; return }
        do {
            guard let data = try await client.serverFile(url, under: "videos/") else { return }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("briareus-videos", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent(String(abs(url.hashValue)) + "-" + name)
            try data.write(to: file)
            NSWorkspace.shared.open(file)
        } catch {
            Dialogs.alert("The video could not be opened", errorText(error))
        }
    }
}
