# Performance — package / assets / deps / API-DB (Part C)

Audit 2027-01-01, `~/workspace/fitfreaker-native`. Scope: measure and
report; edits limited to `pubspec.yaml` (provably unused deps),
`supabase/PERFORMANCE_INDEXES.sql` (additive, guarded, NOT applied),
and this file. No exercise media deleted, no `lib/` code edited, no
upload/build. Follow-up the same day: the duplicate-exercise-WebP
dedupe below was approved and done (catalogue + animation map remap,
duplicate media dirs and their `pubspec.yaml` entries removed; still
no upload/build). Sizes are on-disk bytes before store compression
(IPA/AAB zip + App Store thinning / Play split will shrink the
download; installed size tracks the raw asset total much more closely).

## Before: where the bytes are

| Item | Bytes | MiB | Notes |
|---|---:|---:|---|
| `assets/` total (557 files) | 40,739,818 | 38.85 | 98.4% exercise media |
| `assets/exercises/media/` (549 files, 547 dirs) | 40,079,952 | 38.22 | all WebP, see below |
| — `animation.webp` ×514 | 39,614,710 | 37.78 | avg 77,071 · median 73,806 · max 265,868 (`everkinetic-916`) |
| — `still.webp` ×35 (holds) | 465,242 | 0.44 | avg 13,293 |
| `assets/exercises/catalogue.json` | 405,640 | 0.39 | 625 exercises, minified; gzip-9 = 59,241 (store zip gets most of this back) |
| `assets/exercises/ATTRIBUTION.md` | 1,920 | — | CC BY-SA attribution, keep |
| `assets/brand/` (6 files) | 252,306 | 0.24 | see unused files below |
| `lib/` Dart source (22 files) | 2,894,053 | 2.76 | largest: `trainer_app.dart` 795,856 · `user_app.dart` 511,013 · `coach.dart` 330,441 · `exercise_animation_map.dart` 106,737 (generated const map, duplicates catalogue mapping) |

Catalogue integrity: 625 entries, 623 `hasAnimation`, 549 unique
`animationId`s, 547 media dirs — the 2 missing (`wger-279`,
`wger-1582`) are the known no-media exercises with muscle-figure
fallback, not a bug. All 547 media dirs are listed in `pubspec.yaml`
(549 asset entries incl. `brand/` + `exercises/`; Flutter folders are
not recursive, so the long list is required as-is). Every asset path
referenced from `lib/` exists.

Repo weight that does **not** ship: `phase2-shots/` 134 MB,
`build/` 155 MB, `ff-*.zip` ≈ 43 MB (incl. `ff-gap-media.zip` 38 MB).
Not bundle size, but they slow sync/copy to the Mac — prune or move
out of the project tree when convenient (not done here).

## WebP: already done

549/549 exercise media files are WebP (animated for movement,
still for holds). No GIF/PNG exercise media remains, so there is no
format-conversion win left there. Brand images are JPEG/PNG but total
only 252 KB; converting the used ones to WebP would save at most
tens of KB and risks logo/muscle-figure quality — not worth it.
Re-encoding the animated WebPs at lower quality/resolution is the
only media-size lever besides dedupe (below); it trades visual
quality on the core offline library and needs Mahesh's approval plus
a side-by-side check — not done, no target claimed.

## Duplicate assets — exercise WebPs deduped 2027-01-01

MD5 over all 557 asset files: **52 duplicate groups, 58 extra
copies, 4,528,752 bytes (4.32 MiB, 11.1% of assets) of byte-identical
content** — e.g. `everkinetic-894` = `wger-373` (141,774 B),
`everkinetic-870` = `wger-375`, `wger-1638` = `wger-1901`, several
3–4-way groups. Of those, the exercise media alone was **51 groups,
57 extra copies, 4,517,428 bytes**; the 52nd group is the brand logo
duplicate below (11,324 B), which was not touched.

