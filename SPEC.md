# Lift — Personal Nutrition, Activity & Workout Tracker for iPhone

> Product & technical specification. This is the single source of truth for what the app does.
> Where each health rule and number comes from: `SOURCES.md`.
> It describes **behaviour**, not code. Implement everything from this document.
>
> v1 is built for one person (the owner) on iPhone. The owner's goal is **body recomposition**
> (lose fat, build muscle) while starting gym training. Nutrition (§10–§13) comes first,
> then the workout tracker (§2–§7).

---

## 0. Ground rules (read first)

1. **Clean-room build.** This app is inspired by the open-source project *openGym* (AGPL-3.0).
   Do **not** open, fetch, read, or copy any code from that project or its repository.
   Everything you need is described here in plain language. The training formulas below
   (Epley, linear progression, double progression, Greyskull LP) are public domain knowledge.
2. **No server. No accounts. No analytics. No third-party SDKs.** Apple frameworks only.
   If a third-party Swift package ever seems necessary, stop and ask first.
3. **Privacy by construction.** Health data, weights and the diary never leave the device except
   the user's private iCloud (CloudKit) sync, handled by the OS. Since 2026-11-09 (owner's decision)
   the app goes online for one thing only: AI meal capture (Anthropic or Google, §18.3) and nutrition
   lookups (§18), from the `Network/` folder, switched on in Settings.
4. **Pure logic, fully tested.** All training logic (progression, 1RM, plate math, PRs)
   lives in plain Swift types with no UI or persistence imports, covered by unit tests.

---

## 1. Platform & stack

| Concern | Choice |
|---|---|
| Language / UI | Swift 6, SwiftUI |
| Targets | iPhone (v1). iPad layout deferred to phase 3. Minimum iOS 26 |
| Persistence | SwiftData |
| Sync | SwiftData + CloudKit **private** database (automatic, same Apple ID) |
| Health | HealthKit — read step count, read/write body mass, write workouts (phase 1B+) |
| Food data | Bundled read-only `foods.json` (§10.2); user foods in SwiftData |
| On-device AI (phase 2) | FoundationModels, only where Apple Intelligence is available; never required |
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
- **Curated** (owner's decision, 2026-11-17): about 120 common gym exercises are bundled, each with an
  Arabic name, how-to and cues (written for the app, AR + EN) and a note on how it serves the goal.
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

Nutrition & body (phase 1A):

```
UserProfile        sex, birthYear, heightCm, activity, goal (recomposition | fatLoss | muscleGain),
                   stepGoal, proteinPerKg, fatPerKg, kcal/protein/carbs/fat overrides (optional),
                   weightUnit, healthEnabled, reminderEnabled, reminderHour, onboardingDone
                   (one row; the workout `Settings` fields join it in phase 1B)

FoodItem           user-created food: foodId (String), nameEn, nameAr, servingName, servingGrams,
                   kcal, protein, carbs, fat (per serving), barcode?, isArchived

FoodLogEntry       date, slot (breakfast | lunch | dinner | snack), foodId? (nil = quick add),
                   title, titleAr, servings, servingLabel, source (food | quick | meal | import),
                   kcal, protein, carbs, fat  (totals — a snapshot taken at logging time)

MealTemplate       name, slot?, items -> [MealTemplateItem]
MealTemplateItem   order, foodId?, title, titleAr, servings, kcal, protein, carbs, fat (snapshot)

BodyMeasurement    date, waistCm
```

Same principle as workouts: a food log entry is an **immutable snapshot** of what was eaten.
Editing or deleting a food later never changes past days. Targets, gaps, suggestions and
streaks are **always derived** on demand from the log, the profile and the latest weight.
Steps are never stored — they are read from HealthKit when needed.

Key principle: a finished workout is an **immutable log of what happened** (editable by the
user, but never rewritten by the app). The **next prescription is always derived** from the log
on demand — no stored counters. Fixing a typo in an old set immediately fixes the next target.
Each `WorkoutEntry` stamps the plan it was built from (`planned*` fields) so the engine can tell
"the plan was edited" from "the user progressed".

---

## 4. Features by phase

### Phase 1A — Nutrition & activity (first)
1. **Onboarding / profile** — sex, birth year, height, weight, activity, goal, step goal;
   shows the computed daily targets with a "why this number?" line each, all overridable (§10).
2. **Food library** — bundled foods (AR/EN search) + my foods + saved meals (§10.2).
3. **Diary** — log by meal slot, change servings, delete, quick-add macros, custom food from a
   nutrition label, save a slot as a meal, copy yesterday, move between days.
4. **Today screen** — calories + protein/carbs/fat vs target and remaining; the **coach card**
   (gaps and compensation, §11); top meal suggestions with one-tap logging; steps vs goal;
   latest weight + quick log; streaks.
5. **Progress screen** — daily protein / fat / calories vs target (7 / 30 days), weight with
   7-day average, waist, period insights (§11.2), expected results (§13).
6. **HealthKit** — read steps; read/write body mass (opt-in).
7. **Reminder** — one local evening notification, only while some of the day is still open (§12b).
8. **Export / import** nutrition + body data as JSON (also used to import past logs).
9. Arabic + English, full RTL check. A visible note that targets are general estimates,
   not medical advice.

### Phase 1B — Personal coach (owner's decision, 2026-11-17; details in §19)
1. **Training profile** — days a week, preferred weekdays, gym (machines & free weights), group classes or
   a mix, experience, session length, limitations.
2. **Plan building by conversation** — the coach interviews the owner (like the meal assistant) and
   proposes a weekly plan; the app validates it and the owner approves it. Offline: a fixed interview and
   starter templates (full body, upper/lower, push/pull/legs, gym + classes).
3. **Plan** — a week of days (gym, class, cardio, rest); each gym day holds exercises with sets, rep range
   and rest. Everything editable; swap an exercise for one that works the same muscles.
4. **Exercise library** — about 120 curated exercises (§2) with Arabic names, how-to, cues, target
   muscles and how the exercise serves the goal; a catalogue of group classes.
5. **Coach Q&A** — questions about exercises, terms and the plan, answered in the chat.
6. **Attendance & check-in** — per session: done / partial / missed, effort 1–10, soreness, a note;
   workouts from Health (Apple Watch, GymNation …) are linked to the plan day.
7. **Recovery** — after a workout, a recovery notification (protein left today, sleep); warnings when the
   same muscle is trained hard with no rest day between, or after a short night before a hard session.
8. Arabic + English, full RTL check; export / import includes the training data.

Moved to the next stage: guided set-by-set logging, rest timer, history editing, the progression engine
(§5), PRs and 1RM — the former 1B items 5–7 and phase 2 items 1–3.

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
10. **Adaptive TDEE** from logged intake + weight trend once ≥ 14 days of both exist (§13).
11. **Expected results** for weight, waist and strength (§13), including training days in
    the compensation advisor.
12. **On-device meal ideas** with FoundationModels (only where available; the rule-based
    engine of §11 stays the default and the fallback).
    The model only combines 1–3 of the rule-based suggestions and words the idea; every number comes from the food
    list, and an idea that runs over what's left by more than 10 % (or 100 kcal) is dropped.

### Phase 2W — Apple Watch (owner's decision, 2026-11-19: before phase 3)
A watchOS 26 companion app for training from the wrist. The iPhone stays the source of truth (plan, history,
progression); the watch works on its own when the phone is away. Plan details: `docs/reports/apple-watch-plan.md`.
1. **Today's session on the watch** — the phone sends today's plan day with each exercise's prescription (§5),
   warm-up sets, supersets and the best past sets per exercise, over WatchConnectivity (device to device, no
   internet), and re-sends it whenever the plan or the log changes. Rest days show the next session.
2. **Logging sets** — one screen per set with the target weight and reps filled in; the Digital Crown changes weight
   (2.5 kg steps) and reps (1); ✓ completes the set. Warm-up, superset and drop-set rules are the phone's (`SetFlow`,
   `Warmup`), shared code from `Engine`.
