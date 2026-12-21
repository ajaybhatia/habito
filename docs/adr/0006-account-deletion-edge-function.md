# ADR 0006: Account deletion through the `delete-account` Edge Function

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20); shipped in Increment 2 (`supabase/functions/delete-account/index.ts`, `verify_jwt = true`)

## Context

In-app account deletion must remove both the user's cloud records and the Supabase auth user. Deleting an auth user requires the service-role/admin API, which must never ship in the client. The app is source-distributed, so each builder deploys the function into their own Supabase project.

## Decision

- Ship `supabase/functions/delete-account/index.ts` (Deno) with JWT verification; the function resolves the caller only through `auth.getUser()` using the request's bearer token (401 when missing/invalid), creates an admin client from the function's own `SUPABASE_SERVICE_ROLE_KEY` environment, and calls `auth.admin.deleteUser(user.id)`. `records.user_id` has `on delete cascade`, so the rows are removed in the same operation. Responses are `200 {"deleted": true}` or a generic error with no internal detail; the function accepts no user identifier from the body.
- The app calls it only after an explicit destructive confirmation, then signs out and offers to wipe local data; failure leaves account and data untouched.
- README documents deploying the function (`npx supabase functions deploy delete-account`) and configuring function JWT verification in `supabase/config.toml`.

## Consequences

- Easier: service-role key stays server-side; deletion is one atomic auth operation with FK cascade; testable against local Supabase (401/no token, self-deletion, rows gone, other user untouched).
- Harder: builders must deploy one Edge Function before account deletion works; function invocation failures need a clear retryable error in the UI.
- No longer possible without changing this decision: client-side self-deletion or deletion without a server function.

## Alternatives

- A `security definer` SQL RPC deleting from `auth.users`: touching the auth schema from SQL is fragile across Supabase versions; rejected.
- Client calls admin API directly: would require shipping the service-role key; rejected outright.
- Soft-delete account and purge later via a scheduled job: still needs privileged deletion and adds a scheduler; rejected.