Done: each duplicate `animationId` in `catalogue.json` (61
references) and each duplicate asset path in
`lib/app/exercise_animation_map.dart` (71 references) now points at
one canonical byte-identical copy, and the 57 duplicate
`assets/exercises/media/<id>/` folders plus their `pubspec.yaml`
asset entries were removed. Canonical choice kept an id hardcoded in
`lib/app/final_sync.dart` workout templates where a group had one
(so template-constructed paths keep resolving), else the
lexicographically smallest id; the one conflict group
(`everkinetic-955`/`wger-1185`/`wger-1900`, two template ids) kept
`wger-1900`, since the `everkinetic-955` "Tricep Pushdown" template
resolves by name in the animation map to the identical bytes while
"Rope Pushdown" (`wger-1900`) has no name entry.

Result, MD5-verified before/after: media 547 dirs / 549 files /
40,079,952 B → **490 dirs / 492 files / 35,562,524 B (−4,517,428 B,
4.31 MiB, 11.3% of media)**; `catalogue.json` grew 180 B from longer
canonical ids, so `assets/` overall went 40,739,818 → 36,222,570 B.
All 625 exercises preserved (623 `hasAnimation`, 76 `closest`, 38
holds, 2 no-media unchanged), every catalogue and animation-map
(678 entries) media path exists, every exercise's and map entry's
animation MD5 is identical to before, name/`animated`/`closest`
flags unchanged, no duplicate content remains in media, and the
CC BY-SA credit in `catalogue.json` + `ATTRIBUTION.md` is untouched.
The only remaining duplicate group in `assets/` is the brand logo
below. Residue outside this change's scope: `final_sync.dart` still
names removed `everkinetic-955` as a template exerciseId (its
animation card resolves by name to the identical `wger-1900` file;
only a direct `demoUrl` preview of that template would miss) and
removed `wger-1307` in its `_stillOnly` set (dead entry; canonical
`wger-458` is also in the set) — a one-line follow-up there would
clear both. Persisted plans from older builds that stored a removed
id's `demoUrl` likewise rely on the by-name resolution.

Brand duplicates/unused (102,307 B, 40.5% of brand, 0.25% of assets):

- `assets/brand/fitfreaker-logo-512.jpg` (11,324 B) is byte-identical
  to `logo.jpg` and referenced nowhere in `lib/`/`test/`.
- `assets/brand/muscle-body.png` (90,983 B, 917×829) is referenced
  nowhere in `lib/`/`test/`; the app uses `muscle-front.jpg` +
  `muscle-back.jpg` (440×880, the prototype human-body images).
  `docs/PROTOTYPE_TOKEN_DIFF.md` already says retire the PNG.
- Used and fine: `gym.jpg` 56,533 (1080×520), `muscle-front.jpg`
  43,739, `muscle-back.jpg` 38,403, `logo.jpg` 11,324 (512×512).

Deleting those two files is a 102 KB saving — do it only with
explicit approval (human-body asset rule), not silently.

## Dependencies: imported vs declared

Grep proof (`package:<name>/` in `lib/` + `test/`, plus symbol grep):

| Dependency | lib imports | Verdict |
|---|---:|---|
| lucide_icons_flutter | 9 | used |
| shared_preferences | 3 (+8 test) | used |
| image_picker | 5 | used |
| file_picker | 3 | used |
| video_player, youtube_player_flutter | 2 each | used |
| timezone | 2 | used — but see `latest_all` below |
| firebase_core / _auth / _messaging | 1 each | used |
| supabase_flutter | 1 | imported, **never initialised** (`initSupabase()` has no caller; local store is the data layer). Kept: central DB is planned. Removing it would break compile of `lib/core/supabase_client.dart`. |
| flutter_map, geolocator, latlong2 | 1 each | used (gym picker) |
| flutter_local_notifications | 1 | used |
| **cupertino_icons** | **0** (0 `CupertinoIcons`) | **removed** |
| **flutter_riverpod** | **0** (0 `ProviderScope`/`ConsumerWidget`) | **removed** |
| **go_router** | **0** (0 `GoRouter`/`GoRoute`) | **removed** |
| **cached_network_image** | **0** (0 `CachedNetworkImage`) | **removed** |

