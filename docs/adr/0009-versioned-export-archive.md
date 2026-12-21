# ADR 0009: Versioned `.habito.json` export archive with merge or replace import

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20); shipped in Increment 2 (`ExportArchiveService`, `BackupSection`)

## Context

Users own their data: they must be able to back it up and move it without the app or a cloud account. The app has many collections across increments, evolves its schema, and syncs with LWW `(updatedAt, deviceID)` semantics. An export must be portable, readable, and must not leak device-local preferences or tombstones; an import must reject corrupt or unsupported files before changing anything and must play well with sync.

## Decision

- Export format: one UTF-8 JSON file with extension `.habito.json`, shape `{"format":"habito-export","schemaVersion":1,"exportedAt":"<ISO-8601>","appVersion":"<marketing> (<build>)","collections":{"<collection>":[<record>, ...]}}`. Each record is the synced payload plus `id` and `updatedAt`; tombstones (`deletedAt` set), `isDirty`, `modifiedByDeviceID` and device-local preferences (appearance, units, reminders, lock, privacy, cursor, device id) are excluded. Collections are the active rows of every shipped module at export time.
- Export happens only on explicit user action after a plaintext warning, using SwiftUI `.fileExporter` (`HabitoBackupDocument` in `BackupSection`). Import uses SwiftUI `.fileImporter` with a 50 MB archive limit (100k records per collection, 250k total). It never writes to the App Group container or logs content.
- Import decodes and validates first: `format == habito-export`, `schemaVersion == 1`, known collection names, bounded record counts and string lengths, required typed fields (unknown fields are ignored for forward compatibility). Invalid or corrupt files show a list of failures and change nothing.
- Valid imports offer **Merge** (match by `id` within collection; the record with the greater `(updatedAt, deviceID-like tiebreak)` wins; records absent from the archive are kept) or **Replace** (after destructive confirmation, within a transaction, local active rows of shipped collections are soft-deleted and replaced by the archive). Cancelling changes nothing. Imported/updated records are marked `isDirty = true` with the current device id so they sync like local edits; import works offline.
- `schemaVersion` is bumped only for breaking shape changes; readers reject versions they do not know. Later increments add collections without bumping the version because collection names are additive.

## Consequences

- Easier: readable user-owned backups, lossless Export → Replace round-trip, idempotent Export → Merge, import participates in sync and offline use, one codec tested across increments.
- Harder: client-side validation must cover every collection's typed payload; reverse import into older app versions is unsupported; Merge needs a deterministic tiebreak and careful handling of records created on another device; Replace must soft-delete and mark dirty so deletions propagate to cloud.
- Trade-off: no encryption in the archive (warned to the user); sensitive data protection relies on the user's chosen storage and the system share sheet.

## Alternatives

- SQLite/SwiftData store file export: opaque, version-fragile and unsafe across OS versions; rejected.
- ZIP of per-collection CSV files: loses types (arrays, optionals) and needs multiple validation paths; rejected.
- Encrypted archive: requires key management/password UX not in v1 scope; deferred.
- Include tombstones and settings: breaks portability and leaks device-specific state; rejected.
