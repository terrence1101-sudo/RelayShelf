import AppKit
import RelayCore
@preconcurrency import UserNotifications

enum AlertAccess: String {
    case unknown = "尚未请求"
    case granted = "系统通知已启用"
    case quiet = "系统仅静默投递"
    case blocked = "系统通知未获允许"
    case local = "仅应用内提醒"
}

@MainActor protocol GitHubAlerting: AnyObject {
    var onOpen: ((String) -> Void)? {get set}
    func prepare(request:Bool) async -> AlertAccess
    func count(_ unread:Int)
    func deliver(title:String, body:String, target:String, identifier:String) async -> Bool
}

/// The app requests local macOS notifications only for an explicitly enabled connection.
@MainActor final class GitHubAlerts: NSObject, GitHubAlerting, UNUserNotificationCenterDelegate {
    var onOpen: ((String) -> Void)?
    private var access:AlertAccess = .unknown
    private var bundled:Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier == "io.github.relayshelf.mac"
    }
    func prepare(request:Bool) async -> AlertAccess {
        guard bundled else {access = .local;return .local}
        let center=UNUserNotificationCenter.current()
        center.delegate=self
        var status=await center.notificationSettings()
        if request && status.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options:[.alert,.sound,.badge])
            status=await center.notificationSettings()
        }
        switch status.authorizationStatus {
        case .authorized: access = status.alertSetting == .enabled ? .granted : .quiet
        case .provisional: access = .quiet
        case .denied: access = .blocked
        case .notDetermined: access = .unknown
        default: access = .local
        }
        return access
    }
    func count(_ unread:Int) {
        if bundled { NSApp.dockTile.badgeLabel = unread > 0 ? String(unread) : nil }
    }
    func deliver(title:String, body:String, target:String, identifier:String) async -> Bool {
        guard bundled else {return false}
        if access != .granted && access != .quiet { _ = await prepare(request:false) }
        guard access == .granted || access == .quiet else {
            if !NSApp.isActive {NSApp.requestUserAttention(.informationalRequest)}
            return false
        }
        let content=UNMutableNotificationContent()
        content.title=title
        content.body=body
        content.sound = .default
        content.threadIdentifier="GitHub"
        content.userInfo=["relayThread":target]
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"relay."+identifier,content:content,trigger:nil))
            return true
        } catch {
            if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
            return false
        }
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter, willPresent notification:UNNotification)
        async -> UNNotificationPresentationOptions { [.banner,.list,.sound] }

    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter, didReceive response:UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let id=response.notification.request.content.userInfo["relayThread"] as? String else {return}
        await reveal(id)
    }
    private func reveal(_ id:String) {
        NSApp.activate()
        NSApp.windows.first(where:{$0.canBecomeMain})?.makeKeyAndOrderFront(nil)
        onOpen?(id)
    }
}