3. **Rest timer** — starts on ✓; a haptic 10 s before the end and at the end; ±15 s.
4. **Workout session** — an `HKWorkoutSession` (traditional strength training) runs during the session: live heart
   rate and active energy, the app stays active when the wrist is down, and the workout with its energy and heart
   rate is saved to Health at the end. The phone then does not save the same workout again.
5. **Back to the phone** — the finished workout is sent to the phone and stored like one logged there (history,
   check-in, records, charts), exactly once. Without the phone nearby it waits on the watch and is sent later.
6. **Records and plates** — a haptic and a short note on a record (§6, phase 2 #2); tap the weight for the plate
   calculator (§7) with the owner's bar and plates.
7. **Watch face** — a complication / Smart Stack card: today's session or the next one.
8. Arabic + English, RTL checked on the watch.
Not in 2W: editing the plan on the watch, logging food, live mirroring of the session to the phone.
Implementation notes (2026-11-20): the phone sends the next 7 days, not only today, so a watch away from
the phone still knows the week; the sets come from the same `SessionBuilder` the phone starts a workout with.
A workout from the watch replaces a workout started on the phone for the same session that day only when
nothing in it was ticked; otherwise both are kept. Records on the watch use the past sets that decide them
(per weight: most reps, and most reps within the 1RM range). The watch face card reads the plan through the
app group `group.dev.personal.lift.63npnk`.

### Phase 3 — Native polish
1. **iPad layout** — `NavigationSplitView`: routines/history in the sidebar, workout or detail
   on the right; keyboard shortcuts for completing sets.
2. **Live Activity** — rest timer + current exercise on the lock screen and Dynamic Island.
   Implementation notes (2026-11-20): one activity per rest, started when a set is ticked, updated by ±15 s,
   ended by skip, finish or delete; it shows the countdown, a progress bar, the next set (same order as the
   watch: `NextSet` over `WorkoutCursor`) and the session's name. Local only (no push token); stale at the
   end of the rest. Widget extension target "Lift Widgets" (`Widgets/`), attributes shared in `LiveActivity/`.
3. **Widget** — today's workout / next session.
   Implementation notes (2026-11-20): Home Screen (small, medium) and lock screen (rectangular, circular,
   inline) sizes in "Lift Widgets". The app writes the same 7-day `WatchPlan` it sends the watch to the app
   group `group.dev.personal.lift.63npnk` a second after each change, and reloads the widget only when the
   plan changed. `TodayCard` decides what shows: today's open session and its exercises; once it is logged,
   the next session; on a rest day, the next session and its exercises. Redrawn at each midnight the plan covers.
4. **App lock** with Face ID.
5. **iCloud sync** verified between iPhone and iPad (enable CloudKit container last,
   once the schema is stable).
6. **Muscle map** — volume per muscle over the last 7 days, and "untrained for N days".
7. **Barcode** — scan a barcode with VisionKit and link it to a user food (local only, no lookup).

### Later (optional)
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

- [ ] Networking APIs only in `Network/` (lint: `Scripts/check-privacy.sh`); only §18 calls.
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
- With the network link conditioner at 100% loss the app stays fully functional; only AI capture
  (§18) reports that it is offline.
- Phase 1A: every nutrition engine rule in §10–§13 has a test (targets incl. floors and overrides,
  gap flags, suggestion ranking, every compensation path and cap, streaks, projection range).

---

## 10. Daily targets

### 10.1 Energy & macros
- **BMR** — Katch-McArdle `370 + 21.6 × lean kg` when a body-fat % is entered (lean kg = kg × (1 − bf%));
  otherwise Mifflin-St Jeor: `10·kg + 6.25·cm − 5·age + 5` (male) / `− 161` (female).
- **TDEE, measured first** (owner's decision, 2026-11-17): the average daily burn of §15.2 over the last 14 days,
  counting only days with Health data (active energy or steps), once there are ≥ 7 such days. Otherwise
  TDEE = BMR × activity factor: sedentary 1.2, light 1.375, moderate 1.55, active 1.725, very active 1.9.
  The same TDEE drives the target and the planned deficit, so the two never disagree.
- **Calories** by goal — see §15 (pace-based loss/gain, maintenance = TDEE,
  recomposition = TDEE × 0.90). Never below BMR (if it would be, use BMR and say so).
- **Protein** = proteinPerKg × weight (default 2.0, allowed 1.6–2.2).
- **Fat** = fatPerKg × weight (default 0.8, never below 0.6).
- **Carbs** = what's left: `(kcal − 4·protein − 9·fat) / 4`, never below 0. If nothing is left,
  fat drops toward its 0.6 g/kg floor first, then carbs are 0.
- Weight used = average of the last 7 days of weigh-ins (or the latest one).
- Any of kcal / protein / carbs / fat can be overridden. Non-overridden carbs stay the remainder;
  if carbs are overridden but kcal is not, kcal = `4p + 4c + 9f`.
- Each target carries a reason (BMR, activity, goal adjustment, BMR floor, g/kg, remainder,
  overridden) shown as the "why this number?" line.

### 10.2 Food library
- Bundled `Resources/Foods/foods.json`, read-only, never in SwiftData. Each food: `id`,
  `nameEn`, `nameAr`, `category`, values **per 100 g** (`kcal`, `protein`, `carbs`, `fat`),
  `servings[]` (`nameEn`, `nameAr`, `grams`), `approximate` (composite dishes), `source`.
- Values from USDA FoodData Central (public domain). Gulf/Arab composite dishes are computed
  from their ingredients and marked approximate. Generated by `Scripts/foods/build_foods.py`
  from `Scripts/foods/foods.csv`.
- Search by Arabic or English name; Arabic search ignores diacritics and treats
  أ/إ/آ = ا, ة = ه, ى = ي.
- **Rebuild (owner's decision, 2026-11-17; plan in `docs/reports/rebuild-plan.md`)** — the library is the only
  source of numbers for foods it has:
  - Grows to ~800–1,500 foods: everyday drinks as separate foods (plain tea, tea with sugar, tea with milk, karak,
    Arabic coffee…), Gulf breakfast, common Saudi packaged products (label or Open Food Facts, with barcode) and
    USDA generics. Every non-approximate row keeps its FoodData Central id.
  - **Recipes**: Gulf dishes are stored as ingredient lists (grams per portion of verified foods) instead of one
    approximate number; the draft shows the components and each can be changed.
  - **Portion table**: each food lists its household servings (cup, spoon, piece, slice, can, small / medium /
    large plate) with the gram weight and its source in `SOURCES.md`.
- **Accuracy test**: a golden set of the owner's real phrases with reference values (food, grams, kcal) runs as a
  test. Target: the right food in ≥ 95 % of phrases and kcal within ±10 % for foods the library has.

## 11. Gaps, suggestions & compensation

### 11.1 Day status
For a day: eaten totals, remaining = target − eaten, and flags, the same for calories, protein, carbs
and fat (owner's decision, 2026-11-10):
- `short(value)` — below 90 % of its target (end-of-day judgement; during the day the UI shows
  "remaining").
- `over(value)` — above 110 % of its target.

### 11.2 Period insights (7 / 30 days, logged days only)
Average intake vs target; for each of calories, protein, carbs and fat alike (owner's decision,
2026-11-10): days below 90 % or above 110 % of its target ("often" = at least 30 % of logged days and
at least twice), and weekdays where it runs ≥ 20 % above the period average and above target (e.g.
weekends). Ranked by how often, not by which value; "on track" when nothing stands out. Example:
"Protein below target on 22 of 30 days — 45 g short on average."

### 11.3 Meal suggestions (rule-based, offline)
Calories, protein, carbs and fat count alike (owner's decision, 2026-11-10): a food ranks high when it
fills what is left of all four and goes over none — no single macro is favoured.
Candidates: bundled foods (typical serving, also ×1.5 and ×2), my foods, saved meals (×1 only).
Excluded: anything not allowed for the slot. The budget for this meal is
`remaining ÷ meals still to come today` (at least 1), then capped for one sitting: at most 40 % of
the day's calories (at least 400 kcal), scaling all four values down together, and protein at most
`max(30, 0.55 × kg)` g. "Budget" below means that.
Score (higher is better; equal scores keep the smaller serving, then the id):
- **fit** — the average, over the values still open (more than 50 kcal / 5 g left), of
  `min(amount, budget) / budget`; weight 0.6;
- **overshoot** penalty — for each value, `min(1, (amount − budget) / max(budget, scale))` when over,
  with scale 300 kcal / 15 g so a trace of a value already met costs little; weight 0.6 for calories,
  0.3 for each macro;
- **familiarity** — how often it was logged in the last 30 days (0–1), weight 0.1.
Top distinct foods (4 on the coach). Reasons: fits what's left today (fit ≥ 0.5 and almost no
overshoot), fits your calories or goes over them, a usual choice, and a warning for any macro it
takes over today's target ("12 g over your fat target").

### 11.4 Compensation advisor
Inputs: eaten, targets, BMR, weight, steps today, step goal, meals still to come.
Surplus = eaten kcal − target kcal; fat excess = eaten fat − target fat.
In order:
1. **Adjust the rest of the day** — if fat excess > 5 g and meals remain: keep remaining meals
   lean (fat budget 0, calorie budget = what is left). If fat is over but calories are within
   target, say so: no extra activity is needed if the remaining meals stay lean.
2. **Extra steps** — if surplus ≥ 100 kcal: net walking cost ≈ `0.0004 kcal × kg` per step;
   steps = surplus / cost, rounded up to 500, on top of the step goal. Max 6,000 extra steps.
3. **Cardio** alternative — net kcal/min = `(MET − 1) × 3.5 × kg / 200`; stationary bike
   (MET 6.8) by default; minutes rounded up to 5. Max 45 min.
4. **Spread over the coming days** — whatever the day caps cannot cover: reduce the next days by
   ≤ 150 kcal each (never below BMR), up to 7 days.
Training days (phase 2): on a training day the session is not counted against the surplus (the targets already
include the usual training) and any cardio goes after the session; the spread in step 4 uses only the coming days
that are not training days in the active plan, so training days keep their full calories.
Under 100 kcal surplus there is no activity advice. The advice text is explicit that it
compensates the extra **calories** (most of which came from fat), it never suggests skipping
meals, and it never goes below BMR.

## 12. Meals: free logging in categories

- There is **no fixed number of meals**. The owner eats 2–4 times a day plus tea, soft drinks and
  snacks, and logs whatever was eaten whenever it was eaten. Nothing is asked about meals in onboarding.
- Every entry goes into one of four categories, which only make the diary easier to read:
  breakfast, lunch, dinner, snack. The default follows the clock (04–11 breakfast, 11–16 lunch,
  16–22 dinner, otherwise snack) and can be changed while logging or later on the entry.
- The day's totals are the sum of everything logged; targets are daily, and commitment is judged
  over the week and the month (§15.2), never per meal.
- Suggestions assume up to two more sittings before noon, one until 21:00 and none after. The
  protein budget of one suggestion is capped at max(30 g, 0.55 g/kg). When one sitting is left and
  more than 70 g of protein remains, the assistant suggests a small protein "bridge" (protein milk,
  Greek yogurt) instead of an unrealistic single meal.
- Logging is by **household units, not weight** (piece, sandwich, cup, spoon, small / medium /
  large plate). Accuracy comes from calibration (§15.3), not from weighing food.

## 12b. Steps & motivation
- Steps today and per day from HealthKit (`stepCount`); default goal 8,000 (editable).
- Streaks (consecutive days, today counts once achieved and never breaks a streak while in
  progress): balanced day — calories, protein, carbs and fat all within ±10 % of their targets, none
  counting more (owner's decision, 2026-11-10) — step goal reached, day logged (≥ 50 % of target kcal).
- Evening reminder (local, opt-in, default 20:00): scheduled for today only while a value is still
  open at the last refresh — any of calories, protein, carbs or fat with at least 20 % of its target
  left (and at least 200 kcal / 15 g / 15 g / 10 g). It names what's left of all four alike, plus two
  suggestion names; removed once the day is covered (owner's decision, 2026-11-10).

## 13. Expected results
- **Phase 1A**: weekly weight change expected from the average logged intake vs TDEE, using
  7,700 kcal ≈ 1 kg, shown as a **range** (TDEE ± 10 %), plus the observed trend
  (slope of weigh-ins over the last 28 days, needs ≥ 4 weigh-ins over ≥ 14 days).
  For recomposition the text explains that the scale may move slowly and that waist and
  strength are the better signals.
- **Phase 2**: adaptive TDEE (intake − 7,700 × observed weekly change / 7), shown as "measured
  maintenance" next to the estimate once ≥ 14 complete days and the weigh-in trend exist (display only, §15.3);
  strength trend = average change of each exercise's best e1RM over the last 8 weeks (≥ 2 sessions ≥ 14 days
  apart); waist trend = slope over 8 weeks (≥ 3 measurements over ≥ 14 days).

## 15. Goal, cumulative deficit & calibration

### 15.1 Goal and pace (asked during onboarding, editable in Settings)
| Goal | Daily calories |
|---|---|
| Lose weight | TDEE − pace × 7,700 / 7 (pace 0.25 / 0.4 / 0.5 / 0.75 / 1 kg a week) |
| Maintain | TDEE |
| Gain (muscle) | TDEE + pace × 7,700 / 7 (pace 0.25 / 0.5 kg a week) |
| Recomposition | TDEE × 0.90 |

Safety: loss pace ≤ 1 % of body weight a week; deficit ≤ 25 % of TDEE; gain ≤ 0.5 kg a week;
never below BMR. Each cap adds a "why this number?" reason. Optional target weight → expected date
(weeks = (target − current) ÷ weekly change). Changing the goal or pace restarts the cumulative count.

### 15.2 Weekly budget and cumulative deficit
- A day counts only when its log is **complete**: at least half of the day's calorie target is
  logged, or it holds an imported whole-day total, or the owner marked it complete. The owner can
  also mark a day incomplete. From 21:00 an incomplete day with something logged triggers
  "Is today's log complete?".
- Burn per day, best source first: active energy from Health, BMR × 1.1 + active; steps,
  BMR × 1.2 + steps × 0.0004 × kg; otherwise TDEE. Always in real kcal (never scaled by calibration).
- **Week** (calendar week, locale's first weekday): planned = (TDEE − target) × 7;
  actual = Σ(burn − intake) over complete days; remaining days = days not yet counted (today
  included until complete); "about N kcal a day keeps you on plan" = (planned − actual) ÷ remaining.
- **Cumulative** since the goal start: Σ(burn − intake); expected kg = −Σ ÷ 7,700.
- **Commitment** (progress screen): the last four calendar weeks and the last 30 days, each judged on
  the average daily (burn − intake) over its complete days ÷ the planned daily deficit:
  ≥ 150% beyond plan, ≥ 80% on plan, ≥ 50% close, below that off plan. A week needs 3 complete
  days and the month 10, otherwise "too few days". For maintenance, within ±150 kcal a day is on
  plan and ±300 close. One heavy day never decides a week.

### 15.3 Calibration from weigh-ins
Portions are estimated, so logged calories are systematically off. Over the last 28 days, with
≥ 10 complete days and ≥ 4 weigh-ins spanning ≥ 14 days:
adaptive TDEE = average logged intake − weekly weight change × 7,700 / 7;
factor = adaptive ÷ TDEE, clamped to 0.6–1.25.
**The factor never changes a target or the burn** (owner's decision, 2026-11-17): scaling the calorie target
while protein and fat stayed in grams pushed the target below BMR and carbs toward zero (≈ 1,150 kcal and
22 g carbs for the owner). It is a check on the logging instead: below 0.9 the UI says the logs come to about
N % of what the weight trend implies, so portions are probably logged smaller than they are; above 1.1, larger;
in between, that the logs match the weight trend. Otherwise it shows what data is still needed.

## 16. Faster logging, preferences & Health sources (step 1, phase 1)

### 16.1 Logging
- **Quick picks**: favourites first, then the foods logged most in the last 30 days (ties: most
  recent), up to 8. Imported day totals never count.
- **Log a past meal again**: the last 6 meals (a day's slot with its items, last 14 days, today
  excluded) — one tap copies the snapshots into the chosen slot.
- **Meal tray**: foods are added to a tray (serving chips, quick amounts ×0.5 / 1 / 1.5 / 2 / 3, fine
  stepper) and logged together; "Log now" logs the tray with the current item. Swipe a row to add it
  straight to the tray or to favourite it.

### 16.2 Preferences
- Allergens: milk, egg, gluten, peanut, tree nuts, sesame, fish, shellfish, soy. Bundled foods carry
  best-effort tags (`allergens` column in `foods.csv`); the UI always says to check the label.
- Foods with an avoided allergen and **hidden** foods are never suggested; logging them shows a warning.
  **Favourites** count as fully familiar in suggestion scoring and pin to quick picks.
- Asked during onboarding (allergies), edited in Settings → Food preferences; long-press a suggestion
  to hide it.

### 16.3 Health sources (read only, opt-in)
- Active energy per day — first choice for daily burn: BMR × 1.1 + active (§15.2).
- Workouts from any app (Apple Watch, GymNation …) shown on the Activity tab.
- Last night's sleep (the source with the most sleep, never summed across sources).
- Food other apps saved to Health today, with a one-tap "add to my log" (this app's own samples
  excluded) so nothing is counted twice.
- When the read set grows, existing users are asked again once (`healthPermissionsVersion`).

## 17. Step 2 — assistant intelligence (planned; meal understanding moved to §18)
- **On-device first**: Apple's FoundationModels framework (no network, Apple-only). Arabic is not yet
  supported by Apple Intelligence, so Arabic input/output goes through Apple's on-device Translation
  framework (ar ↔ en) around the model until Apple adds Arabic; a cloud model is a later, opt-in
  decision that would change the no-network rule.
- **Meal understanding**: free text ("two eggs and half a plate of kabsa") → structured items mapped
  to library foods and portions via tool calling into the existing library/engine (the model never
  invents nutrition numbers; values come from `foods.json`).
- **Knowledge library**: bundled, curated articles and a glossary written for this app, each citing
  trusted sources (WHO, Saudi MOH / SFDA guidance, NIH ODS, USDA Dietary Guidelines, ISSN position
  stands). Used both as in-app guidance content and as retrieved context for answers. Answers must
  cite the article they used and carry the not-medical-advice note.
- **Goal-based suggestions and meal assessment** (deferred from step 1): "protein-rich breakfast from
  my usual foods", lighter alternatives, a per-meal score and how it fits the day.

## 14. Assistant home & look

Visual reference: the owner's `Design /` folder (prompt + reference image). Dark-first:
midnight background with a purple/magenta glow, glass cards and pills, purple→magenta gradient
buttons. A second palette ("calm mint") is selectable in Settings.

- **Home = the assistant**: a fluid glowing orb with a companion face (eyes look around, blink,
  happy / thinking / concerned moods, ripples when it speaks, swells with the voice level),
  "Hi, [name]! How can I help your nutrition goals today?", one row of four quick-option icons
  (Log a meal, Meal suggestions, Step counter, View progress — icons only, their titles read by
  VoiceOver; the whole home fits on one screen without scrolling), and one "Today" card: four rings (kcal, protein,
  carbs, fat) and the steps with a progress bar. Nothing else, so the home stays clean (owner's
  request, 2026-11-10). No coach headline on the home: singling out protein would suggest it matters
  more than the rest; the orb's mood still follows the coach. No daily-report icon — the Today card already shows the day and opens the
  report — and no weight icon: weight isn't daily, it lives in Progress.
- **Meal suggestions** have their own screen: "Left today" with all four values alike (kcal,
  protein, carbs, fat), the compensation card, and a 2-column grid "Suggested for the rest of today";
  each tile shows kcal and P · C · F with none highlighted (log with +, "Don't suggest this" from the
  context menu), ranked by §11.3.
- **Chat** has its own screen (header button): the conversation lasts for the session only and is
  never saved; a reply that points to a screen shows it as a button. Example prompts when empty.
- **Bottom tab bar**: Assistant, Reports (daily report), Progress, Steps. Settings from the gear.
  It shrinks while scrolling down and grows back on scrolling up or a tap, like Apple's apps.
  Everything opened from the home (quick options, the Today card) or from a chat reply opens as a
  sheet, so a swipe down always returns where it came from (owner's request, 2026-11-10).
- **Voice language** is chosen apart from the app's language (owner's request, 2026-11-10): Apple's
  recognizer listens for one language at a time and can't detect it. Automatic = Arabic when the app
  or the iPhone uses Arabic, else English; Arabic or English can be fixed in Settings, or by holding the
  mic. While listening the bar names the language. Typing accepts both languages.
- **Input bar**: type a request, tap the mic to talk (live waveform), or the camera to add a meal
  (barcode, meal photo, label). From the home, quick actions and food descriptions ("2 eggs and a
  cup of laban") open their screen directly; questions open the chat with the answer. Voice uses Apple Speech
  with `requiresOnDeviceRecognition` — if on-device recognition isn't available for the
  language, the app says so and typing still works. Speech recognition stays on the device.
- **Understanding requests** (rule-based, Arabic + English, offline): log a meal, daily report,
  progress, steps, weight, "weight 84.5" (logs it), protein left, calories left, "what's left
  today?" (all four values, with a button to the daily report), "what should I eat?" (the
  suggestions screen; in the chat, the top one with all four values), settings; a sentence naming foods from the library counts as
  logging a meal; anything else gets a short help reply. Keywords are matched
  after the §10.2 normalization; Arabic-Indic digits are accepted.
- Arabic copy is gender-neutral (nominal or passive forms, no gendered imperatives).
- Numbers, digits and calendar follow the phone's region settings; birth years and ages are
  always Gregorian.

## 18. AI meal capture (online — owner's decision, 2026-11-09)

The owner rarely knows a meal's protein or carbs, only what it was and roughly how much. So logging
asks for **what and how much**, never for macros; values come from the library, a label, a barcode
lookup or the AI, in that order of trust.

### 18.1 Flow
- "Log a meal" opens the assistant in **meal mode**: "What did you eat?" with text, voice and camera.
- **Local first** (offline, instant): the parser (§18.2) matches the library and the owner's foods.
  If every item matches and has an amount, the draft appears without going online.
- Otherwise — an unmatched item, a free sentence, a photo — the AI (§18.3) reads it.
- **Draft card**: each item with its amount (grams or household size, editable), kcal, protein and a
  source badge (library, my food, AI estimate, label, barcode); the category (default by time,
  editable); one "Log" action. Items the library doesn't have are saved to my foods (per 100 g) when
  logged, so next time they match locally.
- Manual macros stay available only as an advanced option of "New food".

### 18.2 Local parser (Engine, offline)
- Splits on "و", "and", commas, "+" and new lines.
- Amounts: digits (Arabic-Indic too), number words (1–10, half, quarter), Arabic dual forms
  ("حبتين", "بيضتين", "كوبين"…).
- Units: g, kg, ml, cup, spoon, piece, slice, plate, bowl, can, loaf, sandwich; sizes small / medium / large.
- Matching uses the §10.2 normalization over the library and my foods; the portion is the matching
  serving × the amount, or grams when given.
- **Honest matching (rebuild, 2026-11-17)**: each match carries a confidence. A weak match, or two close
  candidates, is never picked silently: the draft shows the choices ("plain tea? with sugar? karak?"). Known traps
  are explicit rules (tea is not karak; "a slice of cheese" is sliced cheese).
- **Learned portions**: when the owner changes the serving of a food, that serving becomes the default for that
  food next time. Frequent combinations can be saved as a meal and logged again with one tap.

### 18.3 AI service
- Two providers, so the owner can compare them (owner's decision, 2026-11-10); each has its own key and
  model, and Settings picks the one that logs meals:
  - **Claude** via the Anthropic Messages API (raw HTTP, `anthropic-version: 2026-10-21`):
    `claude-opus-5-5` (default) or Claude Haiku 5.5 at a lower cost.
  - **Gemini** via Google's Interactions API (raw HTTP, `POST /v1beta/interactions`,
    `Api-Revision: 2026-05-20`): `gemini-4-argon` (default) or `gemini-3.8-flash` at a lower cost.
    Requests set `store: false` so Google doesn't keep them.
- Keys are entered by the owner in Settings and kept in the Keychain (one per provider, this device only);
  never in the project.
- Both get the same instructions, the library (id, names, per-100 g values) as context and the same answer
  schema. The model must use a library id when a food fits (the app then uses the bundled values),
  otherwise estimate per-100 g values; web search (Claude's web search tool, Gemini's Google Search) is
  allowed for branded and restaurant items. Claude answers through a strict `record_meal` tool, Gemini
  through a JSON response format with the same schema: items (names ar/en, library id or estimate, grams,
  portion text, per-100 g kcal/protein/carbs/fat, source note), an optional category, and at most one
  clarifying question when an amount can't be inferred.
- **Comparison**: the model that reads meals is shown on the assistant page and in "Log a meal" (a chip
  that also switches model), while reading ("Reading with …") and on the draft card, which can have the
  other one read the same input again. Each logged item keeps the model that read it (`aiModelRaw`,
  exported too), and the daily report shows it next to the amount, so results can be compared over
  time. Settings → AI assistant → Compare sends one meal (text and/or photo) to two models at
  once and shows the values the app would log, the time taken and an estimated cost from list prices;
  nothing is logged from there.
- Photos are downscaled to at most 1280 px and re-encoded as JPEG (metadata dropped) before sending.
- Offline, a wrong key or a quota error never blocks logging: the local draft and manual entry work.
- **The AI reads, the library counts (rebuild, 2026-11-17)**: the catalogue sent to the model holds ids and names
  only, no values. The model splits a plate into its components (a known dish maps to its recipe) and picks a
  library or my-food id for each; the app takes the values from the library. Only a food with no fitting id gets
  the model's estimate, shown with an "estimate" badge, and it is saved to my foods only after the owner confirms
  it. With web search off, Claude is forced to call `record_meal`.

### 18.4 Camera
- **Barcode** (VisionKit) → Open Food Facts (no key) → per-100 g values → the owner gives the amount;
  the product is saved to my foods with its barcode, so it is found offline next time.
- **Label photo** → the AI reads the per-100 g (or per-serving) values.
- **Meal photo** → the AI lists the items with estimated portions; the owner confirms before logging.


## 19. Personal coach (phase 1B — owner's decision, 2026-11-17)

### 19.1 Training profile
Days per week (1–7), preferred weekdays (optional), modality (gym | classes | mixed), experience
(new | some | experienced), session length in minutes, limitations (free text, e.g. "lower back").
Asked by the coach's interview, editable in Settings.

### 19.2 Plan
- A plan is a week of days; each day is gym, class (one class type from the catalogue), cardio or rest.
  Gym days list exercises from the library with sets, rep range (`repsMin`–`reps`), rest seconds and a note.
- One plan is active. Plans come from the AI, a template or manual editing; each keeps its rationale
  ("why this split").
- **Validation** (Engine, offline; returns reasons the UI shows on the proposal):
  - every exercise id exists in the library;
  - the number of training days matches the profile;
  - weekly hard sets per major muscle (chest, back, shoulders, quads, hamstrings, glutes): 10–20;
    6–20 for a new trainee — below or above is flagged, not blocked. A set counts fully for the
    exercise's primary muscles; for the minimum, its secondary muscles count half a set; the maximum
    counts primary sets only (so pressing doesn't inflate the shoulders);
  - the same major muscle trained hard (≥ 4 primary sets, or a hard class) on two consecutive days is
    flagged (Saturday → Sunday counts);
  - an estimated session length (sets × (work 40 s + rest)) above the profile's length is flagged.
- Classes count toward weekly volume by intensity: hard 4, moderate 2, light 0 sets per loaded muscle group.
- **Templates** (offline): 1–3 days full body; 4 upper/lower; 5–6 push/pull/legs; mixed modality gives
  half the days (rounded down) to classes, alternating with gym days. Classes are picked from a rotation,
  skipping any that would train a muscle hard the day before or after another hard day. Compound lifts
  first; new trainees 3 × 8–12 (compound) and 2 × 10–15 (isolation). Sets are then balanced into the
  weekly range (one set at a time, 2–5 per exercise) and trailing exercises dropped while a session is
  longer than the owner's session length (at least three stay).

### 19.3 Coach conversation (online, with limits)
- Uses the provider and key of §18.3, with a separate "Coach uses AI" switch in Settings.
- Sent upstream, and nothing else: the training profile, goal, sex, age, weight rounded to the kg, the
  current plan, check-ins of the last 4 weeks and the library's exercise ids and names. Never the food
  diary, Health samples or the name.
- Both providers answer in one JSON format (Claude: `output_config.format` JSON schema; Gemini: the same
  schema as its response format): a short message, the library exercise ids it mentions (shown as buttons),
  an optional plan using library ids only, and the training profile the interview learned. The app checks the
  proposal (§19.2) and shows it with its notes; nothing changes until the owner accepts it. On accepting,
  exercises and classes missing from the library are left out and the learned profile is saved.
- Claude's history is replayed exactly as sent and received (append-only, thinking blocks included); Gemini
  gets earlier turns as text because interactions aren't stored.
- Interview: one question at a time — days, goals, gym/classes, experience, session length, limitations.
- No medical advice; pain or injury questions are referred to a professional. Arabic is gender-neutral.
- The conversation lasts for the session only. Offline or without a key: the fixed interview and templates.

### 19.4 Attendance & recovery
- Check-in per plan day: done | partial | missed, effort 1–10, soreness 0–3, note; linked to a Health
  workout of that day when there is one.
- Adherence: sessions done ÷ planned, for this week and each of the last 4 weeks; one missed day never
  decides a week.
- **Recovery advisor** (Engine, offline), in order:
  1. After a workout (check-in or a new Health workout today): protein left today and a sleep target of
     7–9 h; one local notification per day.
  2. **Same muscle, no rest**: tomorrow's plan trains hard a major muscle trained hard today → suggest a
     lighter version or swapping days.
  3. **Short sleep before a hard session**: under 6 h last night and today is a gym day or a hard class →
     suggest lowering the sets by a third or a lighter session.
  4. **Soreness**: soreness 3 on two check-ins in a row → suggest an extra rest day.
