# Review bugs — Mahesh, TestFlight 1.1.0 (9), 2026-12-30
Do fixes only when Mahesh says review done.

1. Login phone number text field: number not vertically centred (sits high vs +91). Vertically centre, left aligned.
2. Packages hero card edges cut/clipped at screen edges — show properly with full rounded border/margin.
3. Enroll · Choose Package button content too small — bigger/bolder button text, add content if needed.
4. Remove floating Recommended/Enroll sticky bar flow.
5. User Create workout plan not proper — rebuild taking reference from trainer create workout flow (proper exercise builder sets/reps/rest/media, not free-text Squats 3x12).
6. Health tab flow different from prototype — match prototype flow/functionality 100%, refer properly. After AI reads document, show AI suggestions as in prototype (summary, precautions, foods, exercise, doctor questions etc). Note: AI did read report (49 normal, 12 attention in screenshot).
7. Meals need timestamp as in prototype (trainer-set meal time shown clearly on Meal 1/2 cards; also logged/eaten time if prototype shows).
8. Save workout / Keep training / Discard workout buttons not looking good — full-width aligned proper buttons.
9. Organise properly overall (alignment/spacing/layout clean everywhere).
10. Gym address: type/search, select from maps, detect current location — standard map picker flow (permissions, pin, reverse geocode).
11. Ask coach doubts card design very nicely — shorter copy, clean layout, buttons aligned one-line.
12. If trainer already assigned diet (and workout), user cannot create own plan — hide/disable Create my plan while trainer plan active.
13. Medication/supplement add: start and end date fields must be there (user + trainer).
14. Proper button standard everywhere: consistent height/width (full-width primary/secondary), padding, text size, alignment. Save/Remove gym example.
15. Finish setting up workflow confusing where to add — proper clear workflow, each step obvious tap/add, done state clear.
16. Trainer client diet monitor page content-heavy — better UX, light/progressive disclosure. Trainer cannot see meal pic uploaded by client — show client meal photo (tap enlarge).
17. Trainer client workout Day page hard to understand — improve UI/UX, summarise exercises (sets x reps weight) clean rows, not paragraph text.
18. Trainer Plans diet cards UI/UX improvements: organised title/meta/period, Update/Deactivate/View meals aligned standard buttons.
19. YouTube workout video must play inside app — currently not playing (00:00, Watch on YouTube). Fix embedded playback/autoplay tap, no external.
20. Login screen 100% like prototype screenshot Mahesh sent 18:44: TRAIN·TRACK·TRANSFORM pill, Welcome back 2 lines, Workout/diet/coach/health copy, Workout/Diet/Health reports chips, glass card User/Trainer, mobile +91 vertically centred, Account found, Terms checkbox, Sign in -> button.
20. Login screen 100% match prototype screenshot/flow.
21. Push notifications not received — all notifications must be real device push (local scheduled + FCM/APNs remote).
