import AppKit
import UserNotifications

/// Tells you when a friend starts or stops studying.
@MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: (() -> Void)?
    /// Asking for the center outside an app bundle crashes.
    private let center = Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil

    override init() {
        super.init()
        center?.delegate = self
    }

    /// Asks the first time. Later it only reports what was chosen.
    func allow() async -> Bool {
        (try? await center?.requestAuthorization(options: [.alert])) ?? false
    }

    /// One per friend, so a newer note replaces the older one. Silent, as you may be studying too.
    func post(_ title: String, _ body: String, about id: UUID) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        center?.add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        Task { @MainActor in self.onOpen?() }
        done()
    }
}
