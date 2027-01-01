// Node tests for the pure helpers in the Supabase Edge Functions.
// Run: node test/ai_accuracy_node_test.mjs   (Node >= 22, type stripping)
// The Dart mirrors are covered by test/ai_nutrition_test.dart.
import assert from "node:assert/strict";
import {
  dishNameFromItems,
  normaliseVisionItems,
  visionConfidenceLabel,
} from "../supabase/functions/meal-vision/index.ts";
import {
  parsePrintedNumber,
  parseRangeText,
  reconcileValues,
  validReportDate,
} from "../supabase/functions/medical-report/index.ts";

let passed = 0;
const check = (name, fn) => {
  fn();
  passed++;
  console.log(`ok - ${name}`);
};

// --- meal vision: appam plate regression (2027-01-01) ---
check("appam plate dish name from detected items", () => {
  const items = normaliseVisionItems([
    { name: "Rice Appam", qty: 2, unit: "piece", grams: 120, kcal: 194, protein: 5, carbs: 40, fat: 3, fibre: 2, confidence: 0.92 },
    { name: "Mutton Gravy", qty: 1, unit: "katori", grams: 150, kcal: 240, protein: 17, carbs: 6, fat: 16, fibre: 1, confidence: 0.62 },
    { name: "Boiled Egg", qty: 1, unit: "piece", grams: 50, kcal: 69, protein: 6.3, carbs: 0.6, fat: 5.3, fibre: 0, confidence: 0.95 },
    { name: "Raw Onion", qty: 1, unit: "slice", grams: 20, kcal: 4, protein: 0.2, carbs: 1.9, fat: 0, fibre: 0.3, confidence: 0.8 },
  ]);
  assert.equal(dishNameFromItems(items), "Rice Appam + Mutton Gravy + Boiled Egg");
  assert.equal(items[0].veg, true);
  assert.equal(items[1].veg, false);
  assert.equal(items[2].veg, false);
  assert.equal(visionConfidenceLabel(items, "high"), "medium");
  assert.equal(visionConfidenceLabel([], "high"), "low");
  for (const it of items) {
    assert.ok(it.kcalLow <= it.kcal && it.kcal <= it.kcalHigh);
  }
});

check("vision duplicates merge, impossible macros scaled", () => {
  const items = normaliseVisionItems([
    { name: "Idli", qty: 1, unit: "piece", grams: 40, protein: 2, carbs: 12, fat: 0.4, confidence: 0.9 },
    { name: "Idli", qty: 2, unit: "piece", grams: 80, protein: 4, carbs: 24, fat: 0.8, confidence: 0.7 },
    { name: "Paneer", qty: 1, unit: "serving", grams: 50, protein: 60, carbs: 60, fat: 60, confidence: 0.95 },
  ]);
  assert.equal(items.length, 2);
  assert.equal(items[0].qty, 3);
  assert.equal(items[0].confidence, 0.7);
  assert.ok(items[1].protein + items[1].carbs + items[1].fat <= 51);
  assert.ok(items[1].confidence <= 0.5);
});

// --- medical report reconciliation ---
check("printed value wins over model value, conflict flagged", () => {
  const [v] = reconcileValues([
    { name: "Haemoglobin", displayValue: "13.2", value: 15.9, unit: "g/dL", rangeText: "13.0 - 17.0", flag: "", category: "Blood Profile", sourcePage: "5" },
  ]);
  assert.equal(v.value, 13.2);
  assert.equal(v.verify, true);
  assert.equal(v.low, 13.0);
  assert.equal(v.high, 17.0);
  assert.equal(v.flag, "Normal");
  assert.equal(v.sourcePage, "Page 5");
});

check("range/flag parsing", () => {
  assert.deepEqual(parseRangeText("< 200"), { low: null, high: 200 });
  assert.deepEqual(parseRangeText("Up to 200"), { low: null, high: 200 });
  assert.deepEqual(parseRangeText("> 40"), { low: 40, high: null });
  assert.equal(parsePrintedNumber("1,200"), 1200);
  assert.equal(parsePrintedNumber("<0.5"), 0.5);
  const [v] = reconcileValues([
    { name: "Total Cholesterol", displayValue: "240", value: 240, unit: "mg/dL", rangeText: "< 200", flag: "H", category: "Cholesterol & Lipid" },
  ]);
  assert.equal(v.flag, "High");
  assert.equal(v.high, 200);
  assert.equal(v.verify, false);
});

check("summary/detail duplicates de-duplicated, most complete kept", () => {
  const out = reconcileValues([
    { name: "TSH", displayValue: "2.5", value: 2.5, unit: "µIU/mL", rangeText: "", flag: "" },
    { name: "TSH", displayValue: "2.5", value: 2.5, unit: "µIU/mL", rangeText: "0.4 - 4.2", flag: "", explanation: "Thyroid hormone." },
    { name: "Test Name", displayValue: "Result", value: null, unit: "" },
  ]);
  assert.equal(out.length, 1);
  assert.equal(out[0].rangeText, "0.4 - 4.2");
  assert.equal(out[0].low, 0.4);
});

check("same parameter, two values: both kept and marked verify", () => {
  const out = reconcileValues([
    { name: "Glucose Fasting", displayValue: "98", value: 98, unit: "mg/dL", rangeText: "70 - 110" },
    { name: "Glucose Fasting", displayValue: "112", value: 112, unit: "mg/dL", rangeText: "70 - 110" },
  ]);
  assert.equal(out.length, 2);
  assert.ok(out.every((v) => v.verify));
});

check("flag contradicting lab range is flagged for verification", () => {
  const [v] = reconcileValues([
    { name: "Sodium", displayValue: "140", value: 140, unit: "mmol/L", low: 135, high: 145, rangeText: "135 - 145", flag: "High" },
  ]);
  assert.equal(v.verify, true);
});

check("missing range/value stays missing, never 0", () => {
  const out = reconcileValues([
    { name: "Urine Protein", displayValue: "Negative", value: null, textValue: "Negative", unit: "", low: null, high: null, rangeText: "", flag: "" },
    { name: "Vitamin D", displayValue: "32", value: 32, unit: "ng/mL", low: null, high: null, rangeText: "", flag: "" },
  ]);
  assert.equal(out[0].value, null);
  assert.equal(out[1].low, null);
  assert.equal(out[1].high, null);
  assert.equal(out[1].flag, ""); // no range -> no invented High/Low
});

check("report date validation", () => {
  const today = new Date("2027-01-01T00:00:00Z");
  assert.equal(validReportDate("2026-12-20", today), "2026-12-20");
  assert.equal(validReportDate("2027-13-40", today), "");
  assert.equal(validReportDate("2028-01-01", today), "");
  assert.equal(validReportDate("20-12-2026", today), "");
});

console.log(`\n${passed} checks passed`);
