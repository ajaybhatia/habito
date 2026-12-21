import Foundation
import Observation
import SwiftData

enum AuthSheetRoute: Identifiable, Equatable {
    case signIn
    case resetRequest
    case passwordReset
    case merge(MergePrompt)

    var id: String {
        switch self {
        case .signIn: "signIn"
        case .resetRequest: "resetRequest"
        case .passwordReset: "passwordReset"
        case .merge(let prompt): "merge.\(prompt.localCount).\(prompt.isDifferentAccount)"
        }
    }
}

enum MergeChoice: Sendable {
    case merge
    case discardLocal
    case cancel
}

struct MergePrompt: Equatable, Sendable {
    let localCount: Int
    let isDifferentAccount: Bool
}

enum SyncState: Equatable, Sendable {
    case signedOut
    case idle
    case syncing
    case offline
    case pausedUnauthorized
    case error(String)
}

@Observable
@MainActor
final class AccountSyncCoordinator {
    var session: StoredSession?
    var isCloudConfigured: Bool
    var syncState: SyncState
    var lastSyncedAt: Date?
    var pendingCount: Int
    var showSignedOutBanner: Bool
    var activeAuthSheet: AuthSheetRoute?
    var statusMessage: String?
    var errorMessage: String?
    var isBusy: Bool
    var lastBackupSummary: String?
    var backupErrorMessage: String?

    private let environment: AppEnvironment
    private let modelContainer: ModelContainer
    private let cursorStore: SyncCursorStore
    private let authService: AuthService
    private let deviceID: String

    private var pendingMergeSession: StoredSession?
    private var pendingMergeIsDifferentAccount: Bool = false
    private var syncEngine: SyncEngine?
    private var activeSyncEngineUserID: UUID?

    init(environment: AppEnvironment, modelContainer: ModelContainer) {
        self.environment = environment
        self.modelContainer = modelContainer

        let sessionStore = KeychainSessionStore()
        let defaults = AppGroup.userDefaults(for: environment.appGroupID)
        let cursorStore = SyncCursorStore(defaults: defaults)
        self.cursorStore = cursorStore
        self.deviceID = DeviceIdentifier.loadOrCreate(defaults: defaults)

        let authClient: (any AuthClientProtocol)?
        if environment.isCloudConfigured {
            #if canImport(Supabase)
            authClient = SupabaseAuthClient(environment: environment)
            #else
            authClient = nil
            #endif
        } else {
            authClient = nil
        }

        let authService = AuthService(
            environment: environment,
            client: authClient,
            sessionStore: sessionStore
        )
        self.authService = authService
        self.isCloudConfigured = authService.isConfigured

        let loadedSession = try? authService.loadStoredSession()
        self.session = loadedSession
        self.lastSyncedAt = cursorStore.lastSyncedAt
        self.pendingCount = 0
        self.syncState = loadedSession == nil ? .signedOut : .idle
        self.showSignedOutBanner = loadedSession == nil && authService.isConfigured
        self.activeAuthSheet = nil
        self.statusMessage = nil
        self.errorMessage = nil
        self.isBusy = false
        self.lastBackupSummary = nil
        self.backupErrorMessage = nil

        self.pendingCount = dirtyRecordCount()
    }

    func signIn(email: String, password: String) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

