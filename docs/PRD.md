# Habito — local-first habit & health tracker (v1)

Status: approved at launch gate G-01 (2026-12-20)
Tracking issue: #1 — https://github.com/ajaybhatia/habito/issues/1

## Problem and goal

Most habit and health trackers either hold personal data hostage in someone else's cloud or stop at simple checkboxes. Habito is a personal-first habit and health tracker for iPhone and iPad that anyone can build and install from source, with their own optional Supabase project for sync. It keeps a complete habit model (binary, quantity, quit, checklist routines, routine groups) beside an Indian-first food log, body metrics, workouts, menstrual-cycle tracking, medications, a daily Markdown journal, local reminders, widgets, Shortcuts and optional end-to-end account sync.

The goal of v1 is a complete, ownable, source-distributed app: fully usable offline with no account, synced through the builder's own Supabase project when signed in, with every requirement proven by recorded evidence.

## Users and journeys

- **Ajay (owner, primary user):** uses Habito daily on iPhone and iPad, signed in with his own Supabase project so data syncs across devices; works offline and syncs automatically when online.
- **Builder (another developer):** clones `github.com/ajaybhatia/habito`, optionally creates a free Supabase project, applies the migrations and deploys the Edge Function, sets their bundle id / team / Supabase host and anon key in a gitignored `Local.xcconfig`, builds in Xcode and installs on their device. With no Supabase config the app runs in local-only guest mode.
- **Guest user (no account):** installs and uses every feature locally and offline; can optionally sign up or sign in later and merge local data into the account.
- **Main journeys:** create a habit, routine or group and check in on Today; backfill or edit a past day; log a meal from IFCT Indian foods or a scanned Open Food Facts barcode; log weight, water, sleep, mood, a workout, a period day or a medication dose; write the day's journal entry; review streaks and health insights; enable reminders, widgets and Shortcuts; sign in and sync across two devices; export and restore a backup; lock the app; delete account and cloud data.

## Scope

In scope (v1, delivered in six increments — see Delivery):

- **Habits:** binary, quantity (target, unit, increment), quit/avoid, checklist routines (ordered steps, complete when all done), routine groups (folders of independent habits). Schedules: daily, specific weekdays, X times per week (1–7). Check-ins on Today, history calendar and past-day editing, optional check-in notes, starter templates. Scheduled-day streaks and completion rates; no skips/freezes.
- **Diet:** bundled IFCT 2017 dataset (528 foods, per-100 g) with curated household measures; Open Food Facts name search and barcode scanning; custom foods; meals (breakfast/lunch/dinner/snacks), daily calorie and protein/carb/fat goals; food diary with past-date editing.
- **Body metrics:** weight, water, sleep, mood; 7/30/90-day charts; water goal; unit toggle.
- **Workouts:** manual log (type, date/time, duration, intensity, optional distance and calories, notes), history, weekly summary.
- **Menstrual cycle:** period days with flow, symptoms and notes; calendar; next-period prediction from recent cycle lengths; prediction-only disclaimer; no fertility/ovulation estimates.
- **Medications & supplements:** dose, schedule, dose times, Taken/Skipped logging with optional reason, 7/30-day adherence, local dose reminders, pause/resume.
- **Journal:** one Markdown entry per local day (plain-text editing + rendered preview), user-defined tags, daily mood check-in (shared with Body metrics), full-text and tag search.
- **Reminders & surfaces:** local notifications only — multiple reminder times per habit, notification actions (Mark done / Mark clean / Taken / Skipped / Snooze 1 hour), configurable morning and evening daily digest; Home and Lock Screen widgets (interactive binary check-in); Control Center controls; Shortcuts/App Intents.
- **Privacy:** optional Face ID/Touch ID app lock with passcode fallback, app-switcher cover, content privacy for widgets/notifications.
- **Accounts & sync:** guest-first; email + password sign-up/sign-in, password reset; offline-first automatic LWW sync with per-record `updatedAt`, device tie-break, deterministic day-record identity, soft-delete tombstones, no realtime; merge on first sign-in; keep local copy with sync paused on sign-out; in-app account deletion (cloud rows + auth user) via Supabase Edge Function with optional local wipe; versioned JSON export/import (merge or replace).
- **Platform & packaging:** iOS/iPadOS 18.0+, universal iPhone + iPad; 5 top-level destinations (Today, Health, Journal, Insights, Settings) as tabs on iPhone and sidebar on iPad; Native Liquid Glass system-first design with material fallback on iOS 18–25; Dynamic Type, VoiceOver, Reduce Motion, dark mode, contrast. Public MIT repository `github.com/ajaybhatia/habito`; README with free and paid Apple ID install and Supabase setup; `docs/ARCHITECTURE.md`; ADRs; attribution.

Not in scope (v1 non-goals):

- App Store / TestFlight distribution; paid Apple Developer Program requirement.
- HealthKit read or write; watchOS app; native macOS app; Android or web.
- Sign in with Apple; push notifications (APNs); iCloud/CloudKit; realtime sync subscriptions.
- Photo attachments or media in journal; multiple journal entries per day.
- Fertility/ovulation window predictions; cycle HealthKit sync.
- GPS workout routes; strength sets/reps/PR tracking; workout HealthKit import.
- Medication inventory/refill counts; as-needed (PRN) medications.
- Streak freezes/skips/excused days; configurable day-start hour; future-dated entries.
- Localization beyond English; social features; report exports beyond JSON backup.
- GitHub Actions or any hosted CI; analytics, ads or tracking SDKs.

