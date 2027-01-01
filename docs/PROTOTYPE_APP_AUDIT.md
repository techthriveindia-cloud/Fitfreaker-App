# Prototype-to-app audit + security audit (integration batch E)

Date: 2027-01-01 (IST). Prototype: `fitfreaker-new-app` (ts-spaces,
`client/src/App.tsx` + `theme.css`). Native: this repo. Method: rules/docs
in repo + prototype theme/classes, code grep audit, widget regression
pumping every major screen at 390×844 (`test/screen_audit_test.dart`),
`flutter analyze`, full `flutter test`. No TestFlight.

**Not claimed:** pixel side-by-side vs the running prototype / iOS
simulator was not done in this run (no simulator here; existing
`phase2-shots/` are from earlier runs and predate batch E). Screens below
are code + widget-render audited, not screenshot-compared.

## Screen inventory audited

- Auth: splash, welcome/role, login (user/trainer), OTP, onboarding
  user/trainer, approval waiting/rejected gate (code + existing tests).
- User shell tabs: Home, Coach, Workout, Diet, Health (all pumped).
- Coach: landing categories, Online/Offline choice, coach list/filters,
  profile About/Results(transformations)/Reviews/Packages(availability),
  Quick View, packages/enroll/payment TEST, gym picker/change, offline
  slots (profile tabs + slots + gym pumped; rest existing tests).
- Workout: today, rotation/history, record player, exercise library
  (625 catalogue + bundled animations), own-plan builder, templates.
- Diet: date strip, calories/macros/water, meal tick 3 options, AI log,
  meal photo AI page (pumped), medication/supplements, own diet plan.
- Health: Summary / Health Timeline / Body (all pumped), Add Document
  floating above nav, background Continue auto-add, report detail,
  compare, delete, log weight/measurements/photos.
- Chat: list enquiries/enrolled (pumped), thread, voice/video call.
- Account (pumped), Help & FAQ (pumped), profile/cover crop, settings,
  logout/delete confirm.
- Trainer shell tabs: Home, Bookings, Clients, Plans, Profile (all
  pumped) + profile Availability/Showcase/Earnings (pumped).
- Trainer client detail: Overview / Diet / Workout / Health monitor
  (all pumped), diet-only routing (no Workout tab, opens on Diet),
  diet history day sheet.
- Trainer builders: workout builder, diet builder (both pumped),
  templates, KYC/bank, share-profile poster, schedule session (pumped).

## Rules checked (grep + render)

- No emojis in UI strings; Lucide icons only (no Material `Icons.`).
- No manual Add client; no Tracker section; no Apple Health sync widget.
- Only floating button in the app is Add Document on the Health tab
  (above bottom nav, all Health sub-tabs) — Mahesh's explicit rule.
- Branding in top nav: none on signed-in screens; `FitFreaker` text
  only on the branded share-profile poster (intended).
- Button standard: one token `FFDesign.buttonHeight` = 48px compact
  (2026-12-31), 15px, one-line labels.
- Text fields left-aligned + vertically centred.
- Health sharing: exactly one share control (user Health page, with
  confirm + cancel); duplicate switch in the health section removed.
  Trainer health monitor is locked unless `healthSharing` is on.
- Diet-only clients: workout monitor hidden everywhere (tabs, overview
  tile, deep-link initial tab), monitor opens on Diet.
- Exercise demos: `bundled_animation` renders the bundled looping
  .webp (still for holds) in user + trainer previews, with CC BY-SA
  credit; builders accept it as a preview type (no dropdown crash).
- Font sizes: native spread matches the prototype's own spread
  (prototype App.tsx uses 12/13/14/15/16px dominantly plus display
  sizes); the "exactly 4 sizes" direction is not literal in either.

## Mismatches found and fixed in this audit

1. Stale 52px button tests/docs vs 48px compact standard → tests +
   `LITE_DESIGN.md` / `PROTOTYPE_NATIVE_DESIGN_PARITY.md` updated.
2. Record-player Prev/Next/Finish buttons hardcoded 52px → token.
3. Coach search field hardcoded 56px → `FFDesign.fieldHeight` (52).
4. Five `final_sync.dart` text fields missing left/centre alignment.
5. Trainer-home setup checklist label overflowed (27–98px) → Expanded
   + ellipsis.
