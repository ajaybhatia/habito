<div align="center">

# Habito

**A local-first habit, health, and journal tracker for iPhone and iPad.**

Built with SwiftUI and SwiftData. Works completely offline with no account required — with optional cloud sync and Gemini-powered food estimation backed by your own Supabase project.

[![Swift 6.0](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Platform](https://img.shields.io/badge/iOS-18.0%2B-007AFF?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/ios/)
[![Devices](https://img.shields.io/badge/Devices-iPhone%20%26%20iPad-5856D6?style=flat-square)](https://developer.apple.com/design/)
[![Supabase](https://img.shields.io/badge/Sync-Supabase%20(Optional)-3ECF8E?style=flat-square&logo=supabase&logoColor=white)](https://supabase.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg?style=flat-square)](LICENSE)

[Features](#features) · [Quick Start](#quick-start) · [Supabase Setup](#optional-supabase-setup) · [Architecture](docs/ARCHITECTURE.md) · [Security & Privacy](#security--privacy) · [Contributing](#contributing)

</div>

---

## Why Habito?

- **Local-first by default.** Launch and use everything immediately in guest mode — zero accounts, zero analytics, zero tracking SDKs, zero network calls.
- **Built for everyday life.** Habits, routines, reminders, widgets, Indian food & diet logging, body metrics, workouts, cycle tracking, medications, and a Markdown journal in one cohesive native app.
- **You own your backend.** Optional accounts, sync, account deletion, and AI meal estimation run against **your own** Supabase project — no vendor lock-in.
- **Accessible & adaptive.** Native tab bar on iPhone, `NavigationSplitView` sidebar on iPad, VoiceOver, Dynamic Type, Reduce Motion, and Light/Dark/System appearance.

---

## Features

### Habits, Routines & Insights
- **4 habit types:** binary (yes/no), quantity, quit (clean/slipped), and multi-step checklist routines.
- **Flexible schedules:** daily, specific weekdays, or times per week, organized into custom **groups**.
- **Today timeline & starter templates:** quick check-ins, notes, undo (soft delete), and one-tap onboarding templates.
- **History & backfill:** month calendar with completion markers and past-day editing (future dates blocked).
- **Insights:** current/best streaks, 7-day and 30-day completion rates, and a 30-day completion grid using Monday–Sunday ISO weeks.

### Reminders, Widgets, Shortcuts & App Lock
- **Local notifications:** rolling 7-day schedule capped at 60 pending requests, morning/evening digests (`08:00` / `20:00`), 1-hour snooze, and actionable **Mark done** / **Mark clean** / **Taken** / **Skipped** actions.
- **Home & Lock Screen widgets + Control Center:** interactive binary check-ins (`ToggleBinaryHabitWidgetIntent`), `TodayProgressControl`, and `LogWaterControl`.
- **Shortcuts & App Intents:** `CheckInHabitIntent`, `UndoCheckInIntent`, `GetTodaySummaryIntent`, `LogWaterIntent`, and `AppendJournalIntent`.
- **App Lock & Content Privacy:** optional biometric/passcode lock, app-switcher cover, `.privacySensitive()` modifiers, and redacted notification/widget/intent previews.

### Diet & Indian Food (Offline + AI)
- **Meal-grouped diary:** Breakfast, Lunch, Dinner, and Snacks with daily calorie and macro goal tracking.
- **Offline food database:** 528 foods from **ICMR-NIN IFCT 2017** (80 household measures) **plus 24 curated cooked Indian dishes** (*Veg Dalia*, *Plain Dalia*, *Poha*, *Upma*, *Khichdi*, *Dal Tadka*, *Moong Dal*, *Chana Masala*, *Rajma*, *Roti*, *Paratha*, *Idli*, *Dosa*, *Paneer Bhurji*, *Masala Oats*, etc. with 37 household measures).
- **Open Food Facts & barcode scanning:** online search and camera barcode lookup with a 30-day local cache and manual barcode fallback.
- **AI meal estimation (optional):** describe homemade dishes in plain language (e.g. `"1 bowl veg dalia"`) via the authenticated `estimate-food` Supabase Edge Function (Gemini). Estimates always open in the **Custom Food editor** for review before saving and logging.
- **Custom foods:** full CRUD with snapshot isolation — editing or deleting a food never changes historical logs.

### Health: Body, Workouts, Cycle & Medications
- **Body metrics:** weight, accumulating water intake, sleep, and mood (synced with Journal) with `kg`/`lb`, `ml`/`L`, and `km`/`mi` toggles and 7/30/90-day Swift Charts.
- **Workouts:** 7 workout types, intensity, optional distance/calories/notes, history, and ISO weekly summary.
- **Menstrual cycle tracking:** flow intensity, symptoms, notes, and 3-cycle rounded-average period prediction (with explicit disclaimer: *"Prediction only — not a method of contraception"*). No ovulation or fertility predictions.
- **Medications & supplements:** dose amounts/units, daily or specific-day schedules, multiple dose times, **Taken** / **Skipped** (with reason & note), pause/resume, 7-day & 30-day adherence, and `MED_DOSE` reminders.

### Journal
- **One Markdown entry per day** (up to 20,000 chars) with plain-text editor and rendered preview (`http`/`https`-only link allowlist).
- **Tags, mood & search:** case- and diacritic-insensitive reusable tags, daily mood synced with Body Metrics, full-text/tag search, calendar day picker, and unsaved-draft discard guard.

### Optional Accounts, Sync & Backups
- **Offline guest mode** by default.
- **Supabase Auth:** sign up, sign in, email verification (supports both PKCE and implicit deep links on `habito://auth/confirm`), password reset (`habito://auth/reset`), **Check Your Email** guidance, and self-service **Delete Account** (with progress state and option to erase local data).
- **Sync engine:** actor-based `SyncEngine` with FK-safe batching (`100`), cursor-paged pulls (`500`), debounce (`>= 1s`), and LWW `(updatedAt, deviceID)` matching Postgres `COLLATE "C"`.
- **Portable `.habito.json` backups:** versioned plaintext JSON export/import (`Merge` or `Replace` with validation limits and explicit plaintext warning).

---

## Tech Stack

| Layer | Technology |
|---|---|
| UI | SwiftUI (iOS 18+ floor, Liquid Glass `#available(iOS 26.0, *)` fallbacks) |
| Persistence | SwiftData in App Group container (`completeUntilFirstUserAuthentication`) |
| Concurrency | Swift 6.0 (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, actors, `Sendable`) |
| Charts & Auth | Swift Charts, LocalAuthentication, Keychain |
| Extensions | WidgetKit, App Intents, Control Center (`HabitoWidgets`) |
| Cloud SDK (only runtime dep) | [`supabase-swift`](https://github.com/supabase/supabase-swift) pinned at `2.56.0` (app target only) |
| Backend (optional) | Supabase (Postgres + RLS + LWW trigger + Deno Edge Functions) |
| Testing | Swift Testing (`HabitoCoreTests`), XCUITest (`HabitoUITests`), pgTAP (`supabase/tests`) |

---

## Requirements

- **Xcode:** 27.3+ (uses the Xcode 27 JSON project format, `habito.xcodeproj/project.xcproj`)
- **Swift:** 6.0
- **Deployment target:** iOS 18.0+ (iPhone & iPad)
- **Optional for backend dev:** Docker + Node.js (`npx`) for local Supabase verification

---

## Quick Start

### 1. Clone and open

```bash
git clone https://github.com/ajaybhatia/habito.git
cd habito
open habito.xcodeproj
```

A clean clone with **no** `Config/Local.xcconfig` builds for the simulator and launches immediately in offline guest mode.

### 2. Local configuration (optional)

Copy the template to create the gitignored override file:

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
HABITO_BUNDLE_ID = com.example.habito
HABITO_APP_GROUP_ID = group.com.example.habito

// Omit "https://" — .xcconfig treats "//" as a comment.
// Leave empty to stay in offline guest mode.
HABITO_SUPABASE_HOST = your-project-ref.supabase.co
HABITO_SUPABASE_ANON_KEY = your-anon-or-publishable-key
```

> Never commit `Config/Local.xcconfig`, team IDs, API keys, or service-role secrets.

### 3. Build & run

**Simulator (no Apple Developer account needed):**
Select the `habito` scheme and an iPhone/iPad simulator in Xcode, then press **⌘R**. Or via CLI:

```bash
xcodebuild build -project habito.xcodeproj -scheme habito \
  -destination 'generic/platform=iOS Simulator' CODE_SIGN_ALLOWED=NO
```

**Physical device (free Personal Team or paid account):**
1. Sign in via **Xcode → Settings → Accounts** and set unique `HABITO_BUNDLE_ID` / `HABITO_APP_GROUP_ID` + `DEVELOPMENT_TEAM` in `Config/Local.xcconfig`.
2. Build, install, and launch via CLI (replace `<UDID>` from `xcrun devicectl list devices`):
   ```bash
   xcodebuild build -project habito.xcodeproj -scheme habito -configuration Release \
     -destination "platform=iOS,id=<UDID>" -derivedDataPath build && \
   xcrun devicectl device install app --device <UDID> \
     build/Build/Products/Release-iphoneos/habito.app && \
   xcrun devicectl device process launch --device <UDID> <YOUR_BUNDLE_ID>
   ```
3. On device, enable **Developer Mode** and trust your certificate under **Settings → General → VPN & Device Management**. *(Free Personal Team profiles expire every 7 days.)*

---

## Optional Supabase Setup

1. **Create a project** at [supabase.com/dashboard](https://supabase.com/dashboard).
2. **Apply the database migration:** run [supabase/migrations/0001_records.sql](supabase/migrations/0001_records.sql) in the **SQL Editor** (or `npx supabase db push` after linking).
3. **Configure Auth URLs** under **Authentication → URL Configuration**:
   - **Site URL:** `habito://auth/confirm`
   - **Redirect URLs:** `habito://auth/confirm` and `habito://auth/reset`
4. **Deploy Edge Functions:**
   - `delete-account` ([supabase/functions/delete-account/index.ts](supabase/functions/delete-account/index.ts)) — required for self-service account deletion.
   - `estimate-food` ([supabase/functions/estimate-food/index.ts](supabase/functions/estimate-food/index.ts)) — optional Gemini meal estimator. Add secret **`GEMINI_API_KEY`** under **Edge Functions → Secrets** before deploying.
   ```bash
   npx supabase login
   npx supabase link --project-ref <your-project-ref>
   npx supabase functions deploy delete-account
   npx supabase functions deploy estimate-food
   ```
5. **Copy Project URL (host only, no `https://`) and anon/publishable key** into `Config/Local.xcconfig`.
   *(Tip: for local testing, Supabase's built-in mailer rate-limits auth emails; configure custom SMTP for production or temporarily disable email confirmation during development.)*

---

## Project Structure

```text
habito/
├── habito/                 # SwiftUI app target (App, DesignSystem, Features, Resources/ifct)
├── HabitoWidgets/          # WidgetKit & Control Center app extension
├── Shared/                 # Domain models, SwiftData store, sync, auth, food, AI client, intents
├── HabitoCoreTests/        # Hostless Swift Testing unit test suite
├── HabitoUITests/          # XCUITest end-to-end journeys
├── supabase/               # config.toml, migrations/, tests/ (pgTAP), functions/
├── Config/                 # Shared.xcconfig and Local.xcconfig.example
├── scripts/                # verify.sh and dev-time ingest-ifct.mjs
└── docs/                   # ARCHITECTURE.md, PRD.md, and ADRs
```

---

## Testing & Verification

All checks run locally (no hosted CI by design):

```bash
# Build + unit tests (HabitoCoreTests)
./scripts/verify.sh

# Build + unit tests + UI journeys (HabitoUITests)
./scripts/verify.sh --ui

# Database reset + pgTAP RLS/LWW tests (requires Docker + npx)
./scripts/verify.sh --supabase

# Validate bundled IFCT 2017 seed integrity
node scripts/ingest-ifct.mjs --check
```

---

## Security & Privacy

- **Encrypted at rest:** SwiftData store uses `FileProtectionType.completeUntilFirstUserAuthentication`.
- **Keychain-only credentials:** auth tokens (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and install `DeviceIdentifier` stay in iOS Keychain; no tokens or sensitive content are logged.
- **Server-side secrets:** `GEMINI_API_KEY` and `SUPABASE_SERVICE_ROLE_KEY` live exclusively in Supabase Edge Function secrets — never in the app.
- **Row Level Security:** single `public.records` table scoped to `user_id = (select auth.uid())` for `authenticated` users only; `delete-account` and `estimate-food` derive the caller strictly from the verified JWT.
- **Minimal, allowlisted networking:** guest mode makes zero requests. Open Food Facts uses an ephemeral `URLSession` with HTTPS/host allowlisting and a 2 MB response cap. Camera permission is requested only when scanning a barcode.
- **Safe Markdown rendering:** `JournalMarkdownPreview` allows only `http`/`https` links with a non-empty host.
- **No analytics, ads, or HealthKit:** zero tracking SDKs and no HealthKit imports.
- **Plaintext backups:** `.habito.json` exports are unencrypted JSON created only after an explicit in-app warning.

---

## Known Limitations

- **Sync transport wiring:** `SyncEngine` and `supabase-swift` auth are wired and active; the production `SupabaseSyncTransport` inside `AccountSyncCoordinator.syncNow()` is pending.
- **Free Apple ID App Groups:** personal teams may restrict provisioning `com.apple.security.application-groups` if the identifier conflicts; override `HABITO_BUNDLE_ID` and `HABITO_APP_GROUP_ID` in `Config/Local.xcconfig`.
- **iOS 18 runtime:** liquid glass APIs are guarded with `#available(iOS 26.0, *)`; automated verification runs on iOS 26.5 and 27.3 simulators.
- **Camera in Simulator:** use manual barcode entry in `BarcodeScannerSheet` when running without a physical camera.
- **IFCT `N001` quirk:** upstream `@ifct2017/compositions@2.0.9` lists `383.6 kcal/100g` for *Chicken, poultry, leg, skinless*, kept unedited per [ADR-0007](docs/adr/0007-ifct-seed-ingest.md).

---

## Data Attributions

- **ICMR-NIN Indian Food Composition Tables 2017** (National Institute of Nutrition, Hyderabad) — 528 offline Indian foods.
- **`@ifct2017/compositions@2.0.9`** & **`@ifct2017/columns@2.0.13`** (MIT) — dev-time seed generation via `scripts/ingest-ifct.mjs`.
- **Open Food Facts** (ODbL) — optional online search and barcode lookup.
- **Curated cooked Indian dishes** (`habito/Resources/ifct/cooked-dishes.json`) — approximate home-style per-100 g values.

## Documentation

- [Architecture](docs/ARCHITECTURE.md)
- [Product Requirements Document](docs/PRD.md)
- [Architecture Decision Records (ADRs)](docs/adr/)

## Contributing

Issues and pull requests are welcome! Before opening a PR:

1. Fork the repo and create a feature branch.
2. Keep changes scoped and follow existing Swift 6 concurrency and design-system conventions.
3. Run `./scripts/verify.sh` (and `./scripts/verify.sh --ui` for UI changes).
4. Ensure no secrets, `Config/Local.xcconfig`, or personal team IDs are included in your diff.

## License

MIT License — see [LICENSE](LICENSE). Copyright (c) 2026 Ajay Bhatia.
