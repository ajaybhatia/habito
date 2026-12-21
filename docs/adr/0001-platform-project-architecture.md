# ADR 0001: iOS 18 floor, Swift 6, Xcode 27 JSON project and shared-folder architecture

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20)

## Context

The repository is a fresh Xcode 27.3 template with a JSON project file (`habito.xcodeproj/project.xcproj`), iOS 27.3 deployment target, Swift 5 mode and one app target. Habito must reach iPhone and iPad users on iOS 18+, support Liquid Glass on iOS 26+ with a fallback on older systems, run on each builder's own free or paid Apple account, and later share code with a widget extension, App Intents and tests. The project format is new and hand-editing it carries schema risk; the app must not depend on secrets or Ajay's team/bundle identity.

## Decision

- Set `IPHONEOS_DEPLOYMENT_TARGET = 18.0` for all targets and `SWIFT_VERSION = 6.0`, keeping the template's `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_APPROACHABLE_CONCURRENCY = YES`.
- Keep the Xcode 27 JSON project format. Use synced-folder `target-membership` so new files need no project edits, and keep structural edits (test targets in Increment 1, widget extension `HabitoWidgets` now shipped in Increment 3, package reference for `supabase-swift` still pending) few and each validated with `xcodebuild -list`, `build` and `test`.
- Organise code as `habito/` (app UI, design system, features) and `Shared/` (models, engines, store services, support), where `Shared/` is compiled into the app target, the hostless `HabitoCoreTests` target and later the widget/intents targets — no local Swift package and no module import.
- Put identity and configuration in `Config/Shared.xcconfig` with committed defaults and an optional `#include?` of gitignored `Config/Local.xcconfig` (`DEVELOPMENT_TEAM`, `HABITO_BUNDLE_ID`, `HABITO_APP_GROUP_ID`, Supabase host/anon key). Values reach the app via Info.plist keys read by `AppEnvironment`. No team id is committed.
- Gate every iOS 26+ Liquid Glass API behind `if #available(iOS 26.0, *)` with a standard-material fallback; keep custom glass to at most one surface.

## Consequences

- Easier: one module, simple tests, widgets share code by folder membership, builders override identity/secrets without code edits, guest mode works with no config.
- Harder: no compiler-enforced module boundary between `Shared/` and UI (enforced by review); duplicated compilation in app/tests/widget; the JSON project format is unfamiliar so structural edits need care and verification.
- No longer possible: relying on iOS 26-only APIs unconditionally; committing a fixed team id or secrets; assuming Swift 5 concurrency semantics.

## Alternatives

- Local Swift package `HabitoCore`: cleaner boundary but the Xcode 27 JSON package-reference schema is unverified; rejected for now, can be revisited.
- Legacy `.pbxproj` via XcodeGen: moves away from the repo's native format and adds tooling; rejected.
- Keep iOS 27.3 deployment target: fails the iOS 18+ requirement and excludes older devices; rejected.
