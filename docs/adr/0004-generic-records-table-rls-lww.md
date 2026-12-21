# ADR 0004: Generic `records` JSONB table with RLS, LWW trigger and cursor pull

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20); shipped in Increment 2 (`supabase/migrations/0001_records.sql`)

## Context

Each builder brings their own Supabase project and applies the repo's migrations. Habito v1 spans many collections (habits, check-ins, foods, body metrics, workouts, cycle days, medications, doses, journal, tags) delivered across increments, and the sync contract is per-record LWW with tombstones, idempotent upserts, no realtime and small personal-scale data. Every table must be protected by row-level security as the tenant boundary. Fewer, simpler server objects are easier to review for security and easier for a builder to maintain.

## Decision

- One table `public.records(user_id uuid references auth.users on delete cascade, collection text, id uuid, data jsonb, updated_at timestamptz, device_id text, deleted_at timestamptz, server_seq bigint unique, primary key (user_id, collection, id))` with a collection-name check, a 128 KB payload check and an index on `(user_id, server_seq)`.
- RLS enabled; explicit `revoke all` from `public, anon, authenticated` followed by least-privilege `grant select, insert, update` on `public.records` and `grant usage` on `public.records_seq` to `authenticated`. Policies for select/insert/update `to authenticated` require `user_id = (select auth.uid())`; no delete policy. Clients only tombstone; rows vanish when the auth user is deleted (cascade).
- A single `before insert or update` trigger function (`public.records_apply_lww()` with `set search_path = ''`) assigns `server_seq` from `public.records_seq` and enforces LWW `(updated_at, device_id collate "C")`, returning `old` for stale writes so they are ignored without bumping `server_seq`.
- Push: PostgREST upsert on `(user_id, collection, id)` with `return=minimal` in batches. Pull: `server_seq > cursor` ordered ascending, paged 500; cursor stored locally per account. New modules add collection names and client models, not tables or policies.

## Consequences

- Easier: one RLS surface to review and test; no server migration per feature; uniform sync codec; cascade deletion for account removal; idempotent retries.
- Harder: Postgres cannot enforce typed payload fields, so validation lives in the client and the server only bounds size/shape; JSON payloads must stay backwards compatible across app versions; `data` duplicates nothing about ownership.
- No longer possible without a new migration: per-collection server queries or constraints; hard deletes by clients.

## Alternatives

- Typed tables per entity: stronger constraints but many policies/triggers/migrations and drift with the SwiftData schema; rejected.
- Per-op sync log (append-only mutations with server replay): more machinery and conflict complexity than LWW requires; rejected.
- Client-supplied `server_seq` or timestamp-based pull cursor: ties/ordering issues on equal timestamps; a trigger-assigned sequence is monotonic per row update; rejected.
