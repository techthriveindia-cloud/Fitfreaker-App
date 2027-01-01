# Prototype → Native design-token diff

Audit snapshot: **2027-01-01 09:18–09:25 IST**. No native code and no prototype
code was edited for this audit; this file is the only output.

> **Concurrent-edit warning.** Other agents were actively fixing native during
> this audit. Two findings changed under the audit and are recorded both ways
> below: (1) native `FFColors.bg/accent` were `#0A0F0B / #9BE816` at 09:18 and
> were reverted to the prototype values `#050807 / #8FE000` by ~09:20;
> (2) the bottom-nav radius and the muscle-body asset were being corrected at
> ~09:19–09:20. Re-verify every "required change" against current code before
> applying it — some may already be done.

## Sources and method

| Side | Source inspected |
|---|---|
| Prototype | `~/workspace/ts-spaces/fitfreaker-new-app/client/src/theme.css` (`:root` tokens, body font), `client/src/App.tsx` (24,399 lines; primitives `Card`, `limeBtn/ghostBtn/dangerBtn`, `inputCls`, `TopHeader/BackHeader`, `SectionHead`, `Sheet`, `TSeg`, `MuscleBodyPair`, bottom nav, tab icons), `client/src/main.tsx`, `package.json`, `client/src/assets/muscle-front.jpg` + `muscle-back.jpg` (viewed) |
| Native | `~/workspace/fitfreaker-native/lib/core/theme.dart` (`FFColors`, `FFDesign`, `ffTheme()`), `lib/app/common.dart` (`FFCard`, `Eyebrow`, `SectionTitle`, `PageHeader`, `TopActions`, `showFFSheet`, `FFField`, `FFBottomNav`, `FFPage`, `TSeg`, `TStrip`), `lib/app/{user_app,trainer_app,coach,phase2,final_sync,auth_flow,chat}.dart` (button helpers, type/icon/spacing counts), `pubspec.yaml`, `assets/brand/muscle-body.png` (viewed) |
| Counts | Regex frequency counts over the two codebases (Tailwind classes vs Dart literals). Counts show the *de-facto* scale, not rendered pixels; primitives are quoted exactly. |

**Source-hierarchy trap:** `theme.css`'s header comment describes an older
"lite" spec (card padding 18, section gap 24, item gap 14, page title 25/800,
buttons 52/15) that the prototype itself no longer follows — `App.tsx`
primitives are card `p-3.5` (14), buttons `min-h-[48px]`, header title 20px.
Native `docs/LITE_DESIGN.md` and `docs/PROTOTYPE_NATIVE_DESIGN_PARITY.md`
repeat the stale numbers (card 18, section 24, buttons 52 in places, nav
radius 28). **Trust `App.tsx` primitives + `:root` over every comment/doc.**

## Verdict in one table

| Area | Status | Headline |
|---|---|---|
| Plus Jakarta Sans | ❌ Not actually used anywhere | Dependency installed in prototype, never imported; native has no font at all. Both render system font (SF/Roboto). Licence permits bundling (OFL-1.1), but Flutter needs TTFs, not the shipped woff2. Decision needed (§1). |
| Colours `#0A0F0B / #9BE816` | ⚠️ Native-only drift, reverted during audit | Prototype is `#050807 / #8FE000` everywhere. All other 13 colour tokens match exactly (§2). |
| Typography sizes/weights | ⚠️ Same family of sizes, different centre of gravity | Prototype is 16px-heavy; native is 14/12px-heavy. Weights align (800 dominant). Sheet title, input text and several button helpers differ (§3). |
| Spacing grid | ⚠️ Page margin matches; rhythm differs | Both 20px page padding / 560 max width. Prototype gaps centre on 8/12; native vertical gaps centre on 14/10. `FFDesign` spacing/radius tokens are defined but almost never referenced (§4). |
| Card radius/padding | ✅ Match | Radius 20, padding 14, flat surface, 1px border, no shadow — both sides. |
| Button height | ✅ 48 both, ⚠️ helper drift | Primary standard matches (48 / 15px / w800 / pill / px-20). `fsBtn` is 14px, phase2/user/trainer ghost+danger are w700 not w800 (§5). |
| Icon set/style | ✅ Lucide both, ⚠️ coverage + stroke | Same set and tab icons; 24 prototype icons have no native use; native font icons cannot vary stroke width (prototype uses stroke 2.5 active nav, 3 in 40 places) (§6). |
| Body image | ⚠️ Was wrong asset/crop; fix in flight | As found: native combined pale PNG, fingers/feet clipped. Prototype: two separate white-on-black 440×880 JPGs, `mix-blend-screen`. Exact JPGs were copied into native during the audit — verify (§7). |

