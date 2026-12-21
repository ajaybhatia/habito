# Habito

A local-first habit and health tracker for iPhone and iPad, built with SwiftUI and SwiftData. Runs without an account or network connection; cloud sync (planned for Increment 2) uses your own Supabase project.

## Increment 1 scope (shipped)

- **Habit tracking**: binary, quantity, quit (clean/slipped), and checklist routine habits with daily, specific-weekday, or times-per-week schedules.
- **Routine groups**: create, rename, reorder, and assign habits into sections on Today.
- **Today timeline**: check in across all habit kinds, log notes (binary, quantity, quit; routine notes deferred to follow-up), undo/uncheck (soft delete), and start from starter templates on first launch.
- **History & backfill**: month calendar with completion marks and past-day check-in editing. Future dates are disabled in the UI and rejected by store services.
- **Insights**: current and best streaks, 7-day and 30-day completion rates, and a 30-day completion grid computed with Monday–Sunday ISO weeks in device-local time.
- **Adaptive shell & accessibility**: tab bar on iPhone, `NavigationSplitView` sidebar on iPad; System, Light, and Dark appearance; VoiceOver labels, Dynamic Type, 44×44 pt targets, and Reduce Motion support.
- **iOS 18+ with Liquid Glass fallback**: iOS 26+ APIs are guarded with `if #available(iOS 26.0, *)` and fall back to standard system materials on iOS 18–25.
- **Zero third-party runtime dependencies** and no network requests.

## Roadmap

Later increments build on the same local SwiftData store and shared service layer:

- **Increment 2 — Accounts, sync & backup (planned)**: optional Supabase email/password auth, offline-first sync via a single `public.records` table with RLS and last-write-wins trigger, `delete-account` Edge Function, versioned JSON export/import.
- **Increment 3 — Reminders, widgets & lock (planned)**: rolling 7-day local notifications and digests, Home/Lock Screen widgets, Control Center control, App Intents/Shortcuts, biometric app lock, lock-screen content privacy.
- **Increment 4 — Indian food & diet (planned)**: ICMR-NIN IFCT 2017 bundled seed with household measures, Open Food Facts search and barcode lookup, custom foods, meal diary, daily macro goals.
- **Increment 5 — Body, workouts & cycle (planned)**: weight, water, sleep, and mood metrics, workout logging, menstrual cycle tracking and prediction.
- **Increment 6 — Medications, journal & polish (planned)**: medication schedules and adherence, Markdown journal with tags and search, final v1 docs and polish.

## Requirements

- **Xcode**: 27.3 or newer (uses Xcode 27 JSON project format `habito.xcodeproj/project.xcproj`).
- **Swift**: 6.0 language mode (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`).
- **Deployment floor**: iOS 18.0 (`TARGETED_DEVICE_FAMILY = 1,2` — iPhone and iPad).
- **Simulators**: installed runtimes used for verification are iOS 27.3 (`iPhone 18 Pro`, `iPad Pro 11-inch (M5)`) and iOS 26.5 (`iPhone 17 Pro`).
- **Device**: iPhone or iPad running iOS 18.0 or later for on-device install.
- **Supabase**: not required in Increment 1 (planned as optional from Increment 2).

## Repository layout

| Path | Purpose |
|---|---|
| `Shared/` | Platform-light domain layer compiled into `habito` and hostless `HabitoCoreTests` (and widgets from Increment 3). Contains `Support/`, `Models/`, `Schedule/`, `Store/`, `Stats/`. |
| `habito/` | SwiftUI app target: `App/` shell, `DesignSystem/` tokens and shared views, `Features/` (`Today`, `Habits`, `History`, `Insights`, `Settings`). |
| `Config/` | `Shared.xcconfig` defaults and `Local.xcconfig.example` template. `Local.xcconfig` is gitignored. |
| `HabitoCoreTests/` | Hostless unit test suite using Swift Testing (`import Testing`, `@Test`, `#expect`). |
| `HabitoUITests/` | XCUITest end-to-end suite targeting `habito`. |
| `scripts/` | Local verification script (`verify.sh`). |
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

// Unused in Increment 1; optional from Increment 2 onward (omit "https://" — .xcconfig treats "//" as a comment):
HABITO_SUPABASE_HOST =
HABITO_SUPABASE_ANON_KEY =
```

> Never commit `Config/Local.xcconfig`, team IDs, service-role keys, or other secrets. `Local.xcconfig` is listed in `.gitignore`.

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

### What is not automatically verified in Increment 1

- **iOS 18 runtime**: no iOS 18 simulator runtime is installed in the development environment (available: iOS 26.5, 27.0, 27.2, 27.3). The iOS 18–25 fallback path is verified by `#available(iOS 26.0, *)` guards, iOS 26.5 builds/smoke tests, and code review.
- **Physical device signing & file protection**: not part of the automated loop; verified manually.
- **Hosted CI**: intentionally absent (no GitHub Actions or other CI workflows).

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Product Requirements Document (PRD)](docs/PRD.md)
- [Architecture Decision Records (ADRs)](docs/adr/)

## License

MIT License — see [LICENSE](LICENSE). Copyright (c) 2026 Ajay Bhatia.
