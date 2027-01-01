# FitFreaker iconography & style audit vs prototype — 2026-12-30

Mahesh: "Iconography and style everything should 100% match prototype."
Source: `~/workspace/ts-spaces/fitfreaker-new-app/client/src/theme.css` + `App.tsx` (lucide-react).
Native: `~/workspace/fitfreaker-native`, Mac `~/Documents/Fitfreaker-App`. No TestFlight.

## Icons — FIXED (was Material, now Lucide)
- Prototype uses **lucide-react** stroke icons everywhere. Native used Material Icons (filled/outlined mix) — visible mismatch on every screen.
- Added `lucide_icons_flutter: ^4.0.5` (pub get exit 0 on Mac) and remapped **all** `Icons.*` in lib/ to `LucideIcons.*` (tools/lucide_remap.py). No Material icon references remain.
- Tab icons now exactly prototype tabsByRole:
  - User: Home=home, Coach=users, Workout=dumbbell, Diet=**apple** (was salad), Health=heartPulse.
  - Trainer: Home=home, Bookings=**calendarCheck** (was calendarDays), Clients=users, Plans=clipboardList, Profile=user.
- Header: messageCircle + bell (19px in prototype), account=user. Verified in simulator home/diet/account screenshots (phase2-shots/resumed/).
- Other mappings follow prototype imports: flame, droplets, sparkles, leaf, salad (diet plans), camera/imagePlus, phone/video/phoneOff/videoOff, mic/micOff, star, mapPin, calendarDays, clock, trash2, pencil, x, check, chevron*, arrowLeft/Right, lock, shieldCheck, badgeCheck, crown, wallet, pill, flaskConical, heartPulse, brain, target, trendingUp/Down, fileUp, circleHelp, lifeBuoy, logOut, search, send, plus/minus, play/pause, volume2/volumeX, headphones, refreshCw, slidersHorizontal, ellipsis, eye/eyeOff, minimize2, zap, clipboardList, users/user.

## Colours — FIXED token drift
Prototype `:root` vs native FFColors, corrected in lib/core/theme.dart:
- surface #101613 → **#0F1511** (--surface)
- muted/dim #A9BBAE → **#B4C3B7** (--dim)
- border #26352B → **#243329** (--border)
- placeholder #71806F → **#93A596** (::placeholder)
- Already exact: bg #050807, surface2 #18211A, well #0A0F0C, accent #8FE000, accent2 #A6F750, accentSoft #14240A, accentSoft2 #1D3A0A, onAccent #0A1400, danger #FCA5A5, barTrack #223028, sheet #0D120F.

## Radius / shadow / spacing / type — audited, already matching
- Card: prototype ff-card rounded-[22px] p-4, gradient 165deg surface2→surface 52%, shadow 0 12px 32px rgba(0,0,0,.38). Native FFCard: radius 22, padding 16, same gradient, BoxShadow blur 32 offset (0,12) alpha .38. ✅
- Sheet: rounded-t-[28px], bg #0D120F, shadow-float 0 18px 44px rgba(0,0,0,.55), grab handle. Native showFFSheet/bottomSheetTheme radius 28 top, sheet bg. ✅
- Bottom nav: floating rounded-[28px], well/92 blur, px-1.5 py-1.5, active rounded-[22px] accentSoft2 + accent2, icon 23, label 11px w700. Native FFBottomNav matches (padding 6, radius 28/22, icon 23, label 11 w700, shadow blur44 offset18). ✅
- Eyebrow: 11px w800 ls .14em uppercase accent2. Native Eyebrow matches. ✅
- Headings: prototype text-[26px] font-black leading-tight tracking-tight; login 33px, OTP 36px. Native titleSize/w900/letterSpacing negative. ✅ (SF/system font both sides: prototype -apple-system stack, native iOS default.)
- Buttons: lime pill, on-accent text, one-line labels (FittedBox scaleDown fix 6). Inputs: well/surface, border, radius ~16-22, focus accent ring. ✅
- Bar: h-2.5 track #223028 accent→accent2 gradient. Native FFBar matches. ✅
- Trainer flat surfaces: ff-flat/ff-tile plain surface no shadow. Native FFCard flat flag. ✅

## Bugs found in this audit + fixed
1. Enquiry thread header name truncated "TE…" + banner clipped (empty auto-scroll). Fixed compact ENQUIRY badge in thread + no scroll-to-end when empty.
2. Own workout/diet builder unreachable when trainer governs (no Create button). Fixed: Create always shown; saved own plan marked replaced, trainer stays active, delete available. Verified workout own plan saved "Replaced by trainer plan" in simulator.
3. Chat list overflow stripes (name/badges/Call-after-enroll row overflowed 65px), title "Chat & C…" squeezed by extra TopActions not in prototype. Fixed: removed TopActions from chat list header, name+badges Wrap (prototype flex-wrap), segmented user label "My trainer" (prototype).
4. Token drift + Material icons (above).

## Verification
- Mac: pub get 0, analyze 0 errors / 54 info, test 15/15, build/install/launch 0 (style.log 13:25–13:31 IST; final.log from 13:44 IST).
- Simulator screenshots: phase2-shots/resumed/*.jpg + phase2-shots/final/*.png (harness, all tabs user+trainer).
- Remaining gaps: see PHASE2_ALL_SCREENS_AUDIT.md (backend Admin/Supabase/FCM/real OTP+payment; some deep sub-screens code-present not tap-verified; meal-photo AI save + PDF binary extraction not completed in simulator — picker opens, no recents).
