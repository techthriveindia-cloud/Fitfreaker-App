# FitFreaker design system — one system, Client + Trainer (2027-01-01)

Mahesh: "Maintain consistency entire app." Source: prototype
`fitfreaker-new-app` tokens + his 4-font-size rule.

## Tokens (`lib/core/theme.dart`, the only source)
- Colours: bg `#050807`, surface `#0F1511`, surface2 `#141B16`,
  well `#0A0F0C`, sheet `#0D120F`, border `#1E2A22`, muted `#B4C3B7`,
  accent `#8FE000`, accent2 `#A6F750`, accentSoft `#14240A`,
  accentSoft2 `#1D3A0A`, onAccent `#0A1400`, danger/warning families.
- Typography: exactly 4 sizes — Title 28 / Section 20 / Body 16 /
  Caption 12 (`FFDesign.textTitle/textSection/textBody/textCaption`).
  Only graphical hero numbers (health gauge %, calorie ring) exceed 28.
  System font both sides (prototype never imports Plus Jakarta Sans).
- Spacing 4pt grid: 4/8/12/16/20/24 (`spaceXs..spaceXxl`);
  page padding 20 (16 below 360px), card padding 14, section gap 20.
- Radii: pill 999 (buttons/chips), card 20, sheet 28, field 16,
  inner tile 12, small 6.
- Controls: button 48 tall / Body 16 extrabold / one line;
  field 52 tall / radius 16 / text vertically centred, left aligned
  (numeric/OTP centred); header title Section 20, action 40;
  bottom nav shared `FFBottomNav`, tap reloads tab root.
- Icons: Lucide, sizes 16/20/24 tokens for new code; dense inline
  glyphs keep prototype sizes. No emojis. Human body image wherever
  required. Less content, more graphical; required data preserved.
- Responsive: full-screen bg, content max-width 560 (720 large),
  no horizontal scroll, 44px minimum tap targets.

## Enforcement
- No hard-coded `fontSize:` numbers, `BorderRadius.circular(<number>)`
  or off-grid `SizedBox` gaps in `lib/app` after this pass (hero
  numbers excepted). Use tokens.
- `test/design_parity_test.dart` locks the tokens.

## Known conflict / gaps
- Prototype itself uses ~25 font sizes; the 4-size rule is Mahesh's
  later instruction and wins in native. Dense rows therefore render
  Body 16 / Caption 12 where prototype used 13–15 — screenshot review
  on device is required before claiming parity; overflow risk is
  highest in chips, stat rows and trainer monitor cards.
- Not verified: flutter analyze/test + simulator screenshots (no
  Flutter on VM, Mac offline 2027-01-01). Build-13 script runs
  analyze+test on the Mac and aborts on failure.
