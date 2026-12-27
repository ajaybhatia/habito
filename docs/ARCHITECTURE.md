# Design: Habito — local-first habit & health tracker v1

PRD: [PRD.md](PRD.md)
Risk: high

## Today

Increments 1–6 deliver the complete v1 local-first habit and health tracker for iPhone and iPad with all five top-level destinations (`Today`, `Health`, `Journal`, `Insights`, `Settings`), accounts/auth UI, actor-based sync engine, `.habito.json` backup/restore, Supabase backend artifacts, local reminders/digests (including `MED_DOSE` medication reminders), biometric app lock/content privacy, Home/Lock Screen widgets, Control Center controls (`TodayProgressControl`, `LogWaterControl`), Shortcuts/App Intents (`CheckInHabitIntent`, `UndoCheckInIntent`, `GetTodaySummaryIntent`, `LogWaterIntent`, `AppendJournalIntent`), offline IFCT 2017 food logging, household measures, Open Food Facts search/barcode lookup, custom foods, daily macro goals, body metrics (`weight`, `water`, `sleep`, `mood`), workouts, menstrual cycle tracking (with zero ovulation, fertile-window, or fertility predictions), medications & supplements with 7/30-day adherence, and a daily Markdown journal with tags, shared mood, search, and calendar picker:

- `habito.xcodeproj/project.xcproj` — Xcode 27 JSON project format with **4** targets: `habito` (app), `HabitoWidgets` (`HabitoWidgets.appex` extension), `HabitoCoreTests` (hostless Swift Testing bundle), and `HabitoUITests` (XCUITest bundle). Settings: `IPHONEOS_DEPLOYMENT_TARGET = 18.0`, `SWIFT_VERSION = 6.0`, `TARGETED_DEVICE_FAMILY = 1,2`, `PRODUCT_BUNDLE_IDENTIFIER = $(HABITO_BUNDLE_ID)` (with `.widgets`, `.core-tests`, and `.ui-tests` suffixes for extension and test targets), `CODE_SIGN_ENTITLEMENTS = habito/App/Habito.entitlements` (and `HabitoWidgets/HabitoWidgets.entitlements`), `INFOPLIST_FILE = habito/App/Info.plist` (includes `NSFaceIDUsageDescription` and `NSCameraUsageDescription`). Folders are synced by `target-membership` (`Shared/` includes `HabitoCoreTests`, `HabitoWidgets`, and `habito`), so Swift files inside a member folder compile without project edits. **Zero resolved SPM dependencies today** (`supabase-swift` is not yet wired into `project.xcproj`, so `SupabaseAuthClient` is `#if canImport(Supabase)` gated).
- `Config/Shared.xcconfig` & `Config/Local.xcconfig.example` — Debug and Release reference `Config/Shared.xcconfig` (leaves `DEVELOPMENT_TEAM`, `HABITO_SUPABASE_HOST`, and `HABITO_SUPABASE_ANON_KEY` empty by default; optionally includes gitignored `Config/Local.xcconfig`).
- `.gitignore` — ignores `Config/Local.xcconfig`, `xcuserdata/`, build artifacts, `.DS_Store`, and local agent/workflow tooling.
- `scripts/verify.sh` — local verification script building `habito` (`CODE_SIGN_ALLOWED=NO`) and running `HabitoCoreTests`, plus `HabitoUITests` with `--ui` and Supabase `db reset` + pgTAP tests with `--supabase`.
- `habito/App/**`, `habito/DesignSystem/**`, `habito/Features/{Habits,Today,History,Insights,Health,Diet,Body,Workouts,Cycle,Medications,Journal,Auth,Privacy,Settings}/**` — adaptive shell (`TabView` / `NavigationSplitView`) with `AppSection` exposing all 5 destinations (`Today`, `Health`, `Journal`, `Insights`, `Settings`), `RootView` deep-link routing (`habito://today`, `habito://auth/confirm`, `habito://auth/reset`) and unmounting `mainShell` whenever `appLock.isLocked` or `appLock.showAppSwitcherCover` is true, `RemindersCoordinator` (`UNUserNotificationCenterDelegate`, reconciling habits + medications and reloading widget timelines on Content Privacy toggle and after non-`.ignored` notification actions), design tokens, Increment 1 feature views, `HabitRemindersSection`, Increment 2 auth UI (`AccountSyncCoordinator`, `AuthSheet`, `PasswordResetSheet`, `SignInMergeSheet`, `SignedOutBanner`), `PrivacyLockCoverView` / `AppSwitcherCoverView`, Settings sections (`AccountSection`, `SyncSection`, `BackupSection`, `RemindersSection`, `PrivacySection`, plus Increment 5 unit toggles `kg`/`lb`, `ml`/`L`, `km`/`mi`), Increment 4 `HealthView` (linking to Diet, Body Metrics, Workouts, Cycle, and Medications) / Diet diary views (`DietView`, `FoodSearchSheet`, `FoodLogSheet`, `BarcodeScannerSheet`, `DietGoalsSheet`, `CustomFoodsView` presented in a sheet from `diet.moreMenu`, `CustomFoodEditorSheet`, `DietAttributionSheet`), Increment 5 Body, Workouts, and Cycle views (`7/30/90`-day Swift Charts, workout history/editor/Mon–Sun ISO weekly summary, and cycle month calendar with prediction disclaimer), and Increment 6 Medications (`MedicationsView`, `MedicationEditorSheet`, `SkipDoseSheet`) and Journal (`JournalView`, `JournalMarkdownPreview`, `JournalTagsSheet`, `JournalSearchSheet`, `JournalCalendarSheet`).
- `Shared/{Support,Models,Schedule,Store,Stats,Auth,Sync,ExportImport,Reminders,Security,Widgets,Intents,Food,OpenFoodFacts,Body,Workouts,Cycle,Medications,Journal}/**` — platform-light domain layer compiled into `habito`, `HabitoCoreTests`, and `HabitoWidgets` (includes `HabitoSchemaV1` registering `DietSchema.models`, `BodySchema.models`, and `Inc6Schema.models` with 8 distinct UUIDv5 namespaces, `wipeAllUserData`, `HabitoPerfSeeder` resetting all 16 models, `ExportArchiveService` validating imports across all 16 collections (`HabitValidator` for habit collections, `validated()` for diet/body/workout/cycle/medication/journal payloads), `HabitRepository`, `CheckInService`, `ScheduleEngine`, `HabitStatsEngine`, `InsightFormatting`, `HistoryMonth`, `AuthService`, `AuthClientProtocol`, `SupabaseAuthClient`, `KeychainSessionStore`, `StoredSession`, `SyncEngine`, `SyncCursorStore`, `SyncTransport`/`InMemorySyncTransport`, `SyncLWW`, `HabitoExportArchive`, `ExportArchiveLimits`, `ReminderModels` incl. `MED_DOSE`, `ReminderPlanBuilder`, `ReminderScheduler`, `ReminderActionHandler`, `AppLockController`, `LocalAuthenticationClient`, `PrivacySettingsStore`, `ContentPrivacyRedactor`, `WidgetSnapshot`, `WidgetReloadHelper`, `HabitIntentService`, `WaterIntentService`, `JournalIntentService`, `HabitoAppIntents` incl. `LogWaterIntent` and `AppendJournalIntent`, `IFCTFoodModels`, `IFCTFoodRepository`, `DietService`, `OFFModels`, `OpenFoodFactsClient`, `OFFCacheStore`, `BodyService`, `BodyUnits`, `WorkoutService`, `CycleService`, `MedicationService`, `MedicationAdherenceEngine`, and `JournalService`).
- `habito/Resources/ifct/**`, `scripts/ingest-ifct.{mjs,lock.json}` — committed IFCT 2017 offline seed (528 foods) and 80 curated household measures across 74 foods generated by the pinned dev-time Node ingest script.
- `HabitoWidgets/**` — `HabitoWidgetsBundle` (Home/Lock Screen widgets and Control Center `TodayProgressControl` and `LogWaterControl`) and `ToggleBinaryHabitWidgetIntent`.
- `supabase/**` — `config.toml`, `migrations/0001_records.sql`, `tests/0001_records_rls_lww_test.sql`, and `functions/delete-account/index.ts`.
- `HabitoCoreTests/{Auth,Body,Domain,ExportImport,Food,Inc6,Intents,OpenFoodFacts,Reminders,Security,Stats,Support,Sync}/**` and `HabitoUITests/{AuthSync,Habits,History,Insights,Shell,Today,Journeys/Inc2JourneysTests.swift..Inc6JourneysTests.swift}` — unit and UI tests for Increments 1–6.
- Toolchain: Xcode 27.3, Swift 6.0 mode, simulators iOS 26.5 / 27.0 / 27.2 / 27.3 (no iOS 18 runtime).

Constraints that shape the design:

