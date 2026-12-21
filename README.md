# Habito

A local-first habit and health tracker for iPhone and iPad, built with SwiftUI and SwiftData. Runs without an account or network connection; optional cloud sync (Increment 2) targets your own Supabase project.

## Shipped scope

### Increment 1 — Core habit tracker (shipped)

- **Habit tracking**: binary, quantity, quit (clean/slipped), and checklist routine habits with daily, specific-weekday, or times-per-week schedules.
- **Routine groups**: create, rename, reorder, and assign habits into sections on Today.
- **Today timeline**: check in across all habit kinds, log notes (binary, quantity, quit; routine notes deferred to follow-up), undo/uncheck (soft delete), and start from starter templates on first launch.
- **History & backfill**: month calendar with completion marks and past-day check-in editing. Future dates are disabled in the UI and rejected by store services.
- **Insights**: current and best streaks, 7-day and 30-day completion rates, and a 30-day completion grid computed with Monday–Sunday ISO weeks in device-local time.
- **Adaptive shell & accessibility**: tab bar on iPhone, `NavigationSplitView` sidebar on iPad; System, Light, and Dark appearance; VoiceOver labels, Dynamic Type, 44×44 pt targets, and Reduce Motion support.
- **iOS 18+ with Liquid Glass fallback**: iOS 26+ APIs are guarded with `if #available(iOS 26.0, *)` and fall back to standard system materials on iOS 18–25.
- **Zero third-party runtime dependencies** and no network requests in guest mode.

### Increment 2 — Accounts, sync & backup (shipped)

- **Offline guest mode**: remains the default with empty `HABITO_SUPABASE_HOST` / `HABITO_SUPABASE_ANON_KEY`; all habit tracking and `.habito.json` backup/restore work without an account or network.
- **Auth & account UI**: `AuthService`, Keychain-backed `KeychainSessionStore` (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), `AuthSheet`, `PasswordResetSheet`, `SignInMergeSheet`, `SignedOutBanner`, deep-link handling for `habito://today`, `habito://auth/confirm`, and `habito://auth/reset`, and Settings sections (`AccountSection`, `SyncSection`, `BackupSection`).
- **Sync engine**: actor-based `SyncEngine` with FK-safe push batching (`100`), cursor-paged pull (`500`), debounce (`>= 1s`), and LWW `(updatedAt, deviceID)` matching Postgres `COLLATE "C"`, backed by `SyncCursorStore` and `SyncTransport` / `InMemorySyncTransport`.
- **Supabase backend artifacts**: `supabase/config.toml`, hardened `supabase/migrations/0001_records.sql` (RLS, LWW trigger, monotonic `records_seq`, explicit grants), `supabase/tests/0001_records_rls_lww_test.sql` (pgTAP), and `supabase/functions/delete-account/index.ts`.
- **Versioned backup & restore (`.habito.json`)**: `HabitoExportArchive` (`format = "habito-export"`, `schemaVersion = 1`) with validation limits (50 MB max, 100k per collection, 250k total), plaintext warning, and SwiftUI `.fileExporter`/`.fileImporter` (Merge or Replace with confirmation).

### Increment 3 — Reminders, widgets & lock (shipped)

- **Reminders & Digest**: rolling 7-day local notification plan capped at 60 pending requests (`ReminderPlanBuilder`, `ReminderScheduler`), morning/evening digest defaults (`08:00` / `20:00`), 1-hour snooze, actionable **Mark done** / **Mark clean** responses (`ReminderActionHandler`), and `RemindersCoordinator` acting as `UNUserNotificationCenterDelegate` (reloading widget timelines after non-`.ignored` actions and on Content Privacy changes).
- **App Lock & Content Privacy**: biometric/passcode lock via `AppLockController` and `LocalAuthenticationClient`, `PrivacyLockCoverView`, `AppSwitcherCoverView`, `ContentPrivacyRedactor` for lock-screen/widget/intent redaction, and `NSFaceIDUsageDescription` in `habito/App/Info.plist`. `RootView` unmounts `mainShell` whenever locked or showing the app-switcher cover.
- **Widgets & Control Center**: `HabitoWidgets` app extension (`$(HABITO_BUNDLE_ID).widgets`, App Group `group.com.ajaybhatia.habito`) providing Home/Lock Screen widgets, interactive binary check-in (`ToggleBinaryHabitWidgetIntent`), and Control Center `TodayProgressControl`.
- **Shortcuts & App Intents**: `CheckInHabitIntent`, `UndoCheckInIntent`, `GetTodaySummaryIntent`, and `HabitoShortcutsProvider` backed by `HabitIntentService` sharing the same local SwiftData store and validation rules.

