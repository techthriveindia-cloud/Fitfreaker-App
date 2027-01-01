# Real data wiring (behind flag)

Status: catalogue read-only step only. No UI change, no login/OTP
change, no TestFlight upload implied by this doc.

## What it does

`lib/data/real_data.dart` fetches the public catalogue from Supabase
REST after the first frame and, only on a complete valid response,
serves those prices through the existing `Catalogue` pricing surface
(`price` / `monthlyBase` / `sessionPrice` / `gross` in
`lib/data/store.dart`). Screens are untouched.

- `packages` (`id, name, duration_days, online_price_paise,
  offline_price_paise, active`) maps onto the 5 existing duration
  slots (1 Session / 1 Month / 3 Months / 6 Months / 1 Year) by name
  and/or `duration_days`; paise convert to whole rupees. All five
  slots must map exactly once with positive prices, otherwise the
  whole remote list is rejected.
- `coach_categories` is fetched best-effort (missing table/policy is
  fine) and held in `RemoteCatalogue.categories`, exposed as
  `Catalogue.coachCategories`. Coach UI still keys off local category
  keys/titles; rewiring it is a later, separately reviewed step.
- Any failure — flag off, missing/invalid config, non-200, timeout,
  malformed/incomplete rows — keeps local pricing exactly as before.
  Startup is never blocked (fire-and-forget after first frame).

## Exact flag usage

Default (off, current behaviour, no network call):

```sh
flutter run -t lib/main_user.dart
```

Real catalogue on:

```sh
flutter run -t lib/main_user.dart \
  --dart-define=FF_REAL_DATA=true \
  --dart-define=FF_SUPABASE_ANON_KEY=<publishable anon key>
```

- URL defaults to `https://xzmsbvtwnpmferdkmnbs.supabase.co`;
  override with `FF_SUPABASE_URL` (fallback names `SUPABASE_URL`,
  and the origin of `FF_AI_VISION_URL`, are also honoured).
- Key fallback name: `SUPABASE_ANON_KEY`. Publishable/anon key only —
  never a service-role key (extractable from the binary; the config
  tripwire rejects values containing `service_role` or the
  `.env.example.json` placeholder).
- `--dart-define-from-file` works too if the file carries
  `"FF_REAL_DATA": "true"` plus the key above (see
  `.env.example.json`, which ships with the flag `"false"`).
- Debug/profile log line: `FF_REAL_DATA applied|fallback|notConfigured …`
  (status only, never the key or response body).

## Server prerequisite

RLS must allow anon `SELECT` on active `packages` rows (and
`coach_categories` if present) before enabling the flag in any build
given to testers. The anon key is public by design; RLS is the
boundary. Verify with the publishable key that anon can read active
packages and cannot read/write anything else.

## Gaps / next steps

1. **Firebase OTP bridge (next):** real Phone OTP sign-in, verify the
   Firebase ID token in an Edge Function, mint a Supabase JWT with
   `app_metadata` account_id/role, then per-login RLS reads/writes.
   Dummy OTP + local store remain until then; do not trust a
   client-supplied phone/role.
2. Coach categories + trainer catalogue rewiring (keys, filters,
   tiers) once server rows carry stable keys.
3. Session storage in Keychain/Keystore before real sessions
   (see `lib/core/supabase_client.dart` notes).
4. Cache/refresh policy for catalogue prices (currently one fetch
   per launch, in-memory only).
