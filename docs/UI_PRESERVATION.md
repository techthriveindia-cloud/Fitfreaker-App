# UI preservation contract (Mahesh: do not disturb UI)
Source of truth: approved prototype `fitfreaker-new-app` + PRD + later corrections.
- Theme: black background, dark-green surfaces, lime/green accent, bold white text. Tokens in lib/core/theme.dart.
- Visual-first, minimal essential content, detail behind tap; professional icons only, NO emojis.
- No branding in top nav on signed-in screens; title first, chat/bell/account icons on title line.
- User tabs: Home / Coach / Workout / Diet / Progress. Trainer tabs: Home / Bookings / Clients / Plans / Profile.
- Home leads with Today (workout + nutrition), setup checklist below, no quick-action tiles, no push prompt first.
- Packages are the sale point: eye-catching cards, per-day price, real duration savings
  (3mo -15%, 6mo -25%, 1yr -35%), sticky Enroll above bottom nav, nav never covers CTA.
- Login: no Sign-in/Create tabs — auto-detect number; role chosen once (separate flavor apps);
  onboarding Goal -> Body -> Ready. Terms unticked by default.
- Rules: trainer assigns workout/diet; user records only today's assigned workout (editable same day,
  edit history), other workouts in Tracker; diet tick 3 options; online enroll no slot, offline gym slot;
  enquiries vs enrolled chat separate; no manual Add client; unique ringtones per alert type.
Any native screen must match prototype layout/spacing/copy before feature work; UI-only changes stay UI-only.
