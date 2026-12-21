# ADR 0005: Official `supabase-swift` as the only runtime dependency

Status: proposed (SPM package wiring pending)
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20); wrapper shipped behind `#if canImport(Supabase)` in Increment 2

## Context

Accounts and sync (Increment 2) need email/password auth, session refresh, password recovery deep links, and authenticated PostgREST/Edge Function calls against each builder's Supabase project. Rolling these on raw `URLSession` would mean hand-written token storage/refresh, PKCE/recovery handling and request signing — a security-sensitive surface. The project otherwise intends to use only system frameworks.

## Decision

- Add the official `supabase-swift` package (Auth, PostgREST, Functions products) via Swift Package Manager, pinned to an exact version in the project's package resolution, and use it for auth, session Keychain storage, REST upsert/select and Edge Function invocation. No other runtime third-party dependency is added in v1.
- Keep Supabase access behind small wrappers in `Shared/Auth` and `Shared/Sync` so screens and engines never import the SDK directly; record the resolved version and audit result in the Increment 2 security evidence.
- **Current status (Increment 2):** `supabase-swift` is **not** yet added to `habito.xcodeproj/project.xcproj`, so `SupabaseAuthClient` is gated behind `#if canImport(Supabase)` (zero resolved SPM dependencies today) and no production `SupabaseSyncTransport` is wired in `AccountSyncCoordinator.syncNow()` yet.
- Do not add a third-party HTTP client, Markdown renderer, chart library or UI kit; use `URLSession`, Swift Charts, `AttributedString(markdown:)` and SwiftUI.

## Consequences

- Easier: standard auth flows, Keychain session handling, maintained PostgREST mapping; fewer bespoke security-sensitive lines.
- Harder: one external dependency to keep pinned/audited; SDK API changes need wrapper updates; the package must be added to the Xcode 27 JSON project and resolved before build (Increment 2 ticket).
- Trade-off: build-time network access is needed once to resolve the package (README documents it).

## Alternatives

- Hand-written URLSession auth + REST client: avoids a dependency but re-implements token refresh, Keychain, recovery and retry logic; rejected.
- Third-party BaaS SDKs (Firebase, Realm): different backend or adds another vendor; rejected.
- No SDK, SQL over direct Postgres connection: impossible securely from a mobile client; rejected.
