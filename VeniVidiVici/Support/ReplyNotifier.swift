import AppKit
import UserNotifications

/// Tells the owner, through macOS notifications, that an agent answered while the app was not in front.
@MainActor
final class ReplyNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called when a notification is clicked, with the agent and the conversation it is about.
    var open: ((UUID, UUID) -> Void)?

    func start() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Asks macOS for permission. False when the owner said no.
    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func post(agentID: UUID, conversationID: UUID, title: String, reply: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = Self.preview(of: reply)
        content.userInfo = ["agent": agentID.uuidString, "conversation": conversationID.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// The start of a reply on one line, short enough for a notification.
    nonisolated static func preview(of reply: String, limit: Int = 180) -> String {
        let line = reply.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > limit ? String(line.prefix(limit - 1)) + "…" : line
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let agent = (info["agent"] as? String).flatMap(UUID.init)
        let conversation = (info["conversation"] as? String).flatMap(UUID.init)
        await MainActor.run {
            if let agent, let conversation { self.open?(agent, conversation) }
        }
    }
}
