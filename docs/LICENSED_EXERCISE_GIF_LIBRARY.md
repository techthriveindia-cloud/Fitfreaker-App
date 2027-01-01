# Licensed exercise GIF / animation library for FitFreaker

Researched 2026-12-31. No purchase made. Prices USD, before tax/FX, as listed on vendor/comparison pages checked Dec 2026. Verify price and licence text again at checkout — several vendors changed catalogues/prices during Dec 2026, and comparison pages are written by competitors.

## Requirement assumed

- Commercial FitFreaker app (User + Trainer apps, iOS/Android, paid packages).
- Animated demo for every exercise in the workout flow (prototype currently 95 exercises; audit recommendation 300–500 quality exercises first).
- Prefer: real GIF (or looping MP4/WebP that plays like a GIF), self-host on own CDN / bundle for offline gym use, no recurring per-view fees, no attribution in UI, clear written commercial licence, metadata (muscle/equipment/instructions) included.
- Do NOT use openGym / GitHub-mirror GIFs: code licence does not license the Gym visual artwork inside.

## Comparison

| Vendor | Count | Format / quality | Price | API | Self-host / bundle in app | Licence / attribution | Redistribution |
|---|---|---|---|---|---|---|---|
| **ExerciseDB.io** (dataset, not AscendAPI) | 1,394 exercises, GIF for each | GIF 180+360px Starter; +720+1080px Pro. Generally male figure only; paced/step-by-step, less smooth | **Starter $199 once; Pro $599 once**. No future updates included | No API — downloadable JSON+GIF files | Yes: own server/CDN/database or bundle in app, perpetual | Commercial use in own app/platform, mobile/web/desktop, perpetual, one-time. Attribution not stated on FAQ/pricing. Ownership stays with vendor | No resell/redistribute/sublicense raw dataset or GIFs as standalone library/API |
| **FitExerciseDB marketplace** | 1,324 GIFs (V2: 1,365 movements, one athlete/appearance per purchase) | GIF 1080+360px (V2: 1080+480px), clean, previews watermarked | Single $0.99; Starter 500 = $199; **Complete 1,324 = $329 once**; V2 $1.20 each / $476 whole style | Separate API $9/$29/$99/mo (clean GIFs only on $99 Scale; cache ≤24h; no offline on API plans). Marketplace ZIP has **no metadata export / no API** | Marketplace: yes, host yourself | Perpetual, no attribution, **one project only** (one app/website incl. updates/languages). Second product = second licence | No raw download for users, resell, sublicense, asset-library/template reuse |
| **Gym visual (GymVisual)** | ~6,633 animated GIF products; ~10,045 videos; male/female/grey/colour variants sold separately | GIF (180/360/720/1080px per comparisons), also MOV video + stills | GIF $3.60 each 1–9, **$0.90 each from 10 in cart** → 100 ≈ $90, 300 ≈ $270, 500 ≈ $450. Video $10, $6 from 5 | No API, no exercise metadata bundle | Yes, files yours to use in apps | Non-Exclusive Commercial Royalty-Free, perpetual, worldwide, pay once, apps included. Licence belongs to account owner, non-transferable, one-person/employee for company projects. Attribution not stated. No AI training / AI-generated content from media | No resell/redistribute, no stock sites, no products for resale containing raw media |
| **ExerciseGIF** | ~250–265 curated exercises (most searched first) | GIF 480+720px, animated WebP, MP4, poster JPG; anatomy figure, worked muscles coloured | API **$29/mo** no request counting; packs from $29 once; **250-exercise library $249 once** | Yes REST; exercise data free no key, media paid; stable URLs | Yes: one-time packs forever; API while subscribed. Download/serve own storage/ship in app | Commercial in own apps/sites/programs/content, no attribution, licence certificate with packs | Raw redistribution not permitted (standard; confirm exact text) |
| **WorkoutX** | 1,900+ exercises, 2,700–2,900 clips, male+female | **MP4 not GIF**: 720p 30fps (600×720), 1080p Enterprise only; free watermarked 360p | Free 500 requests total; Starter $19/mo, Growth $39/mo, Scale $79/mo (yearly $190/$390/$790); media-view caps 25k/150k/600k per month | Yes REST + MCP, 7 languages | **No. Streaming only**, expiring signed links 24–25h; downloading/storing/re-hosting banned on every plan; no offline beyond player cache | Commercial display inside own app on paid plans; attribution not stated. Media stops after cancel | No downloading/re-hosting at all |
| **ExerciseDB / AscendAPI** (different product, same name) | V1 1,500 free; V2 11,000+ claimed | V1 GIF 180px free, multi-res paid; V2 WebP stills + MP4 video | Free V1 keyless 1,000 req/hr; paid via RapidAPI monthly (V2 ~$100/mo reported). One-time GIF packs $300–$600 reported earlier Dec, but shop showed no products 30 Dec 2026 | Yes RapidAPI | API: caching only if plan allows; media URLs rotate weekly Mon 00:00 UTC | Commercial/media terms not clearly stated in docs — risk | Do not rely on free V1 GIFs commercially without written licence |
| **MoveKit** | 697 exercises in most sources; vendor comparison page says 850 (verify) | Loopable HD H.264 MP4 + PNG poster/stills, JSON/CSV. No GIF. Single faceless grey figure, light background, no female | $4.99/clip; packs $199 (175) / $269 (384) / $329 (474) / **$399 Complete**, once; 12 months new releases | Included with purchase | Yes download/self-host; in-app if users cannot extract raw files | Permanent commercial, no attribution, no AI training. Separately branded/white-label app = own licence | No raw resale/redistribution as stock pack |
| **Exercise Animatic** | 2,600+ videos, 5,000+ stills, male+female | 3D MP4 up to 4K/60fps, vertical, green-screen. No GIF, heavy files need transcoding | $1/clip; Ultimate Bundle $599 list (~$300 sale Dec 2026) | No API, manual delivery, no documented JSON | Download/self-host per B2B licence (confirm offline wording) | Lifetime Non-Exclusive B2B, apps/subscription platforms/courses, no sublicensing/AI training. Attribution not stated | No sharing raw files outside team/resale/competing library |
| **RepDB** | ~708–747 exercises, ~551–668 animated (sources differ) | Transparent 960px animated WebP + 512px MP4/GIF, 2D illustration; holds static | Stills $299 / Standard $499 once; female add-on extra | No REST API (dataset/SQLite) | Yes one-time files | Own products; white-label/client needs Enterprise; attribution requested not required | No raw redistribution |

