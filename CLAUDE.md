# CLAUDE.md

Personal nutrition, activity & workout tracker for iPhone (v1, one user, goal: body recomposition).
The full product spec is in `SPEC.md` — read it before any task and treat it as the source of truth.

## Hard rules
- **Clean-room**: never open, fetch or copy code from the openGym project (AGPL). Build from `SPEC.md` only.
- **Apple frameworks only.** No Swift packages, no SDKs, no analytics. Ask before adding any dependency.
- **No network calls** from the app (no `URLSession`). Sync is SwiftData + CloudKit private DB only.
- SwiftData models must stay CloudKit-compatible: optional or defaulted properties, no `.unique`,
  optional relationships with inverses.
- `PersonalData/` holds the owner's health data and is gitignored — never commit or copy it elsewhere.

## Architecture
- `App/` — entry point, root/tab view, model container
- `Models/` — SwiftData `@Model` types only
- `Engine/` — pure Swift logic: `Engine/Nutrition` (targets, gaps, suggestions, compensation,
  streaks, projection) and later `Engine/Training` (progression, 1RM, plates, PRs).
  **Foundation only — no SwiftUI/SwiftData imports.** Engine returns reason enums; the UI localizes them.
- `Library/` — bundled read-only catalogues (foods now, exercises in phase 1B) loading & search
- `Features/<Name>/` — one folder per screen (Onboarding, Today, Nutrition, Stats, Settings; Workout later)
- `Features/Shared/` — shared views, formatters, reason → text
- `Health/` — HealthKit wrapper (steps, body mass)
- `Resources/` — `Localizable.xcstrings` (ar + en), `Foods/foods.json`
- `Scripts/` — dev-time generators (e.g. `Scripts/foods/build_foods.py` → `foods.json`)
- `Tests/` — Swift Testing; Engine coverage first

The Xcode project uses folder-synchronized groups: new files inside these folders are picked up
without editing `project.pbxproj`.

## Conventions
- Swift 6, strict concurrency, zero warnings.
- Store weights in kg and food in grams; convert at the UI edge.
- Every user-facing string goes through the String Catalog with Arabic and English.
  Check RTL layout for every new screen.
- Prefer small views and `@Observable` view models; keep views free of business logic.

## Workflow
- Work one phase at a time (see SPEC §4: 1A nutrition → 1B workout → 2 → 3). Within a phase,
  propose a short plan, then implement in small commits.
- Write Engine tests **before** wiring the engine into UI.
- Before each commit run `sh Scripts/check-privacy.sh` (no networking APIs, Engine imports Foundation only).
  It is a script, not a test: the simulator cannot read the project folder.
- After each feature: build, run tests, and launch in the iPhone simulator (iPad from phase 3) to verify.
