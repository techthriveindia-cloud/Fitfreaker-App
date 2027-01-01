# Push notifications — ALL notifications are push (Mahesh)

Why Mahesh was not getting push: notifications only rendered as an
in-app banner while the app was open. There was no local-notification
plugin, no scheduled device notifications, and FCM had no config.
Fixed in code (2026-12-30); native config templates + the exact
credentials still needed are below. **No TestFlight upload was made.**

## What works now (no server, no FCM config needed)

Code: `lib/features/notifications/push_service.dart`
(`flutter_local_notifications ^23.2.0` + `timezone ^0.11.2`),
integrated in `lib/app/app.dart` (lifecycle + per-minute resync).
Tests: `test/push_notifications_test.dart` (pure planner).

1. **Scheduled local device notifications** — fire on the lock
   screen with the app backgrounded or killed, iOS + Android:
   - Meal time **and** +1h follow-up ("Meal N still pending").
     Ticking the meal cancels both (resync diffs against the OS).
   - Supplement + medication doses: dose times, weekdays,
     start/end dates; marking taken cancels that dose.
   - Session reminders: day before 6pm + 1h before (user + trainer).
   - Package expiry: 3 days, 1 day, expiry morning 9am
     (trainer gets "Client package …").
   - Workout-plan days 7am (until recorded), legacy custom reminders.
   - Plan is rebuilt from store state on app start, login/logout,
     every data change (debounced), foreground resume and every
     minute while open. Stable hash IDs dedupe; stale pending
     notifications (ticked/taken/cancelled/signed-out/other login)
     are cancelled. Soonest-first, capped at 58 pending (iOS keeps
     only 64; foreground resync refills — if the app is not opened
     for ~a week, later reminders beyond the window will not fire).
   - Fired scheduled notifications are written into bell history on
     next launch/foreground, deduped against in-app generation.
2. **Immediate local device notifications** for every event
   generated while the app is alive (chat, enquiry, call, enroll,
   plan assigned/updated, booking, payment, expiry…) via the
   existing `ffAddNotification` -> `PushService.deliver` path.
   Per-category Android channels `fitfreaker_<category>` with the
   category vibration pattern; iOS thread grouping. The old in-app
   banner is now only a fallback when permission is denied.
3. **Permission**: requested once, automatically, at the first
   signed-in moment (never on the login screen, no settings/info UI
   added). Denied = banner fallback + status line, no nagging.
   Android exact alarms: `SCHEDULE_EXACT_ALARM` + inexact fallback
   until granted (explicit "Send test push" offers the grant
   screen). `USE_EXACT_ALARM` is deliberately **not** declared —
   Play restricts it to alarm/calendar-core apps.
4. **Tap routing**: payload `{kind, route, …}` routes to chat /
   diet / workout / coach / trainer tabs / notifications sheet,
   including cold start (launch details) and signed-out taps
   (held until login).

## FCM/APNs remote push — wired, waiting on credentials

For events from the **other** user while this app is killed (their
chat message, incoming call, plan assigned from their device), local
notifications cannot know — that needs FCM/APNs + a backend sender.
Already wired: foreground/background/terminated handlers, data-only
background messages shown as local notifications, permission, FCM +
APNs token capture/refresh stored in
`db['pushTokens']['role:phone']`, graceful no-op with no config.

### Exact asks from Mahesh (no secrets in this repo, ever)

1. **Firebase iOS app**: in Firebase project `mamba-e9d0a`, add an
   iOS app with bundle ID `com.welness`, download
   `GoogleService-Info.plist`, place it in `ios/Runner/` on the Mac
   and add it to the Runner target in Xcode. (File is gitignored.)
2. **Firebase Android app**: same project, Android package
   `com.welness`, download `google-services.json` to `android/app/`
   on the Mac, then apply the Google Services Gradle plugin
   (snippet in `docs/native-config/android/build.gradle.additions.txt`).
3. **APNs Auth Key**: Apple Developer > Certificates, Identifiers &
   Profiles > Keys > create key with **Apple Push Notifications
   service (APNs)** enabled. Download the `.p8` **once**, note its
   **Key ID**, and upload `.p8` + Key ID + **Team ID `UK37489899`**
   to Firebase Console > Project settings > Cloud Messaging >
   Apple app configuration. The `.p8` never goes in the repo/chat.
4. **Backend sender** (Supabase Edge Function or server, never the
   client): a Firebase **service-account** credential for FCM HTTP
   v1, stored as a server secret. On notification insert, look up
   `pushTokens` for the recipient `role:phone` and send
   `notification{title,body}` + `data{kind, route, id}` (high
   priority; calls need APNs `push-type: alert`/`voip` + short TTL,
   and true incoming-call UI needs CallKit/PushKit — not in scope
   here). Respect per-category prefs server-side too. This also
   needs the central DB live: today each device only has local data,
   so another user's event does not exist on this phone at all.

## Native config on the Mac (ios/ + android/ are not in this repo)

