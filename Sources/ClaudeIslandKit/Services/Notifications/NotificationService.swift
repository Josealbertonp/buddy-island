import Foundation
import ServiceManagement
import UserNotifications

/// Native macOS notifications (Notification Center). Only works when running as an .app bundle.
@MainActor
final class NotificationService {
    private var authorized = false
    private var lastByKind: [AlertKind: Date] = [:]

    private var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    func requestAuthorization() {
        guard available else { return }
        // Async API: a completion-handler closure here would be inferred @MainActor but called on a
        // background queue, which traps under Swift 6 runtime isolation checks.
        Task {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            self.authorized = granted
        }
    }

    func post(_ alert: IslandAlert) {
        guard available, authorized else { return }
        // Extra guard against repetition: same kind at most once every 2 minutes.
        if let last = lastByKind[alert.kind], Date().timeIntervalSince(last) < 120 { return }
        lastByKind[alert.kind] = Date()
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.message
        content.threadIdentifier = alert.accountId.uuidString
        if alert.kind.priority >= 70 { content.sound = .default }
        let req = UNNotificationRequest(identifier: alert.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

/// Launch at login through `SMAppService` (macOS 13+).
enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return "Não foi possível alterar a inicialização automática: \(error.localizedDescription). Mova o app para /Applications e tente de novo."
        }
    }
}
