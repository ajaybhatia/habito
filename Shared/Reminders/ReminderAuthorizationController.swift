import Foundation

/// Tracks notification authorization and requests permission only when the app
/// has not been granted or denied it yet.
@MainActor
final class ReminderAuthorizationController {
    private let notificationCenter: any NotificationCenterProtocol
    private let scheduler: ReminderScheduler

    private(set) var status: NotificationAuthorizationStatus = .notDetermined

    init(notificationCenter: any NotificationCenterProtocol, scheduler: ReminderScheduler) {
        self.notificationCenter = notificationCenter
        self.scheduler = scheduler
    }

    func refreshStatus() async {
        status = await notificationCenter.authorizationStatus()
    }

    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        await refreshStatus()
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            let granted = await scheduler.requestAuthorization()
            await refreshStatus()
            return granted
        }
    }
}
