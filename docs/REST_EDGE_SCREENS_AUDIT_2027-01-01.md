# Rest / edge screens prototype-parity audit — 2027-01-01

Static audit of native (`lib/app/`) vs latest prototype
(`~/workspace/ts-spaces/fitfreaker-new-app/client/src/App.tsx`),
including edge screens/sheets/empty/error/loading states.
No TestFlight upload. Build 1.1.0 (11) remains unuploaded.

## Fixed in this pass

- Big Buck Bunny placeholder YouTube (`aqz-KE-bpKQ`) removed from both
  screenshot-harness Barbell Squat records; no placeholder anywhere.
- Shared bundled-animation resolver by prototype name/alias map
  (`lib/app/exercise_animation_map.dart`, generated from prototype
  `oe3dMedia.ts` + 625 catalogue), name-first so the 22
  catalogue-vs-prototype animation disagreements use the prototype
  choice. Seed/custom/trainer-typed exercises with empty demo fields
  now play; alias/DB-normalised names resolve; hold = still +
  "Hold position"; closest labelled; full open-exercises-3d CC BY-SA
  credit; unmatched custom + Hand Grip / Side-laying interior
  rotation keep human-body fallback.
- Prototype animation card (white, radius 20, h240, Minimize,
  Play/Pause with poster freeze, reduced-motion starts paused,
  muscle · equipment · closest · credit caption) in client player,
  preview rows, library detail, trainer preview/monitor/plan detail
  and builder "exactly what the user sees" preview. Attached
  GIF/video/image inside the card; attached YouTube below the card,
  playing in-app in both apps (shared `FinalEmbeddedYouTube`).
- Animated thumbnails on client today/rotation rows and workout
  template preview rows (with credit).
- Swap exercise clears old demo/IDs so media never follows the swap.
- "Exercise animation" removed from attached-preview type dropdowns
  (bundled animation is automatic, as in prototype).
- Trainer booking Cancel/Reject/No-show confirm first with prototype
  consequence copy; "Reschedule" renamed "Cancel booking";
  Auto-assigned / Client-selected / Rated chips added.
- Trainer can no longer edit/delete a client review (feature/reply
  only, as in prototype).
- Chat list search + "No chats match / Clear search"; tab labels
  Enquiries / Enrolled (My trainer for client).

Verified on Mac simulator 2027-01-01: format clean, analyze 0 errors
(122 info/warnings), tests 73/73 (incl. new
`test/exercise_animation_test.dart`), simulator build/install OK,
10 screenshots in `phase2-shots/animation-fix/`; two timed record
screenshots differ (MD5), proving the Barbell Squat animation moves.

## Remaining mismatches (not fixed in this pass — do not claim 100%)

### Client
- Sheet dirty-discard guard, sheet/page entrance animations, toast
  style, empty-state metrics, photo-crop controls (rotate/reset/
  pinch) vs prototype.
- Onboarding truncated to Goal/Targets (prototype 6 steps
  Welcome→Goal→Targets→Gym→Photos→Ready); FTUE checklist card
  missing on Home; login/OTP copy and sizes drift; load-error state
  missing; dead WelcomeScreen harness-only.
- Coach: offline flow order package-first vs prototype
  slot→package (1 Session exception aside); Quick View hardcoded
  "5 SLOTS LEFT" + synthesised About; list filters missing
  Slots/Tier/Sort + Recently Viewed; mode-select/know-more/profile/
  slots/packages/payment/review copy and structure drift; gym sheet
  replaced by map page (prototype sheet fields/errors).
- Workout: library favourites/create-own/grid/detail stats missing;
  own plans single card vs multi-plan list/paused/replaced/template
  start; rotation/history sheet detail + volume chart; player extra
  coaching copy; empty/complete state copy.
- Diet: item-level consumed/quantity/options menu missing; own diet
  builder single card vs full DietPlanSheet; meal-add/AI-log/photo/
  medication/Set Macros copy and modes drift (Custom tab extra,
  favourites/recipes missing).
- Health: share sheet replaced by dialog (+ download block not in
  prototype); category detail/missed-tests missing; dashboard,
  upload, report/test detail, timeline, Body tab structure/copy
  drift.
- Chat/call: failed-message Retry/Discard missing; thread banner/
  composer copy; call test/ringtone copy; notifications Mark-all-
  read/category labels extra.
- Account/assessment/help: labels, missing assessment fields
  (email/equipment/preferences/restrictions/allergies/limitations),
  help questions/ticket categories drift.

### Trainer
- Approval gate stub vs prototype pending/rejected/suspended gate
  with 7-item checklist, KYC/photos/schedule/edit/support/locked
  list, real check-status/resubmit.
- Two divergent schedule flows vs one prototype ScheduleSessionSheet
  (client picker, session types, daily range preview, custom time,
  note, guards, unified record fields).
- KYC/bank missing fields/validation/draft/checklist/PDF; Admin
  verify/reject/settle actions inside Trainer app.
- Templates funnel to generic page; no template detail/customise/
  delete in Plans tab; diet "My templates" filter broken; builders
  lack template mode, Day/Focus/Minutes, renameable meal titles.
- Client Overview Plans section + Progress tiles/week bars; diet
  monitor Change-from-template; share poster Download/WhatsApp/
  native share sheet; global loading/error/offline states; profile/
  edit/showcase label drift; Directions action on booking card
  (needs maps launcher).

### Backend (unchanged)
Dummy OTP, plaintext local DB, test payment, Supabase/RLS
unconnected, real Firebase OTP/server identity, gateway
webhook/settlement, KYC private storage/Admin portal, remote-push
backend, native share sheet, AI/YouTube real-link proof.

## Gap-fix pass 2027-01-01 (Mahesh: fix remaining gaps)
Implemented: 6-step onboarding + FTUE + load-error; coach slot→package,
QuickView real slots/About, filters/Recently Viewed, gym sheet;
library favourites/create/grid/detail, own multi-plans + full diet
builder, diet item actions, health share sheet/category/missed-tests,
assessment/help; trainer approval gate, unified schedule, KYC/bank
(no Admin actions in Trainer), templates detail/builder, overview/
diet-change/share/directions; chat Retry/Discard, sheet dirty guard,
entrance/toast/empty metrics, photo crop rotate/reset/pinch.
Approval gate wired via TrainerShell; cover crop 3:1.
Remaining: backend (dummy OTP/test payment/Supabase/real OTP/gateway/
push/share-sheet), diet-builder catalogue/camera, health exact defs/
biological age, gym embedded map. Mac verification pending below.

## Mac verification 2027-01-01 (rest-gaps)
Synced ff-rest-gaps.zip to Mac, format clean, analyze 0 errors
(129 info/warnings), tests 93/93 passed, simulator build/install OK,
16 screenshots in phase2-shots/rest-gaps/ with contact-sheet.jpg.
Fixed during verification: misplaced onboarding initState, chat const,
trainer menu syntax, approval-gate ISO date parse, ListTile Material
wraps, health tile overflow, empty-state icon, chat discard, templates/
booking/poster overflows, crop zoom/pinch, harness approved trainer,
test timing/scroll/keyboard issues. No TestFlight upload; build
1.1.0 (11) remains unuploaded. Backend gaps unchanged.
