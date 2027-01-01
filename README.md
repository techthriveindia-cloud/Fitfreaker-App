# FitFreaker Native — Production Test Build

Flutter (PRD-recommended stack) codebase scaffold for **separate User and Trainer apps**
(flavors `user` / `trainer`, one codebase, one central Supabase DB). UI preserved from
the approved prototype: black/dark-green/lime, visual-first, minimal content, professional
icons, no emojis, no top-nav branding on signed-in screens, 5-tab nav.

## Status (2026-12-29)
- Full app screens ported: splash/welcome/auto-detect login/6-box OTP, short onboarding,
  User 5 tabs (Home/Coach/Workout/Diet/Progress), Trainer 5 tabs
  (Home/Bookings/Clients/Plans/Profile), client monitor, separate enquiry/enrolled chat.
  Shared local data model (`lib/data/store.dart`, shared_preferences): trainer assigns ->
  user sees; user records/edits -> trainer monitor sees.
- Unsigned iOS release build already succeeded on Mahesh's Mac for the scaffold
  (Runner.app 21.7MB, bundle `com.welness`, Flutter 3.50.4). Copy this folder to the Mac,
  `flutter pub get`, analyze, rebuild. TestFlight needs Xcode Apple ID signing/team.
- Dummy data: clearly-labelled TEST/DUMMY seed data is seeded for testing (see
  "Dummy / testing seed data" below). Only real catalogue: trainer Yedhu Murali,
  Abishek/Akshay transformations, approved package prices — untouched by the seed.
- Auth (testing build): dummy OTP 123456, clearly labelled in UI, behind `AuthService`
  abstraction. Launch: Firebase Phone OTP (project `mamba-e9d0a`, India-only) after
  config files/APNs are added; dummy OTP must be removed before public launch.
- Payments in app: test-mode sheet only, no real charge, labelled in UI.
- DB: Supabase Mumbai project `xzmsbvtwnpmferdkmnbs` — 15 core tables live, RLS on, **no policies yet**.
  Do not ship client with anon key until RLS policies (central-db/02) are applied & tested.
- Payments: Cashfree chosen (0% offer) but **KYC pending** (MOA/AOA + VCIP). Payment code is
  feature-flagged OFF (`CASHFREE_ENABLED=false`); test build uses test-mode/no-charge flow only.

## Run (on a Mac / dev machine)
```
flutter pub get
flutter run -t lib/main_user.dart
flutter run -t lib/main_trainer.dart
flutter test
```
Copy `.env.example.json` to `.env.user.json`, fill public config only (Firebase/Supabase anon).
Never put service-role, Cashfree secret, or DB password in the app.

## Release
See `docs/RELEASE_CHECKLIST.md` and `docs/BLOCKERS.md`.

## Exact prototype parity pass (2026-12-29, build 1.1.0+4)
Mahesh installed TestFlight 1.1.0 (3), said it was not same as prototype
Space `fitfreaker-new-app`: "This exact I need" / same features + same UI,
even AI features. Native rebuilt to match prototype exactly as Flutter
allows: exact theme tokens/gradients, splash/welcome/login auto-detect/
OTP/success, new-account onboarding (client Goal+Targets with estimate
formula; trainer Profile+Service+Availability), floating bottom nav,
User Home/Coach/Workout/Diet/Progress/Account, Get a Coach categories/
Online-Offline/list/profile/packages/sticky enroll/test payment,
Trainer Home/Bookings/Clients/Plans/Profile/client monitor, enquiry vs
enrolled chat, notifications/ringtones settings, profile/cover photos.
AI features ported locally (labelled estimates): trainer diet builder AI
food text -> items/kcal/macros/micronutrients + catalogue/favourites/
recipes; user ate-different AI log; meal-photo picker preview + editable
AI calories/macros. External stubs only: real SMS OTP (dummy 123456
labelled), real payment (test mode labelled), real voice/video calling,
locked-phone push (FCM/APNs), cloud AI recognition, Supabase sync
(local shared_preferences store). Not compiled in VM (no Dart/Flutter);
build/analyze on Mac before TestFlight upload.

## Dummy / testing seed data (2026-12-29)