## Delivery

v1 is delivered as six shippable increments, each its own XtremeFlow initiative with its own Launch and Ship gate and one reviewable pull request. The whole-v1 PRD and design are written once; the first increment is planned ticket-by-ticket now and the rest are outlined.

| Increment | Outcome | Requirements |
|---|---|---|
| 1 (this initiative) | Local core habit tracker: app shell, habits, routines, groups, Today, history, streaks/insights, settings | R-1 – R-8, R-22 (AC-22.1), part of R-23 |
| 2 | Accounts, offline-first Supabase sync, export/import, account deletion | R-9, R-10, R-11, R-22 (cloud ACs) |
| 3 | Local reminders + digest, widgets, Control Center, Shortcuts, app lock & content privacy | R-12, R-13, R-14, R-22 (lock ACs) |
| 4 | Indian food database (IFCT + household measures), Open Food Facts + barcode, custom foods, diet diary & goals | R-15, R-16, R-22 (network AC) |
| 5 | Body metrics, workouts, cycle tracking, units | R-17, R-18, R-19 |
| 6 | Medications, journal, final docs, full-system E2E and security review | R-20, R-21, R-23; digest/Shortcuts extensions |

## Requirements

### R-1 Platform, app shell and local-first operation

The app is a universal iPhone/iPad SwiftUI app with deployment target iOS 18.0, a five-destination information architecture, and no feature that blocks on a network connection.

- [x] AC-1.1 When the app launches with no habits, Today shows an empty state with a create-habit action and one-tap starter templates; no fake or seeded user data exists.
- [x] AC-1.2 On iPhone the app presents top-level destinations in a tab bar; on iPad (portrait and landscape) it presents the same destinations in a sidebar with a detail column and every destination is reachable. Destinations are Today, Health, Journal, Insights, Settings; a destination whose module has not shipped yet is hidden and appears with its increment.
- [x] AC-1.3 With all network access disabled, every shipped feature works locally (habit CRUD, check-ins, history, insights, settings, and later local health modules); loading states never hang on a network call.
- [x] AC-1.4 The app builds and runs as an iOS 18.0+ app; on iOS 26 and later system chrome and custom glass surfaces use Liquid Glass, and on earlier versions the same screens render with standard system materials and no missing or blank views.
- [x] AC-1.5 On iPad the app runs in portrait and landscape without clipped navigation, and resizing the window keeps the selected destination and detail visible.

### R-2 Accessibility, appearance and visual design

The visual system is Native Liquid Glass, system-first (SF Pro text styles, SF Symbols, grouped inset lists, one accent color and a small fixed habit palette), supporting dark mode, Dynamic Type, VoiceOver and Reduce Motion.

- [x] AC-2.1 Every interactive control exposes a VoiceOver label; check-in and step controls announce the item name, current state and the new state after activation.
- [x] AC-2.2 With Dynamic Type at the largest accessibility size, every screen remains operable: text wraps or scrolls and no required label, value or control is clipped.
- [x] AC-2.3 With Reduce Motion enabled, no custom animation or transition plays beyond system-default behaviour.
- [x] AC-2.4 Text and essential icons meet WCAG 2.1 AA contrast (≥ 4.5:1 body text, ≥ 3:1 large text/icons) in light and dark appearance.
- [x] AC-2.5 Every tappable control has a hit target of at least 44×44 pt.
- [x] AC-2.6 Light and dark appearance render every screen legibly, and System appearance follows the device setting.

### R-3 Habits: kinds, schedules and editing

Users define habits of four kinds with a schedule, icon and color, and can edit or delete them without losing recorded history.

- [x] AC-3.1 The user can create, edit and delete a habit of each kind: binary, quantity (target > 0, unit label, increment > 0), quit/avoid, and checklist routine (one or more ordered steps).
- [x] AC-3.2 The user can set a schedule: daily, specific weekdays (at least one day), or X times per week (X from 1 to 7). A daily/weekday habit is due only on its scheduled days; an X-times-per-week habit is available every day and completes its week when the weekly count reaches X.
- [x] AC-3.3 Invalid input — blank name, name over 60 characters, quantity target or increment ≤ 0, no weekday selected, X outside 1–7, routine with no step, or blank step title — is rejected with an inline message and nothing is saved.
- [x] AC-3.4 Each habit shows a name, an SF Symbol icon and a color from the fixed palette; edits persist across relaunch and update the habit's modification time.
- [x] AC-3.5 Deleting a habit asks for confirmation; confirming removes it from Today, history and insights without changing any other habit; cancelling leaves everything unchanged.
- [x] AC-3.6 Editing a habit's schedule, target, steps or kind preserves recorded check-ins; past days are evaluated against the habit's current definition.
- [x] AC-3.7 Routine steps can be added, renamed, deleted and reordered; the order persists and deleting a step keeps the remaining steps' recorded history.

### R-4 Routine groups and organisation

Users organise independent habits into routine groups (folders) and control display order.

