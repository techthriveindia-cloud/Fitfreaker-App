# Performance — Part A (bootstrap / cache / monitoring / helpers)

Scope of this pass: `lib/main*.dart`, `lib/app/app.dart`,
`lib/app/perf.dart` (new), `lib/core/**`,
`lib/features/notifications/**`. No design, function or security
behaviour changed; no TestFlight build. Shell/tab internals
(`user_app.dart`, `trainer_app.dart`, coach, chat, phase2,
final_sync) were **not** edited — adoption notes for them are at the
bottom.

## Before measurements (2027-01-01, this VM; no Dart/Flutter SDK here)

Static measurements only — no device/profile run was possible in
this environment, so no runtime numbers are claimed.

| Item | Before |
|---|---|
| Entry points | `main.dart`/`main_user.dart` 15 lines/561 B, `main_trainer.dart` 10 lines/283 B; synchronous `runApp`, no image-cache limits, no perf marks |
| `lib/app/app.dart` | 797 lines / 26,620 B; imports both shells + coach/chat/phase2/final_sync eagerly |
| Shells (not edited) | `user_app.dart` 511,013 B, `trainer_app.dart` 795,856 B, `coach.dart` 330,441 B, `phase2.dart` 291,893 B — both flavors compile both shells |
| Assets | 40 MB / 557 files (`assets/exercises` ≈ 40 MB, `assets/brand` 256 KB) |
| Image cache | No limits set anywhere (grep: 0 hits for `imageCache`/`maximumSize`/`cacheWidth` in editable scope) → Flutter defaults 1000 images / 100 MiB decoded |
| Startup path | `main` → `runApp` → splash (design gate ≈650 ms + 500 ms leave) while `Future.wait([SharedPreferences.getInstance()+reload() (harness prefs, **also in release**), store.load()])`; then `PushService.init` immediately: tz database parse (`timezone/data/latest_all`), plugin init, 3 prefs drains, plan build + persist, OS pending query, permission, Firebase init + token — competing with dashboard first paint |
| Home rebuilds | App-level `AnimatedBuilder(store)` rebuilt the whole home subtree on **every** store notify, and each shell has its own `AnimatedBuilder(store)` inside → double rebuild cascade; `ffTheme()` rebuilt `ThemeData` on every `MaterialApp` build |
| Dashboard tabs | Both shells use `IndexedStack` with all 5 tabs constructed on first frame (verified in `user_app.dart`/`trainer_app.dart`; not editable in Part A) |
| Notification resync | Every store change (700 ms debounce) **and** every minute, foreground or background: permission platform call + plan build + **SharedPreferences write** + OS pending query, even when the plan was identical |
| Foreground | FCM `getToken()` platform round-trip on every resume |
| Helpers | No skeleton, retry/backoff, offline queue, or API dedupe/cache helpers existed |

## Changes made

1. **Bootstrap (`main*.dart`, `lib/app/perf.dart`)** — `FFPerf.start()`
   (marks + debug/profile frame-jank monitor, off in release) and
   `ffConfigureImageCache()`: decoded-image cache capped at
   **64 MiB / 300 images** (was 100 MiB / 1000). Memory-pressure
   callback trims decoded images (live/on-screen kept).
2. **Launch (`app.dart`)** — release builds skip the harness
   SharedPreferences read+reload entirely (debug/profile unchanged);
   harness env getters short-circuit in release. Push init now starts
   **after first frame** instead of competing with dashboard paint
   (tap routing/permission unchanged, one frame later).
3. **Dashboard rebuilds (`app.dart`)** — home widget cached; rebuilt
   only when routing inputs change (splash/loaded/session/onboarded/
   role/push-tab). Shells still rebuild from their own store listener,
   so no UI update is lost. `ffTheme()` memoized in `core/theme.dart`.
4. **Reminder timer (`app.dart`)** — per-minute timer pauses while
   backgrounded (paused/hidden/detached), restarts + reconciles on
   resume. OS-scheduled notifications unaffected.
5. **Push resync (`push_service.dart`)** — plan signature
   (items + sound/vibrate): unchanged plan within 5 min skips the
   permission call, prefs write and OS pending query. Forced full
   reconcile on foreground and permission change; 5-minute staleness
   cap bounds external drift. Plan persisted only when changed.
   Queued resync preserves a forced flag. FCM token refetch on
   foreground throttled to 6 h (`onTokenRefresh` still covers
   rotation).
6. **Core** — `AppConfig.supabaseConfigValid` computed once (env is
   compile-time const; same checks). `initSupabase()` deduped
   (concurrent callers share one init; failure clears memo; still
   never called at startup).
7. **New helpers (`lib/app/perf.dart`, opt-in)** —
   `FFLazyIndexedStack` (build tab on first selection, keep alive
   after), `FFSkeletonBox`/`FFSkeletonList` (theme tokens,
   reduced-motion aware), `ffRetry` (exponential backoff + jitter,
   per-attempt timeout, idempotent calls only), `FFDedupeCache`
   (in-flight dedupe + TTL + stale-while-revalidate + bounded LRU;
   keys must include account scope, `clear()` on sign-out),
   `FFOfflineQueue` (ordered, idempotency-key dedupe, JSON
   round-trip for caller-chosen persistence, stops at first
   failure), `ffAfterFirstFrame`/`ffScheduleIdleWork`.

## Targets (verify on device, profile build)

- Cold start → first frame ≤ 800 ms; splash done → dashboard
  interactive ≤ 300 ms (`FFPerfTargets`).
- Frames ≤ 16.7 ms budget; jank counted > 32 ms. Check
  `FF_PERF` log marks (`bootstrap`, `firstFrame`, `storeLoaded`,
  `pushInitStart`) and `FFPerf.summary()`.
- Verify with: `flutter run --profile --trace-startup`,
  DevTools timeline/CPU profiler, and
  `flutter build apk --analyze-size` / iOS size report. **None of
  this was run here: no Dart/Flutter SDK on this VM, and
  `dart format`/`flutter analyze`/tests still need a Mac run.**

## Remaining gaps / adoption notes (outside Part A scope)

- **Biggest dashboard win, not yet adopted:** replace `IndexedStack`
  in both shells with `FFLazyIndexedStack` (builders list) so 4 of 5
  tabs don't build on first frame. Needs shell edits + screenshot
  parity check (tab state/scroll behaviour after first visit is
  identical; first visit builds then).
- Both flavors compile both shells (user+trainer ≈1.3 MB source);
  deferred imports are not safe on iOS — split entrypoints/flavor
  tree-shaking is a build-config decision for the owner.
- `assets/exercises` 40 MB dominates bundle size; on-demand/download
  or slimmer media is a product/licensing decision, untouched here.
- `cached_network_image` disk cache has no configured cap in app
  code; configure its `CacheManager` (e.g. max 200 objects / 7-day
  stale) at its call sites when network images land.
- Store load/save is one JSON blob (`lib/data/store.dart`, outside
  scope): every `save()` re-encodes the whole DB. Splitting/debouncing
  persistence is the next backend-adjacent win; security note in that
  file (plaintext prefs) still applies and was not weakened here.
- Skeleton/offline/retry/cache helpers are provided but not wired
  into coach/chat/diet screens (outside scope); adopt per screen
  where a real loading/offline state exists, keeping approved UI.
- Splash minimum duration (≈1.15 s animation gate) is design, left
  untouched.
