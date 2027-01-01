# Free exercise GIF / animation libraries for commercial FitFreaker

Researched 2026-12-31. No download/purchase made. Counts/terms as published by each project/publisher pages checked Dec 2026; re-verify licence text in the repo at import time and keep a copy + attribution record per asset. This is not legal advice.

## Short answer

Yes, free libraries exist that can legally ship in a commercial app — but **there is no large, free, true-GIF anatomy library** like openGym's 5,632. The free options are: (a) stills/frames we animate ourselves under a licence that allows it, (b) a smaller CC0 video set, or (c) partial Creative Commons media with attribution. Every popular "free GIF" repo with 1,300+ anatomy GIFs is re-hosting Gym visual artwork whose licence does not come with the repo.

## Legally usable free options

| Library | Count | GIF / animation | Licence | Commercial use | Attribution |
|---|---|---|---|---|---|
| **RepDB free tier** | 708 exercises; 1,231 stills (523 moving exercises have start+peak, 185 holds/stretches one pose) | No GIF supplied, but publisher explicitly shows making a 512×512 crossfade GIF from start/peak and says use GIFs in app same way as images | RepDB Free Tier License v1.0 (custom, not open data) | **Yes, inside apps incl. paid** | **Required:** visible "Exercise data by RepDB (repdb.co)" link on credits/about screen. No redistribution as dataset/API; no generative-AI derivation/training from images; paid premium samples evaluation only |
| **workout-guide (bryllim)** | 302 exercises × 3 frames = 906 transparent 512×512 SVG (PNG also in repo) | No GIF file; 3 ordered frames loop 1→2→3 as animation (Flutter port `workout_flutter_guide` ships `ExerciseAnimation` loop widget, offline) | Code MIT; **artwork CC BY-SA 4.0** (builds on Everkinetic) | **Yes** | **Required:** credit Bryl Lim + Everkinetic, link licence, mark changes. Adapted artwork must stay CC BY-SA 4.0 (share-alike applies to the artwork, not FitFreaker code) |
| **workout-free-videos (namnq)** | 143 exercises, 28 muscle groups | **Real looping motion:** 720p MP4 3–13s, convert to GIF/WebP ourselves; JSON/CSV data, 8 languages | **CC0-1.0** | **Yes, incl. paid apps** | None required. Caveat: AI-generated, creator hand-reviewed; male model only; form accuracy must be QA'd exercise by exercise before shipping as instruction |
| **wger** | 979 exercises, ~395 images, ~176 videos (partial coverage) | **No GIFs** — image validator rejects animated images; stills + some videos only | Code AGPL-3.0 (don't copy/host modified code without obligations); **media/data per entry:** CC BY-SA 4.0 / 3.0 / CC0, author+licence fields in API | **Yes, per entry** | Required for CC BY-SA entries (credit author, link licence, mark changes; adaptations share-alike). Build credits screen from API fields. Mixed art styles |
| **Everkinetic data** | 289 exercises | PNG/SVG drawings (start/end style), animate by crossfade ourselves | **CC BY-SA 4.0** | **Yes** | Required + share-alike on adapted artwork. Older, smaller set; workout-guide above is the expanded successor |
| **Wikimedia Commons** | Category:Fitness animations = 58 files; bodyweight/bodybuilding subcategories similar small sets | **Real GIFs** (push-ups, squats, pull-up, burpees etc.), mostly small/low-res, inconsistent style | Per file: CC BY / CC BY-SA / public domain; Commons does not accept NonCommercial | Yes if file licence allows (check each file page) | Per file — usually required. Only useful for a handful of hero/bodyweight moves, not a library |
| **Pexels / Pixabay stock video** | Large general stock; exercise clips exist but no exercise taxonomy/coverage guarantee | Real video clips; trim/loop/convert to GIF ourselves | Pexels License / Pixabay Content License | **Yes** | Not required. Limits: don't sell/redistribute clip unaltered, don't imply endorsement, Pixabay bars commercial use of clips with recognisable brands/logos. Real people, inconsistent style — good for marketing/hero, not per-exercise instruction |

## Free metadata (no usable free media)

| Dataset | Count | Licence | Note |
|---|---|---|---|
| free-exercise-db (yuhonas) | 876 exercises, rich JSON (force/level/mechanic/muscles/instructions) | Data: Unlicense (public domain) | **Images NOT cleared:** maintainer says origin unknown, "do not assume public domain"; upstream wrkout says scraped, advises against commercial use. Use JSON only, pair with RepDB/workout-guide media |
| MoveKit open dataset | 811 exercises JSON/CSV, aliases/muscles/equipment/patterns | Metadata CC BY 4.0 (attribution) | Watermarked MP4 previews are evaluation/dev only, excluded from CC BY; clean clips are paid. Metadata only for free |
| ExerciseGIF data API | ~250 exercises data free, no key | Data free; media paid | Useful to match exercise lists before buying; no free GIFs |

## Not legally usable free (avoid for launch)

- **ExerciseDB free V1 API (AscendAPI):** 1,500 exercises, 180px GIFs, no key — but docs state **no licence for the GIFs**; code repo AGPL is not a media licence; a DMCA notice (Nov 2025) from the exercisedb.io dataset owner is on record. Do not ship commercially without written licence.
- **hasaneyldrm/exercises-dataset:** 1,324 GIFs, MIT for data/text only; GIFs are Gym visual's, repo grants no media licence.
- **openGym:** AGPL code; exercise media Gym visual licensed for openGym only (already audited).
- **free-exercise-db / wrkout images:** scraped, provenance disclaimed (above). Derived GIFs from them inherit the defect.
- **Random GitHub GIF mirrors** (e.g. ExerciseGymGifsDB, exercises-gifs backups): no licence file / author does not own content.
- **"MIT" video repos with no media provenance** (e.g. free-exercise-db-with-videos, 317 exercises/593 videos): licence claim covers repo, but where the demo videos came from is not documented — verify provenance in writing before any commercial use.

## Recommendation for FitFreaker (free path)

1. **Launch set: RepDB free tier.** 523 moving exercises → generate our own 512×512 crossfade GIFs (publisher-sanctioned method) for library thumbnails + workout preview; holds/stretches show still. One visible RepDB credit line in About/Credits. Consistent single character/style, metadata included (muscles/equipment/MET/instructions EN/DE/ES). Crossfade is not true motion — same technique as the 180px GIFs in popular repos, at higher resolution.
2. **Real-motion core (optional): namnq CC0 143 MP4s** for the most-used gym exercises, converted to looping GIF/WebP, after form QA. No attribution, no cost. Style differs from RepDB illustrations — pick one visual system per surface to stay consistent.
3. **Alternative illustration system: workout-guide 302×3 SVG frames** if transparent-on-dark look is preferred over RepDB flat style; Flutter package exists with loop widget + attribution helper. Cost is CC BY-SA obligations on the artwork.
4. **Metadata:** RepDB JSON already covers launch; free-exercise-db JSON (Unlicense) or MoveKit metadata (CC BY) can enrich fields. Keep per-asset licence/attribution records in the repo.
5. **Upgrade path stays open:** if crossfade quality is not enough, paid RepDB Standard ($499, 551 true animations, same character as free stills) or ExerciseDB.io Pro ($599) from `LICENSED_EXERCISE_GIF_LIBRARY.md` — free set lets us launch first and decide with real usage.

## Before shipping any free set

1. Save exact licence text + version/date downloaded; record source URL per asset batch.
2. Credits screen: RepDB link (required), CC BY-SA credits if workout-guide/wger/Everkinetic used, licence links + change notes.
3. Do not redistribute the RepDB set as a dataset/API; do not use its images for AI generation/training.
4. QA form accuracy (especially CC0 AI videos) — wrong form in a coaching app is a product/safety issue, not just legal.
5. Check style on FitFreaker dark theme; RepDB flat stills have solid background, workout-guide SVGs are transparent.

## Sources

- RepDB free tier: https://github.com/repdb/exercise-dataset , https://huggingface.co/blog/RepDB/free-exercise-dataset-with-images
- workout-guide: https://github.com/bryllim/workout-guide , https://pub.dev/documentation/workout_flutter_guide/0.1.0/
- workout-free-videos: https://github.com/namnq/workout-free-videos
- wger / Everkinetic / free-exercise-db licence summary: https://setskit.com/guides/free-exercise-datasets-licences
- free-exercise-db: https://github.com/yuhonas/free-exercise-db
- MoveKit open dataset: https://movekit.com/open-exercise-dataset
- Wikimedia Commons: https://commons.wikimedia.org/wiki/Category:Fitness_animations
- ExerciseDB free GIF licence gap: https://exercisegif.com/exercisegif-vs-exercisedb , https://setskit.com/guides/exercise-gifs-for-apps