- [x] AC-4.1 The user can create, rename and delete a routine group; deleting a group keeps its member habits, which become ungrouped.
- [x] AC-4.2 A habit belongs to at most one group; the user can assign, move or remove habits, and reorder groups and habits.
- [x] AC-4.3 A group is not completable itself and shows aggregate progress for its due members (for example "2 of 4 done"); an empty group shows an empty hint.
- [x] AC-4.4 Today displays due items under their group sections in the saved order, followed by ungrouped items; a group with no due items on a day is not shown.

### R-5 Today and check-ins

Today is the daily timeline for everything due on the device-local date, with check-in controls per habit kind.

- [x] AC-5.1 Today lists items due on the device-local date. Marking a binary habit done shows it complete immediately and persists across relaunch; unmarking reverses it.
- [x] AC-5.2 For a quantity habit, adding an increment increases today's total (never below zero), reaching or exceeding the target marks it complete, an exact total can be entered, and totals are shown with the habit's unit.
- [x] AC-5.3 For a quit habit, the user marks the day clean or logs a slip; the state is shown on the day, persists, and can be changed between clean and slip for the same date.
- [x] AC-5.4 For a checklist routine, steps are checked and unchecked individually; the routine counts complete only when every current step is checked for that date.
- [ ] AC-5.5 An optional check-in note (up to 280 characters) can be added to any check-in and is shown in the day detail.
- [x] AC-5.6 Tapping a starter template (Drink water, Read 10 minutes, Walk 20 minutes, Quit smoking) creates that habit with its preset kind and schedule and it appears on Today if due today.
- [x] AC-5.7 A habit not due today does not appear on Today; an X-times-per-week habit shows its weekly progress and, once the week's target is met, shows as done for the rest of the week.
- [x] AC-5.8 For a checklist routine, marking it done from a reminder or shortcut marks every current step done for that date; marking it not done clears that date's step check-ins. (Shortcut/reminder surfaces arrive in Increment 3; the rule is fixed here.)

### R-6 History and backfill

- [x] AC-6.1 A month calendar marks each day by completion state (all due items done, some done, none done, nothing due) and lets the user move between months.
- [x] AC-6.2 Selecting a past date opens that day's detail with the same check-in controls as Today; edits update Today, the calendar and insights immediately.
- [x] AC-6.3 Future dates cannot be edited or checked in: future calendar days are visibly disabled and any write for a future date is rejected.
- [x] AC-6.4 A day with no due items shows an explicit empty state; check-in notes and quit clean/slip states are visible in day detail.

### R-7 Streaks, completion and habit insights

- [x] AC-7.1 Daily habit: current streak counts consecutive completed days ending today (or yesterday when today is not yet complete); a missed past day resets it; best streak is the longest completed run in history.
- [x] AC-7.2 Specific-weekday habit: only scheduled weekdays count; unscheduled days neither extend nor break the streak; completion rate counts scheduled days only.
- [x] AC-7.3 X-times-per-week habit: weeks run Monday–Sunday local time; a week is completed when its check-ins reach X; current and best streaks count consecutive completed weeks (the current week extends the streak only once its target is met).
- [x] AC-7.4 Quit habit: current streak counts consecutive clean days ending today (or yesterday when today is unmarked); a slip or an unmarked past day breaks the current streak; best streak is the longest clean run.
- [x] AC-7.5 Quantity habits complete when total ≥ target; checklist routines complete only when every current step is complete; binary habits complete when marked done.
- [x] AC-7.6 Completion rate over 7 and 30 days equals completed due units ÷ due units in the window, where due units are scheduled days (or weeks whose Monday falls in the window for X-times-per-week habits) and today counts as due.
- [x] AC-7.7 The Insights tab lists every non-deleted habit with its current streak and 30-day completion, and shows an empty state when there are no habits; selecting a habit shows current streak, best streak, 7-day and 30-day completion rates and a 30-day day grid whose values match the rules above.
- [x] AC-7.8 Changing a habit's schedule, target or steps re-evaluates all streaks and rates from history using the current definition.

### R-8 Settings

- [x] AC-8.1 Appearance can be System, Light or Dark; the choice applies immediately across the app and persists across relaunch.
- [x] AC-8.2 About shows the app name, version, build number and MIT license.
- [x] AC-8.3 Settings sections added by later increments (Account & Sync, Reminders & Digest, Units, Privacy Lock, Data) appear only once their increment ships; unshipped sections are hidden.

### R-9 Accounts and guest lifecycle

- [x] AC-9.1 Without sign-in — and whenever the build has no Supabase configuration — the app is fully usable; Account shows local-only status and, when configuration is missing, explains that the builder must supply it instead of showing non-functional sign-in fields.
- [ ] AC-9.2 With configuration, the user can sign up and sign in with email + password (valid email, password ≥ 8 characters); invalid input shows inline errors; wrong credentials or network failure show a clear, non-revealing error and leave local data unchanged.
- [ ] AC-9.3 When the project requires email confirmation, sign-up shows a "check your email" state and unconfirmed sign-in explains the confirmation step.
- [ ] AC-9.4 Password reset sends a reset email; opening the `habito://auth/reset` link in the app lets the user set and confirm a new password (≥ 8 characters); an expired or invalid link shows an error with a way to request another.
- [ ] AC-9.5 On first sign-in or sign-up when local data exists, a sheet offers "Merge local data into this account" or "Cancel sign-in"; merging adopts all local records under the account without data loss; cancelling leaves the user signed out with local data unchanged.
- [ ] AC-9.6 Signing out keeps all local data, pauses sync, shows a signed-out banner, and leaves the app fully usable locally; signing back into the same account resumes sync including edits made while signed out.
- [ ] AC-9.7 Signing into a different account while local data from another account or guest use exists offers Merge, Discard local data (with destructive confirmation) or Cancel.
- [ ] AC-9.8 Delete account, after a confirmation explaining cloud and sign-in deletion, removes the user's cloud records and auth user, signs out, and asks whether to erase local data; success is confirmed; any failure shows an error and leaves account and data intact.
- [x] AC-9.9 The session persists across launches in Keychain; tokens are never logged or written to preferences.

