# CLAUDE.md

Personal workout tracker for iPhone & iPad. The full product spec is in `SPEC.md` — read it
before any task and treat it as the source of truth.

## Hard rules
- **Clean-room**: never open, fetch or copy code from the openGym project (AGPL). Build from `SPEC.md` only.
- **Apple frameworks only.** No Swift packages, no SDKs, no analytics. Ask before adding any dependency.
- **No network calls** from the app (no `URLSession`). Sync is SwiftData + CloudKit private DB only.
- SwiftData models must stay CloudKit-compatible: optional or defaulted properties, no `.unique`,
  optional relationships with inverses.

## Architecture
- `App/` — entry point, app lock, scene setup
- `Models/` — SwiftData `@Model` types only
- `Engine/` — pure Swift training logic (progression, 1RM, plates, PRs). **No SwiftUI/SwiftData imports.**
- `Library/` — bundled exercise catalogue loading & search
- `Features/<Name>/` — one folder per screen (Today, Routines, Workout, History, Stats, Settings)
- `Health/` — HealthKit wrapper
- `Resources/` — `Localizable.xcstrings` (ar + en), exercise JSON & images
- `Tests/` — Swift Testing; Engine coverage first

## Conventions
- Swift 6, strict concurrency, zero warnings.
- Store weights in kg; convert at the UI edge.
- Every user-facing string goes through the String Catalog with Arabic and English.
  Check RTL layout for every new screen.
- Prefer small views and `@Observable` view models; keep views free of business logic.

## Workflow
- Work one phase at a time (see SPEC §4). Within a phase, propose a short plan, then implement in small commits.
- Write Engine tests **before** wiring the engine into UI.
- After each feature: build, run tests, and launch in the simulator (iPhone + iPad) to verify.