- iOS 18.0 deployment floor while compiling with Xcode 27: every iOS 26+ Liquid Glass API needs an availability guard and a material fallback.
- Source distribution under each builder's own signing and Supabase project: no secrets or team ids baked into tracked files; missing Supabase config must yield a working local-only app; bundle id and app group must be overridable from a gitignored `Local.xcconfig`.
- Free Apple Developer provisioning allows App Groups, Keychain and local notifications, but not push, CloudKit, Sign in with Apple or Siri capability. The design avoids all four.
- Xcode 27 JSON project format: project-file edits carry schema risk, so the number of structural project edits is kept small and each is validated with `xcodebuild -list`/`build`/`test`.
- No CI: every proof is a local `xf-run` command.

## Approach

Habito is a SwiftUI app whose source is organised in two layers that compile into the same module(s):

1. **`Shared/` — platform-light domain layer** (SwiftData models, schedule/streak engines, store services, later sync/export/import/reminders/food/nutrition engines). Compiled into the app target and the hostless `HabitoCoreTests` target in Increment 1; from Increment 3 the widget extension and intents also compile the same folder. No `import HabitoCore`, no app-only UI types.
2. **`habito/` — SwiftUI app** (`App/` shell, `DesignSystem/` tokens, `Features/<area>/` screens). Adaptive `RootView` shows tabs on iPhone and a `NavigationSplitView` sidebar on iPad. Screens read with `@Query` and write only through services in `Shared/Store`.

The local SwiftData store in the App Group container (`group.com.ajaybhatia.habito`, override via `HABITO_APP_GROUP_ID`) is always the UI's source of truth. Every user-data model conforms to `SyncRecord` (`id`, `updatedAt`, `deletedAt`, `isDirty`, `modifiedByDeviceID`) and carries a deterministic UUID for day-keyed rows (habit+date, step+date, kind+date, day, medication+date+time), so two devices independently creating the same logical record produce the same primary key. Deletes are soft (tombstones) so they can propagate.

For the full v1, sync is an optional layer around that store (Increment 2): a `SyncEngine` actor pushes dirty records to one generic Supabase table `public.records(user_id, collection, id, data jsonb, updated_at, device_id, deleted_at, server_seq)` with row-level security, pushes upserts that a trigger guards with last-write-wins (`updated_at`, tie-broken by greater `device_id`), then pulls rows with `server_seq > cursor`. Realtime is deliberately absent; sync is triggered on launch, foreground, debounced after edits, on network return and manually. Later modules only add collections to `records` and models to the versioned schema — no new server tables.

### High-level module & layer architecture

```mermaid
flowchart TD
    subgraph AppShell["habito App Shell (TabView / NavigationSplitView)"]
        Today["Today & History"]
        Health["Health Hub (Diet, Body, Workouts, Cycle, Medications)"]
        Journal["Journal Tab (Markdown, Tags, Mood, Search, Calendar)"]
        Insights["Insights"]
        Settings["Settings (Appearance, Account, Sync, Backup, Reminders, Privacy, Units)"]
    end

    subgraph Surfaces["Extensions & OS Surfaces"]
        Widgets["HabitoWidgets & Control Center"]
        Intents["App Intents / Shortcuts (HabitoShortcutsProvider)"]
        Notif["UNUserNotificationCenter (RemindersCoordinator)"]
    end

    subgraph Shared["Shared/ Domain Services & Engines"]
        HabitSvc["HabitRepository · CheckInService · ScheduleEngine · HabitStatsEngine"]
        HealthSvc["DietService · BodyService · WorkoutService · CycleService · MedicationService · MedicationAdherenceEngine"]
        JournalSvc["JournalService (Shared Mood via BodyService)"]
        SyncExport["SyncEngine · ExportArchiveService · AuthService"]
        SecuritySvc["AppLockController · PrivacySettingsStore · ContentPrivacyRedactor"]
        ReminderSvc["ReminderPlanBuilder · ReminderScheduler · ReminderActionHandler"]
    end

    subgraph LocalStorage["On-Device Protected Storage"]
        SwiftData["SwiftData Store (App Group Container, Data Protection)"]
        Keychain["iOS Keychain (Session Tokens & Device ID)"]
        Defaults["App Group UserDefaults (Device-Local Prefs & Cursor)"]
    end

    subgraph External["Optional External Services"]
        Supabase["Builder's Supabase (Auth, public.records w/ RLS, delete-account)"]
        OFF["Open Food Facts HTTPS (world.openfoodfacts.org, 30-day cache)"]
    end

    Today --> HabitSvc
    Insights --> HabitSvc
    Health --> HealthSvc
    Journal --> JournalSvc
    JournalSvc --> HealthSvc
    Settings --> SyncExport
    Settings --> SecuritySvc
    Settings --> ReminderSvc

    Widgets --> HabitSvc
    Widgets --> HealthSvc
    Intents --> HabitSvc
    Intents --> HealthSvc
    Intents --> JournalSvc
    Notif --> ReminderSvc

    HabitSvc --> SwiftData
    HealthSvc --> SwiftData
    JournalSvc --> SwiftData
    SyncExport --> SwiftData
    SyncExport --> Keychain
    SyncExport --> Defaults
    SecuritySvc --> Defaults
    ReminderSvc --> Defaults

    SyncExport -. "Optional Cloud Sync & Auth" .-> Supabase
    HealthSvc -. "Optional Search & Barcode" .-> OFF
```

### Optional offline-first sync & data flow

```mermaid
flowchart LR
    LocalWrite["UI / Intent / Reminder Write"] --> Validate["Domain Validator & Deterministic UUIDv5"]
    Validate --> LocalStore["SwiftData Store (isDirty = true, updatedAt, deviceID)"]
    LocalStore -->|"Sync Trigger (Launch / Foreground / Debounced)"| SyncEngine["SyncEngine Actor"]
    SyncEngine -->|"Push Batch (100, FK-safe order)"| Records["Supabase public.records (RLS + LWW Trigger)"]
    Records -->|"Pull by server_seq > cursor (500/page)"| SyncEngine
    SyncEngine -->|"LWW (updatedAt, deviceID COLLATE C)"| LocalStore

    LocalStore -->|"Plaintext Warning + .fileExporter"| Export["ExportArchiveService (.habito.json, schemaVersion 1)"]
    Export -->|".fileImporter (Merge / Replace)"| LocalStore

    SettingsDel["Delete Account (JWT)"] -->|"POST /functions/v1/delete-account"| EdgeFn["Edge Function (Verified JWT -> Service Role)"]
    EdgeFn -->|"Cascade Delete Auth User & Rows"| Records
```

Increments 1–6 are all shipped: Today, Health (Diet, Body Metrics, Workouts, Cycle, Medications), Journal, Insights, and Settings are all active in `AppSection`.

## Changes