---

## 1. Plus Jakarta Sans — availability, licence, bundling

| Token | Prototype (source) | Native (current) | Required change |
|---|---|---|---|
| Declared dependency | `@fontsource-variable/plus-jakarta-sans` in `package.json` (local tgz), installed v5.3.1 | None. No `google_fonts`, no `fonts:` in `pubspec.yaml`, no font files in `assets/` | Decide first (below), then change both sides or neither |
| Actually imported/used | **No.** No import in `main.tsx` or `theme.css`; no `font-family: "Plus Jakarta Sans"` anywhere in `client/src`. `theme.css` body stack is `-apple-system, BlinkMacSystemFont, system-ui, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif` | **No.** `ffTheme()` sets no `fontFamily` (deliberate comment: null = SF on iOS, Roboto on Android, matching the prototype stack) | Today the two sides match *because both use the system font*. Adopting Jakarta in native only would create the mismatch it is meant to fix |
| Weights available | Variable font, `font-weight: 200 800` (`index.css`), subsets latin / latin-ext / vietnamese / cyrillic-ext, normal + italic | Weights used in code: w800 ×486, w700 ×195, w600 ×90, w500 ×22, w400 ×54 — all inside 200–800; **no w900 remains**, so Jakarta's 800 ceiling is not a blocker | Bundle 400/500/600/700/800 (the five weights actually used) |
| Licence | OFL-1.1 (`node_modules/@fontsource-variable/plus-jakarta-sans/LICENSE`, package.json `"license": "OFL-1.1"`; © 2020 The Plus Jakarta Sans Project Authors) | — | OFL-1.1 permits bundling/embedding/redistribution with software, including commercial apps, provided the font is not sold by itself and the licence/copyright notice ships with it. Add the OFL text to the app's licences (e.g. `LicenseRegistry` / about page) and keep the reserved font name unmodified |
| File format for Flutter | Package ships only `.woff2` (latin normal 27 KB, latin-ext 22 KB) — **Flutter cannot load woff2** | — | Obtain static TTF instances (400–800) from the upstream project (tokotype/PlusJakartaSans, also on Google Fonts). Do not try to register the woff2 files in `pubspec.yaml`. Prefer static instances over the variable TTF: Flutter variable-font weight selection needs explicit `FontVariation('wght', …)` per style, while the codebase uses plain `FontWeight` everywhere |
| Glyph coverage risk | Fontsource unicode-ranges for latin/latin-ext do **not** include ₹ (U+20B9) or Devanagari | `₹` appears in native strings (14 grep hits in `lib/`) plus user/trainer names | Keep a system-font fallback (`fontFamilyFallback`) and visually test ₹ amounts and Hindi names; expect ₹ to fall back to SF/Roboto, which will look slightly different next to Jakarta digits |
| Tabular numbers | Prototype sets `font-variant-numeric: tabular-nums` on body | Native sets `FontFeature.tabularFigures()` in the theme body style | Verify Jakarta's `tnum` feature in the bundled TTFs; if absent, numbers will jitter in count-ups/timers |
| Metrics knock-on | — | Header/button labels are one-line, several with `FittedBox(scaleDown)` / ellipsis | Jakarta is wider than SF at the same size; re-check 20px header titles, 48px button labels and bottom-nav labels for truncation after any switch |

