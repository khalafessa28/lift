# SOURCES — where every rule and number in the app comes from

Checked on 2026-11-17 against each paper's PubMed or publisher record (abstract level unless noted).
Every row has one status:

- **Sourced**: the number appears in the cited source and was confirmed there.
- **Sourced, adapted**: the source supports the idea, but the app's exact number is our pick inside or near it.
- **Mismatch**: the app differs from the current source; a fix is pending the owner's decision.
- **Design choice**: no source; a product decision the owner can change.
- **Unverified**: a source exists but its exact wording was not confirmed (only secondary summaries were reachable).

When a rule changes in code, update its row here in the same commit.

---

## 1. Energy (Engine/Nutrition)

| Rule in the app | Code | Status | Source |
|---|---|---|---|
| BMR = 10·kg + 6.25·cm − 5·age + 5 (men) / − 161 (women) | `EnergyEngine.bmr` | **Sourced** | Mifflin MD, St Jeor ST et al. *A new predictive equation for resting energy expenditure in healthy individuals.* Am J Clin Nutr 1990;51(2):241–247. doi:10.1093/ajcn/51.2.241 — [PubMed 2305711](https://pubmed.ncbi.nlm.nih.gov/2305711/) |
| BMR = 370 + 21.6 × lean kg (when body-fat % is known) | `EnergyEngine.bmr` | **Unverified (textbook)** | Katch-McArdle, as given in McArdle WD, Katch FI, Katch VL, *Exercise Physiology* (textbook; primary derivation not checked). The closely related Cunningham equation, 500 + 22 × fat-free mass: Cunningham JJ, Am J Clin Nutr 1980;33(11):2372–2374 ([PubMed 7435418](https://pubmed.ncbi.nlm.nih.gov/7435418/)), gives values about 10 % higher (≈1,710 vs 1,558 kcal for 55 kg lean). |
| Activity multipliers 1.2 / 1.375 / 1.55 / 1.725 / 1.9 | `ActivityLevel.factor` | **Unverified** | A widespread convention; no primary source found. Physical-activity-level ranges from doubly-labelled-water studies (FAO/WHO/UNU) are similar (1.2 bed-bound to ~1.9–2.0 very active). Used only as a fallback: once ≥ 7 of the last 14 days have Health data, TDEE is the measured burn (§10.1). |
| Burn with Apple Watch: BMR × 1.1 + active energy | `EnergyBalance.burn` | **Design choice** | 1.1 ≈ the thermic effect of food (~10 %) plus light movement, with no single source for this exact form. |
| Burn from steps: BMR × 1.2 + steps × 0.0004 kcal/kg | `kcalPerStepPerKg` | **Design choice** | Derived: ~0.5 kcal/kg/km walking ÷ ~1,300 steps/km. Not from one paper. |
| Calories from macros 4 / 4 / 9 kcal per g | `Macros.kcalFromMacros` | **Sourced** | Atwater general factors — FAO Food and Nutrition Paper 77, *Food energy: methods of analysis and conversion factors* (2003). [fao.org/3/Y5022E](https://www.fao.org/3/Y5022E/y5022e04.htm) |
| 7,700 kcal = 1 kg of body weight | `EnergyEngine.kcalPerKg` | **Sourced, with known error** | The classic 3,500 kcal/lb rule. Hall KD. *What is the required energy deficit per unit weight loss?* Int J Obes 2008;32:573–576 ([PubMed 17848938](https://pubmed.ncbi.nlm.nih.gov/17848938/)) shows it **overestimates** the deficit needed by leaner people and over long periods. The app keeps it for simplicity and corrects with calibration from weigh-ins (§15.3). |
| Expected-change band TDEE ± 10 % | `Projection.tdeeUncertainty` | **Design choice** | Roughly the typical error of prediction equations; not a cited figure. |

## 2. Goals and pace

| Rule | Code | Status | Source |
|---|---|---|---|
| Fat loss at most 1 % of body weight per week (paces 0.25–1 kg) | `maxLossShareOfWeight` | **Sourced** | Helms ER, Aragon AA, Fitschen PJ. *Evidence-based recommendations for natural bodybuilding contest preparation.* JISSN 2014;11:20 — 0.5–1 %/week to keep muscle. [PMC4033492](https://pmc.ncbi.nlm.nih.gov/articles/PMC4033492/) |
| Deficit never above 25 % of TDEE, never below BMR | `maxDeficitShare` | **Design choice** | Safety cap. |
| Muscle gain at most 0.5 kg/week (paces 0.25 / 0.5) | `maxGainRateKg` | **Sourced, adapted** | Iraki J, Fitschen P, Espinar S, Helms E. *Nutrition recommendations for bodybuilders in the off-season.* Sports 2019;7(7):154 — 0.25–0.5 % of body weight per week. [PMC6680710](https://pmc.ncbi.nlm.nih.gov/articles/PMC6680710/). Fixed kg is slightly above 0.5 % for people under 100 kg. |
| Recomposition = TDEE − 10 % | `recompositionShare` | **Sourced idea, design number** | Recomposition in trained people is documented: Barakat C et al. *Body recomposition: can trained individuals build muscle and lose fat at the same time?* Strength Cond J 2020;42(5):7–21. doi:10.1519/SSC.0000000000000584. The 10 % is our pick for a "modest deficit". |

## 3. Macros

| Rule | Code | Status | Source |
|---|---|---|---|
| Protein 1.6–2.2 g/kg, default 2.0 | `proteinPerKgRange` | **Sourced, adapted** | Morton RW et al. Br J Sports Med 2018;52(6):376–384 ([PubMed 28698222](https://pubmed.ncbi.nlm.nih.gov/28698222/)): gains in fat-free mass plateau at ~1.62 g/kg/day. The 2.2 upper bound is the paper's upper confidence limit as usually quoted — **not confirmed** from the full text. The ISSN position stand (Jäger R et al. JISSN 2017;14:20, [PMC5477153](https://pmc.ncbi.nlm.nih.gov/articles/PMC5477153/)) recommends 1.4–2.0 g/kg, and up to 2.3–3.1 g/kg of **lean** mass in a deficit. |
| Fat 0.8 g/kg default, never below 0.6 g/kg | `fatPerKg`, `minFatPerKg` | **Design choice** | Common practice, with no single source. Helms 2014 gives fat as 15–30 % of calories instead. |
| Carbs = calories left | `EnergyEngine.targets` | **Design choice** | |
| Short / over = 10 % off target | `GapAnalyzer.band` | **Design choice** | |
| "Often" = ≥ 30 % of days, ≥ 2 days; weekday pattern = 1.2× average | `PeriodAnalyzer` | **Design choice** | |

## 4. Weight trend and calibration

| Rule | Code | Status | Source |
|---|---|---|---|
| 7-day average weight; 28-day least-squares slope; ≥ 4 weigh-ins over ≥ 14 days | `WeightTrend` | **Design choice** | Standard smoothing; thresholds are ours. |
| Adaptive TDEE = intake − slope × 7,700 / 7; factor clamped 0.6–1.25; ≥ 10 complete days | `Calibration` | **Design choice** | Energy-balance arithmetic (inherits the 7,700 error above). Clamp and thresholds are ours. Since 2026-11-17 the factor only flags under/over-logging (outside 0.9–1.1); it never scales targets. |
| Adaptive TDEE shown as "measured maintenance" once ≥ 14 complete days back it; display only | `CalibrationResult.showsAdaptiveTDEE` | **Design choice** | SPEC §4 phase 2 #10. Same arithmetic as the row above; never changes a target (owner's decision 2026-11-17). |
| Waist trend: least-squares slope over 56 days, ≥ 3 measurements spanning ≥ 14 days | `WaistTrend` | **Design choice** | SPEC §13. Longer window than weight because waist is measured less often. |
| Week judged on ≥ 3 logged days, month on ≥ 10; maintenance tolerance ±150 kcal | `Adherence` | **Design choice** | |

## 5. Compensation (cardio and steps)

MET formula: kcal/min = (MET − 1) × 3.5 × kg / 200 (net of resting burn) — standard MET arithmetic.
Values from the **2024 Adult Compendium of Physical Activities** (Herrmann SD et al. J Sport Health Sci 2024,
[PubMed 38242596](https://pubmed.ncbi.nlm.nih.gov/38242596/); tables at [pacompendium.com](https://pacompendium.com/conditioning-exercise)).

| Activity | App MET | 2024 Compendium | Status |
|---|---|---|---|
| Stationary bike, general | 6.8 | 6.8 | **Sourced** |
| Elliptical, moderate | 5.0 | 5.0 | **Sourced** |
| Rowing machine, moderate | 5.0 | 5.0 (< 100 W, moderate effort) | **Sourced** (was 7.0, the 2011 value; fixed 2026-11-17) |
| Brisk walk | 4.8 | 4.8 (3.5–3.9 mph, brisk) | **Sourced** (was 4.3, the 2011 value; fixed 2026-11-17) |

Training days (SPEC §4 phase 2 #11): the day's session is not counted against a surplus (targets already include the
usual training), cardio is suggested after the session, and the spread over the coming days skips the plan's training
days so they keep their full calories: **Design choice**.

Caps (≤ 6,000 extra steps, ≤ 45 min cardio, ≤ 150 kcal/day spread over ≤ 7 days, never below BMR): **Design choice**.

## 6. Food values (Resources/Foods/foods.json)

- **89 of 146 foods: Sourced.** Each row of `Scripts/foods/foods.csv` with `approx = 0` carries its USDA
  FoodData Central SR Legacy id (`fdc_id`, public domain, [fdc.nal.usda.gov](https://fdc.nal.usda.gov/)), and
  `python3 -I Scripts/foods/verify_usda.py` checks kcal, protein, carbs and fat against the official download
  (kcal to the unit, macros to 0.1 g). First run, 2026-11-17: 33 of 85 rows differed and were corrected, e.g.
  chicken thigh 209 → 179 kcal, canned light tuna in water 116 → 86, hummus 166 → 237, peanut butter 588 → 598,
  ghee 900 → 876.
- Choices among USDA records (**Sourced, adapted**): hummus = "Hummus, commercial" (restaurant style, with oil);
  dates = Deglet Noor (SR has no Khalas or Sukkari); Arabic coffee = brewed coffee; samoli = hamburger roll;
  sliced cheese = processed American cheese; plain cake = butter pound cake.
- Serving weights follow USDA household portions where one fits (egg, slice, cup, medium fruit, thigh).
  **Design choices**: Gulf plate sizes (rice and dishes: small 250, medium 350–400, large 500–550 g), date 10 g
  (Gulf dates are larger than USDA's 7 g Deglet Noor), samoli 60 g (USDA bun 44 g), soda can 330 ml,
  istikana tea glass 100 ml, tamees loaf 250 g.
- **57 of 146 are estimates** (`approx = 1`, shown as approximate in the app): Gulf and Levantine composite dishes,
  sandwiches, sweets, karak, tea with milk, tamees and instant noodles (SR has no prepared record). They are built
  from ingredients, not checked against a single source.
- **AI estimates** (foods outside the list): a list id always means the list's values. Other estimates, labels
  and barcodes are checked by `ValuePlausibility` (kcal vs 4p+4c+9f within 15 % or 12 kcal, ≤ 900 kcal/100 g,
  macros ≤ 100 g/100 g, ≤ 2 kg per item); the draft card shows a warning when one fails. **Design choice.**

## 7. Training (Engine/Training)

| Rule | Code | Status | Source |
|---|---|---|---|
| ≥ 10 hard sets per muscle per week | `PlanValidator.minWeeklySets` | **Sourced** | Schoenfeld BJ, Ogborn D, Krieger JW. *Dose-response relationship between weekly resistance training volume and increases in muscle mass.* J Sports Sci 2017;35(11):1073–1082. Dose-response shown up to 10+ sets per muscle per week, mostly in untrained people. |
| ≤ 20 sets per muscle per week | `maxWeeklySets` | **Design choice** | Common practical ceiling; the 2017 paper had too few high-volume studies to set an upper limit. |
| 6 sets minimum for someone new | `minWeeklySets(.new)` | **Design choice** | |
| Secondary muscle = ½ set | `WeeklyVolume` | **Sourced** | Pelland JC et al. *The resistance training dose-response: meta-regressions exploring the effects of weekly volume and frequency on muscle hypertrophy and strength gain.* Sports Med 2025, doi:10.1007/s40279-025-02344-w (preprint on SportRxiv 2024). The "fractional" method (indirect set = 0.5) fit the data best. |
| Same muscle not hard two days in a row | `consecutiveHard` | **Sourced, adapted** | ACSM 2009 (below): 24–48 h recovery between sessions; ACSM 2011 (Garber CE et al. Med Sci Sports Exerc 2011;43(7):1334–1359): each major muscle group 2–3 days/week. The 48 h figure is **unverified** in the 2011 text. |
| Hard day = ≥ 4 primary sets, or a hard class | `WeeklyVolume.hardGroups` | **Design choice** | |
| Classes count hard 4 / moderate 2 / light 0 sets per loaded muscle | `ClassIntensity.setsPerMuscle` | **Design choice** | No study measures classes in sets. |
| Rep ranges: new 8–12 (compound), others 6–10 compound / 10–15 isolation | `StarterPlans.prescription` | **Sourced, adapted** | Ratamess NA et al. *ACSM position stand: Progression models in resistance training for healthy adults.* Med Sci Sports Exerc 2009;41(3):687–708 ([PubMed 19204579](https://pubmed.ncbi.nlm.nih.gov/19204579/)): novices 8–12 RM, 2–3 days/week; intermediate/advanced 1–12 RM, periodized. |
| Rest 120–150 s compound, 60–75 s isolation | `prescription` | **Sourced, adapted** | Schoenfeld BJ et al. *Longer interset rest periods enhance muscle strength and hypertrophy in resistance-trained men.* J Strength Cond Res 2016;30(7):1805–1812 ([PubMed 26605807](https://pubmed.ncbi.nlm.nih.gov/26605807/)): 3 min beat 1 min. Our exact seconds are picks. |
| Session minutes = sets × (40 s + rest) | `TrainingCatalog.minutes` | **Design choice** | |
| Hand edits: 1–8 sets, 1–30 reps, rest 30–300 s; added exercises start from the starter prescription | `TrainingRepository.update`, `AppModel.addExercise` | **Design choice** | Bounds only stop typos; the volume and recovery checks still flag the plan. |
| Templates by days per week (full body 2–3, upper/lower 4, PPL 5–6) | `StarterPlans` | **Design choice** | Common splits; fits the ACSM frequencies above. |
| General warm-up: 5 min light cardio, then mobility moves for the day's muscles (10 reps each) | `Warmup.moves` | **Sourced, adapted** | Fradkin AJ, Zazryn TR, Smoliga JM. *Effects of warming-up on physical performance: a systematic review with meta-analysis.* J Strength Cond Res 2010;24(1):140–148 ([PubMed 19996770](https://pubmed.ncbi.nlm.nih.gov/19996770/)): warm-up improved performance in 79% of criteria, little evidence of harm. The minutes, moves and reps are picks. |
| Warm-up sets: 50% × 8 then 80% × 4 of the working weight, snapped down to 2.5 kg; only before the first compound exercise of each muscle group | `Warmup.sets`, `Warmup.entriesNeedingWarmup` | **Sourced, adapted** | Crossover trial of a 40% then 80% warm-up before 3 × 6 at 80% 1RM ([PMC7558980](https://pmc.ncbi.nlm.nih.gov/articles/PMC7558980/)); a heavier last warm-up set beat a light one in several small studies ([Stronger by Science review](https://www.strongerbyscience.com/?p=61279)). Evidence is small and partly conflicting; our shares, reps and the first-compound rule are picks. |
| Session reading: hit = every planned working set done with ≥ the bottom of the range; warm-ups and extra sets ignored | `WorkoutLog.reading` | **Design choice** | SPEC §5.1. |
| Check-in from a finished workout: all planned working sets → done, some → partial, none → missed | `WorkoutLog.status` | **Design choice** | |
| Double progression: +1 rep per set at a fixed weight; every planned set at the top of the range → add weight, reps back to the bottom | `Progression.next` | **Sourced, adapted** | ACSM 2009 position stand (above, PubMed 19204579): a 2–10% load increase once the current load can be done for 1–2 reps over the target. SPEC §5.3 rule; the one-rep step is a pick. |
| Increment 5 kg lower body and back, 2.5 kg everything else (dumbbells too, per hand) | `Progression.increment` | **Design choice** | SPEC §5.2. Kept in kg also when the display is lb. |
| Three sessions in a row without beating the best total reps at a weight → deload to 90%, rounded down | `Progression.stallCount`, `deloadFactor` | **Design choice** | SPEC §5.3. |
| Bodyweight: +1 rep per set; all at the top → +1 set, up to 6; then add weight or a harder variation | `Progression.bodyweight` | **Design choice** | SPEC §5.4. |
| Estimated 1RM: Epley w × (1 + r/30); one rep is its own max; none above 12 reps | `Strength.estimatedMax` | **Sourced, adapted** | Epley B. *Poundage chart.* Boyd Epley Workout, 1985. LeSuer DA et al. *The accuracy of prediction equations for estimating 1-RM performance in the bench press, squat, and deadlift.* J Strength Cond Res 1997;11(4):211–213: estimates are close at low reps and drift as reps rise. The 12-rep cut-off is SPEC §6. |
| Records: heaviest weight, more reps at the same weight, best estimated max; none in the first session | `Strength.records` | **Design choice** | SPEC phase 2 #2. |
| Progress charts: hard sets per week (done, not warm-ups); heatmap levels: logged workout > check-in (done/partial); planned weight pace = goal start weigh-in moving at the chosen kg a week until the target | `ProgressCharts` | **Design choice** | SPEC phase 2 #4–5. The weekly rate is the owner's own setting (§2). |
| Plate calculator: nearest loadable weight with the owner's plates (fewest plates, biggest first on a tie); standard set 25/20/15/10/5/2.5/1.25 kg × 4 per side; bars 20/15/10 kg | `PlateCalculator` | **Design choice** | SPEC §7. Exact search instead of the spec's greedy so loads like 15+15+10+10 are found. |
| RIR 0–5, colour: 0 red, 1–2 amber, 3+ green; optional, off by default | `RIRStyle`, `WorkoutSet.rir` | **Design choice** | SPEC phase 2 #8. Not used by the progression engine yet. |
| Strength trend: average change of the best estimated 1RM, first to last session in 56 days, per exercise with ≥ 2 sessions ≥ 14 days apart | `Strength.trend` | **Design choice** | SPEC §13. Uses the Epley estimate above, so it inherits its error at higher reps. |
| Finished workouts go to Health as traditional strength training with start and end only (no estimated energy), once each, when at least 1 minute long and Health is on | `HealthSync.workoutToSave`, `HealthService.saveStrengthWorkout` | **Design choice** | SPEC phase 2 #6. No energy is written because the app has no measured burn for a session. |
| Supersets: no rest between partner exercises, the planned rest after the last; drop set = 80% of the set before, rounded down to 2.5 kg, no rest before it | `SetFlow` | **Design choice** | SPEC phase 2 #9. |

## 8. Recovery (SPEC §19.4)

| Rule | Status | Source |
|---|---|---|
| Sleep target 7–9 h | **Sourced** (≥ 7 h) / **Unverified** (9 h upper) | Watson NF et al. AASM/SRS consensus, *Sleep* 2015;38(6):843–844 ([PMC4434546](https://pmc.ncbi.nlm.nih.gov/articles/PMC4434546/)): adults ≥ 7 h. The 7–9 h range is the National Sleep Foundation's (Hirshkowitz M et al. *Sleep Health* 2015) — not yet checked at the source. |
| Short sleep = under 6 h before a hard session | **Design choice** | |
| Post-workout protein reminder | **Sourced** | ISSN 2017 above: 20–40 g doses every 3–4 h. |

## 9. Exercise library and AI

- **Exercise data and images**: free-exercise-db ([github.com/yuhonas/free-exercise-db](https://github.com/yuhonas/free-exercise-db)),
  Unlicense (public domain), pinned commit `f00c92c`. Community-made, not a scientific reference. The image licence
  is asked about in that repository's issue #12 with no answer seen.
- **Arabic and English how-to text, cues and goal notes** (`Scripts/exercises/exercises_ar.csv`): written by the
  assistant from general coaching knowledge, with no source per exercise. **Design choice**, owner review wanted.
- **Class catalogue** (`classes.json`): intensities and loaded muscles are our estimates. **Design choice**.
- **AI coach and meal assistant answers**: from the model's own knowledge, uncited. Safeguards: every proposed plan
  passes `PlanValidator`, nothing is saved without the owner's tap, pain and injury questions are referred to a professional.

- **On-device meal ideas** (phase 2 #12, Apple FoundationModels, only where Apple Intelligence is available and
  supports the app language): the model only picks 1–3 foods from the rule-based suggestions and writes a title and a
  reason; unknown ids are dropped and every value shown comes from the food list (`MealIdeaCheck`). An idea that runs
  over what's left by more than 10 % or 100 kcal is not shown. **Design choice**. Nothing leaves the device.

## 10. Open items

1. Check the 57 estimated foods against recipes or labels, starting with the most logged.
2. Confirm from full texts: Morton 2018 upper limit 2.2, ACSM 2011 "48 h", NSF 7–9 h, activity multipliers' origin.
3. Later (SPEC §17 knowledge library): let the coach cite these rows by id.
