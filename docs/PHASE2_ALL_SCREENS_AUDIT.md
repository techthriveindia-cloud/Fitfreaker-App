# FitFreaker Phase 2 — All modules / sub-screens / sheets audit vs prototype

Date: 2026-12-30 (IST). Prototype: `fitfreaker-new-app` (ts-spaces). Native: `~/workspace/fitfreaker-native`, Mac `~/Documents/Fitfreaker-App`.
No TestFlight upload.

## Verification done this run
- Sync VM→Mac: pubspec.yaml (file_picker), lib/app/phase2.dart, user_app.dart, trainer_app.dart, test/phase2_test.dart, supabase/functions/medical-report/index.ts, docs/AI_MEDICAL_REPORT.md — all byte-count matched.
- Mac VS Code terminal: `CI=true flutter pub get` exit 0 (file_picker 8.3.7 added), `flutter analyze` exit 1 with **0 errors, 54 info/warnings** (incl. unused image_picker import in phase2.dart), `flutter test` exit 0 **15/15 passed**.
- Harness screenshots re-taken (build/install/launch/shot all exit 0): workout, diet, trainer-bookings, health, home → `phase2-shots/*.png`.
- Interactive tap E2E (normal build, fresh install): login → OTP autofill → home → Coach → Online/Offline → online list → Quick View → coach profile → packages → enroll → test payment → success → enrolled chat → send message → voice call → end/logged → notifications sheet → mark all read → chat list → enquiries. Tour screenshots: `phase2-shots/tour/*.jpg`, contact sheet `phase2-shots/tour-contact-sheet.jpg`.
- **BLOCKER mid-tour:** Mac computer control paused after an unconfirmed drag/service restart ("paused until the user sends a new message from this Mac"). Remaining sub-screen taps + re-verify of fixes below need Mahesh to send a message from the Mac / resume control. File sync still works; fixes are synced to Mac but not yet re-built/re-screenshotted.

## Bugs found interactively + fixes applied (VM + Mac, awaiting re-verify)
1. Home "0/5 meals ticked" vs Diet "2/5" (same 870 kcal) — Phase 2 slot rename (Meal 1…) broke `_mealLogFor` slot match. Fixed in user_app.dart: secondary key first, primary name-key accepted regardless of old slot name.
2. Chat thread header overflow stripe, trainer name squeezed out by TEST+ENROLLED badges. Fixed chat.dart: dropped duplicate TEST badge in thread header.
3. Chat list page had no back button/nav (user stuck). Fixed: back button when canPop.
4. Chat segmented label truncated "My trainer · enrol…". Fixed: label "Enrolled".
5. Call screen copy "Demo media preview in this prototype — … connects in the native app" inside native. Fixed copy to test-build/launch wording.
6. Coach buttons clipped: "Enroll · Choose P…", "See Online Coac", "See Nearby Coac". Fixed coach.dart `_lime`/`_ghost`: FittedBox scaleDown so label always fully visible.
7. Coach name truncated "TEST Sn…" in cards/Quick View/packages — `_coachMeta` Flexible+Spacer split width. Fixed: Spacer → 8px gap, name takes remaining width.

Not bugs: packages sticky Recommended/Enroll bar overlaps mid-scroll content by prototype design (ListView bottom padding 220, content reachable); Enquiries (0) with enquiry-history thread under Enrolled is prototype chatGroups logic.

## Per-screen checklist
Status: ✅ screenshot+tap verified · 🖼 screenshot verified · 🔎 code-present, tap/screenshot pending (control paused) · ⚠️ gap

### Auth
- ✅ Login straight to login, Client/Trainer toggle, +91, terms unticked — tour/t-122514.jpg, interactive-login.png
- ✅ Existing number → "Welcome back / Account found / Sign in · Send OTP"
- ✅ OTP boxes, resend timer, labelled dummy autofill 123456, auto-verify — tour/t-122825.jpg
- 🔎 User onboarding (Goal/Body/Ready), Trainer onboarding, Trainer approval waiting gate (local gate; backend Admin approval still pending — known gap)

### Home / Coach
- 🖼✅ Home greeting, today workout, nutrition, water, setup steps — home.png, tour/t-123757.jpg (tick-count bug fixed, re-verify pending)
- ✅ Coach landing packages + categories — tour/t-122924.jpg
- ✅ Online/Offline choice, gym row, counts — tour/t-123000.jpg
- ✅ Online coach list (4 incl TEST), Quick View/Enroll/Chat — tour/t-123012.jpg
- ✅ Coach Quick View sheet, reviews, stats — tour/t-123035.jpg
- 🔎 Coach profile About/Results/Reviews/Packages tabs (seen, tabs not all tapped)
- ✅ Select Package, recommended 3mo ₹3,570 save ₹630, sticky enroll — tour/t-123111.jpg
- ✅ Test payment sheet ₹4,200−15%=₹3,570, cancel/simulate-fail — tour/t-123210.jpg
- ✅ Payment success receipt, enrolled, call/video unlocked — tour/t-123233.jpg
- 🔎 Offline nearby list, gym change sheet, slot picker, offline enroll

### Workout / Diet / Health
- 🖼 Workout today, trainer plan replaces own, Start & record, exercises/sets — workout.png
- 🔎 Rotation, History, Record player, Tracker, own-plan builder, exercise preview media
- 🖼 Diet calendar, calories/macros, water, 2/5 ticked — diet.png
- 🔎 Meal tick 3 options, AI log, meal photo, medication, supplements, own diet plan, water add
- 🖼 Health overview/reports/body, Add report, weight — health.png
- 🔎 Add-report upload sheet (PDF/photo), report detail direct values, compare previous, categories

