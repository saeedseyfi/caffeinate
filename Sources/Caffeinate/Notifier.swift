import Foundation
import UserNotifications

/// "Ends in 2 minutes" with +15m / +1h buttons, and a quiet "can sleep again" at the end.
enum Notifier {
    static let category = "ending"
    static let ids = ["ending", "ended"]

    /// UNUserNotificationCenter crashes outside an app bundle (e.g. `swift run`).
    static var available: Bool { Bundle.main.bundleIdentifier != nil }

    static func setUp(delegate: UNUserNotificationCenterDelegate) {
        guard available else { return }
        let c = UNUserNotificationCenter.current()
        c.delegate = delegate
        c.setNotificationCategories([UNNotificationCategory(
            identifier: category,
            actions: [
                UNNotificationAction(identifier: "add15", title: "+15 min"),
                UNNotificationAction(identifier: "add60", title: "+1 hour"),
            ],
            intentIdentifiers: [])])
    }

    static func schedule(end: Date?) {
        guard available else { return }
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ids)
        c.removeDeliveredNotifications(withIdentifiers: ids)
        guard let end else { return }

        c.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let time = end.formatted(date: .omitted, time: .shortened)
            let warnAt = end.timeIntervalSinceNow - 120
            if warnAt > 1 {
                let n = UNMutableNotificationContent()
                n.title = "Caffeinate ends in 2 minutes"
                n.body = "Your Mac can sleep after \(time)."
                n.sound = .default
                n.categoryIdentifier = category
                c.add(UNNotificationRequest(identifier: "ending", content: n,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: warnAt, repeats: false)))
            }
            let atEnd = end.timeIntervalSinceNow
            if atEnd > 1 {
                let n = UNMutableNotificationContent()
                n.title = "Your Mac can sleep again"
                n.body = "Caffeinate finished at \(time)."
                c.add(UNNotificationRequest(identifier: "ended", content: n,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: atEnd, repeats: false)))
            }
        }
    }
}
