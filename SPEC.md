# Lift — Personal Workout Tracker for iPhone & iPad

> Product & technical specification. This is the single source of truth for what the app does.
> It describes **behaviour**, not code. Implement everything from this document.

---

## 0. Ground rules (read first)

1. **Clean-room build.** This app is inspired by the open-source project *openGym* (AGPL-3.0).
   Do **not** open, fetch, read, or copy any code from that project or its repository.
   Everything you need is described here in plain language. The training formulas below
   (Epley, linear progression, double progression, Greyskull LP) are public domain knowledge.
2. **No server. No accounts. No analytics. No third-party SDKs.** Apple frameworks only.
   If a third-party Swift package ever seems necessary, stop and ask first.
3. **Privacy by construction.** The app makes **zero network requests of its own**.
   The only data that leaves the device is the user's private iCloud (CloudKit) sync,
   handled by the OS.
4. **Pure logic, fully tested.** All training logic (progression, 1RM, plate math, PRs)
   lives in plain Swift types with no UI or persistence imports, covered by unit tests.

---

## 1. Platform & stack

| Concern | Choice |
|---|---|
| Language / UI | Swift 6, SwiftUI |
| Targets | iPhone + iPad (one universal app). Minimum iOS/iPadOS 18 |
| Persistence | SwiftData |
| Sync | SwiftData + CloudKit **private** database (automatic, same Apple ID) |
| Health | HealthKit — read/write body mass, write workouts |
| Charts | Swift Charts |
| Rest timer on lock screen | ActivityKit (Live Activity + Dynamic Island) |
| Widgets | WidgetKit ("Today's workout") — phase 3 |
| App lock | LocalAuthentication (Face ID / Touch ID), optional, off by default |
| Notifications | UserNotifications (local only) for rest-timer end |
| Localization | String Catalog, **Arabic (RTL) + English** from day one |
| Tests | Swift Testing for logic; XCUITest smoke test for the workout flow |

### SwiftData + CloudKit constraints (must follow, or sync silently breaks)
- Every stored property is optional **or** has a default value.
- No `@Attribute(.unique)`.
- All relationships are optional and have inverses.
- Schema changes after first release go through a `VersionedSchema` + migration plan.

---

## 2. Exercise library

- Source: **free-exercise-db** (github.com/yuhonas/free-exercise-db), public domain (Unlicense),
  876 exercises, each with: `id`, `name`, `force`, `level`, `mechanic`, `equipment`,
  `primaryMuscles`, `secondaryMuscles`, `instructions[]`, `category`, `images[]` (2 JPGs).
- Bundle `exercises.json` and the images **inside the app** (no runtime download).
  Provide a small script (`Scripts/import-exercises.swift` or shell) that pulls a pinned
  commit, converts to the app's format, and drops it into the asset folder.
- The library is **read-only seed data**, not stored in SwiftData. User-created exercises
  are stored in SwiftData (`CustomExercise`) with an optional user photo; strip EXIF/GPS
  from any photo before saving.
- Arabic names: add an `ar` name field, initially empty, filled progressively. Fall back
  to English when missing.
- Browse & search: by name (AR/EN), muscle, equipment. "My equipment" filter in Settings
  hides exercises needing equipment the user doesn't own.
- Body map (phase 2): front/back SVG-style silhouette; tap a muscle to filter.

---

## 3. Data model (SwiftData)

```
Routine            name, weekday? (1–7 or nil = floating), order, notes,
                   defaultPolicy (ProgressionPolicy), items -> [RoutineItem]

RoutineItem        exerciseId (String), order, mode (reps | time | cardio),
                   sets, reps (top of range), repsMin (bottom, double progression only),
                   seconds (time mode), weight (starting load, optional),
                   increment (optional override), restSeconds,
                   policy override (optional), supersetGroup (Int?), isUnilateral

Workout            date, startedAt, endedAt, routineId?, notes, bodyWeightKg? (snapshot),
                   entries -> [WorkoutEntry]

WorkoutEntry       exerciseId, order, plannedSets, plannedReps, plannedRepsMin, plannedSeconds,
                   targetWeight, excludeFromProgression (Bool), sets -> [WorkoutSet]

WorkoutSet         order, kind (warmup | working | drop | extra), weight, reps, seconds,
                   rir? (0–5), done (Bool), leftReps?/rightReps? (unilateral)

BodyWeight         date, kg, source (manual | health)

Settings           unit (kg | lb), weekStart (sat | sun | mon), ownedPlates, barWeights,
                   ownedEquipment, appLockEnabled, healthSyncEnabled, defaultRest
```

