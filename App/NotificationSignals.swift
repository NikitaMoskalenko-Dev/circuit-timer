import Foundation
import UserNotifications

/// Lock-screen signals through pre-scheduled local notifications.
///
/// Device runs 2a/2b showed iOS refuses to *start* in-app playback from the background for a session
/// that mixes with the user's music ('!pla'). Notifications are played by the system, so they sound
/// while the app is in the background. One notification per stage boundary: its sound already contains
/// the 3-2-1 countdown and the transition tone, and starts 3 s before the boundary.
/// In the foreground notifications are suppressed and the app plays its own signals.
@MainActor final class NotificationSignals: NSObject, UNUserNotificationCenterDelegate {
    struct Cue {
        var fireIn: Double
        var sound: String
        var body: String
        var boundary: Date
    }

    var onLog: ((String, String) -> Void)?
    private let center = UNUserNotificationCenter.current()
    private var scheduled: [String] = []
    private var generation = 0

    override init() {
        super.init()
        center.delegate = self
    }

    func authorize() async -> String {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            let settings = await center.notificationSettings()
            return "granted=\(granted); sound=\(settings.soundSetting.rawValue); timeSensitive=\(settings.timeSensitiveSetting.rawValue); lockScreen=\(settings.lockScreenSetting.rawValue)"
        } catch {
            return "error=\(error.localizedDescription)"
        }
    }

    /// Replaces every pending cue. iOS keeps at most 64 pending notifications per app.
    func schedule(_ cues: [Cue], thread: String) {
        cancel()
        generation += 1
        var ids: [String] = []
        for (n, cue) in cues.prefix(60).enumerated() where cue.fireIn > 0.3 {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Circuit Timer")
            content.body = cue.body
            content.sound = UNNotificationSound(named: UNNotificationSoundName(cue.sound + ".wav"))
            content.interruptionLevel = .active // .timeSensitive needs a paid team (breaks through Focus)
            content.threadIdentifier = thread
            content.relevanceScore = 0
            content.userInfo = ["boundary": cue.boundary.timeIntervalSince1970, "leadSeconds": cue.sound.hasPrefix("cue_") ? 3.0 : 0.0]
            let id = "cue-\(generation)-\(n)"
            ids.append(id)
            let request = UNNotificationRequest(identifier: id, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: cue.fireIn, repeats: false))
            center.add(request) { [weak self] error in
                guard let error else { return }
                let message = error.localizedDescription
                Task { @MainActor in self?.onLog?("notification_error", message) }
            }
        }
        scheduled = ids
        onLog?("notifications_scheduled", "count=\(ids.count); first=\(cues.first.map { String(format: "%.1f s", $0.fireIn) } ?? "-")")
    }

    /// Removes every pending cue, including ones left by a previous process (the app schedules nothing else).
    func cancel() {
        center.removeAllPendingNotificationRequests()
        scheduled = []
    }

    /// On return to the foreground: how late were the delivered cues? Then clear them from Notification Center.
    func auditDelivered() async {
        let delivered = await center.deliveredNotifications().filter { $0.request.identifier.hasPrefix("cue-") }
        guard !delivered.isEmpty else { return }
        let lateness = delivered.compactMap { n -> Double? in
            guard let boundary = n.request.content.userInfo["boundary"] as? Double,
                  let lead = n.request.content.userInfo["leadSeconds"] as? Double else { return nil }
            return n.date.timeIntervalSince1970 - (boundary - lead)
        }
        let maxLate = lateness.map(abs).max() ?? 0
        let average = lateness.isEmpty ? 0 : lateness.reduce(0, +) / Double(lateness.count)
        onLog?("notifications_delivered", String(format: "count=%d; avgLateness=%.2f s; maxAbsLateness=%.2f s", delivered.count, average, maxLate))
        center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [] // Foreground: the app plays its own signals.
    }
}
