# ADR 0002: SwiftData in the App Group container as local source of truth

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20)

## Context

Habito is local-first: every feature must work offline with no account, and widgets, App Intents and notification actions (Increment 3) plus the sync engine (Increment 2) must read or write the same data. Later increments add health collections, so schema evolution must be safe for existing user data. The app targets iOS 18+, where SwiftData is mature, and avoids third-party runtime dependencies apart from the later Supabase SDK.

## Decision

- Store all user data in a SwiftData container located in the App Group container (`group.com.ajaybhatia.habito`, overridable via `HABITO_APP_GROUP_ID`) at `Habito.store`, with file protection `completeUntilFirstUserAuthentication`.
- Define `HabitoSchemaV1: VersionedSchema` (and later additive versions with a migration plan) for all models. Models conform to `SyncRecord` with explicit sync metadata: `id`, `updatedAt`, `deletedAt`, `isDirty`, `modifiedByDeviceID`.
- UI reads with `@Query` scoped to the data it needs (today's check-ins, active habits); all writes go through synchronous main-context services in `Shared/Store` that validate input, stamp sync metadata and save atomically.
- Pure calculations (schedules, streaks, later prediction/adherence) are `nonisolated` functions over value snapshots with injected `Clock`/`Calendar`/`DayKey`, not model-bound logic.
- Device-local preferences live in App Group `UserDefaults`, separate from syncable models.

## Consequences

- Easier: reactive SwiftUI updates, one store for app/tests/widgets/intents, offline-first by construction, deterministic tests via in-memory containers and fixed clocks.
- Harder: SwiftData has no unique constraints, so identity and uniqueness are enforced by deterministic IDs and validation; model changes must go through versioned schemas; Swift 6 concurrency requires care around contexts (UI/services on main context, background work in its own context/actor).
- Trade-off: `completeUntilFirstUserAuthentication` allows widgets/notification actions to read the store while the device is locked after first unlock; the optional app lock covers UI access (documented in the threat model).

## Alternatives

- Core Data: more setup, no `@Query`, still no cross-target sharing benefit; rejected.
- GRDB/SQLite: would add a third-party dependency and hand-written queries; rejected.
- SwiftData with CloudKit automatic sync: requires iCloud/CloudKit capability, not available on free provisioning and conflicts with the chosen Supabase sync; rejected.
- One store per target (app vs widget): duplicates data and breaks local-first consistency; rejected.