Removed from `pubspec.yaml` 2027-01-01 with a re-add comment.
Expected effect (unmeasured — no ios/android in this repo, build is
on the Mac): `cached_network_image` was pulling `flutter_cache_manager`
+ `sqflite` (+darwin/android) + `octo_image` native plugin
registration into the bundle despite zero use; `go_router` pulled
`app_links`; `cupertino_icons` ships its icon font as a bundled
asset; `flutter_riverpod`/`state_notifier` are pure Dart and would
mostly tree-shake, so that one is pub/analyze surface, not size.
`pubspec.lock` (187 packages) was **not** hand-edited: run
`flutter pub get` on the Mac, confirm the lock drops those transitives,
then `flutter analyze` + tests before the next build. If a future
feature needs one back, re-add it with its first import.

Other dep notes (no change made):

- `flutter_lints` (dev) has no `analysis_options.yaml` to include it,
  so it currently does nothing; dev-only, zero bundle impact. Either
  add the include or drop it — cosmetic.
- `timezone/data/latest_all.dart` (`push_service.dart:14`) embeds the
  full historical tz database. `latest.dart` (recent + future years)
  is materially smaller and sufficient for scheduling reminders.
  One-line `lib/` change — flagged for the lib-owning pass, not done
  here. Verify scheduled-notification tests after switching.
- Heavy-but-used: Firebase trio, `video_player` +
  `youtube_player_flutter`, `flutter_map`. No unused-import evidence;
  size work there is build config (split-per-abi / thinning), which
  lives on the Mac, not in this repo.

## Upload compression points (report / PDF / photos)

Already good:

- Most `image_picker` calls cap size: chat/trainer/profile/cover use
  `maxWidth` 720–1600 + `imageQuality` 80–82
  (`chat.dart:2101`, `trainer_app.dart:3764/16367/18429/19775/21641`,
  `user_app.dart:10683/11197/12908`). Meal photo: 1280×1280 q82, then
  base64 to `meal-vision` (4 MB cap both client
  `ai_nutrition.dart:2133` and Edge Function).
- Medical reports: `FilePicker` withData, magic-byte MIME check,
  10 MB/file + 18 MB total caps matching the Edge Function
  (`phase2.dart:1701`, `p2ReportMax*Bytes`), max 8 files.
- KYC/docs: size caps before accept (`trainer_app.dart:137` 8 MB PDF
  / 5 MB photo; `:18390` base64 only ≤600 KB; profile base64 ≤350 KB).
- Storage buckets (in `SECURITY_RLS_HARDENING.sql`, not applied):
  5 MB avatars/meal/progress, 50 MB previews/chat, 10 MB trainer-docs,
  MIME allowlists. Good ceilings; tighten previews/chat when real
  upload lands (a 25 MB client cap vs 50 MB bucket cap mismatch).

Gaps / targets (all `lib/` changes, not made here):

1. **No compression for report files.** PDFs/photos upload as-is,
   base64-inflated (+33%) in one JSON body: up to 18 MB → ~24 MB on
   the wire, held fully in memory (`withData: true` + `base64Encode`
   + `jsonEncode`). Photo reports from a phone camera are routinely
   3–8 MB each. Target: downscale/re-encode report *photos* to
   ≤2000 px long edge, JPEG q80 (text stays legible; verify against a
   real lab report before shipping — AI accuracy is a stated
   priority), keep PDFs untouched, and move to multipart/binary or
   signed-URL direct-to-Storage upload instead of base64 JSON.
   Expected: typical photo-report upload −70–90%.
2. **Uncapped pickers:** `auth_flow.dart:3891` (profile/cover),
   `phase2.dart:6084` and `trainer_app.dart:13598` (workout demo
   image), `final_sync.dart:2010` (`FileType.media`) pick full-size
   originals; only a post-pick byte cap (5/25 MB) rejects. Add the
   same `maxWidth: 1600, imageQuality: 82` used elsewhere.