| Where | Change |
|---|---|
| `habito.xcodeproj/**` | Lower deployment target to 18.0; Swift 6.0 mode; add `HabitoCoreTests` (hostless unit bundle) and `HabitoUITests` (UI test bundle, target app `habito`); add App Group entitlement and xcconfig wiring; display name Habito; add widget extension target in Increment 3. |
| `Config/**`, `.gitignore` | `Shared.xcconfig` defaults + optional include of gitignored `Local.xcconfig`; `Local.xcconfig.example` placeholders; ignore `Local.xcconfig`, `xcuserdata`, `DerivedData`, `.DS_Store`. |
| `habito/App/**` | `HabitoApp` entry, `AppEnvironment` injection, `AppearanceStore`, adaptive `RootView` (TabView / NavigationSplitView), module availability. |
| `habito/DesignSystem/**` | Spacing/typography tokens, accent + habit palette, `ProgressRing`, shared row/badge/empty-state helpers, haptics. |
| `habito/Features/Today/**` | Today timeline, all check-in controls, notes, starter templates, entry points to Habits, History, routine steps. |
| `habito/Features/Habits/**` | Habits management list, habit editor (kinds, schedule, quantity, quit, routine steps), group editor/organiser, validation display. |
| `habito/Features/History/**` | Month calendar with completion marks, day detail reusing the day timeline, future-day blocking. |
| `habito/Features/Insights/**` | Habit stats list, habit insight detail (streaks, 7/30 rates, 30-day grid), empty state. |
| `habito/Features/Auth/**` | `AccountSyncCoordinator`, `AuthSheetRoute`, `MergeChoice`, `SyncState`, `AuthSheet`, `PasswordResetSheet`, `SignInMergeSheet`, `SignedOutBanner`. |
| `habito/Features/Settings/**` | Appearance picker, About, plus `AccountSection`, `SyncSection`, and `BackupSection` (`HabitoBackupDocument`, `.fileExporter`/`.fileImporter`). |
| `Shared/Support/**` | `AppEnvironment` (Info.plist config), `AppGroup` paths, `DeviceIdentifier` (Keychain-backed install id), `Clock` protocol + `SystemClock`, ISO/day calendar helpers. |
| `Shared/Models/**` | Syncable SwiftData models, enums, value snapshots, validators, `HabitoSchemaV1` (holds all Increment 1–6 models; future schema changes should add `HabitoSchemaV2` with a lightweight `MigrationPlan`). |
| `Shared/Schedule/**` | `DayKey`, deterministic UUIDv5 helper, `ScheduleEngine` (due days, week ranges, quit/quantity/routine rules). |
| `Shared/Store/**` | `HabitoStore` container factory, `HabitRepository`, `CheckInService` (validated mutations, cascading soft delete, timestamps). |
| `Shared/Stats/**` | Pure `HabitStatsEngine`: current/best streak, completion rate, day progress, 30-day grid. |
| `Shared/Auth/**`, `Shared/Sync/**`, `Shared/ExportImport/**` (Increment 2, shipped) | `AuthService` (incl. `deleteAccount()`), `AuthClientProtocol`, `SupabaseAuthClient` (`#if canImport(Supabase)`), `KeychainSessionStore` (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), `StoredSession` (redacted description); `SyncEngine` actor (`pushBatchSize = 100`, `pullPageSize = 500`, `minimumDebounceInterval = 1s`, FK-safe order, `SyncLWW` matching `COLLATE "C"`), `SyncCursorStore`, `SyncTransport`/`InMemorySyncTransport`; `HabitoExportArchive` (`format = "habito-export"`, `schemaVersion = 1`), `ExportArchiveLimits` (50 MB / 100k / 250k), `ExportArchiveService`. |
| `Shared/Reminders/**` (Increment 3, shipped) | Pure 7-day notification plan builder capped at 60 (`ReminderPlanBuilder`), `ReminderScheduler`, `ReminderActionHandler`, `ReminderModels` (`DigestSettings` defaults 08:00/20:00, `ReminderSettingsStore`). |
| `Shared/Security/**` (Increment 3, shipped) | `AppLockController`, `LocalAuthenticationClient` (`BiometricAuthProtocol`), `PrivacySettingsStore`, `ContentPrivacyRedactor`. |
| `Shared/Widgets/**`, `HabitoWidgets/**` (Increment 3, shipped) | `WidgetSnapshot`, `WidgetReloadHelper`, `HabitoWidgetsBundle` (Home/Lock Screen widgets + Control Center `TodayProgressControl`), `ToggleBinaryHabitWidgetIntent`. |
| `Shared/Intents/**` (Increment 3, shipped) | `HabitIntentService`, `HabitAppEntity`, `HabitEntityQuery`, `CheckInHabitIntent`, `UndoCheckInIntent`, `GetTodaySummaryIntent`, `HabitoShortcutsProvider`. |
| `habito/Features/Privacy/**`, `habito/App/RemindersCoordinator.swift` (Increment 3, shipped) | `PrivacyLockCoverView`, `AppSwitcherCoverView`, `RemindersCoordinator` (`UNUserNotificationCenterDelegate`), `HabitRemindersSection`, Settings `RemindersSection` and `PrivacySection`. |
| `Shared/Food/**`, `Shared/OpenFoodFacts/**` (Increment 4, shipped) | `IFCTFoodModels`, `IFCTFoodRepository` (offline catalog/search + household measures), `DietService` (custom foods CRUD, food log snapshot writes, daily goals), `OpenFoodFactsClient` (`AllowedHostRedirectDelegate` ephemeral `URLSession`, 2 MB streaming cap, allowlisted HTTPS host), `OFFCacheStore` (30-day file-protected cache), `OFFModels`. |
| `habito/Features/Health/**`, `habito/Features/Diet/**` (Increment 4, shipped) | `HealthView`, `DietView`, `FoodSearchSheet`, `FoodLogSheet`, `BarcodeScannerSheet` (`NSCameraUsageDescription` requested only on scan + manual barcode entry), `DietGoalsSheet`, `CustomFoodsView` (presented in a sheet from `diet.moreMenu`), `CustomFoodEditorSheet`, `DietAttributionSheet`. |
| `Shared/Body/**`, `Shared/Workouts/**`, `Shared/Cycle/**` (Increment 5, shipped) | Body metrics (`weight`, `water`, `sleep`, `mood` with canonical kg/ml/min/1–5 storage and unit conversion), workouts (7 types, Mon–Sun ISO weekly aggregation), menstrual cycle tracking (3-cycle rounded average prediction with ≥ 2 starts, exact disclaimer, zero fertility terms). |
| `habito/Features/Body/**`, `habito/Features/Workouts/**`, `habito/Features/Cycle/**` (Increment 5, shipped) | Body metric views with 7/30/90-day Swift Charts, workout history/editor/weekly summary, cycle month calendar with flow/symptoms/notes and prediction disclaimer. |
| `Shared/Medications/**`, `Shared/Journal/**` (Increment 6, shipped) | `MedicationService`, `MedicationAdherenceEngine` (7/30-day adherence including explicitly logged pre-creation doses while excluding unlogged pre-creation and paused doses), `MedicationMutationCoordinator` (reconciles reminders after each successful medication mutation), `JournalService` (single daily mood source of truth via `BodyService`, case/diacritic-insensitive search, tag CRUD, `appendText`, calendar entry markers); `JournalValidator` in `Shared/Models/Inc6Models.swift` (body/tag validation shared with the UI). |
| `habito/Features/Medications/**`, `habito/Features/Journal/**` (Increment 6, shipped) | `MedicationsView` (notification-denied banner with Settings link), `MedicationEditorSheet` (unsaved-draft discard confirmation, authorization request on create), `SkipDoseSheet`, `MedicationTimeFormatting`; `JournalView` (unsaved-draft discard confirmation on day navigation), `JournalMarkdownPreview` (`http`/`https`-only link allowlist), `JournalTagsSheet`, `JournalSearchSheet`, `JournalCalendarSheet`. |
| `supabase/**` (Increment 2, shipped) | `migrations/0001_records.sql` (records table, sequence, index, hardened LWW trigger, RLS, explicit grants), `functions/delete-account/index.ts`, `tests/0001_records_rls_lww_test.sql` (pgTAP), `config.toml`. |
| `resources` / bundled seed (Increment 4, shipped) | `habito/Resources/ifct/foods.json`, `household-measures.json`; `scripts/ingest-ifct.mjs`, `scripts/ingest-ifct.lock.json`. |
| `HabitoCoreTests/**`, `HabitoUITests/**` | Unit (Swift Testing, incl. `HabitoCoreTests/{Auth,Sync,ExportImport}/**`) and UI (XCUITest, incl. `HabitoUITests/{AuthSync,Journeys/Inc2JourneysTests.swift}`) suites. |
| `README.md`, `LICENSE`, `docs/**` | Increment 1 docs ticket creates them; every increment's docs ticket updates them and moves ADRs into `docs/adr/`. |

## Data model

### Local store

- Store location: `FileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)/Habito.store`, file protection `completeUntilFirstUserAuthentication` (so notification actions and widgets can open the store while the device is locked after first unlock).
- Schema: `HabitoSchemaV1: VersionedSchema` currently registers all Increment 1–6 models (`HabitGroup`, `Habit`, `RoutineStep`, `HabitCheckIn`, `RoutineStepCheckIn`, `DietSchema.models`, `BodySchema.models`, and `Inc6Schema.models` across all 16 collections, all included in `wipeAllUserData`, `HabitoPerfSeeder`, sync, and `.habito.json` export and validated import); `Schema(versionedSchema: HabitoSchemaV1.self)` on the container. Eight distinct UUIDv5 namespaces isolate deterministic row identities across check-ins, routine steps, food goals, body metrics, body goals, cycle days, medication doses, and journal entries. Future model changes should introduce a new `VersionedSchema` (`HabitoSchemaV2`, ...) with a lightweight `MigrationPlan` (see open follow-ups below); no destructive migrations.
- Common fields (protocol `SyncRecord`): `id: UUID`, `updatedAt: Date`, `deletedAt: Date?`, `isDirty: Bool`, `modifiedByDeviceID: String`. UI queries filter `deletedAt == nil`; sync sees tombstones.
- Indices: `#Index` on `(habitID, dayKey)` and `dayKey` for check-ins, `(kindRaw, dayKey)` for body metrics, `(dayKey)` for journal/food/cycle/med dose.

Increment 1 models:

| Model / collection | Fields beyond common | Identity |
|---|---|---|
| `HabitGroup` / `habit_groups` | `name`, `sortOrder`, `createdAt` | random UUID |
| `Habit` / `habits` | `name`, `iconName`, `colorName`, `kindRaw` (`binary`, `quantity`, `quit`, `routine`), `scheduleRaw` (`daily`, `weekdays`, `timesPerWeek`), `weekdays: [Int]` (ISO 1=Mon…7=Sun), `timesPerWeek: Int`, `quantityTarget: Double?`, `quantityUnit: String?`, `quantityIncrement: Double?`, `groupID: UUID?`, `sortOrder: Int`, `createdAt` | random UUID |
| `RoutineStep` / `routine_steps` | `habitID`, `title`, `sortOrder`, `createdAt` | random UUID |
| `HabitCheckIn` / `habit_check_ins` | `habitID`, `dayKey`, `stateRaw` (`done`, `clean`, `slipped`), `value: Double?` (quantity total), `note: String?`, `createdAt` | `UUIDv5(NS_HABIT_CHECKIN, "<habitID>|<dayKey>")` |
| `RoutineStepCheckIn` / `routine_step_check_ins` | `habitID`, `stepID`, `dayKey`, `done: Bool` | `UUIDv5(NS_STEP_CHECKIN, "<stepID>|<dayKey>")` |

