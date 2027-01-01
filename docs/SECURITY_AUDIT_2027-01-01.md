# FitFreaker security audit — 2027-01-01

Owner-authorized audit of Mahesh's own repo. No external attacks, no
TestFlight, no live-system probing. **This app is not claimed secure.**
It is a prototype with known limitations (dummy OTP, test payment,
local store) that are launch blockers, listed below.

## Scope

Audited: `lib/core/`, `lib/features/` (auth, payments, nutrition,
notifications), `lib/data/store.dart`, `lib/app/auth_flow.dart`,
`supabase/` (meal-vision + medical-report Edge Functions),
`pubspec.yaml`, `.env.example.json`, `.gitignore`, `docs/`.
Referenced because docs point to it: `../fitfreaker/central-db/`
schema/RLS/storage SQL (read-only; fixes drafted in
`supabase/SECURITY_RLS_HARDENING.sql`, not applied there or live).

Not audited (other batch integrating): `lib/app/coach.dart`,
`trainer_app.dart`, `user_app.dart`, `final_sync.dart`, `phase2.dart`,
`chat.dart`, `common.dart`, `app.dart`, native iOS/Android projects
(not in repo), Admin/Support portals, live Supabase/Firebase/Cashfree
configuration, git history (only 19 files are tracked; most of the
tree is untracked, so history scanning would prove little).

Method: manual code review + grep scans (secrets, storage, upload,
error leakage, SQL, routes). Retest notes at the end.

## Findings

Severity = impact if shipped as-is with real users/data.

### Critical / launch blockers (known prototype limitations)

| # | Finding | Status |
|---|---------|--------|
| C1 | **Dummy OTP `123456`** (`DummyAuthService`, autofill shown in UI): anyone knowing a phone number can sign in as that user/trainer. No server identity at all. | Documented; attempt/resend throttling added. Must be removed, not hidden, before external builds. Firebase Phone Auth exists but is not wired (`auth_flow` hardcodes dummy). |
| C2 | **Local plaintext store**: whole DB (all accounts, health, medications, chats, push tokens, base64 photos) in one SharedPreferences JSON blob. Any device/backup/root extraction reads everything; every login's data is on every device. | Documented; isolation guards + logout clearing added (below). Not a security boundary. Launch needs server auth + RLS + secure storage. |
| C3 | **Test payment**: enrollment writes `paymentStatus: paid` locally (coach flow, out of scope) and dummy seed does the same. Client-set price/status. | Documented in `payment_service.dart` (no price parameter by design, flagged off). Server order + webhook signature + server-created enrollment required; local "paid" must never drive access/payouts. |
| C4 | **Supabase not connected / RLS not proven**: anon key + missing RLS = open DB. Central-db RLS exists outside this repo, reportedly unapplied (RLS on, no policies), and had flaws (H1–H4). | Hardening SQL drafted in-repo, **not applied/tested**. Do not ship anon key until RLS pen-tested. |
| C5 | **Edge Functions authenticate the app, not the user**: prototype sends publishable anon key as Bearer (shared by all installs). Anyone extracting it can spend Gemini quota / submit health files, subject to rate limits. | Bearer now required; `REQUIRE_USER_JWT=true` switch added to reject anon once per-user JWTs exist. Still open until then. |

### High

| # | Finding | Status |
|---|---------|--------|
| H1 | RLS: account owner could UPDATE own `role`/`status` → self-promote to admin. Trainer could self-approve + set own rating. | Fixed in hardening SQL (freeze triggers) — unapplied/untested. |
| H2 | RLS: approved trainer's full `profiles` row (DOB, weight, gym) readable by anyone incl. anon; trainer exact `base_location` public. | Fixed in hardening SQL (policy + column revoke) — unapplied/untested. |
| H3 | RLS: client could insert confirmed/any-price bookings; parties could rewrite price; trainer could forge transformation consent, rewrite reviews/messages, edit client session exercises (FOR ALL), any trainer could edit food catalogue, presence world-readable, storage policies commented out, `v_admin_kpis` view bypassed RLS. | Fixed in hardening SQL — unapplied/untested. |
| H4 | No server tables/model for medical reports, medications, health sharing. Health data must not be improvised into the DB. | Documented in hardening SQL footer. Design opt-in sharing (private default, hired trainer read-only in-app, revocable) first. |
| H5 | Trainer–client isolation was name-based: renaming a trainer profile could inherit another trainer's records; `trainerOwns` returned true for user logins; client queries took any `clientPhone` (IDOR-shaped). | Partly fixed: phone authoritative when present, user side owns nothing, `canAccessClient` guard on enrollments/workout/diet/meal/water/medication queries, chat guards. Remaining: legacy name-only records, dummy TEST records shared across trainer logins while seed on, public mutable `store.db`/`list()`/`account()` bypass guards in out-of-scope screens. |
| H6 | Session = `{phone, role}` in plaintext, no expiry/token/revocation; logout only nulled session (remembered phone, push token, draft, queued push payloads remained). | Partly fixed: session validated against account on load; logout clears lastPhone/role, this login's push token, workout draft, push tap/inbox/plan (scheduled notifications cancel via PushService resync). Server session revocation (Firebase/Supabase signOut, FCM token deregistration) not wired. |
| H7 | Uploads trusted declared MIME/extension; medical function silently truncated >8 files, returned unbounded unsanitized model output; meal client allowed http endpoint, unbounded response/items. | Fixed: magic-byte sniffing client + both functions, strict base64, size/count caps (meal 4 MB; medical 8 files/10 MB each/18 MB total), https-only client, bounded response read, allowlisted/capped AI output. EXIF/GPS stripping for stored photos still missing. |

