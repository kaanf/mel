import Foundation
import Synchronization
import UserNotifications

/// Banners only show while Mel isn't frontmost (the delegate doesn't opt in), which is what REQ 5.8 asks for.
public enum Notifier {
    public static func requestAuthorization() async {
        guard let center else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// `date` in the future schedules it (usage-limit reset); otherwise it shows now.
    public static func post(title: String, body: String, at date: Date? = nil) {
        guard let center else { return }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content(title, body), trigger: trigger(at: date)))
    }

    /// A build run waits on the user (OQ #40): Allow Once and Deny on the banner. `listen` gets the answer;
    /// a click on the banner itself only brings Mel forward, where the card has the other choices.
    public static func ask(title: String, body: String, spec: String, ask: String) {
        guard let center else { return }
        let content = content(title, body)
        content.categoryIdentifier = askCategory
        content.userInfo = ["spec": spec, "ask": ask]
        center.add(UNNotificationRequest(identifier: ask, content: content, trigger: nil))
    }

    /// Takes the banner of an ask answered in Mel off Notification Center.
    public static func withdraw(ask: String) {
        center?.removeDeliveredNotifications(withIdentifiers: [ask])
    }

    /// `answer(spec, ask, allowed)` for Allow Once or Deny on an ask's banner.
    public static func listen(_ answer: @escaping @Sendable (String, String, Bool) -> Void) {
        guard let center else { return }
        center.setNotificationCategories([UNNotificationCategory(identifier: askCategory, actions: [
            UNNotificationAction(identifier: allowAction, title: "Allow Once"),
            UNNotificationAction(identifier: denyAction, title: "Deny", options: .destructive),
        ], intentIdentifiers: [])])
        Delegate.shared.answer.withLock { $0 = answer }
        center.delegate = Delegate.shared
    }

    private static let askCategory = "permission", allowAction = "allow", denyAction = "deny"

    private static func content(_ title: String, _ body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // Mel/Sounds/Mel.caf in the app bundle; without it (tests) the notification is silent.
        content.sound = UNNotificationSound(named: UNNotificationSoundName("Mel.caf"))
        return content
    }

    /// Wall-clock trigger, so a Mac that sleeps through the reset still fires on wake.
    static func trigger(at date: Date?) -> UNCalendarNotificationTrigger? {
        guard let date, date > .now else { return nil }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    }

    /// `current()` raises outside an app bundle (swift test, command-line tools).
    private static var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
    }

    private final class Delegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
        static let shared = Delegate()
        let answer = Mutex<(@Sendable (String, String, Bool) -> Void)?>(nil)

        func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
            let info = response.notification.request.content.userInfo
            guard [allowAction, denyAction].contains(response.actionIdentifier),
                  let spec = info["spec"] as? String, let ask = info["ask"] as? String else { return }
            answer.withLock { $0 }?(spec, ask, response.actionIdentifier == allowAction)
        }
    }
}
