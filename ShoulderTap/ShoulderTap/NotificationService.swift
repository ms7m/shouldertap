import Foundation
import UserNotifications

final class NotificationService {
    static let shared = NotificationService()
    private init() {}

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func sendMicBusyNotification(micName: String) {
        let content = UNMutableNotificationContent()
        content.title = "Shouldertap Paused"
        content.body = "\(micName) is in use by another app. Wake word detection paused."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "micBusy", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