6. Share-profile poster column overflowed 2.5px at 4:5 → tightened.
7. Template exercises derived `still.webp` from reps text (`10 / side`,
   `30s`) — 8 missing assets → still only for the 33 upstream
   still-only ids; all 103 template exercises now resolve.
8. Catalogue: 32 entries pointed at `animation.webp` for upstream
   holds/stretches that only have `still.webp` → synced to still.
9. `p2s()` called with a fallback argument it did not accept
   (4 analyzer errors in the diet history sheet) → optional fallback.

## Security audit (integration areas)

Checked: isolation, upload validation, secrets, error handling.
**No "secure" claim is made** — items marked UNTESTED were not
penetration-tested; the backend is not connected yet (dummy OTP,
TEST payment, local store), so production security depends on the
backend/RLS work still outstanding.

### Isolation
- Per-login filtering is by phone in local queries (reports, weights,
  plans, logs, chats); trainer sees a client's diet/workout monitor
  only via enrolled-client screens, health only if the client opted
  in (`healthSharing`), user-added medication is excluded from the
  trainer medication monitor. Verified by code read + widget tests.
- RISK (known, pre-existing): all data for every login on the device
  sits in one unencrypted SharedPreferences JSON (`ff_db_v1`).
  Anyone with device/file access can read other logins' data,
  including medical reports. Fix at backend stage: server-side data
  with RLS + encrypted local cache; do not ship real health data on
  this store.
- RISK: dummy OTP `123456` is labelled in the UI and any phone number
  can sign in as that user/trainer in this build. Must be removed /
  gated before any real-user release (Firebase Phone OTP chosen,
  not yet wired).
- Coach reviews now store `clientPhone` + `verified: true` from the
  completed booking, so own-review/edit/delete matching is by phone,
  not name. Dummy TEST reviews carry no phone and are excluded.

### Upload validation
- Medical reports (fixed here): type decided by magic bytes
  (PDF/JPEG/PNG/WebP), max 8 files, 10 MB/file, 18 MB total client-side
  matching the Edge Function; oversize/wrong-type files are skipped
  with a clear warning. Server also caps count/total and mime list.
- Demo video/GIF/image uploads: size caps (25 MB video / 5 MB image)
  in both builders; type comes from the gallery picker.
- RISK: Edge Functions trust the client-supplied mime and base64
  payload (no server magic-byte check); a crafted request could send
  non-image bytes to Gemini (cost/abuse, not code execution). Add
  server-side magic-byte + decoded-size checks before launch.
- RISK: profile/cover/chat/meal photos have no explicit size cap
  beyond picker defaults; they stay on-device in this build.

### Secrets
- No API keys/secrets in `lib/` or `supabase/` (grep); Gemini key only
  in the Supabase secret `GEMINI_API_KEY`, used server-side.
  `.env.example.json` contains placeholders only. Supabase URL is
  public by design; anon/publishable key must only ship after RLS.
- RISK: Edge Function auth is presence-only (`Bearer …` or any
  `apikey` header) with in-memory per-instance rate limiting and
  `Access-Control-Allow-Origin: *`. If deployed with JWT verification
  off, anyone can call them and burn Gemini quota. Require verified
  user JWT + per-user rate limit in a shared store before launch.
  UNTESTED against the deployed functions in this run.

### Errors
- Background report analysis now shows generic messages; raw
  exception text (URLs/status) is no longer stored in report warnings
  or shown. Edge Functions return coded, generic errors.
- RISK: local DB load failure silently resets to an empty DB
  (data-loss, not disclosure); add backup/migration handling before
  real data depends on it.

## Verification this run

- Media: 549/549 .webp downloaded from jsDelivr
  `open-exercises-3d@1.2.0/images/<id>/`, RIFF/WEBP header checked,
  514 animations carry an ANIM chunk, 35 stills static, 40,079,952
  bytes; every catalogue/template reference resolves in the asset
  manifest (test).
- `dart format` on all touched files (Dart 3.14.5, extracted locally
  at `~/workspace/.tools/` — not in the repo).
- `flutter analyze`: 0 errors (56 pre-existing info/warnings).
- `flutter test`: full suite — see batch E report for counts.
