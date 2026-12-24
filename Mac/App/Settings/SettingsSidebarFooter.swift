// Settings sign-out controls, kept apart from the resource lists.
import SwiftUI

struct SettingsSidebarFooter: View {
    /// The foot, as the Windows client's settings page has it: `Settings` and `⎋ Sign out`, 12px muted, above a border.
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 10).padding(.top, 6)
            HStack(spacing: 8) {
                Text("Settings").font(Theme.caption).foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Button(action: SignOut.ask) { Text("⎋ Sign out").font(Theme.caption) }.buttonStyle(HoverInkStyle())
            }
            .frame(height: 18)
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12)
        }
        .background(Theme.sidebar)
    }
}
