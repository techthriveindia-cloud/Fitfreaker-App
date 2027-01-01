# openGym workout audit for FitFreaker — 2026-12-31

Source: DuarteSantos8/openGym (GitHub), openGym docs/NOTICE. No code/media copied.

## What it is
Self-hosted/mobile gym & body-weight tracker. Plan routines, guided workout logging, progress. Not coach marketplace/diet/medical like FitFreaker.

## Workout flow
Home today routine → start guided session → prefilled weights from last time → log sets (weight/reps/time/cardio) → rest timer → PR detection → finish/history/stats. Weekly routine per weekday or rotation, reschedule day, rest-day next session. Mid-session add/remove/swap/superset, freestyle, backfill/edit past workout, photos/videos, save as routine.

## Features worth adopting (own implementation)
- Exercise picker: search typo/shorthand, body-part/muscle body map, equipment-owned filter, favourites first.
- Set types: warm-up (excluded stats), superset, drop set, rest-pause, timed holds, cardio time+speed, bodyweight no-load + added weight, per-side reps.
- Rest per exercise, plate math/bar weight, RIR/RPE optional, screen awake, rest notification.
- Progression rules: linear, double/triple, Greyskull, timed; explain target why; deload flag.
- Stats: muscle balance/fatigue/recency map, estimated 1RM, PRs, heatmap, volume live.
- Replace exercise keeping sets/reps; backup exercise swap.
- Custom exercises with own media/link.

## Exercise inventory structure
Docs say 5,632 exercises (older README 1,324). One JSON per exercise: stable id never reused, name, bodyPart, equipment, target, secondaryMuscles, category, description, 4–7 instructions, optional hold/side/machineKind/muscleMap weights 0–1, translations i18n by id, media still/clip by id. Controlled vocabulary validated.

FitFreaker own schema should add: difficulty, movement pattern, joint cautions, alternatives, trainer cues, Hindi/regional names, equipment availability India gym/home, media rights field, version/source.

## Licence risks — critical
- openGym code + newer catalogue text/translations/descriptions/muscle corrections: **AGPL-3.0**. Copying/forking into commercial network app can require offering corresponding source under AGPL. Do not copy code/text.
- Original 1,324 ExerciseDB v1 names/muscles/instructions via hasaneyldrm dataset: MIT text, attribution needed; verify provenance before use.
- Exercise stills/animations: Gym visual, licensed for openGym only, **not AGPL/MIT**, no reuse/extract/commercial/AI training. Need own licence from gymvisual.com or own media.
- Body map geometry MuscleMap MIT with attribution if used; safer draw own.

## Gaps vs FitFreaker prototype
FitFreaker already: user/trainer separate, own vs trainer-assigned plan replacement, one governing workout/day, sets/reps/rest/media/YouTube, history/monitor, diet/health/coach/packages.
Missing/weak vs openGym: large searchable exercise inventory, muscle/equipment filters/body map, favourites, set-type depth, timed/cardio/bodyweight modes, progression engine, PR/1RM/muscle fatigue, plate math, mid-session swap/superset, backfill.
Do not adopt: weekday-only rigidity (FitFreaker rotation/governing day), self-host/passkey model, settings-heavy UX (Mahesh simple/lite, no settings clutter), Push/Pull/Legs full-rotation assign (removed rule).

## Recommendation
Phase 1 prototype: exercise library picker (search, muscle, equipment, favourites), exercise detail (own description/steps/media), set types basic, rest timer, prefill last, swap keeping sets.
Phase 2: progression suggestions trainer-approved, PR/1RM, muscle map graphical.
Build inventory ourselves: start 300–500 quality India-relevant exercises, own/licensed media, expand. Do not import 5,632 blindly.