Semantics:

- Binary complete = active `HabitCheckIn` with `stateRaw == done`. Quantity complete = `value >= habit.quantityTarget`. Quit = `clean` or `slipped` check-in. Routine complete = every active `RoutineStep` of the routine has an active `RoutineStepCheckIn` with `done == true` for that day; no routine-level check-in row exists.
- "Uncheck" is a soft delete: `deletedAt = updatedAt = now`, `isDirty = true`; checking again resurrects the same deterministic row with `deletedAt = nil` and a newer `updatedAt`. Decrementing a quantity total to 0 soft-deletes the row. Changing quit clean↔slip updates `stateRaw`.
- Deleting a habit cascades a soft delete (same timestamp) to its steps, check-ins and step check-ins. Deleting a group leaves member habits active with `groupID = nil` and bumps their `updatedAt`. Deleting a step soft-deletes its step check-ins.
- Validation limits (thrown as `ValidationError` with a user-facing message): habit name trimmed 1–60; icon from a curated SF Symbol list; color from the 8-name habit palette; quantity target > 0, increment > 0, unit trimmed 1–20; weekdays non-empty unique subset of 1…7; `timesPerWeek` 1…7; routine ≥ 1 step, step title trimmed 1–80, ≤ 50 steps; group name trimmed 1–40; check-in note ≤ 280; deleting/creating for a `dayKey` later than today's local day is rejected (`futureDate`).
- Editing a habit's kind/schedule/target/steps keeps recorded check-ins and updates `updatedAt`; evaluation always uses the current definition (PRD AC-3.6, A-18). A routine step added today is therefore required for today's completion; a removed step no longer blocks it.

Models added by later increments (same common fields, same `SyncRecord` protocol; collections are `records.collection` values):

| Increment | Model / collection | Key fields | Identity |
|---|---|---|---|
| 4 | `CustomFood` / `custom_foods` | `name`, `brand?`, `servingName`, `servingGrams`, `kcal`, `protein`, `carbs`, `fat` (per serving) | random UUID |
| 4 | `FoodEntry` / `food_entries` | `dayKey`, `mealRaw` (`breakfast`, `lunch`, `dinner`, `snacks`), `name`, `sourceRaw` (`ifct`, `off`, `custom`), `sourceRef?`, `grams`, `quantityText`, `kcal`, `protein`, `carbs`, `fat`, `loggedAt` (snapshot; never recomputed) | random UUID |
| 4 | `FoodGoal` / `food_goals` | `kcal?`, `protein?`, `carbs?`, `fat?` | `UUIDv5(NS_FOOD_GOAL, "daily")` |
| 5 | `BodyMetric` / `body_metrics` | `kindRaw` (`weight`, `water`, `sleep`, `mood`), `dayKey`, `value` (canonical kg, ml, minutes, 1–5) | `UUIDv5(NS_BODY_METRIC, "<kind>|<dayKey>")` |
| 5 | `BodyGoal` / `body_goals` | `waterMl: Double?` | `UUIDv5(NS_BODY_GOAL, "daily")` |
| 5 | `Workout` / `workouts` | `typeRaw`, `startedAt: Date`, `durationMinutes`, `intensityRaw`, `distanceKm?`, `calories?`, `notes?` | random UUID |
| 5 | `CycleDay` / `cycle_days` | `dayKey`, `flowRaw` (`light`, `medium`, `heavy`), `symptoms: [String]`, `note?` | `UUIDv5(NS_CYCLE_DAY, "<dayKey>")` |
| 6 | `Medication` / `medications` | `name`, `doseAmount`, `doseUnitRaw` (`mg`, `mcg`, `g`, `ml`, `tablet`, `capsule`, `drop`, `puff`, `IU`), `scheduleRaw` (`daily`, `weekdays`), `weekdays: [Int]`, `timeMinutes: [Int]`, `notes?`, `isActive`, `pausedAt?`, `createdAt` | random UUID |
| 6 | `MedicationDose` / `medication_doses` | `medicationID`, `dayKey`, `timeMinutes`, `stateRaw` (`taken`, `skipped`), `reasonRaw?` (`forgot`, `sideEffect`, `ranOut`, `other`), `note?` | `UUIDv5(NS_MED_DOSE, "<medicationID>\|<dayKey>\|<timeMinutes>")` |
| 6 | `JournalEntry` / `journal_entries` | `dayKey`, `bodyMarkdown` (≤ 20,000 chars), `tagIDs: [UUID]`, `createdAt`; mood lives in `BodyMetric(kind: mood, dayKey)` (single source of truth via `BodyService`, A-17) | `UUIDv5(NS_JOURNAL_ENTRY, "<dayKey>")` |
| 6 | `JournalTag` / `journal_tags` | `name` (≤ 24 chars), `normalizedName` (case/diacritic-folded in `en_US_POSIX`, unique at app level), `createdAt` | random UUID |

Increment 6 domain rules:

- **`MedicationAdherenceEngine`** evaluates scheduled occurrences over `[today - (days - 1), today]` up to `now` (`occurrence <= now`), excluding occurrences at or after `medication.pausedAt`. Unlogged occurrences prior to `medication.createdAt` are excluded from due counts, while **explicitly logged** `MedicationDose` rows prior to `medication.createdAt` are included so historical logging on newly added medications counts accurately.
- **`JournalService`** delegates daily mood 1–5 reads and writes to `BodyService` (`BodyMetric` kind `.mood`), automatically soft-deletes an entry when body, tags, and mood are all cleared, deduplicates `tagIDs`, resurrects soft-deleted `JournalTag` rows sharing a `normalizedName`, removes deleted tag IDs from active entries, and provides case/diacritic-insensitive search (`JournalSearchMatch` with 120-char snippets) plus monthly entry markers (`entryDayKeys`).
- **`JournalMarkdownPreview`** parses headings, paragraphs, blockquotes, bullet/ordered lists, fenced code blocks, and horizontal rules, renders inline Markdown via `AttributedString(markdown:options:)` (`.inlineOnlyPreservingWhitespace`), strips any link whose scheme is not `http`/`https` or lacks a non-empty host (`isAllowedWebURL`), and enforces the same allowlist in `.environment(\.openURL, ...)`.

Device-local state lives in App Group `UserDefaults` (never synced, never exported): `appearance`, `unitSystem` (`metric`/`imperial` display), `privacy.appLockEnabled`, `privacy.contentPrivacyEnabled`, `reminders.digestSettings`, `reminders.habitTimes`, `lastAccountID`, `lastPulledSeq`, `deviceID` (also mirrored in Keychain; generated once per install).

### Cloud store (Increment 2)

```sql
create sequence public.records_seq;

create table public.records (
  user_id uuid not null references auth.users(id) on delete cascade,
  collection text not null check (collection ~ '^[a-z][a-z0-9_]{0,39}$'),
  id uuid not null,
  data jsonb not null default '{}'::jsonb check (octet_length(data::text) <= 131072),
  updated_at timestamptz not null,
  device_id text not null check (char_length(device_id) between 1 and 64),
  deleted_at timestamptz,
  server_seq bigint not null unique,
  primary key (user_id, collection, id)
);
create index records_pull_idx on public.records (user_id, server_seq);

create or replace function public.records_apply_lww()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if new.updated_at < old.updated_at
       or (new.updated_at = old.updated_at and new.device_id collate "C" <= old.device_id collate "C") then
      return old;
    end if;
  end if;

  new.server_seq := nextval('public.records_seq');
  return new;
end;
$$;

create trigger records_lww_trigger
  before insert or update on public.records
  for each row
  execute function public.records_apply_lww();

alter table public.records enable row level security;

revoke all on table public.records from public, anon, authenticated;
revoke all on sequence public.records_seq from public, anon, authenticated;

grant select, insert, update on table public.records to authenticated;
grant usage on sequence public.records_seq to authenticated;

create policy records_select_own on public.records for select to authenticated
  using (user_id = (select auth.uid()));
create policy records_insert_own on public.records for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy records_update_own on public.records for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
-- No delete policy: clients only tombstone; only auth-user deletion (cascade) removes rows.
```

A `before insert or update` trigger assigns `new.server_seq = nextval('public.records_seq')` and applies LWW: on update, if `new.updated_at < old.updated_at` or (`new.updated_at = old.updated_at` and `new.device_id <= old.device_id`), return `old` unchanged (stale write ignored, `server_seq` untouched); otherwise accept the row including its `deleted_at` (so a newer resurrection wins). `data` is the JSON of the model's synced fields (no `isDirty`, no `deletedAt` duplication). The client pushes with PostgREST upsert `on_conflict=user_id,collection,id` and `Prefer: resolution=merge-duplicates,return=minimal`; pulls with `select=collection,id,data,updated_at,device_id,deleted_at,server_seq&server_seq=gt.<cursor>&order=server_seq.asc&limit=500`. New features need no table migration, only new collection names and client models.

## Contracts

