# Prototype → Native design parity (2026-12-30 night)
Source: prototype `fitfreaker-new-app` latest (native review20 designs applied there first), native screenshots `phase2-shots/review20-final/`.
Rule: prototype is design source; native changes are design-only, no business logic / data / navigation changes. No TestFlight without Mahesh review.

## Applied native-only this pass
- Single design source `FFDesign` in `lib/core/theme.dart`: button 48px / 15px extrabold (compact standard 2026-12-31, supersedes 52px), field 52px, page padding 20, card radius 20, sheet 28, field radius 16, min tap 44.
- Unified button standard everywhere (was 56 theme/coach/chat/auth, 52 user/phase2, 48 trainer): theme, coach `_lime/_ghost`, chat, auth CTA, trainer `_lime/_ghost/_danger`, user/phase2 now all `FFDesign.buttonHeight`. Compact chips/icon buttons unchanged.
- Design-lock tests `test/design_parity_test.dart`: tokens + rendered primary/secondary height = 52.

## Already matching (verified in code + review20 screenshots)
Login Client/Trainer, centred +91, Continue/Sign-in OTP, Account found; packages in-flow Enroll, no floating bar; Ask-doubts card; gym map search/current-location/chips; Health overview/reports/AI insights; diet trainer-time + eaten/logged timestamp pills; medication/supplement start+end dates; workout finish full-width Save/Keep/Discard; trainer diet monitor + meal photo, workout day sets×reps rows, diet-plan Update/Deactivate/View meals; YouTube in-app player (muted autoplay, tap sound); setup checklist steps with Set/Add/Change + done state; trainer-plan locks own plan creation.

## Development guardrails (avoid future problems)
1. Never hard-code button height/font — use `FFDesign` / theme. New primary/secondary/danger = 48px, one-line, full-width standalone, Expanded equal pair.
2. Fields stay 56px, vertically centred, left-aligned (numeric/OTP centred both ways).
3. Colours only from `FFColors`; card 22 / sheet 28 radii.
4. Design change in prototype first → mirror native → analyze/test → simulator screenshot → Mahesh review → only then TestFlight.
5. Compact chips (40–44px) are not primary actions; do not use them for Save/Enroll/Update etc.

## Gaps / not proven visually yet
- Existing-account login (Welcome back/Account found) code present, screenshot was new-number state.
- Packages Enroll + meal timestamps below fold in review20 shots.
- Setup checklist not in home shot (all-done/dismissed state hides it).
- Trainer diet-plan cards shot was workout plans; diet card verified in code.
- YouTube actual playback not proven by screenshot (thumbnail + player code/autoplay params present).
- User workout builder locked when trainer plan assigned (intended); builder itself not shot.
- Remote push backend sender/central DB still pending; local + FCM/APNs token verified earlier.

## Verification 2026-12-30 23:13–23:20 IST (Mac, iPhone 17 simulator)
- `tools/ff-design-parity.sh`: unzip OK, format 8 files (2 changed).
- Analyze: 0 errors, 37 warnings, 65 infos (102 issues).
- First test run 48 pass / 1 fail: trainer diet-plan card test still expected old 48px buttons; fixed test to 52px standard (`test/trainer_review_bugs_test.dart`). Rerun: **49/49 all tests passed**.
- Simulator debug build OK (89.4s), install OK, screenshot `phase2-shots/design-parity/login-52.png` (actually logged-in Home; Resume/View workout buttons equal height, aligned).
- No TestFlight.