Key principle: a finished workout is an **immutable log of what happened** (editable by the
user, but never rewritten by the app). The **next prescription is always derived** from the log
on demand — no stored counters. Fixing a typo in an old set immediately fixes the next target.
Each `WorkoutEntry` stamps the plan it was built from (`planned*` fields) so the engine can tell
"the plan was edited" from "the user progressed".

---

## 4. Features by phase

### Phase 1 — MVP (usable in the gym)
1. **Library** — browse, search, view exercise detail (images + instructions).
2. **Routines** — create/edit routines, assign to weekdays, reorder items, set sets/reps/rest.
3. **Starter plans** — Push/Pull/Legs, Upper/Lower, Full Body 3×, 5×5. Loading one creates
   ordinary editable routines.
4. **Today screen** — today's routine (by weekday) with a big "Start" button; on a rest day,
   say when the next session is. Latest body weight + quick "log weight".
5. **Guided workout** — one exercise at a time (swipe/next), sets as rows:
   weight & reps pre-filled from the engine's prescription, tap ✓ to complete a set,
   rest timer starts automatically, add/remove set, swap exercise, notes. Screen stays awake.
6. **Rest timer** — countdown with ±15 s, haptic + local notification at the end
   (works when the app is backgrounded).
7. **History** — list of workouts; open, edit any set, change the date, delete;
   "log a past workout" manually.
8. **Unit toggle** kg/lb with correct conversion of stored data on display (store kg internally).
9. **Arabic + English**, full RTL layout check.
10. **Export / import** all data as one JSON file (Share sheet / Files). This is the backup.

### Phase 2 — Progress
1. **Progression engine** (section 5) with a visible "why this number?" line per exercise.
2. **PR detection** during the workout (heaviest weight, best reps at a weight, best e1RM)
   with a small celebration.
3. **Estimated 1RM** per exercise with a chart over time (section 6).
4. **Charts** — body weight vs goal line; weekly volume; per-exercise e1RM.
5. **Activity heatmap** — a year of training days (GitHub-style grid).
6. **HealthKit** — import body-mass samples; optionally write body mass and each finished
   workout as `HKWorkout` (traditional strength training) with duration.
7. **Plate calculator** (section 7).
8. **RIR column** (optional, Settings), colour-coded 0–5.
9. **Supersets, warm-up sets, drop sets** in the workout UI.

### Phase 3 — Native polish
1. **iPad layout** — `NavigationSplitView`: routines/history in the sidebar, workout or detail
   on the right; keyboard shortcuts for completing sets.
2. **Live Activity** — rest timer + current exercise on the lock screen and Dynamic Island.
3. **Widget** — today's workout / next session.
4. **App lock** with Face ID.
5. **iCloud sync** verified between iPhone and iPad (enable CloudKit container last,
   once the schema is stable).
6. **Muscle map** — volume per muscle over the last 7 days, and "untrained for N days".

### Later (optional)
- Apple Watch companion for logging sets from the wrist.
- AI coach using the user's own API key stored in the Keychain; suggestions only,
  the user approves every change; clearly labelled as sending training history to the provider.
- Structural-balance ratios between lifts.

---

## 5. Progression engine

### 5.1 Reading a past session honestly
For one exercise in one past session, consider **only the planned working sets**
(ignore warm-ups and sets added beyond the plan). The session is a:
- **hit** if every planned set was marked done with **reps ≥ target**;
- **miss** otherwise — a set done with fewer reps, a set never marked done,
  or fewer sets than planned all count as a miss.

A session that fell apart must never advance the load.

The baseline is the **most recent session of this exercise within the same routine**.
If the routine has none yet, use the exercise's most recent session from any routine.
If the plan's sets/reps were edited since that session, **restart from the new plan**
(keep the last lifted weight unless the user also changed the weight) and say
"Plan changed — starting from your new target."