Mahesh asked to "add some dummy data for now" so screens look full like the
prototype during testing. Implemented in `lib/data/store.dart` only; every
seeded record carries `dummySeed: true` + a stable `id`, and visible strings
say TEST/DUMMY. Dummy data is never presented as real: trainer names are
prefixed `TEST `, bios say `TEST TRAINER · FOR TESTING ONLY`, plan / booking /
notification / chat / review / transformation strings are TEST-labelled, and
dummy package prices are derived from the existing approved `Catalogue`
pricing (online ₹499 session / ₹1,400 mo, offline ₹999 / ₹10,000 mo). Yedhu
Murali's real catalogue (name, bio, Abishek/Akshay transformations, prices)
is not modified.

### What is seeded, and where it shows

- **12 TEST trainers** (`db['trainers']`, also matching trainer accounts)
  covering all 10 Get-a-Coach categories, varied tier (Advance/Pro/Elite),
  languages, Bengaluru areas, and online/offline/both modes, each with
  packages priced from `Catalogue`, slots, rating/reviewCount (flagged
  `ratingIsTest`), `status: 'test-dummy'`, `approved: false`. Read them via
  `store.dummyTrainers`. Wired into Get-a-Coach: TEST trainer cards render
  below Yedhu Murali in Online/Offline lists (filtered by mode/category/
  search, labelled TEST TRAINER · DUMMY, tap opens TEST profile sheet).
  Their reviews
  and transformations below already show in Trainer Profile > Showcase.
- **16 TEST reviews + 12 TEST transformations** (1–2 reviews and 1
  transformation per TEST trainer) in `db['reviews']` /
  `db['transformations']` — visible in Trainer app Profile > Showcase,
  alongside (not replacing) the real Abishek/Akshay cards.
- **4 TEST gyms** (`db['gyms']`, `store.dummyGyms`): `TEST Gym · ... (DUMMY)`
  with `TEST ADDRESS · ...` in Electronic City / Koramangala / HSR Layout /
  Whitefield.
- **4 enrolled TEST clients** for the Trainer app (Home counts, Bookings,
  Clients, Plans, client monitor, chat, notifications, earnings): TEST
  Aarav Mehta, TEST Sneha Reddy, TEST Rohit Kumar, TEST Divya Nair, each
  with enrollment + test payment, bookings (completed / confirmed today /
  pending / confirmed upcoming), assigned workout plans, diet plan, meal
  logs, weights, enquiry + enrolled chats, and notifications.
- **Signed-in user flow**: whoever signs in as a user (including a brand-new
  signup — onboarding still runs normally and is not skipped) also gets the
  labelled dummy flow attached to their phone, guarded so real data is
  never shadowed: a `TEST DUMMY · Offline Training — 3 Months` enrollment
  with TEST Aarav Sharma + test payment + bookings (Home hired-trainer /
  package / upcoming session, Coach landing), assigned workout plans
  `TEST · Push Day` today, `TEST · Legs & Glutes` tomorrow, plus rotation
  and recorded sessions + a tracker entry (Home, Workout, Progress),
  `TEST · High-Protein Indian Diet (DUMMY)` with 5 meals, today breakfast
  ticked as-planned and lunch logged ate-different, yesterday fully ticked,
  water 1.5 L today (Home, Diet, trainer monitor), 6 weight/measurement
  entries (Progress), enquiry + enrolled chat threads with messages and
  unread badges, TEST notifications in the bell sheet, and a TEST gym set
  only if the user has no gym yet. Sections are skipped when the user
  already has real (non-dummy) enrollments / workout plans / diet plan /
  chats of that kind. Weight/water numbers have no visible label field in
  the current UI; their records carry a TEST note/tag and sit under
  TEST-labelled plans.
- **TEST logins** (dummy OTP 123456, already onboarded): clients
  `9999900001`–`9999900004`, trainers `9999910001`–`9999910012`.

Seed behaviour: single db key `dummySeedVersion` (absent = seed on first
launch; `1` = current; `0` = cleared, never reseeds). Relaunch is
idempotent — records merge by stable id, no duplicates, user edits, chat
messages, meal ticks and booking status changes are preserved, and seed
dates roll forward so "today/tomorrow" plans, bookings, diet period, meal
logs and notifications stay current. Bumping `FFStore.dummySeedVersion`
replaces old dummy records on next launch without touching real or
user-created data. Deleting one dummy item in the UI (weight, tracker
entry, transformation, meal tick) is not sticky — it reappears on relaunch
while the seed is on; clear the whole seed instead (below). Because a
signed-in user is dummy-enrolled, clear the seed before testing the fresh
Get-a-Coach enroll / test-payment / first-chat flow end to end.

### How to clear dummy data (exact steps)

