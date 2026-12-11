import AppKit
import Foundation
import ServiceManagement
import UserNotifications

/// Local notifications for low space and scan reminders. They only inform and open the app.
public enum Notifier {
    /// Asks once; macOS remembers the answer. Returns whether notifications are allowed.
    /// Banners only: notifications are silent, so no sound permission is asked for.
    public static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
    }

    public static func isAuthorized() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    /// Replaces any earlier notification with the same identifier.
    public static func post(id: String, title: String, body: String) async {
        guard await isAuthorized() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = nil
        content.userInfo = ["kind": id]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    @MainActor
    public static func openSettings() {
        Finder.openSettings("x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    }
}

/// Opt-in launch at login through SMAppService. No helper, no daemon.
public enum LoginItem {
    public enum State: Sendable, Equatable { case off, on, needsApproval, unavailable }

    public static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        case .notRegistered: .off
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    public static func set(_ enabled: Bool) throws {
        if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    public static func openSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Whether this launch came from the login items list (an Apple event macOS sends with it).
    @MainActor
    public static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