### R-10 Offline-first sync

- [x] AC-10.1 Every local create, edit or delete applies immediately, works offline, and marks the record pending with its modification time and device id.
- [ ] AC-10.2 While signed in and online, sync runs on launch, on foreground, after edits (debounced at least one second), when connectivity returns, and on manual "Sync now"; status shows syncing, synced, pending count, offline, last synced time and errors.
- [x] AC-10.3 Two devices signed into the same account converge: after sync each holds the same active records and values; for conflicting edits to the same record the later modification time wins, with ties broken by the lexicographically greater device id, and all devices converge to the same winner.
- [x] AC-10.4 Deleting a record propagates as a tombstone that removes it from the other device's active views; a tombstone is never resurrected by an older write.
- [x] AC-10.5 Check-ins for the same habit and local date created on two devices resolve to one record; retried pushes are idempotent and never create duplicates.
- [ ] AC-10.6 A late push whose modification time is older than the stored row does not overwrite the newer server value.
- [x] AC-10.7 Sync failures (offline, 401/expired session, server error) never block or lose local work: pending edits stay queued and retry; 401 pauses sync and prompts sign-in; server errors show a non-blocking message with Retry.
- [ ] AC-10.8 A first sync of 1,000 records completes in under 5 seconds against local Supabase on the reference simulator and never blocks the main UI.
- [ ] AC-10.9 All cloud records are scoped to the signed-in user; merging guest data adopts it under that user and nothing is ever read or written for another user.

### R-11 Export and import

- [x] AC-11.1 "Export data" shares one `.habito.json` file via the share sheet containing `schemaVersion`, `exportedAt`, `appVersion` and all active records of every shipped module (no tombstones, no device-local preferences), after a warning that the file is unencrypted.
- [x] AC-11.2 Importing a `.habito.json` file validates `schemaVersion` and structure; an invalid, corrupt or unsupported file shows an error listing what failed and changes nothing.
- [x] AC-11.3 Import offers Merge (records matched by id, newer modification time wins, records absent from the archive are kept) or Replace (after destructive confirmation, local active data is replaced by the archive); cancelling changes nothing.
- [x] AC-11.4 Imported records are marked pending and sync like local edits; import works offline.
- [x] AC-11.5 Export → Replace round-trips to the same active records and values; Export → Merge is idempotent.

### R-12 Reminders and daily digest

- [x] AC-12.1 The user can set zero or more reminder times per habit (for a checklist routine, routine-level times), active on the habit's scheduled days; X-times-per-week habits remind daily until the week's target is met; quit habits have a daily reminder time. Reminders are local notifications only.
- [x] AC-12.2 On first enabling a reminder, notification permission is requested; if denied, the app explains that notifications are off, links to system settings, keeps the reminder saved and delivers nothing.
- [x] AC-12.3 A delivered reminder shows the habit name and context (or generic text when content privacy is on) with actions: Mark done (binary, quantity, routine), Mark clean (quit), and Snooze 1 hour; other taps open the app. Mark done/Mark clean records the check-in for the notification's local date and refreshes widgets without opening the app.
- [x] AC-12.4 Snooze schedules a one-off notification one hour later with the same actions; completing the item cancels pending snoozes for it; snoozed actions on an already-completed item do nothing.
- [x] AC-12.5 Completing, editing or deleting a habit cancels and reschedules its pending notifications; the app schedules a rolling 7-day horizon capped at 60 pending notifications and reconciles on launch, foreground and data change.
- [x] AC-12.6 A daily digest has independent morning and evening toggles with configurable times (defaults 08:00 and 20:00); when enabled it summarizes items due today and how many remain, says all clear when nothing is due, and includes medications due today once the medication module ships.
- [x] AC-12.7 Reminder and digest settings are device-local, survive relaunch, and disabling them removes pending notifications.

### R-13 Widgets, Control Center and Shortcuts