There is no in-app clear button yet (store.dart + README only in this pass).
Either of these removes all dummy records and keeps real/user data:

1. Code switch (recommended): in `lib/data/store.dart` set
   `static const dummySeedEnabled = false;`, rebuild/reinstall the app,
   launch it once — dummy data is purged on that launch. Flip it back to
   `true` and rebuild to reseed. (Deleting the app / clearing app data does
   NOT clear dummy data permanently: a fresh install reseeds, and it also
   wipes real local data.)
2. Programmatic: call `store.clearDummyData()` (e.g. from a future settings
   button). This purges dummy records and sets `dummySeedVersion = 0`, so
   it never reseeds on that install; bringing it back then needs a fresh
   install (which reseeds) or removing that key. If signed in as a TEST
   account, clearing signs the session out. Chat threads where the user
   actually sent messages keep those messages (only seed messages are
   stripped); meal logs the user ticked over a dummy log are kept.

Before public launch the seed must be off (`dummySeedEnabled = false`) and
dummy OTP / test payment removed as already noted above.

## Simulator screenshot harness (debug/profile only)

Jump straight to any main screen with TEST dummy data — no login tapping —
so simulator screenshots can be compared with the prototype screen by screen:

```sh
flutter run -d <simulator-id> -t lib/main_user.dart \
  --dart-define=FF_SCREEN=home --dart-define=FF_ROLE=user
# or build once per screen:
flutter build ios --simulator --debug -t lib/main_user.dart \
  --dart-define=FF_SCREEN=diet --dart-define=FF_ROLE=user
```

- `FF_SCREEN`: `splash`, `welcome`, `login`, `otp`, `home`, `coach`,
  `workout`, `diet`, `progress`, `chat`, `trainer-home`, `trainer-bookings`,
  `trainer-clients`, `trainer-plans`, `trainer-profile`.
- `FF_ROLE`: `user` or `trainer` (`trainer-*` screens imply trainer;
  use `FF_ROLE=trainer` with `chat` for the trainer chat list).
- Signed-in screens sign in as the labelled TEST dummy account
  (user `9999900001`, trainer `9999910001`, dummy OTP `123456`) with dummy
  data seeded, bypassing splash/login/onboarding.
- Inert in release builds and when `FF_SCREEN` is unset — a normal build
  is unaffected. Entry screens (welcome/login/otp) are static for
  screenshots; their buttons do not navigate in harness mode.

## AI meal log + photo accuracy

Shared engine: `lib/features/nutrition/ai_nutrition.dart` (User ate-different,
meal photo, Trainer diet builder all use it).

- Text log: ~120 Indian foods with explicit portion grams, Hindi/Hinglish
  quantities (ek/do/teen, aadha, dedh), units (katori, mutthi, chammach,
  glass, plate vs bowl), fractions, ranges, small/large, combos split
  ("2 roti 1 bowl dal sabzi"), cooking modifiers (less/no oil, extra
  ghee, fried, grilled, without sugar). Per-item confidence 0-1,
  kcal range, assumed-quantity clarification questions shown before save.
  Calories are macro-consistent (4/4/9 Atwater).
- Photo: `MealVisionService` interface. True vision is server-side only —
  Supabase Edge Function `supabase/functions/meal-vision` (Gemini,
  key in Supabase secret only). Deploy + build defines:
  `docs/AI_MEAL_VISION.md`.
  Server contract: POST `{imageBase64, dishHint, mealSlot, locale}` with
  user auth header; server holds the vision model key, prompts for Indian
  portions, returns `{items:[{name,qty,unit,grams,kcal,protein,carbs,fat,
  fibre,confidence}], confidence, questions[]}`. Client re-derives kcal
  from macros and keeps every item editable.
- Until that backend exists, photo flow uses the local fallback: photo is
  saved, calories estimated from the user-confirmed dish text, labelled
  as such in UI. It does not claim to read the image.
- Tests: `test/ai_nutrition_test.dart`.


## Phase 2 native port (2026-12-30)
Health tab (medical reports, direct read-only values, private), own workout/diet plans replaced by trainer plans, Meal 1/Meal 2 with trainer times, medication/supplements (zinc/magnesium), trainer Admin-approval gate, keep-adding daily slots, heuristic confirmations, micro-animations, attractive login, no reminder/push/sound settings UI. Dummy OTP and test payment remain labelled. Simulator on Mac is next; do not upload TestFlight until side-by-side parity passes.