### Medium

| # | Finding | Status |
|---|---------|--------|
| M1 | Rate limiting is client/in-isolate only: OTP resend/attempts, Edge Function per-isolate map (attacker keys could grow it). No Postgres/Firebase hard caps; SMS pumping risk when real OTP lands. | Improved: OTP 5 attempts + lockout, 3 resends, send throttle; Edge map pruning/caps, per-subject key. Hard caps still required server-side. |
| M2 | CORS `*` on Edge Functions; any website could call them with a leaked anon key. | `ALLOWED_ORIGIN` env + origin check + security headers added; default still `*` for prototype — set before web client. |
| M3 | Push payloads: arbitrary route honoured, sender data spread could override route/title, unbounded inbox/record, lock-screen visibility public (medication/health bodies). | Fixed: route allowlist, allowlisted fields, caps (inbox 50, title/body), Android visibility private. |
| M4 | Error handling: Firebase `verificationFailed` threw raw async error; auth UI had uncaught send/verify (stuck spinner, provider detail). | Fixed: sanitized generic errors in auth service + UI try/catch. Edge/AI errors already sanitized (status only). |
| M5 | Input bounds: onboarding name/bio/etc. unbounded stored text; payment IDs unvalidated; Supabase URL could be http/wrong host; asserts stripped in release. | Fixed: field maxLength + persist caps, ID pattern, https `*.supabase.co` config validation failing closed. |
| M6 | Account enumeration on device: login UI shows existing-account state before OTP (`_exists`). Local-only today; becomes real if backed by an API. | Documented, not changed (prototype UI). Server login must return uniform responses. |
| M7 | Privacy: meal/medical images sent to Gemini; OSM tiles/Nominatim + geolocation (pubspec), Firebase/FCM tokens in plaintext store, remembered phone prefill. | Documented. Privacy policy + explicit consent must name AI analysis, maps, push before launch; secure-storage for tokens/session. |
| M8 | Secrets hygiene: no live secrets found in scope (below), but sync `.zip` bundles untracked and not ignored; Firebase config files present (gitignored). | `.gitignore` extended (`.env*`, keys, service-account, `*.zip`); verified with `git check-ignore`. |

### Low / informational

- **SQL injection**: no raw SQL in app; Supabase client/PostgREST is
  parameterized. RLS helper loops use `format(... %I ...)` (quoted
  identifiers). No user input interpolated into SQL found in scope.
  Edge Functions run no SQL. Prompt injection via dish hint/report
  content remains possible (bounded/cleaned; treat model output as
  untrusted — now allowlisted/capped).
- **Password hashing**: no passwords anywhere in scope (OTP only).
  Never store OTPs/passwords; if portals get passwords, use Supabase
  Auth/Firebase (managed hashing), never custom.
- **XSS**: native `Text` rendering, no WebView/HTML in scope. Stored
  text (names, bios, chat, AI output) must be escaped in Admin/Support
  web portals — never `innerHTML` with user/AI content. YouTube/video
  URL handling is in out-of-scope files, not audited.
- **CSRF**: native Bearer-token API, no cookies in scope. Web portals
  (out of scope) need SameSite cookies + CSRF tokens if cookie auth.
- **Dependencies** (`pubspec.yaml`): firebase_*, supabase_flutter,
  shared_preferences (plaintext — see C2), image/file_picker,
  video/youtube players, flutter_map/geolocator, cached_network_image
  (fetches arbitrary URLs if fed user URLs — validate hosts in
  out-of-scope screens). No `flutter_secure_storage`, no cert pinning.
  Versions not upgraded here (no Dart toolchain to verify); run
  `flutter pub outdated` + audit before launch.
- **Store corruption**: unreadable local DB silently resets to empty
  (data loss, no backup/export). Acceptable prototype, not launch.
- **Debug logs**: push `debugPrint` is `kDebugMode`-only and logs
  counts/booleans, not tokens. Keep it that way.

## Secrets scan (scope + tracked files)

