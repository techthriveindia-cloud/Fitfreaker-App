# Review bugs progress — 2026-12-30 night (final)
- Mac online after restart, simulator iPhone 17, build succeeded, NO TestFlight.
- Analyze: 0 errors (37 warnings, 64 infos).
- Tests: All 47 passed.
- Screenshots 01–19 pulled to phase2-shots/review20-final/ + contact-sheet.jpg. Visual check done.
- Push: FF_PUSH pending=35–58 planned, granted=true, localReady=true, firebase=false. Local scheduled notifications work; remote FCM/APNs still needs GoogleService-Info.plist + APNs .p8/Firebase config.
- Login: new-number state in shot; existing account code shows Welcome back / Account found / Sign in (prototype flow).
- Gaps in screenshot coverage (not proven visually): packages/enroll button below fold, meal timestamps below fold, setup checklist (home shot), trainer diet-plan cards (workout plans shot), YouTube actual playback (preview thumbnail only), user create-workout builder (locked state shown because trainer plan assigned — bug 12 behaviour).
- Formatted tested lib/test synced back from Mac to VM.