### Chat / Account / Notifications
- ✅ Enrolled thread, send message, attach/report present — tour/t-123308.jpg (header overflow fixed, re-verify pending)
- ✅ Voice call ringing→connected→end, logged in chat — tour/t-123430.jpg
- 🔎 Video call screen, enquiry thread (pre-enroll), attach image picker
- ✅ Chat list enrolled/enquiries tabs — tour/t-123848.jpg (back button + label fixed, re-verify pending)
- ✅ Notifications sheet, meal reminder, mark all read — tour/t-123629.jpg
- 🔎 Account/profile, profile/cover photo crop, settings, help FAQ, payments receipts, gym change

### Trainer
- 🖼 Trainer bookings pending/confirmed, accept/reject/no-show/reschedule — trainer-bookings.png
- 🖼 (previous run, not re-taken) trainer-home/clients/plans/profile — trainer-home.png, trainer-clients.png, trainer-plans.png, trainer-profile.png
- 🔎 Trainer home, clients, client monitor diet/workout, workout builder, diet builder (Assign diet plan / Plan details steps in code), profile details, availability add-slot, showcase, earnings, approval gate

## Known remaining gaps (not 100% yet)
- Interactive tap/screenshot for 🔎 rows above — blocked on Mac control resume.
- Fixes 1–7 synced, need rebuild + analyze/test + re-screenshot on Mac.
- Backend: Admin approval local-only, Supabase not connected, locked-phone FCM/APNs, real OTP/payment — pre-existing, unchanged.
- Medical PDF/Gemini: file_picker + phase2.dart + medical-report Edge Function synced and compile/test pass; actual PDF upload tap-through not yet done in simulator.

## Resumed run 2026-12-30 12:46–13:52 IST (fast wrap-up per Mahesh)
- Rebuild: pub get 0, analyze **0 errors / 54 info**, test **15/15**, build/install/launch 0. No TestFlight.
- Tap-verified: user onboarding Goal/Targets→Home (2/5 meals, Fix1), Coach offline/gym change FitZone/slots/packages (Fix6/7), enquiry send, workout rotation/history/tracker/record 1 set/minimize-resume, diet 3-option tick/AI log 2 idli=119kcal/photo sheet, medication Vitamin D add+taken, water 1.50→1.75L, Health add-report (PDF picker opens, no recents; paste hba1c 5.6→saved), Account/payments/gym/logout, trainer onboarding Profile/Service/Availability→Admin approval gate→Check status→logout.
- Style/iconography (Mahesh): Material→**Lucide all icons** (lucide_icons_flutter ^4.0.5), tab Diet=apple, Bookings=calendarCheck; colour tokens corrected surface #0F1511, dim #B4C3B7, border #243329, placeholder #93A596. Detail: docs/STYLE_ICONOGRAPHY_AUDIT.md. Shots: phase2-shots/resumed/, phase2-shots/final/.
- New bugs fixed VM+Mac: enquiry header compact badge/no empty scroll; own workout/diet Create always (verified own workout saved replaced); chat-list overflow Wrap + header TopActions removed + "My trainer" label (rebuild in progress on Mac ff-final.sh, login harness shot done, remaining harness shots pending on Mac phase2-shots/final/).
- Remaining gaps: deep trainer sub-screens (monitor/builders/Add Diet steps/slots/showcase/earnings) + coach profile tabs + video call + profile crop/help + report compare/delete + meal-photo AI save + PDF binary/Gemini extraction = code-present, not tap-verified this run; backend Admin approval local-only, Supabase not connected, FCM/APNs locked-phone, real OTP/payment dummy/test.

## Pending-screens run 2026-12-30 ~14:02 IST (blocked at Mac trust dialog)
- Gaps found in code: profile/cover crop did not exist (picker saved uncropped; trainer copy said cropping arrives later) and Help & FAQ did not exist (only Contact support). Both implemented VM+Mac: `showFFPhotoCrop` in common.dart (zoom/pan sliders, saves real cropped PNG; profile 1:1, cover 16:9, wired into user + trainer pickers) and Help & FAQ sheet in Account (6 FAQs + Contact support).
- Debug harness extended (app.dart, TEST account, inert in release): trainer-client-diet/workout, trainer-workout-builder, trainer-diet-builder, trainer-slots/showcase/earnings, coach-about/results/reviews/packages, coach-offline-slots, video-call, account, help, crop, health-compare/reports (2 seeded TEST reports), own-diet, meal-photo. Supporting params: TrainerShell initialProfileSeg/initialPlansSeg, ClientDetailPage initialTab, CoachTab/CoachDetailPage initialScreen/mode, Phase2HealthSection initialSeg; public wrappers TrainerWorkoutBuilderPage/TrainerDietBuilderPage/FFCallPage/MealPhotoAiPage/HelpFaqPage.
- New widget tests `test/pending_screens_test.dart` (9 tests): own-diet save, report compare+delete, FAQ expand, crop saves file, coach tabs, offline slots, trainer builders+supplements/showcase/earnings/slots, client monitor diet/workout, meal-photo page.
- Synced to Mac byte-matched: lib/app/{app,common,trainer_app,user_app,coach,chat,phase2}.dart, test/pending_screens_test.dart, tools/ff-pending.sh (analyze+test+20 harness screenshots to phase2-shots/pending/ + normal build + tour capture for interactive taps).
- BLOCKER: opening the Mac folder in VS Code raised the "Do you trust the authors" dialog and a security check flagged that window content; per instructions no code was run in that folder and trust was not clicked. Analyze/test/simulator screenshots/taps (incl. meal-photo AI save with simulator photo, offline enroll completion, slots add tap) are therefore NOT yet verified. Needs Mahesh's explicit go-ahead to trust the folder / run tools/ff-pending.sh on the Mac, then tap through pending/tour.
- No TestFlight upload.
