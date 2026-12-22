import Foundation
import Observation
import UserNotifications

/// Programme les rappels d'échéance (licences, currency) comme notifications locales.
/// Tout reste sur l'appareil : aucun serveur de notification.
@Observable @MainActor
final class ExpiryNotifier {
    private let enabledKey = "expiryNotifications.enabled"
    private let prefixes = ["license-", "currency-"]

    private(set) var isEnabled: Bool
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var scheduledCount = 0
    private(set) var message: String?

    init() {
        isEnabled = UserDefaults.standard.bool(forKey: enabledKey)
    }

    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    func refreshStatus() async {
        authorization = await center.notificationSettings().authorizationStatus
        scheduledCount = await ownPending().count
    }

    func enable() async {
        message = nil
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            await refreshStatus()
            if granted {
                isEnabled = true
                UserDefaults.standard.set(true, forKey: enabledKey)
            } else {
                message = String(localized: "Les notifications sont refusées : autorisez-les dans Réglages › Notifications.")
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func disable() async {
        isEnabled = false
        UserDefaults.standard.set(false, forKey: enabledKey)
        center.removePendingNotificationRequests(withIdentifiers: await ownPending().map(\.identifier))
        await refreshStatus()
    }

    /// Retire les rappels programmés sans changer le réglage (déconnexion)
    func clearScheduled() async {
        center.removePendingNotificationRequests(withIdentifiers: await ownPending().map(\.identifier))
        scheduledCount = 0
    }

    private func ownPending() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests().filter { r in prefixes.contains { r.identifier.hasPrefix($0) } }
    }

    /// Remplace les rappels en attente par ceux du plan (les nôtres seulement : on ne touche pas aux autres)
    func sync(_ planned: [PlannedNotification]) async {
        guard isEnabled else { return }
        await refreshStatus()
        guard authorization == .authorized || authorization == .provisional || authorization.isEphemeral
                || authorization == .notDetermined else { return }
        center.removePendingNotificationRequests(withIdentifiers: await ownPending().map(\.identifier))
        for p in planned {
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = p.body
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: trigger))
        }
        scheduledCount = await ownPending().count
    }
}

private extension UNAuthorizationStatus {
    var isEphemeral: Bool {
        #if os(iOS)
        self == .ephemeral
        #else
        false
        #endif
    }
}
