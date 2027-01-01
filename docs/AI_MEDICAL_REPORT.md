# AI medical report

App -> Supabase Edge Function `medical-report` -> Gemini (free tier, key only in GEMINI_API_KEY secret). PDF/photos inline, every page/test, lab ranges, direct read-only values, verify unclear, educational not diagnosis.

Deploy: `supabase functions deploy medical-report` (project xzmsbvtwnpmferdkmnbs). App derives URL from FF_AI_VISION_URL or FF_MEDICAL_REPORT_URL + FF_SUPABASE_ANON_KEY dart-defines. Local PDF text fallback for simple PDFs.