**Decision required from Mahesh (prototype-first rule):** either
(a) import Plus Jakarta Sans in the prototype (`main.tsx`/`theme.css`) *and*
bundle TTFs in native in the same pass, or (b) remove the unused Fontsource
dependency from the prototype and keep system font on both sides. Status quo
(installed but unused) is the worst option: it implies a brand font that no
user ever sees.

## 2. Colours — exact token table

Prototype values are the `:root` block in `theme.css`; native values are
`FFColors` in `lib/core/theme.dart`.

| Token | Prototype | Native at 09:18 | Native rechecked ~09:20 | Status / required change |
|---|---|---|---|---|
| `--bg` / `bg` | `#050807` | `#0A0F0B` ❌ | `#050807` ✅ | Keep prototype value unless Mahesh approves a palette change in the prototype first. Note: `#0A0F0B` is within 1 blue-unit of `--well #0A0F0C` — adopting it would erase the bg/well distinction |
| `--accent` / `accent` | `#8FE000` | `#9BE816` ❌ | `#8FE000` ✅ | Same as above. If ever adopted, sweep hard-coded uses too (below) |
| `--surface` / `surface` | `#0F1511` | `#0F1511` | `#0F1511` | ✅ |
| `--surface2` / `surface2` | `#141B16` | `#141B16` | `#141B16` | ✅ |
| `--well` / `well` | `#0A0F0C` | `#0A0F0C` | `#0A0F0C` | ✅ |
| sheet bg (`.ff-sheet`) / `sheet` | `#0D120F` | `#0D120F` | `#0D120F` | ✅ |
| `--text` / `text` | `#FFFFFF` | `#FFFFFF` | `#FFFFFF` | ✅ |
| `--dim` / `muted` | `#B4C3B7` | `#B4C3B7` | `#B4C3B7` | ✅ |
| `--border` / `border` | `#1E2A22` | `#1E2A22` | `#1E2A22` | ✅ |
| `--accent2` / `accent2` | `#A6F750` | `#A6F750` | `#A6F750` | ✅ |
| `--accent-soft` / `accentSoft` | `#14240A` | `#14240A` | `#14240A` | ✅ |
| `--accent-soft2` / `accentSoft2` | `#1D3A0A` | `#1D3A0A` | `#1D3A0A` | ✅ |
| `--on-accent` / `onAccent` | `#0A1400` | `#0A1400` | `#0A1400` | ✅ |
| `--danger` / `danger` | `#FCA5A5` | `#FCA5A5` | `#FCA5A5` | ✅ |
| `::placeholder` / `placeholder` | `#93A596` | `#93A596` | `#93A596` | ✅ |
| Bar track (hard-coded `#223028` in `Bar`/`GraphicBar`/`ProgressRing`) / `barTrack` | `#223028` | `#223028` | `#223028` | ✅ |
| Bottom-nav bg (`.ff-bottomnav`) | `rgba(10,15,12,0.95)` + blur 18 | `well` @ 0.92 (as found) → `0xFF0A0F0C` @ 0.95 (in-flight fix) | verify | Align alpha to 0.95 |
| Focus ring | `0 0 0 3px rgba(143,224,0,0.18)` + accent border | accent border only, no 3px ring (theme `focusedBorder`) | same | Minor: add ring equivalent or accept |

Contrast (computed): accent on bg — prototype pair 12.29:1, drifted pair
12.84:1; on-accent on accent — 11.53:1 vs 12.53:1; dim on bg — 10.95:1 vs
10.52:1; placeholder on well 7.42:1. Both palettes pass WCAG AAA for text;
contrast is **not** a reason to prefer `#0A0F0B/#9BE816` — it is purely a
brand/prototype-parity decision.

Hard-coded colour debt that any future palette change must sweep:
prototype `App.tsx` has 285 hard-coded hex literals (top: `#223028` ×34,
`#1D3A0A` ×31, `#14240A` ×25, `#8FE000` ×14 incl. muscle highlight `HL`,
checkbox `accent-[#8fe000]`, chart stroke, share-poster fill; `#050807` in
entry gradients `rgba(5,8,7,…)` and call screens; `main.tsx` error screen).
Native has 204 hard-coded `Color(0x…)` literals (top: `#FCA5A5` ×19,
`#450A0A` ×16, `#FBBF24` ×15, `#7F1D1D` ×14, `#101613` ×7 — an old surface
value that exists in neither token set). `FFColors` is otherwise well used
(muted ×582, accent ×345, border ×144 references).