Merge-ready templates in `docs/native-config/`:

- `ios/Runner/Runner.entitlements` — `aps-environment`. Prefer
  Xcode > Runner > Signing & Capabilities > **+ Push Notifications**
  and **+ Background Modes** (Remote notifications, Background
  fetch), which writes the entitlement + Info.plist keys.
- `ios/Runner/Info.plist.additions.xml` — `UIBackgroundModes`
  (`remote-notification`, `fetch`), Firebase swizzling on.
- `ios/Runner/AppDelegate.swift.additions.swift` —
  `UNUserNotificationCenter.delegate = self` +
  `registerForRemoteNotifications()` (merge, keep existing code).
- `android/app/src/main/AndroidManifest.additions.xml` —
  `POST_NOTIFICATIONS`, `VIBRATE`, `RECEIVE_BOOT_COMPLETED`,
  `SCHEDULE_EXACT_ALARM`, scheduled/boot/action receivers, FCM
  default channel/icon meta-data, `FLUTTER_NOTIFICATION_CLICK`.
- `android/build.gradle.additions.txt` — core-library desugaring,
  Java 17, `compileSdk 37` (plugin 23.x requirement), multiDex;
  Google Services plugin only once `google-services.json` exists.

Sync to Mac: `pubspec.yaml`, `lib/features/notifications/push_service.dart`,
`lib/app/app.dart`, `test/push_notifications_test.dart`, this doc +
`docs/native-config/`. Then `flutter pub get`, analyze, test, and
verify on a **real device** (simulator has no APNs; local scheduled
notifications do work in the simulator): grant permission at login,
set a meal 2 minutes out, kill the app, check lock-screen delivery;
tick the meal and confirm the +1h follow-up is cancelled; deny
permission and confirm the banner fallback; tap each category.

## Configure run — 2026-12-30 22:44 IST (Mahesh: "Configure")

Checked: VM repo and Mac project (`~/Documents/Fitfreaker-App`) have
**no** `GoogleService-Info.plist` and **no** `google-services.json`
(Mac search timed out over build dirs, but `ios/Runner/` and
`android/app/` listings confirm absence). Already wired on Mac:
Push + Background Modes capabilities, `Runner.entitlements`
(aps-environment), Info.plist background modes + Firebase proxy,
AppDelegate UN delegate + `registerForRemoteNotifications()`,
Android manifest permissions/receivers/FCM meta, Dart FCM handlers +
token capture. Simulator last run: local pending 35–58,
`firebase=false`.

Added `tools/ff-push-config.py` (VM + Mac): validates downloaded
config files (project `mamba-e9d0a`, bundle/package `com.welness`),
installs iOS plist into Runner resources, copies Android json and
applies Google Services plugin conditionally. Debug log now reports
`fcmToken=true/false apnsToken=true/false` (never token values).

Remaining, in order (browser, existing logins):
1. Firebase Console project `mamba-e9d0a` (techthriveindia@gmail.com):
   add/verify iOS app `com.welness` → download
   `GoogleService-Info.plist`; add/verify Android app `com.welness`
   → download `google-services.json`. Save both to Mac Downloads
   (or project root), then run `python3 tools/ff-push-config.py`.
2. Apple Developer (team UK37489899): Keys → create APNs key
   (or reuse existing) → download `.p8` once + Key ID. Upload to
   Firebase > Project settings > Cloud Messaging > Apple app
   configuration with Team ID. `.p8` never in repo/chat.
   Mahesh may need to approve Apple 2FA / key creation.
3. Rebuild simulator: expect `FF_PUSH ... firebase=true
   fcmToken=true` (APNs token may stay false in simulator);
   local scheduled still pending. Real iPhone needed for APNs
   token + locked remote test; no TestFlight until Mahesh reviews.
4. Backend sender + central DB still required for other-user
   remote events while app killed (see above).

## Configure run — 2026-12-30 22:52 IST (installed + verified)

Mahesh supplied `GoogleService-Info.plist` + `google-services.json`
(project `mamba-e9d0a`, bundle/package `com.welness`; both gitignored)
and confirmed APNs is already in Firebase. Installed on Mac via
`tools/ff-push-install.sh` → `tools/ff-push-config.py`:
`IOS_OK ... inRunnerResources=yes`, `ANDROID_OK ... plugin=conditional`,
`PUSH_CONFIG_OK`. Plist verified bundled in Runner.app.
Analyze 0 errors (37 warnings, 64 infos), tests **47/47 passed**,
simulator build (iPhone 17) succeeded, install/launch OK.
Final log: `FF_PUSH pending=58 planned=58 granted=true
localReady=true firebase=true fcmToken=true apnsToken=true`.
Evidence: `phase2-shots/push-config/push-log.txt` + `home-push.png`.
No TestFlight. Remaining for other-user remote events while killed:
backend sender + central DB (above); real-device locked remote test
once Mahesh approves a build.
