// FitFreaker true AI meal-photo vision — Supabase Edge Function.
// The Gemini key lives ONLY in the Supabase secret GEMINI_API_KEY.
// Never ship it in the app. Deploy: see docs/AI_MEAL_VISION.md
//
// Request:  POST { imageBase64, mimeType?, dishHint?, mealSlot?, locale? }
//           Authorization: Bearer <Supabase user JWT>  (or apikey header)
// Response: { items:[{name,qty,unit,grams,kcal,protein,carbs,fat,fibre,
//             confidence}], confidence, questions[], provider, model }

declare const Deno: {
  env: { get(name: string): string | undefined };
  serve(handler: (req: Request) => Promise<Response>): void;
};

// Guarded so pure helpers below can be unit-tested under Node
// (test/ai_accuracy_node_test.mjs) without a Deno runtime.
const envGet = (name: string): string | undefined =>
  typeof Deno !== "undefined" ? Deno.env.get(name) : undefined;

const MAX_IMAGE_BYTES = 4 * 1024 * 1024; // 4 MB decoded; app resizes first
const ALLOWED_MIME = new Set(["image/jpeg", "image/png", "image/webp"]);
const MODEL = envGet("GEMINI_MODEL") ?? "gemini-flash-lite-latest";

// Rate-limit hooks: in-memory per-isolate limiter (best effort) +
// env-tunable caps. For hard per-user daily caps across isolates,
// enforce in Postgres (table + RPC) — see docs/AI_MEAL_VISION.md.
const RATE_PER_MIN = Number(envGet("MEAL_VISION_RATE_PER_MIN") ?? "10");
const RATE_PER_DAY = Number(envGet("MEAL_VISION_RATE_PER_DAY") ?? "60");
const hits = new Map<string, number[]>();

function rateLimited(key: string): boolean {
  // Bound memory: attacker-controlled keys must not grow the map forever.
  if (hits.size > 10000) {
    for (const k of hits.keys()) {
      hits.delete(k);
      if (hits.size <= 5000) break;
    }
  }
  const now = Date.now();
  const day = hits.get(key) ?? [];
  const recent = day.filter((t) => now - t < 24 * 60 * 60 * 1000);
  const lastMin = recent.filter((t) => now - t < 60 * 1000).length;
  if (lastMin >= RATE_PER_MIN || recent.length >= RATE_PER_DAY) {
    hits.set(key, recent);
    return true;
  }
  recent.push(now);
  hits.set(key, recent);
  return false;
}

// CORS: native apps send no Origin. Default "*" keeps the prototype
// working; set ALLOWED_ORIGIN to the web app origin before any web
// client ships (a wildcard + bearer token is not classic CSRF, but it
// lets any website spend your Gemini quota with a leaked anon key).
const ALLOWED_ORIGIN = envGet("ALLOWED_ORIGIN") ?? "*";
const cors = {
  "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
  "X-Content-Type-Options": "nosniff",
  "Cache-Control": "no-store",
};

function originAllowed(req: Request): boolean {
  const origin = req.headers.get("origin");
  return !origin || ALLOWED_ORIGIN === "*" || origin === ALLOWED_ORIGIN;
}

// Decode (not verify) JWT claims. Signature verification is the
// Supabase platform's job (verify_jwt must stay ON for this function);
// claims here only distinguish anon vs user tokens and key rate limits.
function jwtClaims(token: string): Record<string, unknown> {
  try {
    const part = token.split(".")[1] ?? "";
    const json = atob(part.replace(/-/g, "+").replace(/_/g, "/"));
    return JSON.parse(json) as Record<string, unknown>;
  } catch {
    return {};
  }
}

const B64_RE = /^[A-Za-z0-9+/]+={0,2}$/;
function validBase64(s: string): boolean {
  return s.length % 4 === 0 && B64_RE.test(s);
}

// Magic-byte sniffing: declared MIME is never trusted.
function sniffMime(b64: string): string | null {
  let head: string;
  try {
    head = atob(b64.slice(0, 24));
  } catch {
    return null;
  }
  const b = [...head].map((c) => c.charCodeAt(0));
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return "image/jpeg";
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) {
    return "image/png";
  }
  if (
    head.startsWith("RIFF") && head.slice(8, 12) === "WEBP"
  ) return "image/webp";
  return null;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

function fail(status: number, code: string, message: string): Response {
  return json({ error: { code, message } }, status);
}

const num = (v: unknown, fallback = 0): number => {
  const n = typeof v === "number" ? v : Number(v);
  return Number.isFinite(n) && n >= 0 ? n : fallback;
};
const r1 = (n: number) => Math.round(n * 10) / 10;

const RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    dishName: { type: "STRING" },
    items: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          name: { type: "STRING" },
          qty: { type: "NUMBER" },
          unit: { type: "STRING" },
          grams: { type: "NUMBER" },
          kcal: { type: "NUMBER" },
          protein: { type: "NUMBER" },
          carbs: { type: "NUMBER" },
          fat: { type: "NUMBER" },
          fibre: { type: "NUMBER" },
          veg: { type: "BOOLEAN" },
          confidence: { type: "NUMBER" },
        },
        required: [
          "name", "qty", "unit", "grams", "kcal",
          "protein", "carbs", "fat", "fibre", "veg", "confidence",
        ],
      },
    },
    confidence: { type: "STRING", enum: ["high", "medium", "low"] },
    questions: { type: "ARRAY", items: { type: "STRING" } },
  },
  required: ["dishName", "items", "confidence", "questions"],
};

// ---- pure helpers (mirrored in lib/features/nutrition/ai_nutrition.dart;
// keep both in step, both are unit-tested) ----

export interface VisionItem {
  name: string; qty: number; unit: string; grams: number; kcal: number;
  kcalLow: number; kcalHigh: number; protein: number; carbs: number;
  fat: number; fibre: number; veg: boolean; confidence: number;
}

export function visionItemIsVeg(e: Record<string, unknown>): boolean {
  if (typeof e.veg === "boolean") return e.veg;
  const name = String(e.name ?? "").toLowerCase();
  if (name.includes("eggplant") || name.includes("brinjal")) return true;
  return !/\b(egg|anda|chicken|mutton|lamb|gosht|fish|prawn|shrimp|meat|beef|pork|keema)\b/
    .test(name);
}

export function normaliseVisionItems(raw: unknown[]): VisionItem[] {
  const items: VisionItem[] = raw.slice(0, 20).map((r) => {
    const e = (r ?? {}) as Record<string, unknown>;
    let protein = Math.min(1000, num(e.protein));
    let carbs = Math.min(1000, num(e.carbs));
    let fat = Math.min(1000, num(e.fat));
    let fibre = Math.min(1000, num(e.fibre));
    const grams = Math.min(5000, num(e.grams));
    let conf = Math.min(1, Math.max(0, num(e.confidence, 0.6)));
    if (conf === 0) conf = 0.6;
    // Plausibility: macros cannot outweigh the food itself.
    const macroMass = protein + carbs + fat;
    if (grams >= 20 && macroMass > grams * 1.02) {
      const scale = grams / macroMass;
      protein *= scale; carbs *= scale; fat *= scale; fibre *= scale;
      conf = Math.min(conf, 0.5);
    }
    if (fibre > carbs && carbs > 0) fibre = carbs;
    const macroKcal = protein * 4 + carbs * 4 + fat * 9;
    const kcal = Math.min(10000, macroKcal > 0 ? macroKcal : num(e.kcal));
    if (macroKcal === 0 && kcal > 0) conf = Math.min(conf, 0.4);
    if (grams === 0 && kcal >= 20) conf = Math.min(conf, 0.55);
    return {
      name: String(e.name ?? "Food item").slice(0, 80),
      qty: Math.min(100, num(e.qty, 1) || 1),
      unit: String(e.unit ?? "serving").slice(0, 30),
      grams: Math.round(grams),
      kcal: Math.round(kcal),
      kcalLow: Math.round(kcal * (conf >= 0.8 ? 0.88 : 0.72)),
      kcalHigh: Math.round(kcal * (conf >= 0.8 ? 1.12 : 1.32)),
      protein: r1(protein), carbs: r1(carbs), fat: r1(fat),
      fibre: r1(fibre), veg: visionItemIsVeg(e),
      confidence: Math.round(conf * 100) / 100,
    };
  }).filter((i) => i.grams > 0 || i.kcal > 0);
  // Merge duplicate rows (same food+unit); confidence keeps the lower.
  const out: VisionItem[] = [];
  const byKey = new Map<string, VisionItem>();
  for (const it of items) {
    const key = `${it.name.trim().toLowerCase()}|${it.unit}`;
    const prev = byKey.get(key);
    if (!prev) { byKey.set(key, it); out.push(it); continue; }
    prev.qty = r1(prev.qty + it.qty);
    prev.grams += it.grams; prev.kcal += it.kcal;
    prev.kcalLow += it.kcalLow; prev.kcalHigh += it.kcalHigh;
    prev.protein = r1(prev.protein + it.protein);
    prev.carbs = r1(prev.carbs + it.carbs);
    prev.fat = r1(prev.fat + it.fat);
    prev.fibre = r1(prev.fibre + it.fibre);
    prev.confidence = Math.min(prev.confidence, it.confidence);
    if (!it.veg) prev.veg = false;
  }
  return out;
}