## 3. Typography — sizes, weights, line-height, tracking

De-facto size scale (literal counts; prototype `text-[Npx]`, native
`fontSize:` + `_t(N, …)`):

| Size | Prototype | Native | Note |
|---|---:|---:|---|
| 8–10.5 | 15 | 42 (10px ×32) | Native uses more micro-labels |
| 11 | 88 | 76 | Eyebrow/pill size, aligned |
| 12 | 412 (+12.5 ×35) | 297 (+12.5 ×7) | Prototype's most-used size |
| 13 | 201 (+13.5 ×29) | 137 (+13.5 ×12) | |
| 14 | 226 | **310** | Native's most-used size |
| 15 | 155 | 130 | Button size |
| 16 | **292** | 80 | **Biggest drift: prototype body/emphasis is 16, native rarely uses it** |
| 17–20 | 73 | 92 | Header 20 both |
| 22–28 | 32 | 42 | |
| 30–38 | 12 | 12 | Entry/display sizes |

Distinct sizes: prototype 27, native 26 — both far from a 4-size standard;
if that rule is to be enforced it must be enforced in the prototype first,
then mirrored. Weights align well: prototype extrabold(800) ×642, semibold
(600) ×265, bold(700) ×248, medium(500) ×43; native w800 ×486, w700 ×195,
w600 ×90, w500 ×22, w400 ×54. Line-height: prototype body 1.45, `leading-snug`
1.375 ×163, `leading-relaxed` 1.625 ×106, `leading-tight` 1.25 ×65;
native helpers default to 1.3 (`final_sync._t`) or inherit. Tracking:
prototype `tracking-tight` (−0.025em) ×125, `tracking-[0.08em]` ×39;
native letterSpacing is ad-hoc (−0.3 ×10, −0.25 ×10, 0.88 ×15, …).

Primitive-by-primitive:

| Primitive | Prototype | Native | Required change |
|---|---|---|---|
| Page/header title (`TopHeader`) | 20px, extrabold, lh 1.15, tracking-tight (= −0.5px), one line | `PageHeader`: 20 (`FFDesign.headerTitleSize`), w800, lh 1.15, letterSpacing −0.3 | letterSpacing −0.3 → −0.5 |
| Section title (`SectionHead`) | 16px, **bold 700**, leading-tight; sub 12px semibold, mt-2 | `SectionTitle`: 16, w700, lh 1.3, ls −0.25; padding top 24 / bottom 12 built in | lh 1.3 → 1.25; spacing model differs (see §4) |
| Sheet title (`Sheet`) | **20px** extrabold (17px centred variant) | `showFFSheet`: **18px** w800 | 18 → 20 |
| Eyebrow (`.ff-eyebrow`) | 11px, w700, ls 0.12em (=1.32px), uppercase, dim | `Eyebrow`: 11, w700, ls 1.2, uppercase, muted (comment above it still says w800/.14em/accent2 — stale) | ls 1.2 → 1.32; fix stale comment |
| Button label | 15px extrabold | 15 w800 in theme/coach/trainer; **14 in `fsBtn`**; ghost/danger **w700** in phase2/user/trainer helpers | `fsBtn` 14 → 15; ghost/danger w700 → w800 |
| Input text (`inputCls`) | **16px semibold**, lh normal, placeholder medium | Theme hint 15; `FFField` text **15px** regular, hint 15 | 15 → 16, weight → w600 (also stops iOS zoom-equivalent sizing drift) |
| Field label (`Field`) | 13px extrabold, dim, sentence case | `FFField`: 11px w800, ls 0.88, **uppercase**, muted | Match prototype or consciously keep native style — currently different design language |
| Bottom-nav label | 11px bold, lh none | 11 w700, lh 1 (after in-flight fix; was 1.25) | ✅ after fix |
| `textTheme` (native only) | — (prototype has no named scale) | display 36/30, headline 26/24, title 20/17/15, body 16/14/12, label 16/12/11 | Mostly unused by screens (raw `TextStyle`s dominate); either adopt it or delete to stop a third scale existing |

