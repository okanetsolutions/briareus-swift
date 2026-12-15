import SwiftUI
import UIKit

extension View {
    /// No Writing Tools ("Write with Siri") on the text fields and editors under this view.
    @ViewBuilder func noWritingTools() -> some View {
        if #available(iOS 18.0, *) { writingToolsBehavior(.disabled) } else { self }
    }
}

extension UITextView {
    /// No Writing Tools ("Write with Siri") on this text view, which SwiftUI's setting does not reach.
    func disableWritingTools() {
        if #available(iOS 18.0, *) { writingToolsBehavior = .none }
    }
}

enum Pasteboard {
    static func copy(_ text: String) { UIPasteboard.general.string = text }
}

/// Whether the car's screen is showing the app, which keeps polling going while the phone is locked in a pocket.
@MainActor
enum CarScreen {
    static var connected = false {
        didSet {
            if connected { WalkModel.shared.stop(reason: "Paseo detenido al conectar CarPlay.") }
            Store.shared.active = connected || UIApplication.shared.applicationState == .active
        }
    }
}

extension SearchFieldPlacement {
    /// A search field that stays in view rather than hiding until the list is pulled down.
    static var pinned: SearchFieldPlacement { .navigationBarDrawer(displayMode: .always) }
}

enum Platform {
    static var name: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
}