> **Current integration limitations (honesty note):**
> - `supabase-swift` is **not** yet added to `habito.xcodeproj/project.xcproj`, so `SupabaseAuthClient` is gated behind `#if canImport(Supabase)` and the project currently builds with zero resolved SPM dependencies.
> - No production `SupabaseSyncTransport` is wired in `AccountSyncCoordinator.syncNow()` yet.
> - **Intentional Increment 3 usability trade-offs**: `HabitEntityQuery` surfaces habit names in the Shortcuts picker, and App Lock does not gate widget toggles or App Intents mutations so quick check-ins remain usable from Home Screen and Shortcuts.

## Roadmap

Later increments build on the same local SwiftData store and shared service layer:

- **Increment 4 — Indian food & diet (planned)**: ICMR-NIN IFCT 2017 bundled seed with household measures, Open Food Facts search and barcode lookup, custom foods, meal diary, daily macro goals.
- **Increment 5 — Body, workouts & cycle (planned)**: weight, water, sleep, and mood metrics, workout logging, menstrual cycle tracking and prediction.
- **Increment 6 — Medications, journal & polish (planned)**: medication schedules and adherence, Markdown journal with tags and search, final v1 docs and polish.

## Requirements

- **Xcode**: 27.3 or newer (uses Xcode 27 JSON project format `habito.xcodeproj/project.xcproj`).
- **Swift**: 6.0 language mode (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`).
- **Deployment floor**: iOS 18.0 (`TARGETED_DEVICE_FAMILY = 1,2` — iPhone and iPad).
- **Simulators**: installed runtimes used for verification are iOS 27.3 (`iPhone 18 Pro`, `iPad Pro 11-inch (M5)`) and iOS 26.5 (`iPhone 17 Pro`).
- **Device**: iPhone or iPad running iOS 18.0 or later for on-device install.
- **Supabase**: optional (not required for offline guest mode or `.habito.json` backup/restore). Local Supabase verification requires Docker and Node.js (`npx`).

## Repository layout

| Path | Purpose |
|---|---|
| `Shared/` | Platform-light domain layer compiled into `habito`, hostless `HabitoCoreTests`, and `HabitoWidgets`. Contains `Support/`, `Models/`, `Schedule/`, `Store/`, `Stats/`, `Auth/`, `Sync/`, `ExportImport/`, `Reminders/`, `Security/`, `Widgets/`, `Intents/`. |
| `HabitoWidgets/` | WidgetKit extension target (`HabitoWidgets.appex`, `$(HABITO_BUNDLE_ID).widgets`) providing Home/Lock Screen widgets, `ToggleBinaryHabitWidgetIntent`, and Control Center `TodayProgressControl`. |
| `habito/` | SwiftUI app target: `App/` shell (including `RemindersCoordinator.swift`), `DesignSystem/` tokens and shared views, `Features/` (`Today`, `Habits`, `History`, `Insights`, `Auth`, `Privacy`, `Settings`). |
| `supabase/` | Local Supabase config (`config.toml`), SQL migrations (`migrations/0001_records.sql`), pgTAP tests (`tests/0001_records_rls_lww_test.sql`), and `functions/delete-account/index.ts`. |
| `Config/` | `Shared.xcconfig` defaults and `Local.xcconfig.example` template. `Local.xcconfig` is gitignored. |
| `HabitoCoreTests/` | Hostless unit test suite using Swift Testing (`import Testing`, `@Test`, `#expect`), including `Auth/`, `Sync/`, `ExportImport/`, `Reminders/`, `Security/`, and `Intents/`. |
| `HabitoUITests/` | XCUITest end-to-end suite targeting `habito`, including `AuthSync/`, `Journeys/Inc2JourneysTests.swift`, and `Journeys/Inc3JourneysTests.swift`. |
| `scripts/` | Local verification script (`verify.sh`, supporting `--ui` and `--supabase`). |
| `docs/` | [ARCHITECTURE.md](docs/ARCHITECTURE.md), [PRD.md](docs/PRD.md), and ADRs in [docs/adr/](docs/adr/). |

Folders under `habito/` and `Shared/` use Xcode 27 target-membership syncing, so adding a Swift file inside an existing member folder does not require editing `project.xcproj`.

## Setup and configuration

### Guest mode (no configuration required)

A clean clone with no `Config/Local.xcconfig` builds for the simulator and launches in local-only guest mode. It makes no cloud calls.

### `Config/Local.xcconfig`

Copy the example file to create your local, gitignored override file:

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

`Config/Shared.xcconfig` provides the tracked defaults:

- `HABITO_BUNDLE_ID = com.ajaybhatia.habito`
- `HABITO_APP_GROUP_ID = group.com.ajaybhatia.habito`
- `DEVELOPMENT_TEAM =` (empty by default)
- `HABITO_SUPABASE_HOST =` (empty by default)
- `HABITO_SUPABASE_ANON_KEY =` (empty by default)

Override them in `Config/Local.xcconfig` with your own values (placeholders shown):

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
HABITO_BUNDLE_ID = com.example.habito
HABITO_APP_GROUP_ID = group.com.example.habito

// Optional Supabase config (omit "https://" — .xcconfig treats "//" as a comment).
// AppEnvironment.supabaseURL prepends "https://" and allows "http://" only for loopback hosts
// (localhost, 127.0.0.1, ::1, [::1]). Leave empty for offline guest mode:
HABITO_SUPABASE_HOST =
HABITO_SUPABASE_ANON_KEY =
```

> Never commit `Config/Local.xcconfig`, team IDs, service-role keys, or other secrets. `Local.xcconfig` is listed in `.gitignore`.

## Supabase setup (optional)

Local Supabase development and database verification require **Docker** and **Node.js (`npx`)**.

Key tracked files:

- `supabase/config.toml`: `project_id = "habito"`, email confirmations enabled, minimum password length `8`, redirect URLs `habito://auth/confirm` and `habito://auth/reset`, and `verify_jwt = true` for `[functions.delete-account]`.
- `supabase/migrations/0001_records.sql`: creates `public.records`, `public.records_seq`, `records_pull_idx`, `public.records_apply_lww()` (`set search_path = ''`, `collate "C"` tiebreak), RLS policies for `authenticated`, and explicit least-privilege grants (`revoke all` + `grant select, insert, update` / `grant usage`).
- `supabase/functions/delete-account/index.ts`: Deno Edge Function (`verify_jwt = true`) that resolves the caller from the verified JWT and deletes the auth user via `SUPABASE_SERVICE_ROLE_KEY` (cascading to `public.records`).
- `supabase/tests/0001_records_rls_lww_test.sql`: pgTAP tests covering RLS and LWW behavior.

Run the local database reset and pgTAP suite via:

```bash
./scripts/verify.sh --supabase
```

## Backup & Restore (`.habito.json`)

Available under **Settings → Backup** in both guest mode and signed-in mode:

- **Plaintext warning**: exported backups are **unencrypted plaintext JSON** containing your habits, notes, and history. Store exported files securely.
- **Export**: uses SwiftUI `.fileExporter` (`HabitoBackupDocument`) to save a versioned `.habito.json` file (`format = "habito-export"`, `schemaVersion = 1`).
- **Import**: uses SwiftUI `.fileImporter` (50 MB maximum archive size, 100k records per collection, 250k total). Files are validated before any store changes and offer **Merge** or **Replace** (with destructive confirmation).

## Build and install

### Simulator (no Apple Developer account needed)

```bash
open habito.xcodeproj
```

Select the `habito` scheme and an iPhone or iPad simulator, then press Run (`⌘R`). Or build from the command line:

```bash
xcodebuild build -project habito.xcodeproj -scheme habito \
  -destination 'generic/platform=iOS Simulator' CODE_SIGN_ALLOWED=NO
```

### Physical device — free Apple ID (Personal Team)

1. In Xcode, sign in with your Apple ID under **Settings → Accounts**.
2. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and set a **unique** `HABITO_BUNDLE_ID` and matching `HABITO_APP_GROUP_ID` (for example `com.<you>.habito` and `group.com.<you>.habito`), plus your Personal Team ID (or choose your Personal Team under **Signing & Capabilities**).
3. Connect your device, select it as the run destination, and run the `habito` scheme.
4. On the device, trust your developer profile under **Settings → General → VPN & Device Management**.
5. Free Personal Team provisioning profiles expire after 7 days; rebuild and re-run from Xcode to renew.

### Physical device — paid Apple Developer account

1. Set `DEVELOPMENT_TEAM` (and optionally a custom `HABITO_BUNDLE_ID` and `HABITO_APP_GROUP_ID`) in `Config/Local.xcconfig`.
2. Let Xcode manage signing automatically (or select your provisioning profile for the app target and its App Group capability).
3. Select your connected device and run the `habito` scheme.

## Running checks

All verification runs locally; there is no hosted CI by design.

```bash
# Build + unit tests (HabitoCoreTests on iPhone 18 Pro, iOS 27.3)
./scripts/verify.sh

# Build + unit tests + UI tests (HabitoUITests)
./scripts/verify.sh --ui

# Build + unit tests + Supabase DB reset & pgTAP tests (requires Docker + Node/npx)
./scripts/verify.sh --supabase

# Validate project structure
xcodebuild -list -project habito.xcodeproj
```

Targeted simulator runs:

```bash
# iPad layout check
xcodebuild test -project habito.xcodeproj -scheme habito \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5),OS=27.3'

# iOS 26.5 compatibility check
xcodebuild build -project habito.xcodeproj -scheme habito \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  CODE_SIGN_ALLOWED=NO
```

### What is not automatically verified or not yet wired

- **`supabase-swift` SPM wiring**: `supabase-swift` is not yet added to `habito.xcodeproj/project.xcproj`; `SupabaseAuthClient` is gated behind `#if canImport(Supabase)` (zero resolved SPM dependencies today), and no production `SupabaseSyncTransport` is wired in `AccountSyncCoordinator.syncNow()` yet.
- **Manual device/simulator checks for Increment 3 surfaces**: real-device Face ID/Touch ID biometric prompts, SpringBoard widget and Control Center rendering, live local notification delivery, and Shortcuts app invocation require manual device or simulator verification.
- **iOS 18 runtime**: no iOS 18 simulator runtime is installed in the development environment (available: iOS 26.5, 27.0, 27.2, 27.3). The iOS 18–25 fallback path is verified by `#available(iOS 26.0, *)` guards, iOS 26.5 builds/smoke tests, and code review.
- **Physical device signing & file protection**: not part of the automated loop; verified manually.
- **Hosted CI**: intentionally absent (no GitHub Actions or other CI workflows).

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Product Requirements Document (PRD)](docs/PRD.md)
- [Architecture Decision Records (ADRs)](docs/adr/)

## License

MIT License — see [LICENSE](LICENSE). Copyright (c) 2026 Ajay Bhatia.