## 4. Spacing grid

| Token | Prototype | Native | Status |
|---|---|---|---|
| Page horizontal padding | `px-5` = 20 | `FFPage` 20; `FFDesign.pagePadding` 20 | ✅ |
| Content max width | `max-w-[560px]` | `FFPage` maxWidth 560 | ✅ |
| Page top padding | `pt-3` (12) + safe-area | 12 | ✅ |
| Page bottom padding (nav clearance) | `pb-[124px]` signed-in / `pb-10` (40) otherwise | 148 always | ⚠️ Native over-pads by 24; align to 124 |
| Base grid | Tailwind 4px, half-steps 2px (`gap-1.5`=6, `p-3.5`=14) | Ad-hoc literals; 10 and 14 are the most-used vertical gaps | ⚠️ See rhythm below |
| Gap rhythm (counts) | `gap-2`=8 ×343, `gap-3`=12 ×155, `gap-1.5`=6 ×67, `space-y-2`=8 ×62, `space-y-3.5`=14 ×48, `space-y-3`=12 ×27, `space-y-5`=20 ×20 | `SizedBox(height:)` 14 ×182, 10 ×175, 12 ×123, 20 ×97, 8 ×72, 6 ×63, 16 ×58 | ⚠️ Native screens breathe ~2px more per gap than prototype; cumulative drift down a long screen. `FFDesign.sectionGap=20 / itemGap=12` describe neither side's reality |
| Token usage | CSS vars used heavily (`--dim` ×886, `--accent` ×524, `--border` ×389) | `FFDesign` references: buttonHeight ×21, headerActionSize ×11, buttonFontSize ×8, headerTitleSize ×6, fieldHeight ×5, cardPadding ×2; **pagePadding, sectionGap, itemGap, cardRadius, sheetRadius, fieldRadius, minTapTarget: 0 references** | ⚠️ Spacing/radius tokens are decorative. Either wire screens to them or delete them; today a token change changes almost nothing |
| Section spacing model | `TSection`: head `mb-2.5` (10), section separation from parent `space-y-*` | `SectionTitle` bakes top 24 / bottom 12 into every title | ⚠️ Different model; first section on a native screen gets 24 top padding the prototype doesn't have |

## 5. Cards, buttons, inputs, sheet, nav, header

