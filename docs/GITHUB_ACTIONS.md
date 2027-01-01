# GitHub Actions — FitFreaker review builds

Repo: `techthriveindia-cloud/FitFreaker-App`

## Review workflow (`.github/workflows/review.yml`)
- Manual trigger: GitHub → Actions → "FitFreaker Review (macOS)" → Run workflow.
- Also runs on push/PR to `main` when app code changes.
- macOS runner: Flutter stable, `flutter pub get`, analyze
  (errors fail; infos/warnings allowed), `flutter test`, then iOS
  simulator screenshots in review order
  Login → Home → Coach → Workout → Diet → Health → Trainer.
- Output: downloadable artifact `fitfreaker-review-<run>` with
  `analyze.log`, `test.log`, `review-screenshots/client|trainer/*.png`
  (kept 14 days). This replaces double-clicking `.command` files on
  Mahesh's Mac for review screens.

## iOS project note
The real `ios/` (and `android/`) projects currently live only on
Mahesh's Mac and are not in git. `tools/ci/bootstrap_ios.sh` generates
a CI-only iOS project with bundle id `com.welness` when `ios/` is
absent — enough for simulator screenshots, not for signing/TestFlight.
Commit the real `ios/` from the Mac when convenient; the bootstrap
then becomes a no-op.

## TestFlight (later, Mahesh approval only)
No TestFlight/App Store upload workflow exists yet, by design.
When Mahesh approves, it will need, stored as GitHub Actions secrets
via secure entry (never chat, never committed):
- App Store Connect API key (`.p8`, Key ID, Issuer ID), or
- distribution certificate `.p12` + password + provisioning profile,
plus the real `ios/` project and `GoogleService-Info.plist` handling.
