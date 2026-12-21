# ADR 0008: Native Liquid Glass system-first visual system with material fallback

Status: accepted
Date: 2026-12-20
Decided by: Ajay Bhatia — Approved at launch gate G-01 (2026-12-20); built in Increment 1

## Context

Habito ships on iOS 18 through iOS 27 and on iPhone and iPad. The owner chose a Native Liquid Glass, system-first look: SF Pro text styles, SF Symbols, grouped inset lists, one accent colour and a small fixed habit palette. Third-party UI kits or custom drawing would age badly, complicate accessibility and duplicate system behaviour. Liquid Glass APIs exist only on iOS 26+, so the app must compile with Xcode 27 while running on iOS 18.

## Decision

- Build the visual system in `habito/DesignSystem/` from system components and tokens: semantic colours (accent deep teal plus background/label colours), spacing and radii constants, SF text styles, a `ProgressRing` built with SwiftUI shapes/`Canvas`, and reusable row/badge/empty-state components. No third-party UI or charting library.
- Use system navigation (`NavigationStack`), tab bar on iPhone and `NavigationSplitView` on iPad, grouped inset lists and forms, `ContentUnavailableView` for empty states, and Swift Charts for later health charts.
- Gate Liquid Glass-only APIs behind `if #available(iOS 26.0, *)`; on earlier OS versions use standard materials (`.regularMaterial`) and system chrome. Custom glass is limited to at most one surface; everything else uses system bars and list backgrounds so the OS selects the right appearance.
- Fixed habit palette of eight named colours (asset-catalog colour sets with light/dark variants); every colour combination used for text or essential icons meets WCAG 2.1 AA (≥ 4.5:1 body, ≥ 3:1 large/icons). All custom animation and transition helpers check Reduce Motion.
- All controls use stable `accessibilityIdentifier`s, VoiceOver labels/values and at least 44×44 pt hit targets. Typography uses Dynamic Type text styles and `@ScaledMetric` where needed.

## Consequences

- Easier: automatic platform look and future OS adaptation, accessibility built in, one design vocabulary across screens, no design-system dependency.
- Harder: must review every screen on both an iOS 26+ simulator and a non-26 target (iOS 26.5 simulator plus availability review; no iOS 18 runtime installed); two rendering paths where glass is used; colour contrast must be checked for both appearances.
- Trade-off: less distinctive branding than a custom-drawn UI, consistent with the owner's system-first preference.

## Alternatives

- Custom-drawn "glass" cards on all versions: fragile, hurts contrast/legibility and accessibility, and conflicts with native feel; rejected.
- Third-party UI/design-system package: adds a dependency and drifts with OS releases; rejected.
- Require iOS 26 to avoid fallbacks: violates the iOS 18 floor; rejected.
- Multiple accent themes: expands contrast-review surface and conflicts with one-accent simplicity; rejected for v1.