// Dish name re-derived from items (garnishes <20 kcal dropped,
// de-duplicated): model/hint naming must never contradict the plate.
export function dishNameFromItems(items: VisionItem[]): string {
  const seen = new Set<string>();
  const names: string[] = [];
  for (const it of items) {
    const k = it.name.trim().toLowerCase();
    if (!k || seen.has(k)) continue;
    seen.add(k);
    names.push(it.name.trim());
  }
  const kcalOf = new Map<string, number>();
  for (const it of items) {
    const k = it.name.trim().toLowerCase();
    kcalOf.set(k, (kcalOf.get(k) ?? 0) + it.kcal);
  }
  const mains = names.filter((n) => (kcalOf.get(n.toLowerCase()) ?? 0) >= 20);
  return (mains.length ? mains : names).slice(0, 4).join(" + ");
}

export function visionConfidenceLabel(
  items: VisionItem[], serverLabel: string,
): string {
  if (!items.length) return "low";
  const confs = items.map((i) => i.confidence);
  const min = Math.min(...confs);
  const avg = confs.reduce((a, b) => a + b, 0) / confs.length;
  const derived = min >= 0.8 && avg >= 0.85
    ? "high"
    : (min < 0.45 || avg < 0.55) ? "low" : "medium";
  const rank: Record<string, number> = { low: 0, medium: 1, high: 2 };
  const server = serverLabel in rank ? serverLabel : "medium";
  return rank[derived] <= rank[server] ? derived : server;
}

