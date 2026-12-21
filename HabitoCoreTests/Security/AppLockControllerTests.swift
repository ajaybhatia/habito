import Foundation
import SwiftUI
import Testing

private final class MockBiometricAuthClient: BiometricAuthProtocol, @unchecked Sendable {
    private let lock = NSLock()
    var availabilityResult: BiometricAvailability
    var authResult: BiometricAuthResult
    private(set) var lastReason: String?
    private(set) var authenticateCallCount = 0

    init(
        availability: BiometricAvailability = .available,
        authResult: BiometricAuthResult = .authenticated
    ) {
        self.availabilityResult = availability
        self.authResult = authResult
    }

    func availability() -> BiometricAvailability {
        lock.withLock { availabilityResult }
    }

    func authenticate(reason: String) async -> BiometricAuthResult {
        lock.withLock {
            authenticateCallCount += 1
            lastReason = reason
            return authResult
        }
    }
}

private final class SuspendingBiometricAuthClient: BiometricAuthProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<BiometricAuthResult, Never>?
    private var startedContinuation: CheckedContinuation<Void, Never>?
    private(set) var authenticateCallCount = 0

    func availability() -> BiometricAvailability {
        .available
    }

    func waitUntilStarted() async {
        await withCheckedContinuation { cont in
            let alreadyStarted = lock.withLock {
                if authenticateCallCount > 0 {
                    return true
                }
                startedContinuation = cont
                return false
            }
            if alreadyStarted {
                cont.resume()
            }
        }
    }

    func authenticate(reason: String) async -> BiometricAuthResult {
        await withCheckedContinuation { cont in
            let startedCont: CheckedContinuation<Void, Never>? = lock.withLock {
                authenticateCallCount += 1
                continuation = cont
                let s = startedContinuation
                startedContinuation = nil
                return s
            }
            startedCont?.resume()
        }
    }

    func resume(with result: BiometricAuthResult) {
        let cont: CheckedContinuation<BiometricAuthResult, Never>? = lock.withLock {
            let c = continuation
            continuation = nil
            return c
        }
        cont?.resume(returning: result)
    }
}

private func makeIsolatedDefaults() throws -> (UserDefaults, String) {
    let suiteName = "com.ajaybhatia.habito.tests.security.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    return (defaults, suiteName)
}

@MainActor
struct AppLockControllerTests {
    @Test func coldLaunchIsLockedWhenEnabledAndUnlockedWhenDisabled() throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        let disabledController = AppLockController(settings: settings, authClient: MockBiometricAuthClient())
        #expect(!disabledController.isLockEnabled)
        #expect(!disabledController.isLocked)
        #expect(!disabledController.showAppSwitcherCover)

