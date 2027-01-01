# Simple / lite design (2026-12-30 night)
Mahesh: entire app content-heavy, tight; make simple/lite, premium, user-friendly, aligned grid/margins/baselines/buttons, organised grouping/navigation, no clutter.

## Applied native (functionality unchanged)
- Flat quiet cards: FFCard plain surface, no gradient/shadow, soft border #1E2A22, radius 20, padding 18. Background flat, no lime glows. Primary button no shadow.
- Grid: page margin 20, card padding 18, section gap 24, item gap 14 (FFDesign tokens). Common gaps opened one step (8→10, 12→14, 16→20 etc.), common paddings 16→18 / 12→14, odd horizontal 14→16.
- Hierarchy: page title 25 w800, section title 16 w700, eyebrow muted w700 (not lime), heaviest w900→w800 everywhere, body line-height roomier.
- Clutter: pills borderless, coach/trainer cover images shorter (176→132/148, 190→160), existing progressive disclosure kept (expandable categories/meals/micronutrients).
- Micro-interactions: FFCard press scale 0.99 (140ms), bottom-nav AnimatedContainer 220ms + existing icon scale, page entrance rise kept.
- Buttons compact standard (2026-12-31): 48px / 15px, full-width standalone, equal pairs.
- Design-lock test updated: radius 20, page 20, card 18, section 24, border token.

## Guardrails
Use FFDesign tokens; no gradients/shadows/glows on cards; one primary action per card/section; secondary detail behind expand/tap; keep 20px page margin on every screen.

## Verification
Mac iPhone 17 simulator via tools/ff-lite.sh; screenshots phase2-shots/lite/. Results appended after rerun.

## Verification result 2026-12-30 23:51 IST
- Analyze 0 errors (102 pre-existing warnings/infos), tests 49/49, simulator build/install OK, 6 screenshots.
- Fixed during verification: availability cover height, offline slot banner shortened, Home Resume/View workout equal-flex buttons (was clipping "Resume workou").