if (typeof Deno !== "undefined") Deno.serve(async (req: Request) => {
  if (!originAllowed(req)) return fail(403, "origin", "Origin not allowed.");
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return fail(405, "method", "POST only");
  const contentLength = Number(req.headers.get("content-length") ?? "0");
  if (contentLength > 6 * 1024 * 1024) {
    return fail(413, "too_large", "Photo is too large.");
  }

  const apiKey = envGet("GEMINI_API_KEY");
  if (!apiKey) {
    return fail(503, "not_configured",
      "Meal vision is not configured yet. Set the GEMINI_API_KEY secret.");
  }

  // Auth check: require a bearer token or apikey. When Supabase JWT
  // verification is on (default), the platform already validated the
  // user JWT before this code runs; we additionally refuse anonymous
  // calls and use the token tail only as a rate-limit key.
  const auth = req.headers.get("authorization") ?? "";
  if (!auth.startsWith("Bearer ") || auth.length < 20) {
    return fail(401, "unauthorized", "Sign in to use AI meal reading.");
  }
  const claims = jwtClaims(auth.slice(7));
  // Prototype sends the publishable anon key as Bearer (shared by all
  // installs, so it authenticates the app, not the user). Once real
  // per-user JWTs land, set REQUIRE_USER_JWT=true to reject anon here.
  if (
    envGet("REQUIRE_USER_JWT") === "true" &&
    (claims.role === "anon" || !claims.sub)
  ) {
    return fail(401, "unauthorized", "Sign in to use AI meal reading.");
  }
  const rateKey = String(claims.sub ?? auth.slice(-32));
  if (rateLimited(rateKey)) {
    return fail(429, "rate_limited",
      "Too many meal photos. Please wait a little and try again.");
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail(400, "bad_json", "Request body must be JSON.");
  }

  const imageBase64 = String(body.imageBase64 ?? "").replace(
    /^data:[^;]+;base64,/,
    "",
  );
  if (!imageBase64) return fail(400, "no_image", "No meal photo received.");
  if (!validBase64(imageBase64)) {
    return fail(400, "bad_image", "Photo data is not valid.");
  }
  const approxBytes = Math.floor(imageBase64.length * 3 / 4);
  if (approxBytes > MAX_IMAGE_BYTES) {
    return fail(413, "image_too_large",
      "Photo is too large. Please retake or choose a smaller photo.");
  }
  const sniffed = sniffMime(imageBase64);
  if (!sniffed || !ALLOWED_MIME.has(sniffed)) {
    return fail(415, "bad_type", "Only JPEG, PNG or WebP photos.");
  }
  const mimeType = sniffed;
  // Strip control chars/quotes from user text interpolated into the
  // prompt (prompt-injection hygiene; residual risk documented).
  const clean = (v: unknown, n: number) =>
    String(v ?? "").replace(/[\u0000-\u001f"\\]/g, " ").slice(0, n);
  const dishHint = clean(body.dishHint, 200);
  const mealSlot = clean(body.mealSlot, 40);

  const prompt =
    `You are FitFreaker's Indian meal-photo nutrition reader. ` +
    `Identify every distinct food and drink visible in this meal photo` +
    (mealSlot ? ` (${mealSlot})` : "") +
    (dishHint ? `. A hint says: "${dishHint}" — it may be the planned ` +
      `meal, not this plate. Ignore it completely if the photo differs; ` +
      `never copy hint foods into items or dishName` : "") +
    `. dishName: join the main detected item names with " + " ` +
    `(e.g. "Rice Appam + Mutton Gravy + Boiled Egg"); build it only ` +
    `from items you return, exclude tiny garnishes, never use a ` +
    `generic name like "Roti + Dal + Sabzi" unless those exact foods ` +
    `are visible. Distinguish South Indian items carefully: appam ` +
    `(lacy fermented rice pancake, often on banana leaf) vs idli vs ` +
    `dosa vs uttapam vs puttu; sambar vs rasam vs dal vs meat gravy ` +
    `in a katori — name the gravy by visible protein, and if the ` +
    `protein is not visible say "Gravy" and lower confidence. ` +
    `Count pieces you can actually see (appam/roti/idli/egg) and ` +
    `report that count as qty; do not double-count a torn or ` +
    `partially eaten piece, and never count the banana leaf, plate, ` +
    `hand, spoon or steel tumbler as food. One row per distinct ` +
    `food — merge repeats into qty. veg=false for egg and any meat/` +
    `fish (egg is non-veg in India). ` +
    `Use Indian portions (roti/piece, katori ~150g, bowl ~200g, ` +
    `plate ~300g, glass ~200ml). Estimate grams and macros per item ` +
    `including visible oil/ghee. confidence is 0-1 per item: lower it ` +
    `when portion or ingredients are unclear; overall "high" only ` +
    `when every main item and portion is clear. Ask up to 3 short ` +
    `clarification questions only when they change calories a lot ` +
    `(ghee/oil, sugar, portion size, gravy base). If no food is ` +
    `visible, return an empty items list, dishName "", confidence ` +
    `"low", and one question asking for a clearer plate photo. ` +
    `Never invent items you cannot see.`;

  let gemini: Response;
  try {
    gemini = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "x-goog-api-key": apiKey,
        },
        body: JSON.stringify({
          contents: [{
            parts: [
              { text: prompt },
              { inlineData: { mimeType, data: imageBase64 } },
            ],
          }],
          generationConfig: {
            temperature: 0.1,
            maxOutputTokens: 2048,
            responseMimeType: "application/json",
            responseSchema: RESPONSE_SCHEMA,
          },
        }),
        signal: AbortSignal.timeout(40_000),
      },
    );
  } catch {
    return fail(502, "vision_unreachable",
      "AI meal reading is unreachable right now. Confirm the dish " +
      "manually — your photo is saved.");
  }
  if (!gemini.ok) {
    // Honest error, no provider internals or key material leaked.
    return fail(gemini.status === 429 ? 429 : 502, "vision_failed",
      gemini.status === 429
        ? "AI meal reading is busy. Please try again in a minute."
        : "AI could not read this photo. Confirm the dish manually — " +
          "your photo is saved.");
  }

  const data = await gemini.json().catch(() => null);
  const text = data?.candidates?.[0]?.content?.parts
    ?.map((p: { text?: string }) => p.text ?? "").join("");
  let parsed: { dishName?: string; items?: unknown[]; confidence?: string; questions?: unknown[] };
  try {
    parsed = JSON.parse(text);
  } catch {
    return fail(502, "vision_bad_output",
      "AI could not read this photo clearly. Confirm the dish " +
      "manually — your photo is saved.");
  }

  const items = normaliseVisionItems(
    Array.isArray(parsed.items) ? parsed.items : [],
  );
  const dishName = dishNameFromItems(items);
  const questions = (Array.isArray(parsed.questions) ? parsed.questions : [])
    .slice(0, 3).map((q) => String(q).slice(0, 160));
  for (const it of items) {
    if (questions.length >= 3) break;
    if (it.confidence < 0.55 || it.grams === 0) {
      questions.push(`Check the ${it.name} portion — AI was unsure about it.`);
    }
  }
  return json({
    dishName,
    items,
    // Capped by the weakest item: model "high" must not survive an
    // item the model itself scored low.
    confidence: visionConfidenceLabel(items, String(parsed.confidence ?? "")),
    questions,
    provider: "gemini",
    model: MODEL,
  });
});
