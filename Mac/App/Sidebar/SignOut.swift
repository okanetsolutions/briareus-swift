// Signing out of the server, from the sidebar's foot and from Settings: this Mac forgets the server at once, then the token
// is revoked there when the server lets a device do so.
import Foundation

@MainActor
enum SignOut {
    static func ask() {
        let store = Store.shared
        let revokes = store.supports("revoke_token")
        guard Dialogs.confirm("Sign out of this server?",
                              revokes ? "The device token is revoked, and it and the saved conversations are removed from this computer."
                                  : "The device token and the saved conversations are removed from this computer. The token itself keeps working until it is revoked on the server.",
                              continueLabel: "Sign out", destructive: true) else { return }
        let client = store.client
        store.forget()
        guard revokes, let client else { return }
        Task {
            do { _ = try await client.call("revoke_token") }
            catch let e as APIError where e.unauthorized {}
            catch {
                // Said on the pairing screen, unless another server was paired meanwhile.
                guard store.client == nil, !store.connecting else { return }
                store.connectionError = "Signed out on this computer, but the token could not be revoked: \(errorText(error)) Revoke it on the server with npm run create-token -- --revoke."
            }
        }
    }
}
