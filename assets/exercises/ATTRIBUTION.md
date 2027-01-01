# Exercise catalogue attribution

`catalogue.json` bundles 625 exercises for offline use:

- 549 exercises from **open-exercises-3d v1.2.0**
  (https://github.com/yupipi93/open-exercises-3d), licensed under
  **CC BY-SA 4.0**, sourced from wger and Everkinetic. Exercise names,
  muscles, equipment and English steps are adapted from that dataset
  (slimmed to the fields the app uses; muscle/equipment labels renamed
  for display).
- 76 additional FitFreaker exercises (`source: "fitfreaker"`, ids
  `ff-001`…`ff-076`) written for FitFreaker. Each maps to the closest
  open-exercises-3d animation (`animationId`, `animationMatch:
  "closest"`).

Animation artwork (open-exercises-3d): gym-week, adapted from Z-Anatomy
(Gauthier Kervyn) and BodyParts3D, © The Database Center for Life
Science, CC BY-SA 4.0. The in-app credit line is:

> Exercises and animations: open-exercises-3d (CC BY-SA 4.0), from wger
> and Everkinetic.

Animation files are referenced by the bundled mapping as
`assets/exercises/media/<animationId>/animation.webp` (or `still.webp`
for holds) and are bundled in this repo: 549 `.webp` binaries
(514 looping animations + 35 stills, ~40 MB) synced from
open-exercises-3d v1.2.0 via jsDelivr
(`https://cdn.jsdelivr.net/gh/yupipi93/open-exercises-3d@1.2.0/images/<animationId>/`),
each `media/<animationId>/` folder listed in `pubspec.yaml`. Upstream
holds/stretches have a still instead of an animation, so those catalogue
entries point at `still.webp`; for `wger-152` and `wger-1951` (animated
upstream, referenced as a still by a FitFreaker hold) the bundled
`still.webp` is the upstream `card.webp` pose. Two upstream entries
(`wger-279`, `wger-1582`) have no upstream animation at all
(`hasAnimation: false`) and show the muscle figure fallback.

Because the upstream data is CC BY-SA 4.0, adaptations of it (including
this slimmed catalogue) must stay under CC BY-SA 4.0 with attribution.
