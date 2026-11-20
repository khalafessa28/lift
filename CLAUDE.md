# CLAUDE.md

Personal nutrition, activity & workout tracker for iPhone (v1, one user, goal: body recomposition).
The full product spec is in `SPEC.md` — read it before any task and treat it as the source of truth.
`SOURCES.md` maps every health rule and number to its source (or marks it a design choice);
update its row whenever such a rule changes.

## Hard rules
- **Clean-room**: never open, fetch or copy code from the openGym project (AGPL). Build from `SPEC.md` only.
- **Apple frameworks first.** Third-party SDKs/packages are allowed when they clearly improve the app
  (owner's decision, 2026-11-17), but ask before adding each one and say what it sends off-device. No analytics.
- **Network only in `Network/`** (owner's decision, 2026-11-09; Gemini added 2026-11-10): the AI meal assistant
  (Anthropic Messages API or Google Gemini Interactions API, raw `URLSession`, one key per provider in the
  Keychain) and nutrition lookups (Open Food Facts). Nothing else goes online:
  no analytics, no tracking; health data, weights and the diary never leave the device. Everything except
  AI capture must keep working offline. Sync is SwiftData + CloudKit private DB only.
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
- `Features/<Name>/` — one folder per area (Assistant, Onboarding, Nutrition, Progress, Settings; Workout later)
- `Features/Shared/` — shared views, formatters, reason → text
- `Watch/` — the watchOS 26 companion app (phase 2W); its target also compiles `Engine/` and uses
  `Resources/` (strings, icon) minus the food and exercise catalogues
- `WatchWidget/` — the watch face / Smart Stack card (widget extension); reads the plan the watch app
  shares through the app group `group.dev.personal.lift.63npnk`
- `LiveActivity/` — `RestActivityAttributes`, shared by the app and the iPhone widget extension
- `Widgets/` — the iPhone widget extension "Lift Widgets" (phase 3): the rest Live Activity and the
  "Today's workout" widget; its target also compiles `Engine/` and reads the plan the app writes to the app group
- `WatchUITests/` — XCUITest walk-through of the watch app with `-demo -noHealth`; saves a screenshot per
  screen (`TEST_RUNNER_LIFT_UI_LANGUAGE=ar` for Arabic)
- `Health/` — HealthKit wrapper (steps, body mass)
- `Network/` — the only place with networking: Anthropic and Gemini clients, meal AI, Open Food Facts, Keychain
- `Resources/` — `Localizable.xcstrings` (ar + en), `Foods/foods.json`
- `Scripts/` — dev-time tools: `foods/build_foods.py` (foods.csv → foods.json), `strings/build_catalog.py`
  (compiler-extracted keys + `strings/ar.json` → Localizable.xcstrings; run after a build), `gen_pbxproj.py` (first bootstrap only — the project file is now
  edited in place; re-running it would drop the watch target)
- `Tests/` — Swift Testing; Engine coverage first

The Xcode project uses folder-synchronized groups: new files inside these folders are picked up
without editing `project.pbxproj`.

## Conventions
- Swift 6, strict concurrency, zero warnings.
- Store weights in kg and food in grams; convert at the UI edge.
- Every user-facing string goes through the String Catalog with Arabic and English: add the Arabic to
  `Scripts/strings/ar.json`, build, run `build_catalog.py` (it fails on missing keys). Arabic copy is
  gender-neutral (no gendered imperatives). Check RTL layout for every new screen.
- Calendar-sensitive maths (ages, birth years) uses the Gregorian calendar explicitly; display follows the region.
- Prefer small views and `@Observable` view models; keep views free of business logic.

## Workflow
- Work one phase at a time (see SPEC §4: 1A nutrition → 1B workout → 2 → 3). Within a phase,
  propose a short plan, then implement in small commits.
- Write Engine tests **before** wiring the engine into UI.
- Before each commit run `sh Scripts/check-privacy.sh` (no networking APIs, Engine imports Foundation only).
  It is a script, not a test: the simulator cannot read the project folder.
- After each feature: build, run tests, and launch in the iPhone simulator (iPad from phase 3) to verify.