        do {
            let newSession = try await authService.signIn(email: email, password: password)
            handleAuthenticatedSession(newSession)
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription
        } catch {
            errorMessage = AuthError.unknown.errorDescription
        }
    }

    func signUp(email: String, password: String) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

        do {
            let result = try await authService.signUp(email: email, password: password)
            switch result {
            case .signedIn(let newSession):
                handleAuthenticatedSession(newSession)
            case .confirmationRequired(let confirmedEmail):
                statusMessage = "Check \(confirmedEmail) to confirm your account."
            }
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription
        } catch {
            errorMessage = AuthError.unknown.errorDescription
        }
    }

    func signOut() {
        session = nil
        pendingMergeSession = nil
        pendingMergeIsDifferentAccount = false
        syncEngine = nil
        activeSyncEngineUserID = nil
        syncState = .signedOut
        showSignedOutBanner = isCloudConfigured
        activeAuthSheet = nil
        errorMessage = nil
        statusMessage = nil

        let service = authService
        Task {
            await service.signOut()
        }
    }

    func requestPasswordReset(email: String) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

        do {
            try await authService.resetPassword(email: email)
            statusMessage = "If an account exists for that email, a reset link has been sent."
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription
        } catch {
            errorMessage = AuthError.unknown.errorDescription
        }
    }

    func updatePassword(newPassword: String) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

        do {
            try await authService.updatePassword(newPassword: newPassword)
            session = try? authService.loadStoredSession()
            statusMessage = "Password updated."
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription
        } catch {
            errorMessage = AuthError.unknown.errorDescription
        }
    }

    func deleteAccount(eraseLocalData: Bool) async {
        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

        do {
            try await authService.deleteAccount()
            if eraseLocalData {
                try HabitoStore.wipeAllUserData(in: modelContainer.mainContext, cursorStore: cursorStore)
            } else {
                cursorStore.reset()
            }
            session = nil
            pendingMergeSession = nil
            pendingMergeIsDifferentAccount = false
            syncEngine = nil
            activeSyncEngineUserID = nil
            lastSyncedAt = cursorStore.lastSyncedAt
            pendingCount = dirtyRecordCount()
            syncState = .signedOut
            showSignedOutBanner = false
            activeAuthSheet = nil
            statusMessage = "Account deleted."
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription
        } catch let storeError as StoreError {
            errorMessage = storeError.errorDescription
        } catch {
            errorMessage = AuthError.deleteFailed.errorDescription
        }
    }

    func syncNow() async {
        guard isCloudConfigured else {
            syncState = .signedOut
            return
        }
        guard var currentSession = session else {
            syncState = .signedOut
            return
        }

        if currentSession.isExpired(at: Date()) {
            do {
                currentSession = try await authService.refreshSession()
                session = currentSession
            } catch let authError as AuthError {
                if authError == .sessionExpired {
                    syncState = .pausedUnauthorized
                    errorMessage = authError.errorDescription
                } else if authError == .networkUnavailable {
                    syncState = .offline
                } else {
                    syncState = .error(authError.errorDescription ?? AuthError.unknown.errorDescription!)
                }
                return
            } catch {
                syncState = .error(AuthError.unknown.errorDescription ?? "Sync failed.")
                return
            }
        }

        syncState = .syncing
        pendingCount = dirtyRecordCount()

        if let syncEngine, activeSyncEngineUserID == UUID(uuidString: currentSession.userID) {
            await syncEngine.resumeAfterReauth()
            _ = await syncEngine.syncNow()
            let status = await syncEngine.status
            switch status {
            case .idle:
                syncState = .idle
                lastSyncedAt = cursorStore.lastSyncedAt
            case .syncing:
                syncState = .syncing
            case .pausedUnauthorized:
                syncState = .pausedUnauthorized
                errorMessage = AuthError.sessionExpired.errorDescription
            case .failed(let reason):
                syncState = mapSyncFailure(reason)
            }
        } else {
            // No remote SyncTransport is wired yet; keep local state consistent.
            syncState = .idle
            lastSyncedAt = cursorStore.lastSyncedAt
        }

        pendingCount = dirtyRecordCount()
    }

    func resolveMerge(choice: MergeChoice) {
        errorMessage = nil

        switch choice {
        case .cancel:
            pendingMergeSession = nil
            pendingMergeIsDifferentAccount = false
            activeAuthSheet = nil
            if session == nil {
                syncState = .signedOut
                showSignedOutBanner = isCloudConfigured
            }
            let service = authService
            Task {
                await service.signOut()
            }

        case .merge:
            guard let pendingSession = pendingMergeSession else {
                activeAuthSheet = nil
                return
            }
            if pendingMergeIsDifferentAccount {
                cursorStore.reset()
            }
            do {
                try markAllActiveRecordsDirty()
            } catch let storeError as StoreError {
                errorMessage = storeError.errorDescription
                return
            } catch {
                errorMessage = StoreError.saveFailed.errorDescription
                return
            }
            completeSignIn(with: pendingSession)

        case .discardLocal:
            guard let pendingSession = pendingMergeSession else {
                activeAuthSheet = nil
                return
            }
            do {
                try HabitoStore.wipeAllUserData(in: modelContainer.mainContext, cursorStore: cursorStore)
            } catch let storeError as StoreError {
                errorMessage = storeError.errorDescription
                return
            } catch {
                errorMessage = StoreError.saveFailed.errorDescription
                return
            }
            completeSignIn(with: pendingSession)
        }
    }

    func dismissSignedOutBanner() {
        showSignedOutBanner = false
    }

    func handleDeepLink(_ url: URL) async -> AppSection? {
        if url.scheme?.lowercased() == "habito", url.host?.lowercased() == "today" {
            return .today
        }

        do {
            let result = try await authService.handleDeepLink(url)
            switch result {
            case .emailConfirmed:
                session = try? authService.loadStoredSession()
                if let session {
                    handleAuthenticatedSession(session)
                }
                statusMessage = "Email confirmed."
                return nil
            case .passwordResetReady(let resetSession):
                session = resetSession
                errorMessage = nil
                statusMessage = nil
                syncState = .idle
                showSignedOutBanner = false
                activeAuthSheet = .passwordReset
                return nil
            case .ignored:
                return nil
            }
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription
            return nil
        } catch {
            errorMessage = AuthError.invalidDeepLink.errorDescription
            return nil
        }
    }

    func exportArchiveData() throws -> Data {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        do {
            let data = try ExportArchiveService.exportData(
                from: modelContainer.mainContext,
                appVersion: appVersion,
                now: Date()
            )
            backupErrorMessage = nil
            lastBackupSummary = "Exported backup archive."
            return data
        } catch let archiveError as ExportArchiveError {
            backupErrorMessage = archiveError.errorDescription
            throw archiveError
        } catch let storeError as StoreError {
            backupErrorMessage = storeError.errorDescription
            throw storeError
        } catch {
            let fallback = StoreError.saveFailed
            backupErrorMessage = fallback.errorDescription
            throw fallback
        }
    }

    func importArchive(data: Data, mode: ImportMode) throws -> ImportSummary {
        do {
            let summary = try ExportArchiveService.importArchive(
                data: data,
                mode: mode,
                into: modelContainer.mainContext,
                deviceID: deviceID,
                now: Date()
            )
            pendingCount = dirtyRecordCount()
            backupErrorMessage = nil
            let totalChanged = summary.insertedCount + summary.updatedCount
            lastBackupSummary = "Imported \(totalChanged) item\(totalChanged == 1 ? "" : "s") (\(summary.skippedCount) skipped)."
            return summary
        } catch let archiveError as ExportArchiveError {
            backupErrorMessage = archiveError.errorDescription
            throw archiveError
        } catch let storeError as StoreError {
            backupErrorMessage = storeError.errorDescription
            throw storeError
        } catch {
            let fallback = ExportArchiveError.validationFailed([])
            backupErrorMessage = fallback.errorDescription
            throw fallback
        }
    }

    func localRecordCount() -> Int {
        let context = modelContainer.mainContext
        let groups = (try? context.fetchCount(FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.deletedAt == nil }))) ?? 0
        let habits = (try? context.fetchCount(FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil }))) ?? 0
        let steps = (try? context.fetchCount(FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.deletedAt == nil }))) ?? 0
        let checkIns = (try? context.fetchCount(FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.deletedAt == nil }))) ?? 0
        let stepCheckIns = (try? context.fetchCount(FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.deletedAt == nil }))) ?? 0
        return groups + habits + steps + checkIns + stepCheckIns
    }

    // MARK: - Private Helpers

    private func handleAuthenticatedSession(_ newSession: StoredSession) {
        let localCount = localRecordCount()
        let lastAccount = cursorStore.lastAccountID?.lowercased()
        let newAccount = newSession.userID.lowercased()
        let isDifferentAccount = lastAccount != nil && lastAccount != newAccount

        if localCount > 0 && (lastAccount == nil || isDifferentAccount) {
            pendingMergeSession = newSession
            pendingMergeIsDifferentAccount = isDifferentAccount
            activeAuthSheet = .merge(
                MergePrompt(localCount: localCount, isDifferentAccount: isDifferentAccount)
            )
            return
        }

        completeSignIn(with: newSession)
    }

    private func completeSignIn(with newSession: StoredSession) {
        pendingMergeSession = nil
        pendingMergeIsDifferentAccount = false
        session = newSession
        showSignedOutBanner = false
        activeAuthSheet = nil
        syncState = .idle
        pendingCount = dirtyRecordCount()

        Task {
            await syncNow()
        }
    }

    private func dirtyRecordCount() -> Int {
        let context = modelContainer.mainContext
        let groups = (try? context.fetchCount(FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.isDirty == true }))) ?? 0
        let habits = (try? context.fetchCount(FetchDescriptor<Habit>(predicate: #Predicate { $0.isDirty == true }))) ?? 0
        let steps = (try? context.fetchCount(FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.isDirty == true }))) ?? 0
        let checkIns = (try? context.fetchCount(FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.isDirty == true }))) ?? 0
        let stepCheckIns = (try? context.fetchCount(FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.isDirty == true }))) ?? 0
        return groups + habits + steps + checkIns + stepCheckIns
    }

    private func markAllActiveRecordsDirty() throws {
        let context = modelContainer.mainContext
        let now = Date()

        let groups = try context.fetch(FetchDescriptor<HabitGroup>(predicate: #Predicate { $0.deletedAt == nil }))
        for group in groups { StoreHelpers.stamp(group, at: now, deviceID: deviceID) }

        let habits = try context.fetch(FetchDescriptor<Habit>(predicate: #Predicate { $0.deletedAt == nil }))
        for habit in habits { StoreHelpers.stamp(habit, at: now, deviceID: deviceID) }

        let steps = try context.fetch(FetchDescriptor<RoutineStep>(predicate: #Predicate { $0.deletedAt == nil }))
        for step in steps { StoreHelpers.stamp(step, at: now, deviceID: deviceID) }

        let checkIns = try context.fetch(FetchDescriptor<HabitCheckIn>(predicate: #Predicate { $0.deletedAt == nil }))
        for checkIn in checkIns { StoreHelpers.stamp(checkIn, at: now, deviceID: deviceID) }

        let stepCheckIns = try context.fetch(FetchDescriptor<RoutineStepCheckIn>(predicate: #Predicate { $0.deletedAt == nil }))
        for stepCheckIn in stepCheckIns { StoreHelpers.stamp(stepCheckIn, at: now, deviceID: deviceID) }

        if context.hasChanges {
            try StoreHelpers.saveOrRollback(context)
        }
    }

    private func mapSyncFailure(_ reason: SyncFailureReason) -> SyncState {
        switch reason {
        case .networkUnavailable:
            .offline
        case .serverError(let statusCode):
            .error("Server error (\(statusCode)). Please try again later.")
        case .invalidResponse:
            .error("Received an unexpected response from sync.")
        case .persistenceFailed:
            .error("Could not save synced changes locally.")
        case .unknown:
            .error("Sync failed. Please try again.")
        }
    }
}