- [x] AC-13.1 Home Screen widgets: small (Today progress ring and remaining count) and medium (ring plus today's due items with state); Lock Screen widgets: circular (progress ring), rectangular (done/remaining counts) and inline (short remaining text). Widgets show the current local date, update after app or widget changes, and roll over at midnight.
- [x] AC-13.2 On the medium widget, binary habits can be checked in or undone directly, updating the shared store so the app reflects it on next launch; other item types open the app.
- [x] AC-13.3 With content privacy on, widgets show no habit or health names/details (generic labels and counts only) and notification banners use generic text.
- [x] AC-13.4 Control Center controls: Today progress (shows today's completion state; activating opens Today; ships in Increment 3) and Log water (adds 250 ml to today's water total and confirms; ships with body metrics in Increment 5).
- [x] AC-13.5 Shortcuts/App Intents: Check in habit (habit, today), Undo check-in (habit, today), Get today's summary (due/completed/remaining and item names; Increment 3), Log water (amount in ml, default 250; Increment 5), Append journal text (text; Increment 6). Each appears in the Shortcuts app and applies the same rules as the app; a deleted/unknown habit or amount ≤ 0 returns a clear error and changes nothing.
- [x] AC-13.6 A failing widget or intent action (unknown habit, invalid amount) surfaces an error and leaves data unchanged.

### R-14 Privacy lock and content privacy

- [x] AC-14.1 An optional app lock toggle can be enabled only after successful Face ID/Touch ID or device-passcode authentication; when the device has no passcode or biometrics the toggle is disabled with an explanation; disabling requires authentication.
- [x] AC-14.2 When enabled, the app locks on cold launch and whenever it has been in the background, covering content with a neutral lock screen until authentication succeeds; failed or cancelled authentication keeps content hidden and offers retry with passcode fallback.
- [x] AC-14.3 The app-switcher snapshot shows a blurred or neutral cover whenever the lock is enabled.
- [x] AC-14.4 An independent content privacy toggle hides habit and health names/details in widgets and notification banners, using generic text.
- [x] AC-14.5 Lock and content-privacy settings are device-local and never modify or sync user data.

### R-15 Indian food database (IFCT) and food search

- [x] AC-15.1 The app ships offline with the full IFCT 2017 dataset (528 foods): per-100 g energy (kcal), protein, carbohydrate, fat, fibre, food group, English name, scientific name, local names and search tags, with attribution to ICMR-NIN IFCT 2017 and the dataset source in credits/About.
- [x] AC-15.2 Search over the bundled dataset is offline, matches English, local and scientific names and tags (case- and diacritic-insensitive, prefix and substring), and returns results in under 100 ms for a 3+ character query on the reference simulator.
- [x] AC-15.3 For foods with curated measures, household measures (for example 1 katori, 1 roti, 1 piece, 1 glass) are offered alongside 50/100/150/200 g presets; selecting a measure displays its gram weight and grams remain editable.
- [x] AC-15.4 Open Food Facts name search and barcode lookup return products with per-100 g nutrition and show Open Food Facts attribution; network failure, no results, invalid barcode, or a product missing energy shows a clear message and offers manual or custom-food entry; camera permission denial explains how to enable it and offers manual barcode entry.
- [x] AC-15.5 Users can create, edit and delete custom foods (name, optional brand, serving name + grams, kcal/protein/carbs/fat per serving; serving grams > 0 and values ≥ 0); custom foods appear in search with a Custom badge.
- [x] AC-15.6 Each food-log entry stores its own nutrition snapshot (name, source, quantity, grams, kcal, protein, carbs, fat), so later edits to a custom food or dataset changes never alter historical entries.
- [x] AC-15.7 Open Food Facts results are cached locally for offline reuse for 30 days; expired entries fall back to the network.

### R-16 Food logging, meals, goals and diet diary

- [x] AC-16.1 In Health → Diet the user picks today or any past date (future disabled) and sees meals (Breakfast, Lunch, Dinner, Snacks) with entries, per-meal totals and a daily total for kcal, protein, carbs and fat.
- [x] AC-16.2 Adding an IFCT, Open Food Facts or custom food lets the user choose meal and quantity (grams, household measure or serving), shows the computed nutrition, and saving creates an entry visible in that meal and updates totals (kcal whole numbers, macros to 0.1 g).
- [x] AC-16.3 Editing an entry's quantity or meal, or deleting it, recomputes meal and day totals immediately.
- [x] AC-16.4 Daily goals for calories, protein, carbs and fat can be set, edited or cleared; progress toward goals is shown per day, totals show without a target when no goal is set, and exceeding a goal is visually flagged.
- [x] AC-16.5 Diet data works offline for IFCT and custom foods, persists across relaunch, and participates in sync and export/import.
- [x] AC-16.6 An empty day prompts to add the first food; past dates can be logged and future dates are blocked.

### R-17 Body metrics

- [x] AC-17.1 The user can log weight, water, sleep and mood for today or any past date: weight in kg or lb per unit setting, water as an accumulating daily total in ml/L with quick-add and custom amount, sleep as hours + minutes, mood on a 1–5 scale. One value per metric per day (water accumulates); editing replaces that day's value; deleting clears it; future dates are blocked.
- [x] AC-17.2 Body metrics shows today's values with quick actions (add water, log weight, sleep, mood) and water progress against an optional daily water goal.
- [x] AC-17.3 The unit setting toggles weight kg/lb, water ml/L and workout distance km/mi; displayed values convert immediately while stored values stay canonical (kg, ml, km).
- [x] AC-17.4 Charts for each metric cover 7, 30 and 90 days with axis labels, handle missing days, and show an empty state with no data; mood has a single daily source of truth shared with the Journal mood check-in.
- [x] AC-17.5 Body data persists, syncs (body metrics and body goals) and is included in export/import.

### R-18 Workouts

- [x] AC-18.1 The user can add a workout with type (strength, run, walk, cycle, swim, yoga, other), date and time not in the future, duration in minutes > 0, intensity (easy/moderate/hard), optional distance for run/walk/cycle/swim (km or mi per unit setting), optional calories ≥ 0, and notes up to 500 characters; invalid input shows inline errors and saves nothing.
- [x] AC-18.2 Workouts appear in reverse-chronological history and can be edited or deleted after confirmation; changes update history and summaries immediately.
- [x] AC-18.3 A weekly summary shows, for a Monday–Sunday week with previous/next navigation up to the current week, total sessions, total minutes and totals by workout type; an empty week shows zeros and an empty hint.
- [x] AC-18.4 Workout data persists, syncs and is included in export/import.

### R-19 Menstrual cycle tracking

- [x] AC-19.1 The user can log any past or present date as a period day with flow (light, medium, heavy), zero or more symptoms from a defined list, and a note up to 500 characters; editing or clearing the day updates the calendar.
- [x] AC-19.2 A month calendar shows logged period days with flow intensity and navigates months; future dates cannot be logged.
- [x] AC-19.3 Periods are runs of consecutive logged period days; cycle length is the number of days between consecutive period start dates. With at least two starts, the predicted next start is the last start plus the average of up to the last three completed cycle lengths (rounded to the nearest day), shown with "Prediction only — not a method of contraception". With fewer than two starts, no prediction is shown and the screen explains why.
- [x] AC-19.4 No ovulation, fertile-window or fertility predictions appear anywhere.
- [x] AC-19.5 Cycle data persists, syncs and is included in export/import.

### R-20 Medications and supplements

- [x] AC-20.1 The user can create a medication/supplement with name, dose amount > 0 and unit (mg, mcg, g, ml, tablet, capsule, drop, puff, IU), schedule (daily or selected weekdays), one or more dose times, and notes; it can be edited, paused (stops appearing and reminding while history is kept) and deleted after confirmation (deleting its dose logs).
- [x] AC-20.2 On each scheduled day Today shows each dose time with state Due, Taken or Skipped; the user can mark a past or today's dose Taken or Skipped with an optional reason (forgot, side effect, ran out, other plus note up to 200 characters); future doses cannot be logged.
- [x] AC-20.3 Adherence over 7 and 30 days is Taken doses ÷ due doses, where due doses are scheduled occurrences up to the current time while the medication was active (skipped and unlogged missed doses count as not taken); it is shown per medication and as an overall summary; pausing excludes later doses from due counts.
- [x] AC-20.4 Each dose time has a local reminder on scheduled days with Taken, Skipped and Snooze 1 hour actions; Taken/Skipped record the dose for that date and time without opening the app; pausing or deleting cancels reminders.
- [x] AC-20.5 Medication and dose data persist, sync and are included in export/import; the daily digest includes medications due today when enabled.

### R-21 Journal

- [x] AC-21.1 One Markdown entry per local day: the user writes or edits text (up to 20,000 characters) for today or any past date, toggles between plain-text editing and a rendered preview (headings, bold/italic, lists, blockquotes, links, inline code), and the entry persists; future dates are blocked; an entry with empty body, no tags and no mood is removed.
- [x] AC-21.2 Entries support user-defined tags (trimmed, case-insensitively unique, 1–24 characters) added and removed per entry, reusable across entries across relaunch.
- [x] AC-21.3 Each day has one mood value (1–5) shown and editable from the journal entry; it reads and writes the same daily mood as Body metrics.
- [x] AC-21.4 Search covers entry bodies and tags (case- and diacritic-insensitive substring), shows matching entries with a snippet and date, filters by tag, updates as the user types and shows an empty state on no match.
- [x] AC-21.5 A day picker/calendar navigates between days and indicates which days have an entry.
- [x] AC-21.6 Journal entries and tags persist, sync and are included in export/import.

### R-22 Security, privacy and data lifecycle

- [x] AC-22.1 The local store sits in the App Group container under iOS data protection, and habit, journal or health content, notes and tokens are never written to system logs or error messages.
- [ ] AC-22.2 Every cloud table has row-level security: anonymous requests and another authenticated user can neither read nor insert, update or delete another user's rows; tests against local Supabase prove it.
- [ ] AC-22.3 The `delete-account` Edge Function accepts only a valid user token, deletes only that user's rows and auth user, rejects missing or invalid tokens with 401, and never exposes the service-role key.
  *Note: AC-22.2, AC-22.3, and AC-23.3 remain unchecked because live local Supabase, pgTAP, and Edge Function CLI execution was not run in this environment (static SQL and Edge Function audits passed in T-50).*
- [x] AC-22.4 No secret (service-role key, user token, signing secret) exists in repository files or git history; `Local.xcconfig` is gitignored and the example holds placeholders; the anon key is the only client credential.
- [x] AC-22.5 Outbound requests go only to the configured Supabase host (auth, REST, functions) and `world.openfoodfacts.org` (search, barcode); there are no analytics, ads or tracking SDKs and no HealthKit request.
- [x] AC-22.6 Export files are written only on explicit user action after a plaintext warning; account deletion removes cloud data and offers local removal.
- [x] AC-22.7 Passwords are handled only by Supabase Auth; session tokens are stored in Keychain, never logged, and cleared on sign-out.
- [x] AC-22.8 Camera access is requested only when the user starts barcode scanning; denial is explained with a link to Settings.

### R-23 Build, documentation and source distribution

- [x] AC-23.1 A clean clone with no `Local.xcconfig` builds for the simulator and launches in local-only guest mode without attempting cloud calls.
- [x] AC-23.2 `Config/Local.xcconfig.example` lists every build-time setting with placeholder values; copying it to gitignored `Config/Local.xcconfig` and filling host and anon key enables account features without code edits.
- [ ] AC-23.3 `supabase/` holds SQL migrations (schema, RLS, trigger) and the `delete-account` function; README documents creating a project, applying migrations (CLI or SQL editor), deploying the function, configuring redirect URLs (`habito://auth/reset`, `habito://auth/confirm`) and email settings; applying migrations to a fresh local Supabase stack succeeds.
- [x] AC-23.4 README covers features, requirements (Xcode 27+, iOS 18 device, optional Supabase), build and install for a free Apple ID and a paid Apple Developer account, Supabase setup, troubleshooting and attributions (ICMR-NIN IFCT 2017, `@ifct2017` dataset, Open Food Facts); LICENSE contains MIT © Ajay Bhatia.
- [x] AC-23.5 `docs/ARCHITECTURE.md` and `docs/adr/` describe the shipped architecture and decisions; `scripts/ingest-ifct.mjs` regenerates the bundled seed from pinned `@ifct2017/compositions` with a verified hash.
- [ ] AC-23.6 The repository is public at `github.com/ajaybhatia/habito`, default branch `main`, containing app source and docs with no secrets in history (secret scan).

## Non-functional requirements

| Quality | Requirement | How it is checked |
|---|---|---|
| Performance — launch | Cold launch to interactive Today ≤ 1.5 s on the iPhone 18 Pro simulator with 100 habits and 10,000 check-ins | XCTest performance measure / recorded timing |
| Performance — search | IFCT search responds in < 100 ms for a 3+ character query over 528 foods | Swift Testing `measure`/timed unit test |
| Performance — Today query | Today's query completes in < 50 ms with 100 habits and 10,000 check-ins (date-scoped fetch) | Unit performance test on in-memory store |
| Performance — sync | First sync of 1,000 records ≤ 5 s against local Supabase; UI never blocks | Recorded integration run + main-actor check |
| Scale | 100 habits, 100 routine steps, 10,000 check-ins remain smooth to scroll and edit | Seeded performance test / E2E on simulator |
| Accessibility | WCAG 2.1 AA contrast; Dynamic Type to AX5; VoiceOver labels on all controls; Reduce Motion respected; 44 pt targets | Accessibility audit in UI tests + review |
| Reliability | Check-ins, journal and health logs survive kill/relaunch; sync errors never lose local edits; export/import round-trip is lossless | Unit, integration and E2E evidence |
| Privacy | No analytics/tracking; network only to configured hosts; no sensitive content in logs or previews of notifications when privacy on | Code review, network log check, security ticket |
| Security | RLS verified against two users and anonymous; delete-account rejects invalid tokens; no secrets in repo/history | Integration tests + secret scan (security tickets) |
| Localization | English only; all user-facing strings localizable via SwiftUI string literals; no hard-coded date/number formats | Code review |
| Data protection | Local store under iOS data protection (`completeUntilFirstUserAuthentication`); no user content in logs | Security review |

## Data and contracts touched

- **Local store (App Group `group.com.ajaybhatia.habito`, override via config):** versioned schema `HabitoSchemaV1` with collections `habit_groups`, `habits`, `routine_steps`, `habit_check_ins`, `routine_step_check_ins` (Increment 1) and later `custom_foods`, `food_entries`, `food_goals`, `body_metrics`, `body_goals`, `workouts`, `cycle_days`, `medications`, `medication_doses`, `journal_entries`, `journal_tags`. Every syncable record carries `id`, `updatedAt`, `deletedAt`, `isDirty`, `modifiedByDeviceID`.
- **Supabase Postgres (Increment 2):** table `public.records(user_id, collection, id, data jsonb, updated_at, device_id, deleted_at, server_seq, primary key (user_id, collection, id))`, RLS policies for select/insert/update own rows, LWW trigger, sequence-backed pull cursor; new migration per increment for new collections is not needed (collections are data).
- **Supabase Edge Function (Increment 2):** `delete-account` — authenticated POST, deletes caller's auth user (cascade removes `records`).
- **Auth redirect URL scheme:** `habito://auth/reset`, `habito://auth/confirm`; **app deep link:** `habito://today`.
- **Build config:** `Config/Shared.xcconfig` defaults + optional include of gitignored `Config/Local.xcconfig` (`DEVELOPMENT_TEAM`, `HABITO_BUNDLE_ID`, `HABITO_APP_GROUP_ID`, `HABITO_SUPABASE_HOST`, `HABITO_SUPABASE_ANON_KEY`); values reach the app through Info.plist keys.
- **Notification contracts (Increment 3):** local notification categories and actions, identifiers `habit-<id>-<dayKey>-<n>`, `digest-morning`, `digest-evening`, `snooze-...`; App Intents and Shortcuts actions; Control Center controls.
- **Export archive:** `.habito.json` `{format: "habito-export", schemaVersion: 1, exportedAt, appVersion, collections: {...}}`.
- **IFCT seed (Increment 4):** `habito/Resources/ifct/foods.json` (528 foods, per 100 g, source metadata + SHA-256) and `habito/Resources/ifct/household-measures.json`, generated from pinned `@ifct2017/compositions`.
- **External API (Increment 4):** Open Food Facts name search and product barcode endpoints on `https://world.openfoodfacts.org` with a descriptive User-Agent; responses cached locally 30 days.

## Success measure

- Every requirement above has acceptance criteria proven by recorded passing checks (unit, integration, E2E, QA, security) on the integrated head of its increment.
- Increment 1 ships a usable local habit tracker: a fresh clone builds, launches, and a user can create all habit kinds, routines and groups, check in on Today, backfill history, read streaks/insights and switch appearance — on iPhone and iPad simulators, with evidence.
- Later increments pass their independent E2E journeys: sign-up + two-client sync + offline reconnect + export/import + account deletion; reminders + widgets + Shortcuts + app lock; IFCT search + custom food + diet logging + barcode fallback; body metrics + workouts + cycle; medications + journal + docs.
- Security reviews close with no open Critical/High findings: RLS isolation, Edge Function authorization, secret scan, no sensitive logging, app lock, camera/OFF boundary.
- A builder following only the README from a clean clone can configure their own Supabase project and signing and build/install the app; with no config the app runs as a local-only guest.
- NFR budgets in the table above hold on the reference simulator, recorded as evidence.

## Rollout

Source-distributed v1.0 (build 1); there are no existing users or data to migrate. Each increment lands on `main` through its own integration branch and Ship gate so the app stays runnable; new modules appear as their tabs/sections ship. Supabase migrations are additive (`supabase/migrations/0001_records.sql`, `0002_delete_account.sql`); rollback is reverting the increment branch, with cloud data owned by each builder. No feature flags beyond module availability in the navigation shell. The GitHub repository `github.com/ajaybhatia/habito` is created public, MIT licensed, with no CI.

## Assumptions

- A-1 Native Liquid Glass system-first design, single deep-teal accent and fixed habit color palette (confirmed by Ajay 2026-12-20 in discovery).
- A-2 App icon is a simple geometric mark generated by a committed script as asset-catalog PNGs (confirmed in discovery).
- A-3 Local SwiftData store in the App Group container with explicit sync metadata is the local source of truth; Shared sources are compiled into app and test targets (confirmed in discovery; refined in design).
- A-4 Runtime dependency for sync is the official `supabase-swift` SDK, pinned (confirmed in discovery; added at Increment 2 launch).
- A-5 Password reset and sign-up confirmation use `habito://auth/reset` and `habito://auth/confirm` registered in Supabase redirect URLs; email confirmation remains a project setting documented in README (confirmed in discovery).
- A-6 Daily digest defaults are 08:00 morning and 20:00 evening, configurable and toggleable (confirmed in discovery).
- A-7 Notification actions are Mark done (binary, quantity, routine), Mark clean (quit), Taken/Skipped (medications), Snooze 1 hour (confirmed in discovery).
- A-8 Widgets: Home small/medium Today widgets (interactive binary check-in on medium) and Lock Screen circular/rectangular/inline; Control Center: Today progress and quick Log water; no configurable per-habit widget in v1 (confirmed in discovery).
- A-9 Shortcuts/App Intents: Check in/Undo check-in habit, Log water, Append journal text, Get today's summary (confirmed in discovery; water ships in Increment 5, journal in Increment 6).
- A-10 Export/import: one versioned JSON archive; Merge (by id, newer `updatedAt` wins) or Replace (confirmed in discovery).
- A-11 Units: metric defaults (kg, ml/L, km) with imperial display toggles (lb, ml/L, mi); stored values canonical (confirmed in discovery).
- A-12 English-only UI in v1 (confirmed in discovery).
- A-13 No fake seeded data; empty Today shows one-tap starter templates: Drink water, Read 10 minutes, Walk 20 minutes, Quit smoking (confirmed in discovery).
- A-14 Curated household measures for roughly 60–100 common IFCT foods with gram weights; logging always allows gram adjustment (confirmed in discovery).
- A-15 Account deletion Edge Function and local Supabase integration tests via Docker, using `npx supabase@<version>` since no global CLI is installed (confirmed in discovery).
- A-16 Day boundary is device-local midnight; weeks start Monday (ISO); future dates are rejected everywhere; past dates are editable in every module (confirmed in discovery; Monday week start fixed in design).
- A-17 Mood is one daily value shared by Body metrics and the Journal (design decision; resolves the duplicate mood field in the discovery scope).
- A-18 On editing a habit, historical days are re-evaluated against the current definition (schedule, target, steps) — no schedule versioning in v1 (design decision).
- A-19 Device-local settings (appearance, reminders/digest, units, lock, content privacy) do not sync; export excludes them (design decision; units/reminders wording extends discovery).
- A-20 Free Apple provisioning supports App Groups, Keychain and local notifications; Siri voice phrases are not promised, only Shortcuts/App Intents actions (confirmed by Apple capability matrix).

## Open questions

- None blocking. OQ-1 (delivery split) resolved by Ajay on 2026-12-20: follow XtremeFlow increments (six shippable increments; whole-v1 PRD/design written once; first increment planned to tickets now, rest outlined).
- IFCT seed values are generated from the MIT-licensed `@ifct2017/compositions` transcription of ICMR-NIN IFCT 2017; if the owner later supplies an official IFCT export, the ingest script can be re-pointed (owner: Ajay; non-blocking, Increment 4).