Patterns for private keys, JWTs, Google/AWS/Stripe/GitHub keys,
service-role, password assignments: **no hits** in scope; tracked
files only mention "service role" in README prose. `.env.example.json`
contains the Supabase project URL/ref (not secret) + placeholders.
Gemini key is server-secret only; anon key is publishable (RLS-gated).
`google-services.json` / `GoogleService-Info.plist` exist locally and
are gitignored (values not read; Firebase client keys are identifiers,
still restrict by bundle/package + API in Google Cloud). Untracked
`ff-*-sync.zip` bundles were not opened; now gitignored — treat any
shared bundle as containing full source + TEST data.

## Fixed in this audit (in scope only)

- `lib/core/config.dart`, `supabase_client.dart`: https/host/key
  validation, fail-closed, secure-storage + RLS wiring notes.
- `lib/features/auth/auth_service.dart`: Indian-mobile validation,
  dummy attempt lockout/resend throttle, Firebase error sanitization,
  code bound to phone, `signOut()` on interface.
- `lib/app/auth_flow.dart`: sanitized send/verify/resend errors,
  5-attempt + 3-resend caps, onboarding length caps.
- `lib/data/store.dart`: session validation, `canAccessClient` IDOR
  guard on client queries, trainer ownership hardening, chat guards,
  logout clearing per-login residue.
- `lib/features/payments/payment_service.dart`: ID validation,
  env allowlist, test-payment warning.
- `lib/features/nutrition/ai_nutrition.dart`: https-only, 4 MB +
  magic-byte upload guard, bounded/allowlisted response.
- `lib/features/notifications/push_service.dart`: route allowlist,
  payload field allowlist/caps, bounded inbox, private lock-screen
  visibility, trainer-ownership alignment.
- `supabase/functions/meal-vision`, `medical-report`: Bearer required,
  `REQUIRE_USER_JWT` switch, origin allowlist, body caps, strict
  base64 + magic bytes, rate-map bounds, sanitized/capped output
  (medical), security headers.
- `supabase/SECURITY_RLS_HARDENING.sql`: draft RLS/trigger/storage
  fixes (not applied). `.gitignore`: secret/bundle patterns.

## Remaining risks / launch gates

1. Remove dummy OTP + dummy seed; wire Firebase OTP (India-only,
   reCAPTCHA/SMS defence, billing alerts, server rate limits) and
   server-side identity binding (Firebase token → Supabase JWT with
   account_id/role in app_metadata; never trust client phone/role).
2. Apply schema + RLS + hardening in staging; pen-test cross-account
   (user/user, trainer/non-client, anon, storage signed URLs,
   realtime) before shipping anon key. Set `REQUIRE_USER_JWT=true`
   and `ALLOWED_ORIGIN` on Edge Functions; confirm `verify_jwt` on.
3. Replace local store with server data per login; secure storage
   (Keychain/Keystore) for session/tokens; logout revokes server
   session + FCM token; account deletion + data export.
4. Payments: Cashfree server order, webhook signature verification,
   server-created enrollment, refund/commission rules; price always
   server-side.
5. Health data model + consent/privacy policy (AI/Gemini, maps, push),
   EXIF stripping, private storage + signed URLs, audit logging for
   staff access to health/financial data.
6. Trainer approval/KYC/bank details are server workflows (trainer
   self-approval must be impossible — see H1); bank/KYC documents in
   private bucket only.
7. Out-of-scope screens still bypass store guards via `store.db` /
   `list()` / `account()` and direct list filtering (medicalReports,
   weights, notifications, chats). Audit + route through guarded
   queries when that batch lands; server RLS is the real boundary.
8. Dependency/native hardening: pub audit, Android/iOS config
   (ATS/network security, backup rules, screenshot/privacy),
   obfuscation is not a control, crash reporting without PII.

## Retest performed

- Grep rescans: guards present (`canAccessClient`, route allowlist,
  magic-byte checks), no secret-pattern hits in scope, `.gitignore`
  verified via `git check-ignore` for zip/env/key patterns.
- Edge Functions: executed with Node type-stripping (declare block
  stubbed in /tmp copies) — syntax OK; sniff/base64 logic unit-checked
  in Node (JPEG/PDF accepted, EXE rejected, invalid base64 rejected).
- Dart: brace/paren balance checked; diffs manually reviewed.
  **Dart/Flutter not available on this VM — `dart analyze` /
  `flutter test` NOT run.** Run both on the Mac before merging.
- SQL hardening **not run** against Postgres/Supabase. Edge Functions
  **not deployed or live-tested**. No device/TestFlight testing.

## Untested areas

Live Supabase (RLS, storage, realtime, Edge Function config),
Firebase Auth/FCM/APNs, Cashfree, Admin/Support portals, native
iOS/Android config, out-of-scope app files (above), git history,
dependency CVEs, performance/DoS beyond static caps, AI accuracy.
