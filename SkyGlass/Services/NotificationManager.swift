import UserNotifications

/// Local notifications for tracked flights (emergency squawk, landing, take-off).
/// Delivered while the app is running/foreground or briefly in background (no push server needed).
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationManager()
    private let center = UNUserNotificationCenter.current()
    private var recent: [String: Date] = [:]
    private let lock = NSLock()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorizationIfNeeded() async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            Log.notifications.error("auth failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func notify(event: FlightEvent, aircraft: Aircraft) {
        let key = "\(aircraft.hex)-\(event)"
        lock.lock()
        if let last = recent[key], Date().timeIntervalSince(last) < 600 { lock.unlock(); return }
        recent[key] = Date()
        lock.unlock()

        let content = UNMutableNotificationContent()
        switch event {
        case .emergency(let alert):
            content.title = "⚠️ \(aircraft.displayCallsign) squawking \(aircraft.squawk ?? "emergency")"
            content.body = alert.title
            content.interruptionLevel = .timeSensitive
        case .landed:
            content.title = "🛬 \(aircraft.displayCallsign) has landed"
            content.body = "Your tracked flight is on the ground."
        case .tookOff:
            content.title = "🛫 \(aircraft.displayCallsign) is airborne"
            content.body = "Your tracked flight just departed."
        }
        content.sound = .default
        content.userInfo = ["hex": aircraft.hex]
        let req = UNNotificationRequest(identifier: key, content: content, trigger: nil)
        center.add(req) { error in
            if let error { Log.notifications.error("add failed: \(error.localizedDescription, privacy: .public)") }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