        settings.isAppLockEnabled = true
        let enabledController = AppLockController(settings: settings, authClient: MockBiometricAuthClient())
        #expect(enabledController.isLockEnabled)
        #expect(enabledController.isLocked)
        #expect(!enabledController.showAppSwitcherCover)
    }

    @Test func enablingAppLockRequiresSuccessfulAuthentication() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        let client = MockBiometricAuthClient(availability: .available, authResult: .cancelled)
        let controller = AppLockController(settings: settings, authClient: client)

        let cancelledResult = await controller.setAppLockEnabled(true)
        #expect(!cancelledResult)
        #expect(!controller.isLockEnabled)
        #expect(!settings.isAppLockEnabled)
        #expect(controller.lastAuthError != nil)

        client.authResult = .authenticated
        let successResult = await controller.setAppLockEnabled(true)
        #expect(successResult)
        #expect(controller.isLockEnabled)
        #expect(settings.isAppLockEnabled)
        #expect(controller.lastAuthError == nil)
        #expect(client.lastReason == AppLockController.enableReason)
    }

    @Test func unavailableDeviceBlocksEnablingWithExplanation() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let reason = "Set a device passcode in Settings to enable App Lock."
        let settings = PrivacySettingsStore(defaults: defaults)
        let client = MockBiometricAuthClient(availability: .unavailable(reason: reason))
        let controller = AppLockController(settings: settings, authClient: client)

        #expect(!controller.biometryAvailable)
        #expect(controller.unavailableReason == reason)

        let enabled = await controller.setAppLockEnabled(true)
        #expect(!enabled)
        #expect(!controller.isLockEnabled)
        #expect(!settings.isAppLockEnabled)
        #expect(controller.lastAuthError == reason)
        #expect(client.authenticateCallCount == 0)
    }

    @Test func disablingAppLockRequiresAuthenticationAndKeepsEnabledOnFailure() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        settings.isAppLockEnabled = true
        let client = MockBiometricAuthClient(availability: .available, authResult: .cancelled)
        let controller = AppLockController(settings: settings, authClient: client)

        let cancelled = await controller.setAppLockEnabled(false)
        #expect(!cancelled)
        #expect(controller.isLockEnabled)
        #expect(settings.isAppLockEnabled)
        #expect(controller.lastAuthError != nil)

        client.authResult = .failed
        let failed = await controller.setAppLockEnabled(false)
        #expect(!failed)
        #expect(controller.isLockEnabled)
        #expect(settings.isAppLockEnabled)

        client.authResult = .authenticated
        let disabled = await controller.setAppLockEnabled(false)
        #expect(disabled)
        #expect(!controller.isLockEnabled)
        #expect(!controller.isLocked)
        #expect(!controller.showAppSwitcherCover)
        #expect(!settings.isAppLockEnabled)
        #expect(controller.lastAuthError == nil)
    }

    @Test func scenePhaseLocksOnBackgroundAndShowsCoverWhenInactive() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        settings.isAppLockEnabled = true
        let client = MockBiometricAuthClient(availability: .available, authResult: .authenticated)
        let controller = AppLockController(settings: settings, authClient: client)

        let unlocked = await controller.unlock()
        #expect(unlocked)
        #expect(!controller.isLocked)
        #expect(!controller.showAppSwitcherCover)

        controller.handleScenePhase(.inactive)
        #expect(controller.showAppSwitcherCover)
        #expect(!controller.isLocked)

        controller.handleScenePhase(.active)
        #expect(!controller.showAppSwitcherCover)
        #expect(!controller.isLocked)

        controller.handleScenePhase(.background)
        #expect(controller.showAppSwitcherCover)
        #expect(controller.isLocked)

        controller.handleScenePhase(.active)
        #expect(!controller.showAppSwitcherCover)
        #expect(controller.isLocked)

        let unlockedAgain = await controller.unlock()
        #expect(unlockedAgain)
        #expect(!controller.isLocked)
        #expect(!controller.showAppSwitcherCover)
    }

    @Test func scenePhaseDoesNotLockOrShowCoverWhenDisabled() throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        let controller = AppLockController(settings: settings, authClient: MockBiometricAuthClient())

        controller.handleScenePhase(.inactive)
        #expect(!controller.showAppSwitcherCover)
        #expect(!controller.isLocked)

        controller.handleScenePhase(.background)
        #expect(!controller.showAppSwitcherCover)
        #expect(!controller.isLocked)
    }

    @Test func failedOrCancelledUnlockKeepsContentLockedWithRetryMessage() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        settings.isAppLockEnabled = true
        let client = MockBiometricAuthClient(availability: .available, authResult: .cancelled)
        let controller = AppLockController(settings: settings, authClient: client)

        let cancelled = await controller.unlock()
        #expect(!cancelled)
        #expect(controller.isLocked)
        let cancelMessage = try #require(controller.lastAuthError)
        #expect(cancelMessage.localizedCaseInsensitiveContains("passcode"))

        client.authResult = .failed
        let failed = await controller.unlock()
        #expect(!failed)
        #expect(controller.isLocked)
        let failMessage = try #require(controller.lastAuthError)
        #expect(failMessage.localizedCaseInsensitiveContains("try again"))
    }

    @Test func contentPrivacySettingsPersistLocallyAndRedactorReturnsGenericText() throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        #expect(!settings.isContentPrivacyEnabled)
        #expect(!settings.isAppLockEnabled)

        let controller = AppLockController(settings: settings, authClient: MockBiometricAuthClient())
        controller.isContentPrivacyEnabled = true

        let reloaded = PrivacySettingsStore(defaults: defaults)
        #expect(reloaded.isContentPrivacyEnabled)
        #expect(defaults.bool(forKey: PrivacySettingsStore.contentPrivacyEnabledKey))

        #expect(ContentPrivacyRedactor.habitTitle("Quit Smoking", isRedacted: true) == "Habit")
        #expect(ContentPrivacyRedactor.habitTitle("Quit Smoking", isRedacted: false) == "Quit Smoking")
        #expect(ContentPrivacyRedactor.notificationTitle("Morning Walk", isRedacted: true) == "Habito")
        #expect(ContentPrivacyRedactor.notificationTitle("Morning Walk", isRedacted: false) == "Morning Walk")
        #expect(ContentPrivacyRedactor.notificationBody("Take 500mg Vitamin D", isRedacted: true) == "You have a reminder waiting.")
        #expect(ContentPrivacyRedactor.notificationBody("Take 500mg Vitamin D", isRedacted: false) == "Take 500mg Vitamin D")
        #expect(ContentPrivacyRedactor.remainingCountText(remaining: 3, isRedacted: true) == "3 remaining")
        #expect(ContentPrivacyRedactor.remainingCountText(remaining: 0, isRedacted: true) == "All done")
        #expect(ContentPrivacyRedactor.summaryText(completed: 2, total: 5, isRedacted: true) == "2 of 5 done")
    }

    @Test func backgroundingDuringSuspendedUnlockKeepsAppLocked() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        settings.isAppLockEnabled = true
        let client = SuspendingBiometricAuthClient()
        let controller = AppLockController(settings: settings, authClient: client)

        let unlockTask = Task { await controller.unlock() }
        await client.waitUntilStarted()

        controller.handleScenePhase(.background)
        #expect(controller.isLocked)
        #expect(controller.showAppSwitcherCover)

        client.resume(with: .authenticated)
        let unlocked = await unlockTask.value
        #expect(!unlocked)
        #expect(controller.isLocked)
        #expect(controller.showAppSwitcherCover)
    }

    @Test func backgroundingDuringSuspendedDisableKeepsLockEnabled() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        settings.isAppLockEnabled = true
        let client = SuspendingBiometricAuthClient()
        let controller = AppLockController(settings: settings, authClient: client)

        let disableTask = Task { await controller.setAppLockEnabled(false) }
        await client.waitUntilStarted()

        controller.handleScenePhase(.background)
        #expect(controller.isLocked)
        #expect(controller.showAppSwitcherCover)

        client.resume(with: .authenticated)
        let disabled = await disableTask.value
        #expect(!disabled)
        #expect(controller.isLockEnabled)
        #expect(settings.isAppLockEnabled)
        #expect(controller.isLocked)
        #expect(controller.showAppSwitcherCover)
    }

    @Test func overlappingUnlockAndSetAppLockCallsAuthenticateOnlyOnce() async throws {
        let (defaults, suiteName) = try makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = PrivacySettingsStore(defaults: defaults)
        settings.isAppLockEnabled = true
        let client = SuspendingBiometricAuthClient()
        let controller = AppLockController(settings: settings, authClient: client)

        let firstUnlock = Task { await controller.unlock() }
        await client.waitUntilStarted()

        let overlappingUnlock = await controller.unlock()
        let overlappingDisable = await controller.setAppLockEnabled(false)
        #expect(!overlappingUnlock)
        #expect(!overlappingDisable)
        #expect(client.authenticateCallCount == 1)

        client.resume(with: .authenticated)
        let firstResult = await firstUnlock.value
        #expect(firstResult)
        #expect(!controller.isLocked)
        #expect(controller.isLockEnabled)
        #expect(client.authenticateCallCount == 1)
    }
}
