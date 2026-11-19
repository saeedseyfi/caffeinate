import AppKit
import CaffeinateCore
import SwiftUI
import UserNotifications

/// Plain AppKit entry point. No SwiftUI `App`, so there are no scenes and no stray windows
/// (a SwiftUI Settings scene shows up as an empty "Caffeinate Settings" window).
@main
enum CaffeinateMain {
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var status: StatusController?

    func applicationDidFinishLaunching(_ n: Notification) {
        Notifier.setUp(delegate: self)
        MainActor.assumeIsolated {
            Snapshot.runIfRequested()
            status = StatusController(model: Model.shared)
            if let status { SelfTest.runIfRequested(status) }
        }
    }

    /// Opening the app again (Finder, Spotlight, `open`) should never open a window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { false }

    /// Quitting on purpose ends the session. (A crash or forced update restores it on next launch.)
    func applicationWillTerminate(_ n: Notification) {
        MainActor.assumeIsolated { Model.shared.stop() }
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let id = r.actionIdentifier
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if id == "add15" { Model.shared.extend(minutes: 15) }
                if id == "add60" { Model.shared.extend(minutes: 60) }
            }
            done()
        }
    }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
}