| Component | Prototype | Native | Status / required change |
|---|---|---|---|
| Card (`Card` / `FFCard`) | radius 20, padding 14 (`p-3.5`), `--surface`, 1px `--border`, no shadow/gradient (`.ff-card`) | radius 20, padding 14 (`FFDesign.cardPadding`), surface, 1px border, flat; press scale 0.99/140ms (prototype: 0.99 via CSS, cards excluded from shrink — native scales tappable cards) | ✅ geometry. Radius distribution elsewhere: prototype `rounded-[20px]` ×155, `rounded-2xl` (16) ×136, `rounded-[16px]` ×39, `rounded-[14px]` ×17, `rounded-[18px]` ×12; native circular(16) ×79, (20) ×20, (22) ×19, (12) ×9, (14) ×6, (18) ×3 — **native radius 22 (×19) has no prototype counterpart**; map to 20 or 18 |
| Card padding overrides | `p-4` ×44, `p-3` ×26, `px-4` ×279 across app | `EdgeInsets.all(14)` ×32, `(18)` ×26, `(12)` ×15; `FFCard` padding overrides 14 ×17, 18 ×7, 12 ×5 | ⚠️ Native 18px card padding (lite-era) persists in places; prototype standard is 14 (16 for sheet/empty) |
| Primary button (`limeBtn`) | min-h **48**, px-5 (20), py-2 (8), 15px extrabold, gap-2 (8), pill, accent bg, on-accent text, one line | Theme filled + coach `_lime` + trainer `_limeStyle`: min 48, px-20, 15 w800, pill; icon 18 + gap 8 in coach | ✅ |
| Secondary (`ghostBtn`) | min-h 48, px-5, 15px **extrabold**, surface bg, 1px border | Theme outlined ✅ 15 w800; phase2/user/trainer ghost helpers **w700**; `fsBtn` secondary: surface2, **no border**, 14px | ⚠️ w700 → w800; `fsBtn` → 15px + surface + border |
| Danger (`dangerBtn`) | min-h 48, px-5, 15px extrabold, red-950/40 bg, red-300 text, red-900 border | Helpers: `#450A0A` @0.4, `#FCA5A5` text, `#7F1D1D` border, **w700** | ⚠️ weight only |
| Compact controls | min-h-44 ×51, h-11 (44) ×86, h-10 (40) ×78; global min tap 44 (`theme.css`) | `FFDesign.minTapTarget` 44 (unused); header actions 40; some 36px minimums (`user_app` ×2) | ⚠️ 36px targets below both standards |
| Input (`inputCls`) | min-h **52**, radius 16, px-[14px], py-3, 16px semibold, well bg, border; focus accent + 3px ring | Theme: minHeight 52 (`fieldHeight`), radius 16, px-14, hint 15. **`FFField` overrides to minHeight 56, text 15, py-16** | ⚠️ `FFField` 56/15 → 52/16 w600. (Native docs claiming "fields stay 56" are stale vs prototype 52.) |
| Segmented (`TSeg`) | container pill, well bg, p-1 (4), gap-1 (4); option min-h-44, px-2, py-2, **14px extrabold**, selected accent/on-accent | `TSeg`: surface bg (not well), padding 4, no gap; option py-10 (≈40 tall), 13px w800 | ⚠️ bg surface → well; 13 → 14; height → 44 |
| Sheet (`Sheet` / `showFFSheet`) | radius-t 28, `#0D120F`, padding 16 (`p-4`), grab handle 44×6 mb-3, title 20 w800, close **44×44** circle, X 18, header mb-4 (16), max-h 92dvh, backdrop black/70 | radius-t 28, sheet bg, padding 16/10/16/20, handle 44×6, title **18**, close **40×40**, X 18, gaps 16 + 20, max-h 92%, barrier black 0.7 | ⚠️ title 18 → 20; close 40 → 44; top padding 10 → 16 (handle spacing), header-to-content 20 → 16 |
| Header (`TopHeader`/`HeaderIconButton`) | min-h-10 (40), gap-3 (12), icon buttons 40×40 surface circle + border, icon 18, badge 18px accent, title 20 w800 | `PageHeader`/`TopActions`: height 40, gap 12, buttons 40, icon 18, badge 18 accent | ✅ (title tracking per §3) |
| Bottom nav | wrapper px-5, mb-3 (12), max-w-[520px]; bar radius **20**, px/py-1.5 (6), well @0.95 blur 18, border; tab min-h-56, radius 20, icon 23 (stroke 2.5 active / 2 inactive), label 11 bold, gap-1 (4) | As found: radius **28/22**, padding 16/14, maxWidth 560, alpha 0.92, label lh 1.25. In-flight fix: radius 20/20, padding 20/12, maxWidth 520, alpha 0.95, minHeight 56, label lh 1 | ✅ after in-flight fix — verify; remaining diff is active-icon stroke (§6) |
| Progress bar (`Bar` / `FFBar`) | h-2.5 (10), track `#223028`, accent→accent2 gradient, 700ms ease | height 10, barTrack, same gradient, 700ms | ✅ |
| Pill (`StatusPill`) | px-2.5 (10), py-1 (4), 11px extrabold, dot 6, no border | padding h12/v5, 11 w800, dot 6, **1px border @0.4 alpha** | ⚠️ padding 12/5 → 10/4; drop border |

## 6. Icons — set, style, sizes