3. **Crop output is PNG** (`common.dart` `_apply`: 800/1600 px PNG).
   PNG photos are several× JPEG size, which is likely why the
   ≤350 KB `photoBase64` copy often silently doesn't save. Encode
   JPEG q85 instead (needs an encoder path; `dart:ui` only emits PNG,
   so this may justify a small image package — weigh against the
   dep removals above).
4. **Base64-in-SharedPreferences** for photos/docs (≤350/600 KB each)
   inflates the local store JSON that is parsed on launch. Once
   Supabase Storage is wired, store paths/URLs, not base64.
5. Edge Functions re-send the same base64 to Gemini — unavoidable in
   that API shape, but client-side downscale (point 1) cuts both hops.

## Supabase queries / indexes / pagination

- **No PostgREST queries exist yet.** `lib/core/supabase_client.dart`
  is imported once, `initSupabase()` is never called, and the only
  network calls are the two Edge Functions (`meal-vision`,
  `medical-report`, raw `HttpClient` + base64 JSON) and Nominatim
  gym search (`coach.dart:2496`, debounced, identified UA — fine).
  So there is no N+1 / over-fetch to fix today; the risk is building
  the data layer without a contract.
- `supabase/` contains only `SECURITY_RLS_HARDENING.sql` (not applied)
  + the two functions; the central schema (`01_schema.sql` etc.) is
  not in this repo, so existing indexes cannot be verified from here.
- Added `supabase/PERFORMANCE_INDEXES.sql` (additive, guarded,
  idempotent, NOT applied): owner/counterpart + `created_at` indexes
  for profiles, trainer_profiles (incl. browse
  `approval_status,rating`), bookings, conversations, messages,
  reviews, transformations, workout_sessions(+exercises), tickets,
  ticket_messages, presence, gyms, trainer_availability/pricing —
  these serve both list screens and the RLS policy subqueries
  (`is_my_client`, conversation membership). Each statement no-ops if
  the table/column is absent; verify with `EXPLAIN` in staging.
- Pagination contract is documented in that file: keyset cursor
  (`created_at,id`) + `.limit()` (messages/bookings 50, reviews 20,
  trainers 50), column lists never `select('*')`, no `count:'exact'`
  on hot paths, realtime filtered per conversation/account.

## Targets & gaps

| # | Action | Saving / effect | Owner / gate |
|---|---|---|---|
| 1 | ~~Dedupe identical exercise WebPs via catalogue remap~~ **Done 2027-01-01** | **−4,517,428 B** media, zero visual change (MD5-verified) | CC BY-SA attribution kept; `final_sync.dart` residue noted above |
| 2 | `flutter pub get` on Mac after dep removal; diff lock; analyze+test | Drops sqflite/cache-manager/app_links/font from bundle (unmeasured) | Mac build pass, before next TestFlight |
| 3 | Delete `muscle-body.png` + `fitfreaker-logo-512.jpg` | −102 KB | Explicit approval (human-body rule) |
| 4 | Report-photo downscale + binary/signed-URL upload | −70–90% typical report upload; less memory | `lib/` pass; verify AI accuracy on real report |
| 5 | Cap remaining pickers; JPEG crop output | Smaller photos, `photoBase64` actually saves | `lib/` pass |
| 6 | `timezone` `latest_all` → `latest` | Smaller AOT data segment (unmeasured) | `lib/` pass + notification tests |
| 7 | Apply `PERFORMANCE_INDEXES.sql` in staging, EXPLAIN hot queries | Index scans for RLS + lists at launch | When central schema lands; not applied here |
| 8 | Prune `phase2-shots/`, `ff-*.zip` from project tree | −177 MB repo/sync weight, 0 bundle effect | Housekeeping, approval |

Gaps: no IPA/AAB in this repo, so bundle/download size and dep-removal
savings are unmeasured — measure with `flutter build ipa
--analyze-size` / appbundle on the Mac. Central DB schema absent, so
index list is inferred from RLS references and guarded accordingly.
Animated-WebP re-encode headroom unknown without quality testing.
