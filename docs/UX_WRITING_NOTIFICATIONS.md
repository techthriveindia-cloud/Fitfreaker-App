# UX Writing, Microcopy & Personalised Notifications

Implemented 2027-01-01. Source of truth: `lib/app/ux_copy.dart`
(copy engine) + `lib/features/notifications/push_service.dart`
(scheduling). Tests: `test/ux_copy_test.dart`,
`test/push_notifications_test.dart`.

## Voice
Friendly coach, simple English, short sentences, positive — never
guilt ("Skipping again?" style copy is banned and test-checked).
Personalise only with real data: first name, goal, trainer/client
name, workout/meal title, actual logged activity. Unknown values
fall back cleanly; achievements/streaks/counts are only announced
from real records. **No emojis in app UI or notification text**
(standing rule, overrides emoji examples in the brief).

## Copy sizing
Notification titles ≤ 48 chars (test-enforced), bodies fit a lock
screen, button labels shortened where paired buttons truncate at
320px (e.g. "Check approval status" → "Check status",
"Customise & save as my template" → "Save as my template").
Long help text wraps; meaningful text is not ellipsis-truncated
(names/titles still ellipsize in single-line rows by design).
Font sizes were not reduced to fit copy.

## Notification schedule (local device notifications)
| When | What | Category | Opens |
|---|---|---|---|
| Daily 07:30 (next 7 days, refilled on resync) | Morning motivation, name + goal, rotating variants; trainer variant | motivation | Home / Trainer Home |
| Workout day 07:00 | Workout reminder with real workout title | reminders | Workout |
| Meal time + 1h follow-up | Meal reminder (renamed meal title, food name) / gentle pending | reminders | Diet |
| 11:00 & 16:00 today | Water nudge, only if user tracks water/diet and target not met | reminders | Diet |
| Dose times | Supplement/medication, plain wording | reminders | Diet |
| Session eve 18:00 + 1h before | Session with peer name, slot, gym | bookings | Coach / Bookings |
| Expiry −3d/−1d/day 09:00 | Package expiry, days left | expiry | Coach / Trainer Home |
| Daily 21:00 (today only) | End-of-day summary from actual logs: workout, exercises, minutes, meals done/planned, kcal, water; tomorrow mission | summary | Home |
| Sunday 10:00 | Weekly review (generic body, never stale counts) | summary | Progress |
| 1st 10:00 | Monthly review | summary | Progress |
| Jan 1 09:00 | New Year greeting | motivation | Home |
| Birthday 09:00 | Only when a real DOB is on the account | motivation | Home |
| Membership anniversary 09:00 | Whole years from account createdAt | progress | Home |
| Inactive 3+ days | One gentle restart nudge tomorrow 18:00, once per inactive stretch | motivation | Workout |

Immediate events (chat, calls, plan assigned/updated/paused,
payments, report ready, trainer/client updates) use the same copy
engine kinds (`FFNotifyKind`) so wording stays consistent; remote
other-user push still needs the backend sender (existing gap).

## Anti-overload & controls
- Variations rotate deterministically by day: stable within a day
  (resyncs never reshuffle), different next day.
- Morning capped at 7 days ahead, EOD today-only, water max 2/day
  and stops at target, inactivity once per stretch, total plan
  capped at 58 pending (iOS limit headroom), soonest first.
- Categories: plans, messages, enquiries, calls, bookings,
  payments, reminders, expiry, motivation, progress, summary,
  general. Per-category opt-out is honoured by the planner
  (`notifPrefs` on the account).
- **No notification settings UI is shown** — standing Mahesh rule
  ("reminders/notifications work automatically without showing
  their info or settings to users"). The brief asked for user
  controls; adding a settings screen needs Mahesh to lift that
  rule. Backend category prefs already work if a UI is approved.
- Deep links: every notification carries an allowlisted in-app
  route (home/coach/workout/diet/progress/health/chat/trainer
  tabs); untrusted payload routes fall back safely.

## Honest gaps
- Festival greetings: copy kind exists, but no festival calendar
  data in app — not scheduled until a verified date source exists
  (dates move yearly; guessing would send wrong-day greetings).
- Birthday: account has no DOB field in onboarding yet, so it
  fires only if DOB is present on the record.
- Steps in EOD: no step source wired (Apple Health widget removed
  for now), omitted rather than invented.
- Remote push for other-user events (trainer assigns while client
  app killed) still needs backend sender + real OTP identity.
- Not every one of ~1,100 long strings was rewritten; high-traffic
  surfaces (notifications, empty/error/success, truncating buttons,
  plan/chat copy) were. Remaining long help/legal text wraps by
  design.