- **`AppEnvironment`** (Shared/Support, Sendable): `appGroupID: String`, `supabaseHost: String?`, `supabaseAnonKey: String?`, `isCloudConfigured: Bool`, `supabaseURL: URL?`. Read from Info.plist keys populated by `Config/Shared.xcconfig` (`HABITO_APP_GROUP_ID`) and optional `Local.xcconfig` (`HABITO_SUPABASE_HOST`, `HABITO_SUPABASE_ANON_KEY`). `supabaseURL` prepends `https://` when omitted (because `.xcconfig` treats `//` as a comment) and allows `http://` only for loopback hosts (`localhost`, `127.0.0.1`, `::1`, `[::1]`). Empty/missing keys mean guest-only mode; never fatal.
- **Services (Shared/Store)**: synchronous main-context APIs used by UI and intents; all throw `ValidationError` / `StoreError` carrying safe user messages. Signatures for Increment 1: `HabitRepository.createHabit/updateHabit/deleteHabit/setGroupMembership/reorderGroups/reorderHabits/addStep/updateStep/deleteStep/reorderSteps/createGroup/updateGroup/deleteGroup`; `CheckInService.toggleBinary/setQuantity(add:)/setQuantity(exact:)/logQuit/toggleStep/setNote`; each stamps `updatedAt = clock.now()`, `modifiedByDeviceID = deviceID`, `isDirty = true`.
- **`Clock` / `DateProvider`**: `now() -> Date`; engines also take `Calendar` (local time zone, ISO Monday week) and `today: DayKey`, so tests pin time and DST.
- **`DayKey`**: `yyyy-MM-dd` in the device-local calendar; `dayKey(for: Date, calendar:)`, `date(calendar:)`, comparison; week ranges Monday–Sunday via a Gregorian calendar with `firstWeekday = 2` and the device time zone, day arithmetic via `Calendar.date(byAdding: .day, ...)` (never 86 400 s).
- **Supabase REST**: table `records` as above; auth endpoints through `supabase-swift` (`AuthClient`); Edge Function `POST /functions/v1/delete-account` with the user's bearer token, response `200 {"deleted": true}` or `401`/`500` with a generic message. Edge Function derives the user id only from the verified JWT; it accepts no user id from the body.
- **Deep links**: URL scheme `habito`; `RootView` forwards incoming URLs to `AccountSyncCoordinator.handleDeepLink(_:)`. `habito://today` opens Today; `habito://auth/confirm` and `habito://auth/reset` are Supabase redirect URLs handled by `AuthService.handle(url:)`. Info.plist `CFBundleURLTypes` is registered.
- **Notifications (Increments 3 & 6, shipped)**: categories `HABITO_HABIT_ACTIONABLE` (`HABITO_ACTION_MARK_DONE`, `HABITO_ACTION_SNOOZE_1H`), `HABITO_QUIT_ACTIONABLE` (`HABITO_ACTION_MARK_CLEAN`, `HABITO_ACTION_SNOOZE_1H`), `HABITO_DIGEST` (open only), and `MED_DOSE` (`HABITO_MED_TAKEN` "Taken", `HABITO_MED_SKIPPED` "Skipped", `HABITO_ACTION_SNOOZE_1H` "Snooze 1 hour"). Identifiers deterministic: `habit-<habitID>-<dayKey>-<index>`, `med-<medicationID>-<dayKey>-<timeMinutes>`, `digest-morning-<dayKey>`, `digest-evening-<dayKey>`, `snooze-<habitID>-<dayKey>-<epochSeconds>`, and `med-snooze-<medicationID>-<dayKey>-<timeMinutes>-<epochSeconds>`. `ReminderPlanBuilder` schedules active, unpaused medications alongside due habits within the 7-day / 60-notification budget (prioritizing snoozes) and includes medication due/remaining counts in morning and evening digests (combining counts into generic items when Content Privacy is enabled). `RemindersCoordinator` serves as `UNUserNotificationCenterDelegate` and calls `WidgetReloadHelper.reloadAllTimelines()` on Content Privacy toggle and after non-`.ignored` notification actions (per T-27).
- **App Intents (Increments 3, 5 & 6, shipped)**: `CheckInHabitIntent(habit: HabitAppEntity, date = today)`, `UndoCheckInIntent(habit: HabitAppEntity, date = today)`, `GetTodaySummaryIntent()` (returns due/completed/remaining summary via `ContentPrivacyRedactor`), `LogWaterIntent(amountMl = 250)` (Increment 5, paired with Control Center `LogWaterControl`), and `AppendJournalIntent(text)` (Increment 6, backed by `JournalIntentService.appendJournal`, appending to today's `JournalEntry`, validating 1–20,000 chars and non-future date, reloading widget timelines, and respecting `ContentPrivacyRedactor`), registered in `HabitoShortcutsProvider`. They call the same services as the UI; errors are `LocalizedError` with safe messages.
- **Documented Increment 3 trade-offs (T-25)**: `HabitEntityQuery` surfaces habit names in the Shortcuts picker, and App Lock is not enforced on widget toggles (`ToggleBinaryHabitWidgetIntent`) or App Intents mutations so quick check-ins remain accessible from the Home Screen and Shortcuts.
- **Export archive & sync coverage (Increments 2, 4, 5 & 6, shipped)**: `{"format":"habito-export","schemaVersion":1,"exportedAt":"ISO-8601","appVersion":"1.0 (1)","collections":{"habits":[...],"medications":[...],"journal_entries":[...]}}`; covers all 16 `SyncCollection` values (`habit_groups`, `habits`, `routine_steps`, `habit_check_ins`, `routine_step_check_ins`, `custom_foods`, `food_entries`, `food_goals`, `body_metrics`, `body_goals`, `workouts`, `cycle_days`, `medications`, `medication_doses`, `journal_entries`, `journal_tags`). `SyncEngine` pushes `Medication` before `MedicationDose`, then `JournalEntry` before `JournalTag` (tag IDs are stored inline, so tag/entry order is not FK-constrained). Import validates every payload via `validatePayload`; sync pull validates the 11 diet/body/workout/cycle/medication/journal payloads via `validatedForApply()` (habit collections are not yet domain-validated on pull; see open follow-ups); export writes model payloads without re-validation. Each exported record is the synced payload plus `id` and `updatedAt` (no `deletedAt`, `isDirty`, `modifiedByDeviceID`). Import accepts only `format == habito-export`, `schemaVersion == 1`, known collections, bounded counts/sizes and typed fields; unknown fields ignored.
- **IFCT seed (Increment 4)**: `{"meta":{"source":"ICMR-NIN IFCT 2017","dataset":"@ifct2017/compositions@2.0.9","license":"MIT","sha256":"<seed hash>","count":528},"foods":[{"code","name","scientificName","localNames","group","tags","per100g":{"energyKcal","proteinG","carbsG","fatG","fibreG"}}]}`; household measures `{"meta":{...},"measures":{"<foodCode>":[{"name":"1 katori","grams":150,"sourceNote":"..."}]}}`. `npx`-style dev dependency is pinned and the generated files are committed; runtime never calls npm.
- **Open Food Facts (Increment 4)**: HTTPS only, host `world.openfoodfacts.org`, descriptive User-Agent, endpoints for name search and product-by-barcode, fields `code, product_name, brands, serving_size, quantity, nutriments`; mapping uses `energy-kcal_100g`, `proteins_100g`, `carbohydrates_100g`, `fat_100g`, `fiber_100g`; responses cached locally with fetch time for 30 days. Additive client contract only.

## Flows

1. **Today check-in (main path, Increment 1).** App launches → `HabitoStore` opens the App Group container → `RootView` shows Today → `TodayView` fetches active habits/groups and today's check-ins, computes due items with `ScheduleEngine` and progress with `HabitStatsEngine` → user taps a check-in → `CheckInService` validates (habit active, `dayKey <= today`, value rules), writes the deterministic record with sync metadata and saves → `@Query` refreshes the row, ring and group counts → success haptic → widgets/timelines refresh in Increment 3.
   *Failure path:* validation fails (future date, negative quantity, note > 280, missing habit) → typed error, no model change; store save fails → context rollback and an inline alert; UI state remains the last saved state.
2. **Habit / routine / group editing (Increment 1).** Manage → editor builds a `HabitDraft` → `HabitRepository` validates and saves; inline field errors are shown for `ValidationError`, nothing is written. Creating a checklist routine saves the habit and ordered steps in one transaction; deleting asks for confirmation and cascades soft deletes; group delete clears member `groupID`s.
3. **Backfill (Increment 1).** History calendar → select a past date → same day-timeline view parameterised by `dayKey` → check-in writes as in flow 1; future cells are disabled and service rejects future keys.
4. **Habit deletion and insights (Increment 1).** Stats engine reads active habits, steps and all non-deleted check-ins from history; deleting a habit removes it from `@Query` and therefore from list, insights and compliance counts.
5. **Sign-in and merge (Increment 2).** Account → sign in/sign up via `AuthService` → if local records exist, merge sheet → "Merge" marks every local syncable row dirty, records `lastAccountID`, resets `lastPulledSeq = 0`, starts full sync (push all then pull) → "Cancel sign-in" calls sign out and leaves data untouched. Sign-out keeps records, clears session, pauses sync and shows the signed-out banner. Signing into a different account with local records offers Merge / Discard local (hard wipe after confirmation) / Cancel.
   *Failure path:* offline or invalid credentials → non-revealing error, nothing changes; expired session during sync → 401 pauses sync and prompts sign-in, pending edits stay queued.
6. **Sync cycle (Increment 2).** Trigger (launch/foreground/debounced edit/network return/manual) → `SyncEngine` actor pushes dirty records in batches of 100, clearing `isDirty` only when `updatedAt` is unchanged since the snapshot → pulls pages by `server_seq` → for each row compares with local by `(updatedAt, deviceID)`: newer remote replaces local (and clears dirty); remote older than local leaves local dirty for next push; remote tombstone sets local `deletedAt`; unknown collections ignored with a log-free counter → cursor saved per user → status published to UI.
   *Failure path:* transport/5xx keeps dirty flags and cursor, shows "Sync failed — Retry"; 401 pauses; push is idempotent by primary key + LWW trigger, so retries never duplicate.
7. **Account deletion (Increment 2).** Settings → Delete account → confirmation sheet → calls Edge Function with current JWT → on 200 signs out, clears Keychain session, clears `lastAccountID`/cursor, asks "Erase data on this device too?" (wipe local store or keep as guest data) → on failure shows error and changes nothing.
8. **Reminder action (Increment 3).** Notification action → app delegate handler → resolves habit/dose and `dayKey` from identifier → `CheckInService` / medication service records the result for that date (no-op if already completed) → cancels snoozes → refreshes widgets. Medication creation requests notification authorization via `ReminderAuthorizationController` when status is `.notDetermined`, and `MedicationsView` surfaces a `.denied` banner linking to Settings. Reconciliation in `RootView` and `RemindersCoordinator` runs on launch (`configure()`), foreground (`scenePhase == .active`), habit reminder/digest/content-privacy setting changes, non-`.ignored` notification actions, every successful medication mutation (create/edit/pause/resume/delete/dose log via `MedicationMutationCoordinator` in the medication views/sheets), and on the shared `.habitoDataDidChange` notification posted after backup import, sync pull that applied records, merge/discard sign-in, local-data wipe and check-in mutations, building a 7-day plan (≤ 60 requests), cancelling stale identifiers and adding changed ones.
9. **Export / import (Increment 2).** Export collects active rows for shipped collections into the versioned archive, writes it to a temporary file and opens the share sheet after the plaintext warning. Import decodes and validates into DTOs first; invalid → error list, nothing written; valid → Merge (by id, newer `updatedAt` wins) or Replace (transactional local wipe + insert) → all inserted/updated rows marked dirty → sync.
10. **IFCT seed build (Increment 4, dev-time).** `node scripts/ingest-ifct.mjs` fetches pinned `@ifct2017/compositions@2.0.9` tarball (or reads the lockfile-pinned cache), parses the `;`-delimited CSV, asserts 528 foods with sane ranges and required columns (energy kcal, protein, carbs, fat, fibre), writes `foods.json` with source metadata + SHA-256, and `--check` exits non-zero on drift. No runtime network or npm.

## Alternatives considered

| Option | Why not |
|---|---|
| CloudKit + SwiftData native sync instead of Supabase | Requires iCloud entitlement and an Apple ID identity, is not available reliably on free provisioning, and gives the builder no ownable project or email/password account. |
| Typed relational tables per entity instead of one `records` JSONB table | More migrations, policies, triggers and indexes per module, with drift between SwiftData and SQL; the generic row keeps LWW and RLS in one reviewed place. Server-side per-field constraints are traded for collection/ID/size checks plus client validation. |
| Realtime subscriptions / per-op mutation log instead of cursor pull of LWW rows | Realtime is excluded by the requirements and costs complexity/battery; a pull cursor over LWW rows converges identically after offline use. |
| Server-assigned timestamps or hybrid logical clocks for LWW | Client `updatedAt` gives intuitive offline "latest edit wins" and needs no clock-sync protocol; clock skew is accepted and tie-broken by device id. |
| Local Swift package `HabitoCore` instead of shared-folder target membership | The Xcode 27 JSON project's package-reference schema is unverified; folder membership compiles the same `Shared/` sources into app/tests/widgets now with zero project-format risk. Revisit if a package is later needed. |
| GRDB/SQLite or Core Data instead of SwiftData | GRDB adds a third-party dependency; Core Data is heavier; SwiftData is system-native, iOS 18-ready, `@Query`-reactive, and its CloudKit integration is not needed. Its limits (no unique constraints, careful migrations) are handled by app-level identity and versioned schemas. |
| Tests run against the app target / hosted test bundle | A hostless `HabitoCoreTests` bundle compiles `Shared/` directly and runs fast without launching the app or simulator UI; XCUITest covers integration through the running app. |
| Local notifications scheduled a full month ahead | iOS keeps at most 64 pending requests; a rolling 7-day plan capped at 60 stays within the limit while remaining simple. |
| Third-party Markdown UI library or custom HTTP client | SwiftUI's `AttributedString(markdown:)` + `URLSession` cover v1 needs; the project's dependency rule allows only `supabase-swift`. |
| Firebase/Firestore or a bundled backend | User chose each builder's own Supabase project; Firestore adds Google SDKs and no SQL RLS. |
| Curated ready-to-eat Indian dish database instead of full IFCT | User chose the full IFCT 2017 ingredient dataset; household measures bridge the usability gap and grams remain editable. |
| Two separate mood values (Journal mood and Body mood) | Creates conflicting sources for one daily 1–5 value; single `BodyMetric(kind: mood, dayKey)` is shared by both screens. |

## Risks

| Risk | Likelihood | Impact | Mitigation | Ticket |
|---|---|---|---|---|
| Hand-editing the Xcode 27 JSON project (targets, entitlements, xcconfig) breaks the project | medium | blocks every build | Minimal structural edits; validate with `xcodebuild -list`, build and tests after each change; use synced-folder membership so later tickets add files without project edits | T-01 |
| SwiftData + Swift 6 concurrency friction (MainActor default, model actors) | medium | compile errors, flaky tests | UI and services on main context; pure `nonisolated` engines on value snapshots; sync/import work in a dedicated actor in Increment 2; tests pin clocks | T-02, T-05 |
| Streak/date math bugs across DST, time zones and week boundaries | high | wrong streaks/rates shown as fact | Pure engine, ISO Monday weeks, injected calendar/clock/dayKey, exhaustive unit tests with DST/time-zone fixtures, E2E spot checks | T-03, T-08 |
| Deterministic-ID collision/wrong merge or duplicate check-ins | low | data corruption after sync | Namespaced UUIDv5 helpers with unit tests; composite server key; one row per habit+date; sync integration tests in Increment 2 | T-02 (and Inc 2) |
| UX/design falls below native Apple bar or fails accessibility | medium | unusable for VoiceOver/large text; weak product | Design tokens from system styles, SwiftUI design skills in contracts, accessibility criteria per UI ticket, E2E audit (AX5, VoiceOver labels, dark, iPad) | T-01, T-05, T-07, T-08 |
| iOS 18–25 fallback not runtime-tested (no iOS 18 simulator runtime) | medium | hidden visual bug on older devices | Availability guards for every iOS 26 API; custom glass limited to one surface with material fallback; verified by build + 26.5 simulator + review; note in README | T-01, T-08 |
| IFCT transcription or unit error (kcal vs kJ, per-100 g) | medium | misleading nutrition data | Automated ingest from pinned dataset with no manual retyping; assertions on 528 count, ranges and spot-check values; meta source + hash; per-entry source notes for household measures | Inc 4 |
| Open Food Facts downtime/rate limits/incomplete products | medium | barcode/search fails | Timeouts, local cache, explicit incomplete-data handling, manual barcode and custom-food fallbacks, allowlisted host, attribution | Inc 4 |
| Secrets (service role, keys) committed | medium | cloud data exposure | `Local.xcconfig` gitignored from T-01; placeholders in example; service role only in Edge Function env; secret scan evidence in security tickets | T-01, T-09, Inc 2 |
| Local data loss through delete/import/migration | low | user loses history | Soft deletes, export/import round-trip tests, Replace confirmation, versioned schema with additive migrations | T-02 (and Inc 2) |
| Sync divergence or lost edits on conflict | medium | wrong or missing data across devices | Server LWW trigger + client LWW apply, deterministic IDs, tombstones, two-client integration tests, idempotent push | Inc 2 |
| Account deletion leaves auth user or rows behind | low | privacy/compliance failure | FK cascade on `user_id`, Edge Function tests for 401/self-only/row removal, security review | Inc 2 |
| Notification scheduling errors or 64-request cap | medium | missed/duplicate reminders | Rolling 7-day plan ≤ 60, deterministic identifiers, reconciliation tests and simulator notification checks | Inc 3 |
| App Group + widget signing issues on free provisioning | medium | widgets fail on device | App Groups supported on free accounts; app group id overridable via xcconfig; README steps; simulator + device check | T-01, Inc 3 |
| Health/cycle data sensitivity mishandled | medium | privacy harm, trust loss | Local-first, RLS, no analytics, no fertility claims, prediction disclaimer, lock + content privacy, no content in logs | T-09, Inc 3, Inc 5 |
| Performance degradation with large history | medium | slow Today/insights | Date-scoped fetches and indexes; perf tests at 100 habits / 10,000 check-ins; pagination in history queries | T-02, T-03, T-08 |
| Builder cannot build/install from README (bundle id/team/Supabase setup) | medium | source distribution fails its goal | xcconfig example, guest-mode default, step-by-step README for free/paid Apple ID, clean-clone verification | T-10 (and Inc 6) |
| Scope breadth (six health domains + surfaces) slips delivery | high | no shippable product for long | Six increments each ending in a Ship gate; Increment 1 is a complete local habit tracker; non-goals explicit; later increments detailed only when reached | Launch, all increments |

## Security and privacy

High risk: authentication, personal/sensitive health data (cycle, medications, journal, habits), and cloud sync across tenants. The threat model covers full v1; Increment 1 exercises local-store and secret-hygiene rows, later increments exercise the cloud/mobile-surface rows through their own security tickets.

### Assets

- Health, cycle, medication, journal, habit and check-in content (most sensitive; special-category-like health data).
- Account credentials and session tokens; Supabase service-role key.
- Data integrity (streaks, adherence, cycle predictions, medication logs).
- Availability of the user's own data on device and in their project.

### Actors

Anonymous internet caller (anon key only); authenticated user (legitimate tenant); another tenant (malicious authenticated user); device thief / shoulder surfer; network attacker; compromised dependency (npm dev data, Supabase SDK, Xcode tooling); project insider/log reader (builder as project owner, Supabase logs).

### Entry points and trust boundaries

1. Local store (App Group container) written from UI, widgets, intents, notification actions, import files, sync pull.
2. Auth endpoints (sign-up, sign-in, reset, refresh) over TLS via supabase-swift.
3. PostgREST `records` endpoint (anon key + user JWT), push upsert and pull select.
4. Edge Function `delete-account` (user JWT → service-role admin action).
5. Outbound Open Food Facts HTTPS requests + camera barcode input (Increment 4).
6. Export/import JSON files crossing via share sheet / document picker.
7. Build-time config: `Local.xcconfig` → Info.plist; git repository/history.
8. Dev-time IFCT ingest from npm tarball → committed seed resource.
9. OS surfaces: notifications, widgets, lock screen, app switcher, logs.

### Abuse cases and mitigations

| Entry point | Actor / abuse | Mitigation | Built by |
|---|---|---|---|
| Local store | Device thief reads data or app-switcher snapshot | iOS data protection (`completeUntilFirstUserAuthentication`); optional Face ID/Touch ID + passcode app lock; privacy cover in app switcher; no habit/health content in logs | T-01/T-02, T-09, Inc 3 |
| Local store | Malicious/oversized imported JSON or intent parameters | Typed decoding, schema version check, count/size/string limits, validation before writes; Replace requires explicit confirmation; local store is user-scoped only | Inc 2, Inc 3 |
| Local store | Widget/intent crosses into app data | App Group container is scoped to the same team's apps; intents validate habit/amount and call the same services | Inc 3 |
| Auth | Credential stuffing, user enumeration, weak passwords | Supabase Auth KDF/session handling (platform mechanism), password min 8 chars, generic non-revealing error messages, confirmation/reset email flows | Inc 2 |
| Auth | Token theft from logs/preferences | Keychain-only session storage, no token logging, sign-out clears session, 401 pauses sync | Inc 2 |
| PostgREST `records` | Anonymous reads/writes | RLS enabled; all policies `to authenticated` with `auth.uid()`; no anon policy; tests prove zero rows/denied writes | Inc 2 |
| PostgREST `records` | Tenant B reads/changes tenant A rows or forges `user_id` | Composite PK `(user_id, …)`; select/update `using user_id = auth.uid()`; insert/update `with check user_id = auth.uid()`; no client delete policy; pgTAP tests with two users + anonymous | Inc 2 |
| PostgREST `records` | Oversized/malformed payload, collection flooding | Collection regex check, 128 KB data size check, column length checks, per-user row ownership limits blast radius; Supabase default rate limits; client validates before push | Inc 2 |
| PostgREST `records` | Stale write overwrites newer data | Trigger returns `old` for older `(updated_at, device_id)`; client applies remote LWW only when newer; integration tests | T-02 (identity), Inc 2 |
| Edge Function `delete-account` | Unauthenticated or cross-user deletion | Derives user id only from verified JWT (`auth.getUser`); accepts no target id; 401 on missing/invalid token; test proves only caller's auth user and rows are removed | Inc 2 |
| Edge Function | Service-role key exfiltration | Service role only in function environment variables; never sent to clients, never logged; function returns generic errors; code lacks any echo path | Inc 2 |
| Build config / repo | Secrets committed (service role, personal keys) | `Local.xcconfig` gitignored; example has placeholders only; anon key is the only client credential; secret scan + history check in security tickets | T-01, T-09, Inc 2 |
| Export file | Plaintext health data leakage | Only created on explicit action after plaintext warning; shared via system share sheet by user choice; never written to App Group or logs | Inc 2 |
| Open Food Facts / camera | Malicious response, SSRF, excess permission | Fixed allowlisted HTTPS host, system TLS, bounded decoding, values treated as data; camera requested only on scan action; denial explained; only search term/barcode leaves the device (disclosed in README) | Inc 4 |
| Notifications / widgets | Sensitive names visible on lock screen | Content privacy toggle shows generic text/counts in widgets and banners; user controls iOS lock-screen settings; device-local setting | Inc 3 |
| Dev ingest | Compromised npm package version | Version pinned; tarball resolved from the pinned lockfile; generated seed committed and reviewed; runtime has no npm dependency; audit recorded | Inc 4 |
| OS logs | Sensitive content in logs/errors | `OSLog` with `.private` for any user-derived value or no logging at all; error messages use fixed safe text; security review greps for logging | T-09, Inc 2 security |

### Open follow-ups (T-17 security audit & wiring)

- Wire `supabase-swift` into `habito.xcodeproj/project.xcproj` (currently `SupabaseAuthClient` is `#if canImport(Supabase)` gated) and wire a production `SupabaseSyncTransport` into `AccountSyncCoordinator.syncNow()`.
- Update `SupabaseAuthClient.init?(environment:)` to reuse `environment.supabaseURL` (avoiding duplicate URL construction and enforcing loopback-only `http://`).
- Validate pulled remote payloads in `SyncEngine` against domain rules (`HabitValidator`) before applying.
- Add a clock-skew guard for client timestamps in LWW sync.
- Pin the `jsr:@supabase/supabase-js@2` specifier in `supabase/functions/delete-account/index.ts` to an exact version.

### Open follow-ups (Increment 4)

- Introduce a `HabitoSchemaV2` lightweight migration plan when the next schema change ships (currently Diet, Body, and Increment 6 models are registered directly in `HabitoSchemaV1`).
- ~~Add payload normalization in `ExportArchiveService.validatePayload` for imported archives.~~ **Done in Increment 5** (`validated()` normalized payloads in `ExportArchiveService`).
- Verify the downloaded npm tarball SHA-256 hash *before* extraction in `scripts/ingest-ifct.mjs`.
- ~~Clear `OFFCacheStore.shared` when `wipeAllUserData` runs.~~ **Done in Increment 5** (`wipeAllUserData` triggers `OFFCacheStore.shared.removeAll()` asynchronously; awaiting completion is tracked under Increment 5 follow-ups).

### Open follow-ups (Increment 5)

- Add optional future-date validation on imported and synced records.
- Review `LogWaterIntent` numeric return value under Content Privacy mode.
- Await `OFFCacheStore.shared.removeAll()` completion inside `wipeAllUserData`.
- Apply uniform `isFinite` guards across unit formatters.

### Open follow-ups (Increment 6 / T-50 security review)

- Surface fixed safe messages instead of `error.localizedDescription` in `JournalTagsSheet` and `JournalView` alerts.
- Review `MED_DOSE` notification action options (`.authenticationRequired` if lock-screen gating is desired over quick-action convenience).

### Data classification, retention and least privilege

- Sensitive: all health/cycle/journal/habit content and tokens. Stored locally in the protected App Group container; in cloud only in the user's own Supabase project's `records` table behind RLS. Never sent to analytics (none exist). Only search terms/barcodes leave for Open Food Facts.
- Tokens: Keychain only (supabase-swift); never UserDefaults, logs, tickets or error strings.
- Retention: tombstones retained locally and in `records` for sync correctness; account deletion removes all server rows (FK cascade) and auth user; local data optionally wiped; export files are user-owned temporary files.
- Least privilege: anon key public; user JWT only for own rows; service role only in Edge Function runtime; function has no user-supplied identifiers.
- Dependencies: Increment 1 none; Increment 2 `supabase-swift` pinned; Increment 4 `@ifct2017/compositions` pinned dev-time; audit (`npm audit`/OSV) recorded in security tickets.

## Test strategy

| Requirement | Layer | Notes |
|---|---|---|
| R-1 Platform, shell, local-first | unit, UI, e2e, manual | T-01 build/adaptive shell; T-05 empty state + templates; T-08 iPhone/iPad journeys, offline run; AC-1.4 availability/build check + 26.5/27.3 sim (iOS 18 fallback reviewed) |
| R-2 Accessibility, appearance, design | UI/e2e, review | T-01 tokens/contrast/appearance; UI tickets identifiers+labels+44pt; T-08 AX5 + dark + VoiceOver-label queries + iPad; contrast/reduce-motion by code review + previews |
| R-3 Habit kinds, schedules, editing | unit, UI, e2e | T-02 validation/schedule rules; T-04 UI tests for each kind, validation errors, edit/delete, step reorder; T-08 journey |
| R-4 Routine groups | unit, UI, e2e | T-02 model/repo rules; T-04 group CRUD/assignment; T-05 grouped Today sections; T-08 journey |
| R-5 Today and check-ins | unit, high-risk QA, UI, e2e | T-02 service rules (binary/quantity/quit/step/notes/future reject); T-05 UI tests all kinds + templates; xf-qa independent proof on T-05; T-08 |
| R-6 History and backfill | unit, UI, e2e | T-02 future rejection; T-06 calendar states, past edit, disabled future; T-08 |
| R-7 Streaks, completion, insights | unit, UI, e2e | T-03 engine tests per kind/schedule incl. DST, Monday weeks, rates, best streak, re-evaluation; T-07 UI + 30-day grid; T-08 |
| R-8 Settings | UI, e2e | T-01 appearance + About; T-08 persistence and section visibility as increments ship |
| R-9 Accounts and guest lifecycle | unit, integration, e2e, security | Inc 2: AuthService validation/error mapping, merge/sign-out banner UI tests, local Supabase auth tests, password reset deep link, delete-account flow; guest-mode build proven by T-10/Inc 6 clean-clone check |
| R-10 Offline-first sync | unit, integration, contract, e2e | Inc 2: LWW/id mapping tests, pgTAP + two-client push/pull/convergence/tombstone/idempotency/401/offline, 1,000-record timing, UI sync status |
| R-11 Export and import | unit, e2e | Inc 2: archive codec round-trip, validation failures, merge/replace semantics, UI share/picker flows |
| R-12 Reminders and digest | unit, UI, integration, e2e | Inc 3: plan builder (7-day, cap 60, schedule/quit/X-week rules), category/action handler via service, reconciliation cancellation, permission-denied UX, digest settings/times; simulator notification checks |
| R-13 Widgets, Control Center, Shortcuts | unit, UI, e2e | Inc 3 (Today progress + habit/summary intents), Inc 5 (Log water), Inc 6 (Append journal): intent service tests, widget snapshot/preview checks + simulator widget E2E where feasible, Shortcuts invocation via intent tests |
| R-14 Privacy lock and content privacy | unit, UI, e2e, manual | Inc 3: lock state machine tests with mock LAContext, simulator biometric enrollment E2E, snapshot cover, privacy toggle widget/notification text; real device manual |
| R-15 IFCT and food search | unit, contract, UI, manual | Inc 4: ingest `--check` hash + 528 assertions, search latency/index tests, measure conversion tests, OFF client fixture tests (search/barcode/errors), custom food CRUD, manual live OFF + camera device check |
| R-16 Food logging, meals, goals | unit, UI, e2e | Inc 4: nutrition math + snapshot isolation tests, diary UI tests per meal/date/goals/blocked future, persistence/sync/export |
| R-17 Body metrics | unit, UI, e2e | Inc 5: unit conversion, one-per-day identity, water accumulation, mood shared record, chart data/empty states, history edit |
| R-18 Workouts | unit, UI, e2e | Inc 5: validation, weekly aggregation (Mon–Sun), history edit/delete, unit conversion |
| R-19 Menstrual cycle | unit, UI, e2e | Inc 5: period-run/cycle-length/prediction tests (0/1/2+ starts, 3-cycle average, rounding), calendar states, disclaimer text, no-fertility content check |
| R-20 Medications and supplements | unit, UI, integration, e2e | Inc 6: schedule/dose identity, adherence windows/pause, Taken/Skipped actions, reminders reconciliation, digest inclusion |
| R-21 Journal | unit, UI, e2e | Inc 6: entry save/delete-empty, tags uniqueness, mood shared with body metric, Markdown preview, search matching/empty, day picker |
| R-22 Security, privacy, data lifecycle | security, integration, contract, review | T-09 local store/logging/secrets for Inc 1; Inc 2 RLS/Edge Function/secret scan/network allowlist; Inc 3 lock/privacy; Inc 6 final review; export warning and camera permission reviewed in their increments |
| R-23 Build, docs, distribution | e2e/manual, review | T-10 Inc 1 README/LICENSE/ADRs/architecture and clean-clone guest build; Inc 6 full README free/paid install + Supabase setup + attribution + ingest `--check`; repo public check |

E2E journeys:

- **Increment 1 (T-08, XCUITest on iPhone 18 Pro 27.3 + iPad Pro 11-inch 27.3, plus iPhone 17 Pro 26.5 smoke):** first-launch empty state and starter templates; create binary/quantity/quit/routine habits and a group, assign/reorder; check in binary, quantity (+ increment, exact, target), quit (clean, slip), routine (partial then all steps); add note; uncheck/undo; History past-date edit and future disabled; Insights values for each kind; edit schedule re-evaluates insights; delete habit confirmation; appearance switch and persistence across relaunch; group sections on Today; accessibility audit (AX5 launch, VoiceOver labels, dark appearance); iPad sidebar navigation and rotation.
- **Increment 2:** sign-up with email confirmation via local Mailpit; merge guest data; two clients (two simulators/fresh installs) sync and converge; offline edit then reconnect; conflict LWW; delete propagates; sign-out banner and local use; export → replace round-trip; delete account (local wipe and keep).
- **Increment 3:** enable reminders and receive scheduled notification; Mark done / Mark clean / Snooze actions; permission denied; digest settings; Home/Lock Screen widgets and interactive binary check-in; Control Center Today progress; Shortcuts check-in/summary; Face ID lock on launch/resume, app-switcher cover, content privacy text.
- **Increment 4:** offline IFCT search and log with household measure; custom food CRUD and logging snapshot; barcode manual entry and OFF fixture/fallback; meals, goals, past-date edit, future blocked; persistence.
- **Increment 5:** log weight/water/sleep/mood, unit toggle, charts empty/populated; workout add/edit/delete and weekly summary; cycle log, calendar, prediction with 2+ starts, disclaimer; Log water control/intent.
- **Increment 6:** medications create/schedule, Taken/Skipped, adherence, pause, reminder actions, digest inclusion; journal entry Markdown preview, tags, mood synced with Body, search, day picker; Append journal intent; full-docs clean-clone check.

High-risk `build` tickets (T-02, T-05, and their later equivalents) receive independent `xf-qa` proof before review; T-09 and later `security` tickets record independent reviews and scans.

## Rollout and rollback

- Release 1.0 is source-distributed; no existing production data or API consumers. Increments land sequentially on `main` via `xf/habito-v1/integration` (one PR per increment, merged after its Ship gate). The app stays runnable after every increment.
- Supabase migrations (Increment 2) are additive and forward-only: `0001_records.sql` (table, sequence, index, hardened LWW trigger, RLS, explicit grants); applied by `npx supabase db push` or SQL editor; rollback on a personal project is dropping the table/function or reverting to a backup; README documents it.
- Feature exposure uses the static `AppSection`/module availability list (no remote flags): all 5 destinations (`Today`, `Health`, `Journal`, `Insights`, `Settings`) and all Settings sections are shipped and visible in v1.
- Watch for: SwiftData migration failures (additive schemas only), sync error logs surfaced in UI, accessibility regressions in E2E. No hosted CI to watch.
- Rollback: revert the increment branch (git revert of its merge commits) and redeploy nothing on device; cloud data remains owned by each builder and is not destroyed by reverting app code.

## One-way doors

- ADR-0001: iOS 18 floor, Swift 6 mode, Xcode 27 JSON project and `Shared/`-folder architecture — T-01.
- ADR-0002: SwiftData in the App Group container as local source of truth with explicit sync metadata and versioned schema — T-01/T-02.
- ADR-0003: Deterministic UUIDv5 day-record identity and soft-delete tombstones with LWW `(updatedAt, deviceID)` — T-02 (schema fixed now, server from Increment 2).
- ADR-0004: Generic `records` JSONB table with RLS, LWW trigger and sequence cursor pull — Increment 2.
- ADR-0005: Official `supabase-swift` as the only runtime dependency — Increment 2.
- ADR-0006: Account deletion through the `delete-account` Edge Function with service role server-side — Increment 2.
- ADR-0007: Bundled IFCT 2017 seed from pinned `@ifct2017/compositions` + ingest script + curated household measures — Increment 4.
- ADR-0008: Native Liquid Glass system-first visual system with one accent and material fallback; no third-party UI kit — T-01.
- ADR-0009: Versioned `.habito.json` export archive contract (schemaVersion 1, merge/replace semantics) — Increment 2.
