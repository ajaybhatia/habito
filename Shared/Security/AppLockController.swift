import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class AppLockController {
    static let enableReason = "Authenticate to enable App Lock."
    static let disableReason = "Authenticate to disable App Lock."
    static let unlockReason = "Unlock Habito to access your habits and health data."

    private let settings: PrivacySettingsStore
    private let authClient: any BiometricAuthProtocol

    private(set) var isLockEnabled: Bool
    var isContentPrivacyEnabled: Bool {
        didSet {
            settings.isContentPrivacyEnabled = isContentPrivacyEnabled
        }
    }
    private(set) var isLocked: Bool
    private(set) var showAppSwitcherCover: Bool
    private(set) var biometryAvailable: Bool
    private(set) var unavailableReason: String?
    private(set) var lastAuthError: String?

    init(
        settings: PrivacySettingsStore,
        authClient: any BiometricAuthProtocol
    ) {
        self.settings = settings
        self.authClient = authClient
        let lockEnabled = settings.isAppLockEnabled
        self.isLockEnabled = lockEnabled
        self.isContentPrivacyEnabled = settings.isContentPrivacyEnabled
        self.isLocked = lockEnabled
        self.showAppSwitcherCover = false
        self.biometryAvailable = false
        self.unavailableReason = nil
        self.lastAuthError = nil
        refreshAvailability()
    }

    #if canImport(LocalAuthentication)
    convenience init(settings: PrivacySettingsStore) {
        self.init(settings: settings, authClient: LocalAuthenticationClient())
    }
    #endif

    func refreshAvailability() {
        switch authClient.availability() {
        case .available:
            biometryAvailable = true
            unavailableReason = nil
        case .unavailable(let reason):
            biometryAvailable = false
            unavailableReason = reason
        }
    }

    func setAppLockEnabled(_ enabled: Bool) async -> Bool {
        if enabled {
            return await enableAppLock()
        }
        return await disableAppLock()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            showAppSwitcherCover = false
        case .inactive:
            showAppSwitcherCover = isLockEnabled
        case .background:
            showAppSwitcherCover = isLockEnabled
            isLocked = isLockEnabled
        @unknown default:
            showAppSwitcherCover = isLockEnabled
        }
    }

    func unlock() async -> Bool {
        guard isLocked else {
            showAppSwitcherCover = false
            lastAuthError = nil
            return true
        }

        switch await authClient.authenticate(reason: Self.unlockReason) {
        case .authenticated:
            isLocked = false
            showAppSwitcherCover = false
            lastAuthError = nil
            return true
        case .cancelled:
            isLocked = true
            lastAuthError = "Unlock cancelled. Tap Try Again or use your device passcode."
            return false
        case .failed:
            isLocked = true
            lastAuthError = "Could not verify your identity. Tap Try Again or use your device passcode."
            return false
        case .unavailable(let reason):
            isLocked = true
            biometryAvailable = false
            unavailableReason = reason
            lastAuthError = reason
            return false
        }
    }

    private func enableAppLock() async -> Bool {
        if isLockEnabled {
            return true
        }

        refreshAvailability()
        guard biometryAvailable else {
            lastAuthError = unavailableReason
            return false
        }

        switch await authClient.authenticate(reason: Self.enableReason) {
        case .authenticated:
            settings.isAppLockEnabled = true
            isLockEnabled = true
            lastAuthError = nil
            return true
        case .cancelled:
            lastAuthError = "Authentication was cancelled. App Lock remains off."
            return false
        case .failed:
            lastAuthError = "Authentication failed. Please try again with Face ID, Touch ID, or your device passcode."
            return false
        case .unavailable(let reason):
            biometryAvailable = false
            unavailableReason = reason
            lastAuthError = reason
            return false
        }
    }

    private func disableAppLock() async -> Bool {
        if !isLockEnabled {
            return true
        }

        switch await authClient.authenticate(reason: Self.disableReason) {
        case .authenticated:
            settings.isAppLockEnabled = false
            isLockEnabled = false
            isLocked = false
            showAppSwitcherCover = false
            lastAuthError = nil
            return true
        case .cancelled:
            lastAuthError = "Authentication was cancelled. App Lock remains on."
            return false
        case .failed:
            lastAuthError = "Authentication failed. App Lock remains on."
            return false
        case .unavailable(let reason):
            biometryAvailable = false
            unavailableReason = reason
            lastAuthError = reason
            return false
        }
    }
}
