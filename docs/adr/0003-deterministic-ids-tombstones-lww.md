# ADR 0003: Deterministic day-record identity, tombstones and LWW conflict resolution

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20)

## Context

Sync is offline-first, last-write-wins per record, with no realtime. Two devices can independently create the same logical check-in (same habit, same local date), edit the same record, delete records, and later reconnect in any order. Retried uploads must be idempotent. The day boundary is the device-local calendar date and weeks start Monday. The identity and conflict rules are fixed in Increment 1's local models even though the server arrives in Increment 2, because changing them later would invalidate stored records.

## Decision

- Day-keyed records get deterministic client ids: `UUIDv5(namespace, name)` where name is the natural key — habit id + `dayKey` for `HabitCheckIn`; step id + `dayKey` for `RoutineStepCheckIn`; kind + `dayKey` for `BodyMetric`; `dayKey` for `CycleDay`/`JournalEntry`; medication id + `dayKey` + `timeMinutes` for `MedicationDose`; fixed names for daily goals. Parents (habits, steps, groups, foods, workouts, medications, tags, entries with random identity) use random UUIDs.
- `dayKey` is the local calendar date formatted `yyyy-MM-dd`; all day arithmetic uses `Calendar` (never 86 400-second offsets); ISO weeks Monday–Sunday in the device time zone; future day keys are rejected by services.
- Deletes are soft deletes: `deletedAt` set while the row stays in the store (tombstone). Unchecking a check-in or step and decrementing a quantity to zero soft-deletes the deterministic row; re-checking resurrects the same id with `deletedAt = nil` and a newer `updatedAt`.
- Conflict resolution is LWW on `(updatedAt, modifiedByDeviceID)`: the greater `updatedAt` wins; equal timestamps break ties by the lexicographically greater device id. The same rule runs on the server trigger (Increment 2) and the client apply step, so all devices converge. Client clocks are trusted; skew is an accepted limitation.

## Consequences

- Easier: idempotent push, no duplicate check-ins from two devices, no server-generated ids, tombstones propagate deletes, deterministic unit tests.
- Harder: every day-keyed model must use the shared deterministic-ID helper (review/test enforced); soft-deleted rows accumulate and stay in sync payloads; checking/unchecking creates revised tombstones rather than hard deletes; changing a habit's kind/schedule reinterprets existing rows.
- No longer possible without migration: switching to server-assigned ids or hard deletes.

## Alternatives

- Server-assigned UUIDs for all rows: breaks offline creation and idempotent retries; rejected.
- Unique constraint on (habit, date) with merge-by-natural-key on sync: requires payload-specific server logic per collection and still needs tombstones; rejected in favour of deterministic ids.
- Hard deletes plus a separate tombstone log: two storage mechanisms to reconcile; rejected.
- Hybrid logical clocks / server time LWW: removes clock-skew effects but adds a clock protocol for offline devices; rejected for v1.