| Aspect | Prototype | Native | Status |
|---|---|---|---|
| Set | Lucide (`lucide-react` 0.469.0, ISC), 101 icons imported in `App.tsx` | Lucide (`lucide_icons_flutter` 4.0.5), 88 distinct `LucideIcons.*` used, 531 references, **zero Material `Icons.*`** | ✅ same visual language: 24-unit grid, round caps/joins, outline only, no emojis |
| Tab icons | User: Home/Users/Dumbbell/Apple/HeartPulse; Trainer: Home/CalendarCheck/Users/ClipboardList/User | Identical mapping in `user_app.dart` / `trainer_app.dart` | ✅ exact |
| Default stroke | Lucide default strokeWidth 2; explicit overrides: 3 ×40, 2.6 ×5, 3.5 ×3, 3.2 ×3, 2.8 ×3, 2.2 ×2; bottom-nav active 2.5 | Font glyphs have one fixed stroke; no stroke parameter (except hand-painted `_Lucide` in `auth_flow.dart` for 6 glyphs) | ⚠️ Active nav icon and check/badge icons will look thinner in native. Accept, or hand-paint the few stroke-3 glyphs (check in dots/pills) as auth does |
| Sizes (counts) | 15 ×125, 16 ×106, 14 ×71, 17 ×68, 18 ×63, 19 ×34, 20 ×32, 13 ×29, 22 ×25, 23 ×1 (nav) | 16 ×62, 18 ×55, 15 ×55, 17 ×30, 14 ×24, 20 ×15, 19 ×14, 13 ×11, 23 ×2 (nav) | ✅ same distribution centre (15–18); theme `iconTheme` size 22 is not the de-facto size |
| Prototype icons with no native use (24) | BarChart3, Bean, Bug, Candy, CheckCircle2 (×20 refs), ChefHat, Crop, Download, FileText (×12), FlaskConical, Gauge, GraduationCap, IndianRupee, Info, Languages (×11), List, Magnet, Moon, MoreHorizontal, Navigation, RotateCw, Scale, Stethoscope, Trophy | Substitutes in use: circleCheck, utensils, upload, image, trash, alarmClock, hourglass, zoomIn, chevronUp, circle, circlePlay | ⚠️ Check each surface: some are legitimately absent in native flows, but CheckCircle2/FileText/Languages/IndianRupee are frequent in prototype and their substitutes read differently. Verify `lucide_icons_flutter` 4.0.5 actually contains the missing glyphs before substituting |
| Custom glyphs | `RotationGlyph` hand-drawn SVG (push/pull/leg), stroke 2.6, in 44px lime tile radius 13 | — (check rotation cards) | ⚠️ Verify native rotation tile matches; it is not a Lucide icon on either side |

## 7. Body (muscle) image — asset quality and cropping