## Analysis for FitFreaker

1. **GIF specifically:** ExerciseDB.io, FitExerciseDB, GymVisual and ExerciseGIF sell real GIF files. WorkoutX/MoveKit/Animatic are MP4 — actually better quality/size on mobile, but not GIF and (WorkoutX) streaming-only.
2. **Offline gym use + no recurring cost** rules out WorkoutX and AscendAPI API as primary source: expiring links, view caps, media dies on cancel, no bundling.
3. **Metadata matters as much as media.** FitFreaker flow needs muscle/equipment/instructions/swap/progression. ExerciseDB.io Pro includes taxonomy + similar/substitution/progression/regression links — directly supports swap-exercise and progression already prototyped. GymVisual and FitExerciseDB marketplace are media-only; we would hand-build/maintain all metadata and mapping.
4. **User + Trainer = two apps.** FitExerciseDB "one project" and MoveKit "per branded app" wording must be clarified in writing: does one FitFreaker product with User/Trainer/Admin surfaces count as one project? ExerciseDB.io says mobile/web/desktop under purchased licence — still confirm User+Trainer+portals in writing before paying.
5. **Visual fit:** most GIF libraries are light/white-background figures; FitFreaker is dark/lime. Check free samples on dark cards first. ExerciseGIF's coloured-muscle anatomy figure may read best on dark; GymVisual colour variants also. Do not recolour/edit beyond licence (GymVisual bans AI generation from media).
6. **Female representation:** ExerciseDB.io generally male only. GymVisual/WorkoutX/Animatic offer female variants (GymVisual sells separately, doubling cost if both). Decide before purchase; Women's Health category exists in FitFreaker.
7. **App size:** bundling 1,394 HD GIFs in the app binary is not sensible. Self-host on CDN (Supabase storage/CDN), ship 360px in lists, 720px in detail, cache on device. Licence must allow CDN + device cache — ExerciseDB.io/GymVisual/ExerciseGIF packs do; confirm cache wording.

## Recommendation

**Best overall: ExerciseDB.io Pro — $599 one-time.**
1,394 exercises with GIF each at 180/360/720/1080px, full metadata + taxonomy + substitution/progression relationships, perpetual commercial licence, self-host/bundle allowed, no subscription, no per-view fees. It covers the 300–500 launch set and future expansion in one purchase, and the relationship data powers swap/progression.

**Budget start: ExerciseDB.io Starter — $199 one-time** if 360px GIFs look acceptable on device (list + detail). Same 1,394 exercises/metadata, perpetual, self-host. Risk: detail-screen GIF may look soft on large phones; no upgrade path stated — ask if Starter→Pro upgrade credit exists before buying Starter.

**Curated-quality alternative: GymVisual, buy only the launch list.**
At $0.90/GIF from 10: 300 exercises ≈ $270, 500 ≈ $450, choose exact exercises and male/female/colour variants. Best if visual quality/variants matter more than metadata — but manual selection/download, no API/metadata, mapping work is ours.

**Small premium set: ExerciseGIF 250 library $249 once** (or $29/mo API to evaluate) if its coloured-muscle style fits the dark theme and 250 exercises cover launch. Verify the 250 list against FitFreaker's exercise list first using its free data API.

**Not recommended as primary:** WorkoutX (streaming-only, recurring, view caps, no offline/bundle), AscendAPI free V1 (commercial media rights unclear), any GitHub/openGym mirror (artwork not licensed).

## Before any purchase (get in writing)

1. One licence covers FitFreaker User app + Trainer app + Admin/Support portals + website/social, iOS+Android, paid users, India + worldwide stores.
2. CDN self-hosting, in-app bundling, and on-device caching/offline playback allowed; users cannot extract raw files (protect download endpoints).
3. Attribution: none required in app UI (or exact credit line/place if required).
4. Editing: resize/compress/convert GIF→WebP/MP4, crop, dark-background compositing allowed or not.
5. Updates/upgrade path, refund/sample quality check, invoice in company name (Techthrive Solutions Private Limited) for accounting/GST.
6. Sample pack test: 20 core exercises on dark theme, 360 vs 720px, file sizes, loop smoothness, female variants if needed.

## Sources

- ExerciseDB.io FAQ/pricing: https://exercisedb.io/faq , https://exercisedb.io/pricing
- Gym visual price rules/licence/terms: https://gymvisual.com/content/6-price-rules , https://gymvisual.com/content/9-license , https://gymvisual.com/content/3-terms-and-conditions-of-use
- WorkoutX pricing: https://workoutxapp.com/pricing.html
- FitExerciseDB marketplace/licence/pricing: https://fitexercisedb.com/en/marketplace , https://fitexercisedb.com/en/license , https://fitexercisedb.com/en/pricing
- Comparisons checked Dec 2026 (competitor-authored, cross-checked): https://exercisegif.com/blog/best-exercise-gif-apis-2026 , https://huggingface.co/blog/movekit/exercise-animation-libraries-compared , https://repdb.co/blog/exercisedb-alternatives-2026/
