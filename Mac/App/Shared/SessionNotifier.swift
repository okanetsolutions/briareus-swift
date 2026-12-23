// Notifications for the pinned conversations: one needs your answer, its turn finished or it failed. ProjectsModel says
// what changed (Core's SessionNotices decides); this shows it, and a click opens the conversation.
import AppKit
import Combine
import UserNotifications

@MainActor
final class SessionNotifier: NSObject {
    static let shared = SessionNotifier()
    private var asked = false
    private var signOut: AnyCancellable?

    /// Before the app finishes launching, so a click on a notification that opened it is told here.
    func start() { UNUserNotificationCenter.current().delegate = self }

    /// Once the saved server is back, which the projects model reads its saved copy for.
    func follow() {
        ProjectsModel.shared.onNotices = { [weak self] in self?.show($0) }
        // Another server's conversations are not this one's.
        signOut = Store.shared.$client.map { $0 != nil }.removeDuplicates().dropFirst().sink { connected in
            if !connected { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }
        }
    }

    /// Asks for permission the first time there is a pinned conversation to follow, not before.
    private func show(_ notices: [SessionNotice]) {
        let center = UNUserNotificationCenter.current()
        if !asked {
            asked = true
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        for notice in notices where !inFront(notice.session.id) {
            let content = UNMutableNotificationContent()
            content.title = notice.session.displayTitle
            content.subtitle = notice.session.repo ?? ""
            content.body = notice.status
            content.sound = .default
            // The conversation's id: its next notification takes this one's place.
            center.add(UNNotificationRequest(identifier: notice.session.id, content: content, trigger: nil))
        }
    }

    /// The conversation on show in the window being used says it itself.
    private func inFront(_ id: String) -> Bool {
        NSApp.isActive && Navigator.shared.top == .conversation(id: id, session: nil)
    }

    private func open(_ id: String) {
        NSApp.activate(ignoringOtherApps: true)
        DetachedWindows.shared.bringMainForward()
        let screen = Screen.conversation(id: id, session: ProjectsModel.shared.notices.session(id)?.raw)
        Navigator.main.show(screen)
        // A settings form with unsaved changes may have kept its place, and its sidebar with it.
        if Navigator.main.root == screen { Navigator.main.sidebarMode = .projects }
    }
}

extension SessionNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Task { @MainActor in SessionNotifier.shared.open(id) }
        }
        completionHandler()
    }
}