| Aspect | Prototype | Native as found (09:18) | Native in-flight fix (~09:20) |
|---|---|---|---|
| Assets | Two files: `muscle-front.jpg` + `muscle-back.jpg`, each **440×880** (1:2), 43.7 KB / 38.4 KB, white figure on black | One file: `assets/brand/muscle-body.png`, **917×829** RGBA, 91 KB, pale grey-green (mean opaque RGB 233,238,234) front+back combined | Exact prototype JPGs copied to `assets/brand/muscle-front.jpg` / `muscle-back.jpg` — ✅ verify hashes match prototype (front sha256 `52e27ccb…`, back `c0c4bfd9…`) and remove/retire the PNG |
| Rendering | Each figure `aspect-[1/2]`, `object-contain`, **`mix-blend-screen`** (black background disappears on dark card), pair gap-1 (4) | `BoxFit.contain`, no blend (transparent PNG), width = height × 1.106 | `BoxFit.contain` + `BlendMode.screen`, each width = height/2, gap 4 — ✅ matches prototype geometry |
| Cropping | Figures intact with small margins; fingertips/feet inside frame | **Clipped**: alpha bbox touches all four edges (0,0,917,829); outer fingertips and feet are cut off in the source PNG itself | ✅ resolved by using prototype files |
| Display heights | Pair h-54 (rotation/history cards), h-72, h-76 default, h-88 (Today's workout) | 56 / 72 / 76 / 88, plus 168 in exercise preview | ⚠️ 56 → 54 where prototype card is 54; 168 preview has no prototype counterpart (acceptable if deliberate) |
| Resolution headroom | 440px wide shown at 27–44 CSS px → 10–16× oversampling; crisp at any DPR | 917px shown ≤186 CSS px wide → ≥4.9×; also crisp | ✅ Quality was never the problem — **asset choice, clipping and blend were**. At 168 height, figure is 84 CSS px wide from a 440px source (5.2×), still crisp on 3× displays |
| Highlight overlay | Lime ellipses, viewBox 100×200 spots per muscle, fill `#8FE000`, **opacity 0.88**, `preserveAspectRatio="none"` | Custom painter, fractional regions, accent @ **0.82**, different coordinates | Painter rewritten to prototype spots @ 0.88 — ✅ verify front/back spot tables match `MuscleFigure` exactly |
| Other brand assets | `logo.jpg` 512×512, `gym.jpg` 1080×520 | Byte-identical copies (same sha256 prefixes `8b7ba7fa…`, `10f9e89b…`) | ✅ |

## 8. Required changes, prioritised

**P0 — decisions / parity blockers**
1. **Font decision** (§1): adopt Plus Jakarta Sans in prototype + native
   together (TTF bundle + OFL notice + ₹ fallback test), or remove the unused
   Fontsource dependency. Do not ship native-only Jakarta.
2. **Colour lock** (§2): confirm `#050807 / #8FE000` (prototype) as final and
   keep the reverted native values; if `#0A0F0B / #9BE816` are ever wanted,
   change the prototype `:root` + hard-coded literals first, then mirror.
3. **Verify in-flight fixes landed**: bottom-nav radius 20/20 + alpha 0.95 +
   maxWidth 520; muscle JPGs + `BlendMode.screen` + 0.88 highlights; delete
   `muscle-body.png` if unreferenced.

**P1 — visible token drift**
4. Sheet title 18 → 20, close button 40 → 44, sheet padding to 16 all round.
5. `FFField` 56px/15px → 52px/16px w600; field label to prototype style
   (13px extrabold sentence case) or document the deviation.
6. Button helpers: `fsBtn` 14 → 15px + ghost border/surface; ghost/danger
   w700 → w800 in phase2/user/trainer helpers.
7. `TSeg`: bg surface → well, label 13 → 14, option height → 44.
8. Native radius-22 surfaces (×19) → 20/18 per prototype; 18px card padding
   remnants → 14; `FFPage` bottom padding 148 → 124.
9. Header title letterSpacing −0.3 → −0.5; eyebrow ls 1.2 → 1.32.
10. Icon coverage pass for the 24 missing prototype icons (§6), especially
    CheckCircle2, FileText, Languages, IndianRupee, Crop, Scale, Trophy.

**P2 — hygiene so tokens stay true**
11. Wire `FFDesign` spacing/radius tokens into screens or delete the unused
    ones; today changing them changes nothing.
12. Fix stale comments/docs: `theme.css` header (18/24/52/25), native
    `LITE_DESIGN.md`, `PROTOTYPE_NATIVE_DESIGN_PARITY.md` (52px buttons, nav
    28, fields 56), `Eyebrow`/`FFBottomNav`/`showFFSheet` comments.
13. Reduce hard-coded colours (prototype 285, native 204 literals); native
    `#101613` ×7 is in neither token set.
14. Decide whether the 4-font-size rule applies; both codebases currently use
    ~26 sizes. Enforce in prototype first if yes.
15. Stroke-width exceptions (nav active 2.5, checks 3/3.5): accept the
    thinner native glyphs explicitly or hand-paint those few icons.

*Method note: counts are static literal frequencies, useful for spotting
drift centres; every primitive value above was read directly from source.
Rendered-pixel verification (simulator vs prototype screenshots) is still
required before any TestFlight upload, per the standing workflow.*