Sessions flagged `excludeFromProgression` are skipped.

### 5.2 Load increment & rounding
- Default increment: **5 kg / 10 lb** for lower-body & back lifts (legs, glutes, hips, back);
  **2.5 kg / 5 lb** for everything else. Overridable per routine item.
- New weights are snapped to the increment grid (e.g. 61.3 with 2.5 → 62.5), but if the
  current weight is off-grid (e.g. a sled at 397 lb), simply add the step.

### 5.3 Policies
Each routine has a default policy; each item may override it.

| Policy | Rule |
|---|---|
| **Off** | Targets stay as set. |
| **Linear** | Hit → weight + increment. Miss → same weight. **3 misses in a row** at that weight → deload. |
| **Double progression** | Rep range `[repsMin, reps]` at a fixed weight. Each session, aim for one rep more than last time (within the range). When **every set reaches the top of the range** → weight + increment, reps back to `repsMin`. Beating your previous best reps at this weight counts as progress (resets the stall counter). 3 stalls in a row → deload. |
| **Greyskull LP** | Two straight sets + a final set to failure (AMRAP). If the AMRAP set beats the target reps → weight + increment; if it reaches **double** the target reps → weight + **2×** increment. Any miss → immediate deload of 10%. |
| **Add time** (timed holds) | Every set held for the full duration → +5 s. 3 short sessions in a row → back off and build up again. |

**Deload**: new weight = last weight × **0.90** (configurable 0.50–0.95), rounded **down**
to the grid. A change of weight ends a stall streak (stalls are only counted at the same weight).

### 5.4 Bodyweight exercises
No load to add, so progress in reps: hit → +1 rep (+2 for unilateral so both sides get one).
Above a ceiling (top of range) → go back to the bottom and **add a set**, up to **6 sets**.
At 6 sets, hold and suggest "add weight or a harder variation".

### 5.5 Explainability
The engine returns `{ weight?, reps?, seconds?, sets?, kind, reason }` where
`kind ∈ first | up | hold | deload | off` and `reason` is a localized sentence, e.g.
- "Every rep last time — +2.5 kg."
- "Short 3 sessions in a row — back off to 90 kg and build up again."
- "Nothing logged yet — this session sets the baseline."

The UI shows `reason` under each exercise's target.

---

## 6. Estimated 1RM

- Default formula **Epley**: `1RM = w × (1 + r / 30)`. Optional: Brzycki `w × 36 / (37 − r)`,
  Lombardi `w × r^0.10` (Settings).
- A single rep is its own 1RM. Do **not** estimate above **12 reps** (return nil) —
  formulas diverge too much.
- Ignore sets with weight ≤ 0 or not done. For unilateral sets use one side's reps.
- Per workout, the exercise's e1RM is its best set. Round to 0.1.

---

## 7. Plate calculator

Inputs: target weight, bar weight (barbell 20 kg / 45 lb, EZ bar, trap bar, Smith — all
editable in Settings), and the plates the user owns (with counts).
Output: plates **per side**, largest first (greedy), and the nearest loadable weight
if the exact target isn't possible. Show as a simple visual bar.

---

## 8. Privacy & security checklist

- [ ] No `URLSession` usage anywhere in the app target (add a unit test or lint check).
- [ ] No third-party packages.
- [ ] `PrivacyInfo.xcprivacy` present and accurate (no tracking, no collected data).
- [ ] HealthKit usage strings explain exactly what is read/written; HealthKit is opt-in.
- [ ] Photos for custom exercises: EXIF/GPS stripped before saving.
- [ ] Data protection: `completeUntilFirstUserAuthentication` (default) or stronger.
- [ ] Optional Face ID lock; when locked, the app switcher snapshot is blurred.
- [ ] Export files contain only the user's own data, written via the Share sheet.

---

## 9. Definition of done (per phase)

- Builds with zero warnings in Swift 6 strict concurrency.
- All logic tests pass; progression engine has a test for every row of the policy table,
  every deload path, the plan-changed path, and bodyweight progression.
- App launches and runs a full workout in Arabic (RTL) and English on iPhone and iPad simulators.
- No network calls observed (run once with the network link conditioner set to 100% loss — app
  must be fully functional).
