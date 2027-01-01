# AI meal-photo vision — deploy (Gemini + Supabase)

True vision: app → Supabase Edge Function `meal-vision` → Gemini.
The Gemini key exists ONLY as a Supabase secret. No key in the app,
no UI change, local fallback stays when the URL is not configured.

## 1. Get a Gemini API key (free tier first)
1. Open Google AI Studio (aistudio.google.com) signed in as
   techthriveindia@gmail.com → Get API key → Create API key.
2. Copy it once into secure entry only. Never paste it in chat/code.
3. No paid plan / billing upgrade without Mahesh's separate approval.
   Free tier first; expected paid cost later roughly Rs60-180 per
   1,000 meal photos — verify on the first bill.

## 2. Set Supabase secrets (project xzmsbvtwnpmferdkmnbs, Mumbai)
Dashboard → Edge Functions → Secrets, or CLI:
```
supabase link --project-ref xzmsbvtwnpmferdkmnbs
supabase secrets set GEMINI_API_KEY=<paste in terminal only>
supabase secrets set GEMINI_MODEL=gemini-flash-lite-latest
# optional caps:
supabase secrets set MEAL_VISION_RATE_PER_MIN=10 MEAL_VISION_RATE_PER_DAY=60
```

## 3. Deploy the function
```
supabase functions deploy meal-vision
```
Code: `supabase/functions/meal-vision/index.ts`
- POST {imageBase64, mimeType?, dishHint?, mealSlot?, locale?}
- Auth: Bearer user JWT / apikey required (401 otherwise)
- 4 MB decoded image limit (413), jpeg/png/webp only
- Rate limit hooks: per-token 10/min + 60/day in-isolate; for hard
  cross-isolate daily caps add a Postgres counter table + RPC check
  before launch to many users
- Returns dishName + items name/qty/unit/grams/kcal/protein/carbs/
  fat/fibre/confidence, macro-consistent kcal (4/4/9), questions[]
- Dish name is derived from detected items on server AND client
  (garnishes <20 kcal dropped); the planned meal name is never sent
  as a first-estimate hint and never labels the log. Regression
  2027-01-01: appam/mutton/egg plate labelled "Roti + Dal + Sabzi"
  (the plan) — fixed in app; Edge prompt/schema update in repo,
  deploy pending Mahesh review (client fix works with old function)
- Honest errors: 503 not configured, 429 busy/rate-limited,
  502 unreadable — app keeps the photo and asks user to confirm dish

## 4. Point the app at it (build-time only)
```
flutter build ipa --release -t lib/main_user.dart \
  --dart-define=FF_AI_VISION_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/meal-vision \
  --dart-define=FF_SUPABASE_ANON_KEY=<publishable anon key>
```
Anon key is publishable (RLS-protected), from Supabase → Project
Settings → API. Without these defines the app uses the labelled
local fallback exactly as today.

## 5. Test before locking
20 Indian meals (thali, biryani, dosa, idli, roti-dal-sabzi, paneer,
egg, chicken, street food, sweets) vs known portions. Check item
split, grams, kcal error, confidence honesty, questions. Only then
keep/upgrade model (GEMINI_MODEL secret) — no app change needed.

## Privacy
Image is sent for analysis only, not stored by the function. Saved
meal photos follow the app's existing meal-log storage. Update the
privacy policy to name AI photo analysis before public launch.
