# FitFreaker Native — Production Test Build

Flutter (PRD-recommended stack) codebase scaffold for **separate User and Trainer apps**
(flavors `user` / `trainer`, one codebase, one central Supabase DB). UI preserved from
the approved prototype: black/dark-green/lime, visual-first, minimal content, professional
icons, no emojis, no top-nav branding on signed-in screens, 5-tab nav.

## Status (2026-12-29)
- Scaffold + service wiring: done in this folder.
- **Not compiled here**: this VM is Linux with no Flutter/Xcode/Android SDK/signing.
  TestFlight (.ipa) needs macOS+Xcode+Apple signing; Play internal (.aab) needs Android SDK+keystore.
- Dummy data: none seeded. Test trainers/junk gyms excluded. Only real seed = packages.
- Auth: Firebase Phone OTP (existing project `mamba-e9d0a`, Phone+Google enabled, India-only SMS).
  Dummy OTP 123456 must NOT ship in native test build.
- DB: Supabase Mumbai project `xzmsbvtwnpmferdkmnbs` — 15 core tables live, RLS on, **no policies yet**.
  Do not ship client with anon key until RLS policies (central-db/02) are applied & tested.
- Payments: Cashfree chosen (0% offer) but **KYC pending** (MOA/AOA + VCIP). Payment code is
  feature-flagged OFF (`CASHFREE_ENABLED=false`); test build uses test-mode/no-charge flow only.

## Run (on a Mac / dev machine)
```
flutter pub get
flutter run --flavor user    -t lib/main_user.dart    --dart-define-from-file=.env.user.json
flutter run --flavor trainer -t lib/main_trainer.dart --dart-define-from-file=.env.trainer.json
flutter test
```
Copy `.env.example.json` to `.env.user.json`, fill public config only (Firebase/Supabase anon).
Never put service-role, Cashfree secret, or DB password in the app.

## Release
See `docs/RELEASE_CHECKLIST.md` and `docs/BLOCKERS.md`.
