import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:io';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import '../data/store.dart';
import '../features/nutrition/ai_nutrition.dart' as ai;
import '../features/notifications/push_service.dart';
import 'common.dart';
import 'final_sync.dart';
import 'ux_copy.dart';

/// Phase 2 (Mahesh, 2026-12-30, frozen): Health tab medical reports,
/// own plans replaced by trainer plans, Meal 1/2 + times, medication &
/// supplements, trainer Admin-approval gate, daily slots, heuristic
/// safeguards, micro-animations. Reminders/push/sounds are automatic —
/// no settings or explanatory UI anywhere (Mahesh rule).
String p2s(dynamic v, [String fallback = '']) {
  final out = v == null ? '' : '$v'.trim();
  return out.isEmpty ? fallback : out;
}

String p2id(String p) => '$p-${DateTime.now().microsecondsSinceEpoch}';

// ---------- micro-animations / heuristic helpers ----------
class FFCountUp extends StatelessWidget {
  const FFCountUp(this.value, {super.key, this.style, this.suffix = ''});
  final num value;
  final TextStyle? style;
  final String suffix;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: const Duration(milliseconds: 650),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) =>
        Text('${v.round()}$suffix', maxLines: 1, softWrap: false, style: style),
  );
}

class FFFadeSlide extends StatelessWidget {
  const FFFadeSlide({super.key, required this.child, this.delayMs = 0});
  final Widget child;
  final int delayMs;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: 420 + delayMs),
    curve: Curves.easeOutCubic,
    builder: (_, t, c) => Opacity(
      opacity: t.clamp(0, 1),
      child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: c),
    ),
    child: child,
  );
}

/// One-line button label (never wraps).
Widget ffBtnText(String s) =>
    Text(s, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis);

/// Button standard (review bugs 9/14): every primary/secondary/danger
/// action is 52 high, 15px, full-width when standalone; paired actions
/// share the row equally via Expanded. Compact inline chips are the
/// only exception.
const double ffBtnHeight = FFDesign.buttonHeight;
ButtonStyle ffPrimaryStyle() => FilledButton.styleFrom(
  minimumSize: const Size(0, ffBtnHeight),
  padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
  textStyle: const TextStyle(
    fontSize: FFDesign.textBody,
    fontWeight: FontWeight.w800,
  ),
);
ButtonStyle ffSecondaryStyle() => OutlinedButton.styleFrom(
  minimumSize: const Size(0, ffBtnHeight),
  padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
  textStyle: const TextStyle(
    fontSize: FFDesign.textBody,
    fontWeight: FontWeight.w800,
  ),
);
ButtonStyle ffDangerStyle() => OutlinedButton.styleFrom(
  minimumSize: const Size(0, ffBtnHeight),
  padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
  foregroundColor: FFColors.danger,
  backgroundColor: FFColors.dangerBg.withValues(alpha: 0.4),
  side: const BorderSide(color: FFColors.dangerBorder),
  textStyle: const TextStyle(
    fontSize: FFDesign.textBody,
    fontWeight: FontWeight.w800,
  ),
);

/// Standalone action: always spans the card/sheet width.
Widget ffFullBtn(Widget button) =>
    SizedBox(width: double.infinity, child: button);

/// Heuristic: confirm irreversible actions with plain consequence.
Future<bool> ffConfirm(
  BuildContext context, {
  required String title,
  required String body,
  String confirm = 'Yes, continue',
}) async {
  final r = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: FFDesign.textSection,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              body,
              style: const TextStyle(color: FFColors.muted, height: 1.5),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: ffSecondaryStyle(),
                    onPressed: () => Navigator.pop(c, false),
                    child: ffBtnText('Keep it'),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: FilledButton(
                    style: ffPrimaryStyle(),
                    onPressed: () => Navigator.pop(c, true),
                    child: ffBtnText(confirm),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return r == true;
}

/// Equal date columns — overlap fix everywhere.
Widget ffDateRow({required Widget start, required Widget end}) => Row(
  children: [
    Expanded(child: start),
    const SizedBox(width: FFDesign.spaceMd),
    Expanded(child: end),
  ],
);

// ---------- plan ownership / replacement ----------
bool p2IsOwn(Map<String, dynamic> p) =>
    p['origin'] == 'self' || p['selfPlan'] == true;
bool p2Governs(Map<String, dynamic> p) {
  if (p['active'] == false || p['replaced'] == true) return false;
  final t = todayKey(), s = p2s(p['startDate']), e = p2s(p['endDate']);
  if (s.isNotEmpty && s.compareTo(t) > 0) return false;
  if (e.isNotEmpty && e.compareTo(t) < 0) return false;
  return true;
}

/// Trainer plan replaces user's own plan of same kind (kept, labelled).
void p2ReplaceOwn(FFStore store, String kind, String clientPhone) {
  for (final p in store.list(kind == 'diet' ? 'dietPlans' : 'workoutPlans')) {
    if (p['clientPhone'] == clientPhone &&
        p2IsOwn(p) &&
        p['replaced'] != true) {
      p['replaced'] = true;
      p['active'] = false;
      p['replacedAt'] = todayKey();
      p['statusLabel'] = 'Replaced by trainer plan';
    }
  }
}

bool p2TrainerGoverns(FFStore store, String kind, String phone) => store
    .list(kind == 'diet' ? 'dietPlans' : 'workoutPlans')
    .any((p) => p['clientPhone'] == phone && !p2IsOwn(p) && p2Governs(p));

/// Review bug 12: a trainer plan that is assigned and not finished
/// (including one starting in future) blocks creating an own plan of
/// that kind. Ended trainer plans do not block.
bool p2TrainerAssigned(FFStore store, String kind, String phone) =>
    store.list(kind == 'diet' ? 'dietPlans' : 'workoutPlans').any((p) {
      if (p['clientPhone'] != phone || p2IsOwn(p)) return false;
      if (p['active'] == false || p['replaced'] == true) return false;
      final end = p2s(p['endDate']);
      return end.isEmpty || end.compareTo(todayKey()) >= 0;
    });

/// Normalise meals to Meal 1, Meal 2… in time order, keep food name.
List<Map<String, dynamic>> p2Meals(Map<String, dynamic>? plan) {
  final meals = mapList(plan?['meals']).map((m) => {...m}).toList()
    ..sort((a, b) => p2s(a['time']).compareTo(p2s(b['time'])));
  for (var i = 0; i < meals.length; i++) {
    // Renameable meal title survives slot normalisation; a legacy
    // Breakfast/Lunch slot becomes the title.
    if (p2s(meals[i]['title']).isEmpty) {
      final slot = p2s(meals[i]['slot']);
      if (slot.isNotEmpty &&
          !RegExp(r'^meal\s*\d+$', caseSensitive: false).hasMatch(slot)) {
        meals[i]['title'] = slot;
      }
    }
    meals[i]['slot'] = 'Meal ${i + 1}';
    if (p2s(meals[i]['time']).isEmpty)
      meals[i]['time'] = '${8 + i * 3}:00'.padLeft(5, '0');
  }
  return meals;
}

// ---------- reminders (automatic, deduped, no UI) ----------
void p2GenerateDueReminders(FFStore store, {DateTime? at}) {
  final phone = store.phone;
  if (phone == null || store.isTrainer) return;
  final now = at ?? DateTime.now();
  final today =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  bool due(String time, [int plusMin = 0]) {
    final p = time.split(':');
    if (p.length < 2) return false;
    final t = DateTime(
      now.year,
      now.month,
      now.day,
      int.tryParse(p[0]) ?? 0,
      int.tryParse(p[1]) ?? 0,
    ).add(Duration(minutes: plusMin));
    return !now.isBefore(t) && now.difference(t).inMinutes < 180;
  }

  bool onDay(Map<String, dynamic> m) {
    final days = m['days'];
    if (days is List &&
        days.isNotEmpty &&
        !days.map((e) => '$e').contains(dayNames[now.weekday - 1]))
      return false;
    final start = p2s(m['startDate']), end = p2s(m['endDate']);
    if (start.isNotEmpty && start.compareTo(today) > 0) return false;
    if (end.isNotEmpty && end.compareTo(today) < 0) return false;
    return true;
  }

  void add(String key, String title, String body) {
    if (store.list('notifications').any((n) => n['dedupeKey'] == key)) return;
    store.addTo('notifications', {
      'id': p2id('n'),
      'dedupeKey': key,
      'toRole': 'user',
      'toClientPhone': phone,
      'title': title,
      'body': body,
      'kind': 'reminders',
      'category': 'reminders',
      'push': true,
      'route': 'diet',
      'read': false,
      'at': now.toIso8601String(),
      'createdAt': now.toIso8601String(),
      'date': today,
    });
    if (at == null) {
      PushService.instance.deliver(
        title: title,
        body: body,
        data: const {'kind': 'reminders', 'route': 'diet'},
      );
    }
  }

  for (final plan
      in store
          .list('dietPlans')
          .where((p) => p['clientPhone'] == phone && p2Governs(p))) {
    final meals = p2Meals(plan);
    for (var i = 0; i < meals.length; i++) {
      final m = meals[i],
          ticked = store
              .mapOf('mealLogs')
              .keys
              .any(
                (k) =>
                    k.startsWith('$phone|$today|') &&
                    (k.contains(p2s(m['name'])) || k.contains('${m['slot']}')),
              );
      if (ticked) continue;
      if (due(p2s(m['time']))) {
        final c = ffNotifyCopy(
          FFNotifyKind.mealReminder,
          day: now,
          name: store.myName,
          mealTitle: '${m['slot']}',
        );
        add(
          'meal|$today|${m['slot']}',
          c.title,
          p2s(m['name']).isEmpty ? c.body : '${p2s(m['name'])} — ${c.body}',
        );
      }
      if (due(p2s(m['time']), 60)) {
        final c = ffNotifyCopy(
          FFNotifyKind.mealMissed,
          day: now,
          name: store.myName,
          mealTitle: '${m['slot']}',
        );
        add('meal1h|$today|${m['slot']}', c.title, c.body);
      }
    }
    for (final s in mapList(plan['supplements'])) {
      if (s['active'] == false || !onDay(s)) continue;
      for (final t in (s['times'] as List? ?? const [])) {
        if (due('$t') && !p2DoseTaken(store, p2s(s['id']), today, '$t')) {
          add(
            'supp|$today|${s['id']}|$t',
            'Time for ${s['name']}',
            '${s['dose']}, ${s['when']}. Tap after taking it.',
          );
        }
      }
    }
  }
  for (final med
      in store
          .list('medications')
          .where((m) => m['phone'] == phone && m['active'] != false)) {
    if (!onDay(med)) continue;
    for (final t in (med['times'] as List? ?? const [])) {
      if (due('$t') && !p2DoseTaken(store, p2s(med['id']), today, '$t')) {
        add(
          'med|$today|${med['id']}|$t',
          'Time for ${med['name']}',
          '${med['dose']}, ${med['when']}. Tap after taking it.',
        );
      }
    }
  }
}

bool p2DoseTaken(FFStore store, String id, String date, String time) => store
    .list('medicationLogs')
    .any(
      (l) =>
          l['medId'] == id &&
          l['date'] == date &&
          l['time'] == time &&
          l['taken'] == true,
    );

// ---------- Health: medical reports ----------
const p2Categories = [
  'Blood Profile',
  'Diabetes',
  'Cholesterol & Lipid',
  'Liver Function',
  'Kidney Function',
  'Thyroid',
  'Vitamins & Minerals',
  'Body & BMI',
  'Heart',
  'Other Tests',
];
String p2Category(String name) {
  final n = name.toLowerCase();
  if (RegExp(r'hba1c|glucose|sugar|insulin').hasMatch(n)) return 'Diabetes';
  if (RegExp(r'cholesterol|triglyceride|hdl|ldl|vldl|lipid').hasMatch(n))
    return 'Cholesterol & Lipid';
  if (RegExp(r'bilirubin|sgot|sgpt|ast|alt|alp|ggt|albumin|globulin|protein')
      .hasMatch(n))
    return 'Liver Function';
  if (RegExp(r'creatinine|urea|uric|gfr|kidney|sodium|potassium|chloride')
      .hasMatch(n))
    return 'Kidney Function';
  if (RegExp(r'tsh|t3|t4|thyroid').hasMatch(n)) return 'Thyroid';
  if (RegExp(r'vitamin|iron|calcium|phosphorus|magnesium|zinc|ferritin|b12')
      .hasMatch(n))
    return 'Vitamins & Minerals';
  if (RegExp(r'bmi|weight|height|body fat').hasMatch(n)) return 'Body & BMI';
  if (RegExp(r'crp|ecg|heart|bp|blood pressure').hasMatch(n)) return 'Heart';
  if (RegExp(
    r'haemoglobin|hemoglobin|hb|rbc|wbc|platelet|hematocrit|pcv|mcv|mch|rdw|neutrophil|lymphocyte|monocyte|eosinophil|basophil|tlc|mpv',
  ).hasMatch(n))
    return 'Blood Profile';
  return 'Other Tests';
}

String p2Status(Map<String, dynamic> v) {
  final val = asDouble(v['value'], double.nan);
  if (val.isNaN) return p2s(v['flag']).isEmpty ? 'Recorded' : p2s(v['flag']);
  final lo = asDouble(v['low'], double.nan),
      hi = asDouble(v['high'], double.nan);
  if (!lo.isNaN && val < lo) return 'Low';
  if (!hi.isNaN && val > hi) return 'High';
  if (lo.isNaN && hi.isNaN) return 'Recorded';
  return 'Normal';
}

/// Parse every parameter line from report text (all lab types).
/// Format per line: Name value unit low-high / <x / >x. Never invents.
List<Map<String, dynamic>> p2ParseReportText(String text) {
  final out = <Map<String, dynamic>>[];
  final re = RegExp(
    r'^(.{2,60}?)\s+([<>]?\s*\d+(?:\.\d+)?)\s*([A-Za-zµ/%^0-9.]*)\s*(?:(\d+(?:\.\d+)?)\s*[-–]\s*(\d+(?:\.\d+)?)|<\s*(\d+(?:\.\d+)?)|>\s*(\d+(?:\.\d+)?))?\s*([HL])?\s*$',
  );
  for (final raw in text.split('\n')) {
    final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (line.length < 4) continue;
    final word = RegExp(
      r'^(.{2,60}?)\s+(Negative|Positive|Reactive|Non[- ]reactive|Normal|Absent|Present)\s*$',
      caseSensitive: false,
    ).firstMatch(line);
    if (word != null) {
      out.add({
        'name': word.group(1)!.trim(),
        'textValue': word.group(2),
        'value': null,
        'unit': '',
        'category': p2Category(word.group(1)!),
        'source': 'Report',
      });
      continue;
    }
    final m = re.firstMatch(line);
    if (m == null) continue;
    final name = m.group(1)!.trim();
    if (RegExp(
      r'^(page|date|name|age|sample|report|test name|value|unit|method|machine)',
      caseSensitive: false,
    ).hasMatch(name))
      continue;
    final val = double.tryParse(m.group(2)!.replaceAll(RegExp(r'[<>\s]'), ''));
    if (val == null) continue;
    out.add({
      'name': name,
      'value': val,
      'displayValue': m.group(2)!.trim(),
      'unit': m.group(3) ?? '',
      'low': double.tryParse(m.group(4) ?? ''),
      'high': double.tryParse(m.group(5) ?? m.group(6) ?? ''),
      'rangeText': m.group(4) != null
          ? '${m.group(4)} - ${m.group(5)}'
          : m.group(6) != null
          ? '< ${m.group(6)}'
          : m.group(7) != null
          ? '> ${m.group(7)}'
          : '',
      'flag': m.group(8) ?? '',
      'category': p2Category(name),
      'source': 'Report',
    });
  }
  return out;
}

// ---------- medical PDF/photo AI (Gemini via Supabase, no key in app) ----------
class P2ReportFile {
  const P2ReportFile(this.name, this.bytes, this.mime);
  final String name;
  final List<int> bytes;
  final String mime;
}

/// Upload validation for medical reports: type is decided by magic
/// bytes, never by file extension alone. Returns null for anything
/// that is not a real PDF/JPEG/PNG/WebP.
String? p2ReportFileMime(List<int> b) {
  bool starts(List<int> sig, [int at = 0]) =>
      b.length >= at + sig.length &&
      List.generate(sig.length, (i) => b[at + i] == sig[i]).every((e) => e);
  if (starts(const [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';
  if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (starts(const [0x89, 0x50, 0x4E, 0x47])) return 'image/png';
  if (starts(const [0x52, 0x49, 0x46, 0x46]) &&
      starts(const [0x57, 0x45, 0x42, 0x50], 8)) {
    return 'image/webp';
  }
  return null;
}

/// Per-file and total caps, matching the medical-report Edge Function
/// (18 MB total) so oversize uploads fail here with a clear message,
/// not after a long background upload.
const p2ReportMaxFileBytes = 10 * 1024 * 1024;
const p2ReportMaxTotalBytes = 18 * 1024 * 1024;

String p2MedicalEndpoint() {
  const direct = String.fromEnvironment('FF_MEDICAL_REPORT_URL');
  if (direct.isNotEmpty) return direct;
  const meal = String.fromEnvironment('FF_AI_VISION_URL');
  return meal.replaceAll('meal-vision', 'medical-report');
}

/// Local PDF text fallback for simple text PDFs (Flate streams, Tj/TJ).
String p2ExtractPdfText(List<int> bytes) {
  try {
    final raw = latin1.decode(bytes, allowInvalid: true);
    final out = StringBuffer();
    for (final m in RegExp(r'stream\r?\n').allMatches(raw)) {
      final start = m.end;
      final end = raw.indexOf('endstream', start);
      if (end < 0) continue;
      var chunk = bytes.sublist(start, end);
      while (chunk.isNotEmpty && (chunk.last == 10 || chunk.last == 13))
        chunk = chunk.sublist(0, chunk.length - 1);
      List<int> dec;
      try {
        dec = ZLibDecoder().convert(chunk);
      } catch (_) {
        dec = chunk;
      }
      final s = latin1.decode(dec, allowInvalid: true);
      for (final sm in RegExp(
        r'\((?:\\.|[^()\\]){1,200}\)\s*Tj',
      ).allMatches(s)) {
        out.writeln(
          sm
              .group(0)!
              .substring(1, sm.group(0)!.lastIndexOf(')'))
              .replaceAll(r'\(', '(')
              .replaceAll(r'\)', ')'),
        );
      }
      for (final sm in RegExp(r'\[([^\]]{1,2000})\]\s*TJ').allMatches(s)) {
        final parts = RegExp(r'\((?:\\.|[^()\\])*\)')
            .allMatches(sm.group(1)!)
            .map((e) => e.group(0)!.substring(1, e.group(0)!.length - 1))
            .join(' ');
        if (parts.trim().isNotEmpty) out.writeln(parts);
      }
    }
    return out.toString();
  } catch (_) {
    return '';
  }
}

Future<Map<String, dynamic>> p2AnalyzeMedicalFiles(
  List<P2ReportFile> files,
) async {
  final url = p2MedicalEndpoint();
  const anon = String.fromEnvironment('FF_SUPABASE_ANON_KEY');
  if (url.isEmpty || anon.isEmpty)
    throw Exception('AI report reading is not configured in this build.');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.postUrl(Uri.parse(url));
    req.headers.contentType = ContentType.json;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $anon');
    req.headers.set('apikey', anon);
    req.write(
      jsonEncode({
        'files': [
          for (final f in files)
            {
              'name': f.name,
              'mimeType': f.mime,
              'dataBase64': base64Encode(f.bytes),
            },
        ],
        'locale': 'en-IN',
      }),
    );
    final resp = await req.close().timeout(const Duration(seconds: 90));
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200)
      throw Exception(
        'We could not read that report. Try clearer photos of each page.',
      );
    return Map<String, dynamic>.from(jsonDecode(body) as Map);
  } finally {
    client.close(force: true);
  }
}

List<Map<String, dynamic>> p2NormaliseAiValues(dynamic raw) => [
  for (final e in (raw as List? ?? const []).whereType<Map>())
    {
      'name': '${e['name'] ?? ''}',
      'value': (e['value'] as num?)?.toDouble(),
      'displayValue':
          '${e['displayValue'] ?? e['value'] ?? e['textValue'] ?? ''}',
      'textValue': e['textValue'],
      'unit': '${e['unit'] ?? ''}',
      'low': (e['low'] as num?)?.toDouble(),
      'high': (e['high'] as num?)?.toDouble(),
      'rangeText': '${e['rangeText'] ?? ''}',
      'flag': '${e['flag'] ?? ''}',
      'category': p2Categories.contains(e['category'])
          ? e['category']
          : p2Category('${e['name'] ?? ''}'),
      'source': '${e['sourcePage'] ?? e['source'] ?? 'Report'}',
      'explanation': '${e['explanation'] ?? ''}',
      'verify': e['verify'] == true,
    },
].where((v) => p2s(v['name']).isNotEmpty).toList();

// ---------- Health bug 6: prototype parity helpers ----------
const p2ReportFilters = ['All', 'Blood tests', 'BMI', 'Checkups', 'Other'];
const p2HealthDisclaimer =
    'Educational only, not a diagnosis or medical advice. Values and ranges are shown exactly as printed in your report. Please discuss abnormal or unclear values with your doctor.';
bool p2IsAttention(Map<String, dynamic> v) {
  final st = p2Status(v);
  if (st == 'High' || st == 'Low') return true;
  final t = p2s(v['textValue']).toLowerCase();
  return t == 'positive' || t == 'reactive' || t == 'present';
}

bool p2IsNormal(Map<String, dynamic> v) {
  if (p2Status(v) == 'Normal') return true;
  final t = p2s(v['textValue']).toLowerCase();
  return t == 'negative' ||
      t == 'non-reactive' ||
      t == 'non reactive' ||
      t == 'absent' ||
      t == 'normal';
}

/// Far outside the lab range — flag for prompt doctor discussion.
bool p2Significant(Map<String, dynamic> v) {
  final val = asDouble(v['value'], double.nan);
  if (val.isNaN) return p2IsAttention(v);
  final lo = asDouble(v['low'], double.nan),
      hi = asDouble(v['high'], double.nan);
  final width = (!lo.isNaN && !hi.isNaN && hi > lo)
      ? hi - lo
      : (!hi.isNaN && hi != 0
            ? hi.abs()
            : (!lo.isNaN && lo != 0 ? lo.abs() : 1.0));
  if (!hi.isNaN && val > hi) return (val - hi) / width >= 0.5;
  if (!lo.isNaN && val < lo) return (lo - val) / width >= 0.5;
  return false;
}

bool p2IsStale(String dateKeyStr, {DateTime? now}) {
  try {
    return (now ?? DateTime.now()).difference(parseKey(dateKeyStr)).inDays >
        365;
  } catch (_) {
    return false;
  }
}

double? p2Bmi(double heightCm, double weightKg) {
  if (heightCm <= 0 || weightKg <= 0) return null;
  final m = heightCm / 100;
  return weightKg / (m * m);
}

String p2BmiLabel(double bmi) => bmi < 18.5
    ? 'Underweight'
    : bmi < 25
    ? 'Healthy range'
    : bmi < 30
    ? 'Overweight'
    : 'Obese range';

/// Automatic body-data capture from a report's read values (no review
/// step): weight / height / BMI / body-fat / waist / chest / hip / arms
/// found in the report update the profile and the Body weights log,
/// dated the report date. Returns what was captured (empty = nothing).
/// Units are honoured (lb, m, inch); implausible values are ignored.
Map<String, dynamic> p2CaptureBodyData(
  FFStore store,
  List<Map<String, dynamic>> values,
  String date,
) {
  double? find(List<String> names) {
    for (final v in values) {
      final name = p2s(v['name']).toLowerCase().trim();
      if (!names.contains(name)) continue;
      final n = asDouble(v['value'], double.nan);
      if (!n.isNaN && n > 0) return n;
    }
    return null;
  }

  String unitOf(List<String> names) {
    for (final v in values) {
      if (names.contains(p2s(v['name']).toLowerCase().trim())) {
        return p2s(v['unit']).toLowerCase();
      }
    }
    return '';
  }

  final captured = <String, dynamic>{};
  var weightKg = find(['weight', 'body weight', 'weight (kg)']);
  if (weightKg != null && unitOf(['weight', 'body weight']).contains('lb')) {
    weightKg = weightKg * 0.453592;
  }
  if (weightKg != null && weightKg >= 20 && weightKg <= 400) {
    captured['weightKg'] = double.parse(weightKg.toStringAsFixed(1));
  }
  var heightCm = find(['height', 'body height', 'height (cm)']);
  final heightUnit = unitOf(['height', 'body height']);
  if (heightCm != null && heightUnit == 'm') heightCm = heightCm * 100;
  if (heightCm != null &&
      (heightUnit.contains('in') || heightUnit.contains('ft'))) {
    heightCm = heightCm * 2.54;
  }
  if (heightCm != null && heightCm >= 80 && heightCm <= 250) {
    captured['heightCm'] = double.parse(heightCm.toStringAsFixed(1));
  }
  final bmi = find(['bmi', 'body mass index']);
  if (bmi != null && bmi >= 10 && bmi <= 80) {
    captured['bmi'] = double.parse(bmi.toStringAsFixed(1));
  }
  final bodyFat = find([
    'body fat',
    'body fat %',
    'body fat percentage',
    'fat %',
  ]);
  if (bodyFat != null && bodyFat >= 2 && bodyFat <= 70) {
    captured['bodyFat'] = double.parse(bodyFat.toStringAsFixed(1));
  }
  for (final part in ['waist', 'chest', 'hip', 'arms']) {
    var m = find([part, '$part circumference']);
    if (m == null) continue;
    if (unitOf([part, '$part circumference']).contains('in')) m = m * 2.54;
    if (m >= 20 && m <= 250) {
      captured[part] = double.parse(m.toStringAsFixed(1));
    }
  }
  if (captured.isEmpty) return captured;
  final me = store.me;
  if (me != null) {
    if (captured['heightCm'] != null) me['heightCm'] = captured['heightCm'];
    if (captured['weightKg'] != null) me['weightKg'] = captured['weightKg'];
  }
  if (captured['weightKg'] != null) {
    final exists = store
        .list('weights')
        .any(
          (w) =>
              w['phone'] == store.phone &&
              w['date'] == date &&
              asDouble(w['kg']) == captured['weightKg'],
        );
    if (!exists) {
      store.addTo('weights', <String, dynamic>{
        'phone': store.phone,
        'date': date,
        'kg': captured['weightKg'],
        'bodyFat': captured['bodyFat'],
        'waist': captured['waist'],
        'chest': captured['chest'],
        'arms': captured['arms'],
        'hip': captured['hip'],
        'source': 'medicalReport',
      });
    }
  }
  return captured;
}

/// Categories present in values, always in the fixed prototype order.
List<String> p2CategoryOrder(List<Map<String, dynamic>> values) => [
  for (final c in p2Categories)
    if (values.any(
      (v) =>
          (p2s(v['category']).isEmpty
              ? p2Category(p2s(v['name']))
              : p2s(v['category'])) ==
          c,
    ))
      c,
];
String p2ValueCategory(Map<String, dynamic> v) =>
    p2Categories.contains(v['category'])
    ? '${v['category']}'
    : p2Category(p2s(v['name']));
String p2ReportType(Map<String, dynamic> r) {
  final t = p2s(r['type']);
  if (p2ReportFilters.skip(1).contains(t)) return t;
  final title = p2s(r['title']).toLowerCase();
  final values = mapList(r['values']);
  if (title.contains('bmi') ||
      title.contains('body composition') ||
      values.any((v) => p2ValueCategory(v) == 'Body & BMI') &&
          values.length <= 4)
    return 'BMI';
  if (title.contains('checkup') ||
      title.contains('check-up') ||
      title.contains('health check') ||
      title.contains('master health') ||
      title.contains('comprehensive'))
    return 'Checkups';
  if (values.isNotEmpty) return 'Blood tests';
  return 'Other';
}

double _p2OutDistance(Map<String, dynamic> v, double val) {
  final lo = asDouble(v['low'], double.nan),
      hi = asDouble(v['high'], double.nan);
  final width = (!lo.isNaN && !hi.isNaN && hi > lo)
      ? hi - lo
      : (!hi.isNaN && hi != 0 ? hi.abs() : 1.0);
  if (!hi.isNaN && val > hi) return (val - hi) / width;
  if (!lo.isNaN && val < lo) return (lo - val) / width;
  return 0;
}

/// Earlier -> later verdicts: improved / worsened / stable, with a
/// significant flag on status change or >=15% movement.
List<Map<String, dynamic>> p2CompareVerdicts(
  List<Map<String, dynamic>> earlier,
  List<Map<String, dynamic>> later,
) {
  final prev = {for (final v in earlier) p2s(v['name']).toLowerCase(): v};
  final out = <Map<String, dynamic>>[];
  for (final cur in later) {
    final p = prev[p2s(cur['name']).toLowerCase()];
    if (p == null) continue;
    final a = asDouble(p['value'], double.nan),
        b = asDouble(cur['value'], double.nan);
    if (a.isNaN || b.isNaN) {
      final at = p2s(p['textValue']), bt = p2s(cur['textValue']);
      if (at.isEmpty || bt.isEmpty) continue;
      final verdict = at.toLowerCase() == bt.toLowerCase()
          ? 'stable'
          : p2IsAttention(cur) && !p2IsAttention(p)
          ? 'worsened'
          : !p2IsAttention(cur) && p2IsAttention(p)
          ? 'improved'
          : 'stable';
      out.add({
        'name': cur['name'],
        'from': at,
        'to': bt,
        'unit': '',
        'verdict': verdict,
        'significant': verdict != 'stable',
        'direction': verdict == 'stable' ? 'stable' : 'changed',
      });
      continue;
    }
    final da = _p2OutDistance(p, a), db = _p2OutDistance(cur, b);
    final verdict = db < da - 0.001
        ? 'improved'
        : db > da + 0.001
        ? 'worsened'
        : 'stable';
    final rel = a == 0 ? 0.0 : ((b - a) / a).abs();
    out.add({
      'name': cur['name'],
      'from': a,
      'to': b,
      'unit': p2s(cur['unit']),
      'verdict': verdict,
      'significant': verdict != 'stable' || rel >= 0.15,
      'direction': b == a
          ? 'stable'
          : b > a
          ? 'increased'
          : 'decreased',
    });
  }
  return out;
}

String p2VerdictText(Map<String, dynamic> v) =>
    '${v['name']}: ${v['from']} → ${v['to']}'
    '${p2s(v['unit']).isEmpty ? '' : ' ${v['unit']}'} '
    '(${v['direction']} · ${v['verdict']}'
    '${v['significant'] == true ? ' · significant change' : ''})';

/// History of one test across reports, oldest first.
List<Map<String, dynamic>> p2TestHistory(
  List<Map<String, dynamic>> reports,
  String name,
) {
  final out = <Map<String, dynamic>>[];
  for (final r in reports) {
    for (final v in mapList(r['values'])) {
      if (p2s(v['name']).toLowerCase() == name.toLowerCase()) {
        out.add({...v, 'date': r['date'], 'reportTitle': r['title']});
      }
    }
  }
  out.sort((a, b) => p2s(a['date']).compareTo(p2s(b['date'])));
  return out;
}

/// Plain-words test education (never a diagnosis).
Map<String, String> p2TestInfo(String name, String category) {
  final n = name.toLowerCase();
  Map<String, String> info(String m, String i, String f, String u) => {
    'measures': m,
    'mayIndicate': i,
    'factors': f,
    'followUp': u,
  };
  if (n.contains('hba1c'))
    return info(
      'Your average blood sugar over the last 2–3 months.',
      'A higher value can mean blood sugar has been running high over time.',
      'Recent illness, anaemia and some medicines can affect it.',
      'Ask your doctor what target range suits you and when to retest.',
    );
  if (RegExp(r'glucose|sugar').hasMatch(n))
    return info(
      'The sugar level in your blood at the time of the test.',
      'High or low readings can relate to meals, stress or sugar control.',
      'Food, fasting time, stress and medicines affect the result.',
      'Note whether you were fasting and discuss the pattern with your doctor.',
    );
  if (RegExp(r'cholesterol|triglyceride|hdl|ldl|vldl|lipid').hasMatch(n))
    return info(
      'Fats carried in your blood, linked with heart health over time.',
      'Higher LDL/triglycerides or lower HDL can raise long-term heart risk.',
      'Food, weight, activity, thyroid and family history play a role.',
      'Ask your doctor about diet, activity and when to repeat the lipid profile.',
    );
  if (RegExp(r'bilirubin|sgot|sgpt|ast|alt|alp|ggt|albumin|globulin')
      .hasMatch(n))
    return info(
      'How your liver is working and whether liver cells are stressed.',
      'Raised enzymes can follow fatty liver, alcohol, medicines or infection.',
      'Alcohol, supplements, recent illness and hard workouts can affect it.',
      'Share your medicines and alcohol use with your doctor before retesting.',
    );
  if (RegExp(r'creatinine|urea|uric|gfr').hasMatch(n))
    return info(
      'How well your kidneys filter waste from the blood.',
      'Higher creatinine/urea or lower eGFR can mean the kidneys need attention.',
      'Hydration, muscle mass, protein intake and medicines affect it.',
      'Ask your doctor about hydration, medicines and a repeat test.',
    );
  if (RegExp(r'tsh|t3|t4|thyroid').hasMatch(n))
    return info(
      'Thyroid hormone balance, which controls energy and metabolism.',
      'Out-of-range values can relate to an over- or under-active thyroid.',
      'Time of day, illness and supplements like biotin can affect it.',
      'Discuss symptoms and repeat timing with your doctor.',
    );
  if (RegExp(r'vitamin|b12|iron|ferritin|calcium|magnesium|zinc').hasMatch(n))
    return info(
      'A vitamin or mineral level your body needs in small amounts.',
      'Low levels can affect energy, bones, nerves or immunity over time.',
      'Diet, sunlight, absorption and supplements affect the result.',
      'Ask your doctor whether food changes or a supplement are needed — do not self-dose high strengths.',
    );
  if (RegExp(
    r'haemoglobin|hemoglobin|rbc|wbc|platelet|hematocrit|pcv|mcv|mch|rdw|neutrophil|lymphocyte|tlc',
  ).hasMatch(n))
    return info(
      'Blood cells that carry oxygen, fight infection and help clotting.',
      'Low haemoglobin can mean anaemia; cell counts shift with infection or inflammation.',
      'Recent illness, bleeding, diet and hydration affect counts.',
      'Share symptoms like tiredness or fever with your doctor.',
    );
  if (RegExp(r'bmi|weight|body fat').hasMatch(n))
    return info(
      'Body size relative to height, a rough guide — not a full health picture.',
      'Higher BMI is linked with higher risk of diabetes and heart disease over time.',
      'Muscle mass, age and body build change how BMI should be read.',
      'Track the trend with waist size and discuss a target with your doctor or trainer.',
    );
  if (RegExp(r'crp|ecg|blood pressure|bp').hasMatch(n))
    return info(
      'A heart / inflammation related marker.',
      'Raised values can follow infection, inflammation or heart strain.',
      'Recent illness, injury, stress and caffeine can affect it.',
      'Repeat when you are well and discuss with your doctor.',
    );
  return info(
    'One of the $category values measured in your report.',
    'Outside the lab range, it is a prompt to ask — not a diagnosis by itself.',
    'Food, medicines, illness and lab method can affect results.',
    'Ask your doctor what this value means for you and when to retest.',
  );
}

const _p2CatGuidance = <String, Map<String, List<String>>>{
  'Diabetes': {
    'include': [
      'Vegetables and salad with meals',
      'Whole grains, dal and beans',
      'Unsweetened curd / buttermilk',
    ],
    'limit': [
      'Sugary drinks and sweets',
      'Large portions of white rice / maida',
      'Late-night snacking',
    ],
    'precautions': [
      'Walk 10–15 minutes after meals',
      'Keep meal timings regular',
      'Do not change diabetes medicines without your doctor',
    ],
  },
  'Cholesterol & Lipid': {
    'include': [
      'Oats, fruits and vegetables',
      'Nuts and seeds in small portions',
      'Fish or plant protein a few times a week',
    ],
    'limit': [
      'Fried snacks and bakery items',
      'Ghee, butter and fatty meats',
      'Sugary drinks',
    ],
    'precautions': [
      'Aim for daily brisk walking',
      'Avoid smoking',
      'Retest lipids as your doctor advises',
    ],
  },
  'Liver Function': {
    'include': [
      'Home-cooked balanced meals',
      'Vegetables, fruits and whole grains',
      'Enough water through the day',
    ],
    'limit': [
      'Alcohol',
      'Fried and very fatty food',
      'Unnecessary supplements',
    ],
    'precautions': [
      'Tell your doctor every medicine/supplement you take',
      'Keep a healthy weight',
      'Avoid self-medicating for liver values',
    ],
  },
  'Kidney Function': {
    'include': [
      'Balanced home food',
      'Fruits and vegetables as advised',
      'Water spread through the day',
    ],
    'limit': [
      'Very salty food',
      'Excess protein supplements',
      'Painkillers without advice',
    ],
    'precautions': [
      'Keep blood pressure and sugar in check',
      'Do not start/stop medicines on your own',
      'Repeat the test as advised',
    ],
  },
  'Thyroid': {
    'include': [
      'Iodised salt in normal cooking',
      'Protein at each meal',
      'Varied vegetables and fruits',
    ],
    'limit': [
      'Crash diets',
      'Taking thyroid medicine with food/iron',
      'Unproven thyroid supplements',
    ],
    'precautions': [
      'Take thyroid medicine exactly as prescribed',
      'Retest at the time your doctor sets',
    ],
  },
  'Vitamins & Minerals': {
    'include': [
      'Colourful vegetables and fruits',
      'Milk/curd, eggs or plant protein',
      'Sunlight exposure as suitable',
    ],
    'limit': ['Skipping meals', 'High-dose supplements without advice'],
    'precautions': [
      'Correct deficiency only as your doctor advises',
      'Retest after the advised gap',
    ],
  },
  'Blood Profile': {
    'include': [
      'Iron-rich foods like greens, beans, dates',
      'Vitamin C foods with meals',
      'Protein at each meal',
    ],
    'limit': ['Tea/coffee with iron-rich meals', 'Skipping meals'],
    'precautions': [
      'Share tiredness, bleeding or fever symptoms with your doctor',
    ],
  },
  'Heart': {
    'include': [
      'Vegetables, fruits and whole grains',
      'Unsalted nuts in small portions',
    ],
    'limit': ['Salt-heavy and fried food', 'Smoking and excess alcohol'],
    'precautions': [
      'Check blood pressure regularly',
      'Seek urgent care for chest pain or breathlessness',
    ],
  },
  'Body & BMI': {
    'include': ['Protein and vegetables at each meal', 'High-fibre foods'],
    'limit': ['Sugary drinks', 'Frequent fried snacks'],
    'precautions': [
      'Track weight weekly, not daily',
      'Combine food changes with strength training',
    ],
  },
};

/// Structured insights, exact prototype section order. Uses AI fields
/// when present; otherwise a deterministic educational fallback built
/// from attention categories + summary + doctor questions. No diagnosis.
Map<String, dynamic> p2BuildInsights({
  required List<Map<String, dynamic>> values,
  String summary = '',
  List<String> doctorQuestions = const [],
  List<Map<String, dynamic>> previousValues = const [],
  Map<String, dynamic>? ai,
}) {
  List<String> strList(dynamic v) => [
    for (final e in (v as List? ?? const []))
      if (p2s(e).isNotEmpty) p2s(e),
  ];
  final attention = values.where(p2IsAttention).toList();
  final normal = values.where(p2IsNormal).length;
  final cats = <String>{for (final v in attention) p2ValueCategory(v)}.toList();
  List<String> gather(String key, List<String> fallback) {
    final fromAi = strList(ai?[key]);
    if (fromAi.isNotEmpty) return fromAi;
    final out = <String>[];
    for (final c in cats) {
      for (final s in _p2CatGuidance[c]?[key] ?? const <String>[]) {
        if (!out.contains(s)) out.add(s);
      }
    }
    return out.isEmpty ? fallback : out.take(5).toList();
  }

  final verdicts = previousValues.isEmpty
      ? const <Map<String, dynamic>>[]
      : p2CompareVerdicts(previousValues, values);
  final improved = verdicts.where((v) => v['verdict'] == 'improved').length;
  final worsened = verdicts.where((v) => v['verdict'] == 'worsened').length;
  final stable = verdicts.where((v) => v['verdict'] == 'stable').length;
  final since = p2s(ai?['sincePrevious']).isNotEmpty
      ? p2s(ai?['sincePrevious'])
      : previousValues.isEmpty
      ? 'This is your first saved report here, so there is nothing to compare yet. Your next report will show what improved, worsened or stayed stable.'
      : verdicts.isEmpty
      ? 'No common values with your previous report to compare yet.'
      : '$improved improved · $worsened worsened · $stable stable since your previous report.';
  return {
    'summary': p2s(ai?['summary']).isNotEmpty
        ? p2s(ai?['summary'])
        : summary.isNotEmpty
        ? summary
        : values.isEmpty
        ? 'Your report is saved privately. Values will appear here once they are read.'
        : attention.isEmpty
        ? 'All $normal measured values are within the lab range printed in your report. Keep your routine and retest as your doctor advises.'
        : '${attention.length} of ${values.length} values need attention'
              '${cats.isEmpty ? '' : ' (${cats.join(', ')})'}; $normal are within the lab range. This is educational only — your doctor decides what it means for you.',
    'sincePrevious': since,
    'attention': strList(ai?['attention']).isNotEmpty
        ? strList(ai?['attention'])
        : [
            for (final v in attention)
              '${v['name']}: ${v['displayValue'] ?? v['textValue'] ?? v['value']} ${v['unit'] ?? ''}'
                  '${p2s(v['rangeText']).isEmpty ? '' : ' (lab range ${v['rangeText']} ${v['unit'] ?? ''})'} — ${p2Status(v)}'
                  '${p2Significant(v) ? ' · discuss with your doctor soon' : ''}',
          ],
    'doctorQuestions': strList(ai?['doctorQuestions']).isNotEmpty
        ? strList(ai?['doctorQuestions'])
        : doctorQuestions.isNotEmpty
        ? doctorQuestions
        : attention.isEmpty
        ? [
            'When should I repeat this test?',
            'Is any lifestyle change needed for me?',
          ]
        : [
            'What could cause ${attention.first['name']} to be ${p2Status(attention.first).toLowerCase()}?',
            'Do I need treatment, or only lifestyle changes and a repeat test?',
            'When should I repeat this report?',
          ],
    'precautions': gather('precautions', [
      'Keep regular sleep, meals and daily movement',
      'Do not start or stop medicines based on this report alone',
    ]),
    'foodsInclude': gather('include', [
      'Vegetables and fruits daily',
      'Protein at each meal',
      'Whole grains and dal/beans',
    ]),
    'foodsLimit': gather('limit', [
      'Sugary drinks',
      'Frequent fried and packaged snacks',
      'Excess salt',
    ]),
    'exercise': p2s(ai?['exercise']).isNotEmpty ? p2s(ai?['exercise']) : 'Aim for 30 minutes of brisk walking or your planned workout on most days, as your doctor allows.',
    'hydration': p2s(ai?['hydration']).isNotEmpty ? p2s(ai?['hydration']) : 'Drink water regularly through the day; carry a bottle and sip before you feel very thirsty.',
    'sleep': p2s(ai?['sleep']).isNotEmpty
        ? p2s(ai?['sleep'])
        : 'Keep 7–8 hours of sleep with a regular sleep and wake time.',
    'doctorReview': p2s(ai?['doctorReview']).isNotEmpty
        ? p2s(ai?['doctorReview'])
        : attention.isEmpty
        ? 'No value here needs urgent review. Share this report at your next doctor visit.'
        : 'Please review the attention values with your doctor${attention.any(p2Significant) ? ' soon, as at least one value is well outside the lab range' : ''}. Do not change medicines based on this app.',
  };
}

/// Insights already stored on a report, completed with the fallback so
/// older reports (summary/questions only) still render every section.
Map<String, dynamic> p2ReportInsights(
  Map<String, dynamic> r, {
  List<Map<String, dynamic>> previousValues = const [],
}) {
  final stored = r['insights'];
  return p2BuildInsights(
    values: mapList(r['values']),
    summary: p2s(r['summary']),
    doctorQuestions: [
      for (final q in (r['doctorQuestions'] as List? ?? const [])) '$q',
    ],
    previousValues: previousValues,
    ai: stored is Map ? stored.cast<String, dynamic>() : null,
  );
}

String p2AnalysisText(Map<String, dynamic> r, Map<String, dynamic> ins) {
  final b = StringBuffer()
    ..writeln(
      '${r['title']} — ${fmtDate(p2s(r['date']))}'
      '${p2s(r['lab']).isEmpty ? '' : ' · ${r['lab']}'}',
    )
    ..writeln('AI insights · educational')
    ..writeln(ins['summary'])
    ..writeln('\nWhat needs attention');
  for (final a in (ins['attention'] as List? ?? const [])) {
    b.writeln('- $a');
  }
  b..writeln('\nQuestions for your doctor');
  for (final q in (ins['doctorQuestions'] as List? ?? const [])) {
    b.writeln('- $q');
  }
  b..writeln('\nValues (exactly as printed)');
  for (final v in mapList(r['values'])) {
    b.writeln(
      '- ${v['name']}: ${v['displayValue'] ?? v['textValue'] ?? v['value']} '
      '${v['unit'] ?? ''} (${p2Status(v)}'
      '${p2s(v['rangeText']).isEmpty ? '' : ', lab range ${v['rangeText']}'})',
    );
  }
  b.writeln('\n$p2HealthDisclaimer');
  return b.toString();
}

/// Lab-range bar: healthy band + marker, value read-only.
class _P2RangeBar extends StatelessWidget {
  const _P2RangeBar(this.v);
  final Map<String, dynamic> v;
  @override
  Widget build(BuildContext context) {
    final val = asDouble(v['value'], double.nan);
    final lo = asDouble(v['low'], double.nan),
        hi = asDouble(v['high'], double.nan);
    if (val.isNaN || (lo.isNaN && hi.isNaN)) return const SizedBox.shrink();
    var min = lo.isNaN ? math.min(val, hi) : math.min(val, lo);
    var max = hi.isNaN ? math.max(val, lo) : math.max(val, hi);
    final pad = (max - min).abs() * 0.25 + 0.001;
    min -= pad;
    max += pad;
    double frac(double x) => ((x - min) / (max - min)).clamp(0.0, 1.0);
    final bandL = lo.isNaN ? 0.0 : frac(lo), bandR = hi.isNaN ? 1.0 : frac(hi);
    final st = p2Status(v);
    final color = st == 'Normal' ? FFColors.accent2 : FFColors.warning;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: LayoutBuilder(
        builder: (_, c) => SizedBox(
          height: FFDesign.spaceSm,
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: FFColors.barTrack,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                ),
              ),
              Positioned(
                left: bandL * c.maxWidth,
                width: math.max(4, (bandR - bandL) * c.maxWidth),
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(
                    color: FFColors.accent.withValues(alpha: .45),
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                ),
              ),
              Positioned(
                left: (frac(val) * c.maxWidth - 5).clamp(0, c.maxWidth - 10),
                top: -1,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: FFColors.bg, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _P2TrendChart extends StatelessWidget {
  const _P2TrendChart(this.points, {this.low, this.high});
  final List<double> points;
  final double? low, high;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 110,
    width: double.infinity,
    child: CustomPaint(painter: _P2TrendPainter(points, low, high)),
  );
}

class _P2TrendPainter extends CustomPainter {
  _P2TrendPainter(this.points, this.low, this.high);
  final List<double> points;
  final double? low, high;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    var min = points.reduce(math.min), max = points.reduce(math.max);
    if (low != null) min = math.min(min, low!);
    if (high != null) max = math.max(max, high!);
    final pad = (max - min).abs() * 0.2 + 0.001;
    min -= pad;
    max += pad;
    double y(double v) => size.height - (v - min) / (max - min) * size.height;
    if (low != null && high != null) {
      canvas.drawRect(
        Rect.fromLTRB(0, y(high!), size.width, y(low!)),
        Paint()..color = FFColors.accent.withValues(alpha: .14),
      );
    }
    final stepX = points.length == 1 ? 0.0 : size.width / (points.length - 1);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = points.length == 1 ? size.width / 2 : i * stepX;
      i == 0 ? path.moveTo(x, y(points[i])) : path.lineTo(x, y(points[i]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = FFColors.accent2
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    for (var i = 0; i < points.length; i++) {
      final x = points.length == 1 ? size.width / 2 : i * stepX;
      canvas.drawCircle(
        Offset(x, y(points[i])),
        4,
        Paint()..color = FFColors.accent2,
      );
    }
  }

  @override
  bool shouldRepaint(_P2TrendPainter old) =>
      old.points != points || old.low != low || old.high != high;
}

Widget _p2Bullet(String s) => Padding(
  padding: const EdgeInsets.only(top: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Padding(
        padding: EdgeInsets.only(top: 7),
        child: Icon(
          LucideIcons.circle,
          size: FFDesign.iconSm,
          color: FFColors.accent2,
        ),
      ),
      const SizedBox(width: FFDesign.spaceSm),
      Expanded(
        child: Text(
          s,
          style: const TextStyle(height: 1.5, fontSize: FFDesign.textBody),
        ),
      ),
    ],
  ),
);
Widget _p2InsHead(String s) => Padding(
  padding: const EdgeInsets.only(top: 14),
  child: Text(
    s,
    style: const TextStyle(
      fontSize: FFDesign.textBody,
      fontWeight: FontWeight.w800,
    ),
  ),
);

/// Insights card — exact prototype section order.
Widget p2InsightsCard(Map<String, dynamic> ins) {
  List<String> l(String k) => [
    for (final e in (ins[k] as List? ?? const [])) '$e',
  ];
  return FFCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Eyebrow('AI insights · educational'),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          p2s(ins['summary']),
          style: const TextStyle(height: 1.55, fontSize: FFDesign.textBody),
        ),
        _p2InsHead('Since your previous report'),
        Text(
          p2s(ins['sincePrevious']),
          style: const TextStyle(
            color: FFColors.muted,
            height: 1.5,
            fontSize: FFDesign.textBody,
          ),
        ),
        _p2InsHead('What needs attention'),
        if (l('attention').isEmpty)
          const Text(
            'Nothing outside the lab range in this report.',
            style: TextStyle(
              color: FFColors.muted,
              height: 1.5,
              fontSize: FFDesign.textBody,
            ),
          )
        else
          for (final a in l('attention')) _p2Bullet(a),
        _p2InsHead('Questions for your doctor'),
        for (final q in l('doctorQuestions')) _p2Bullet(q),
        _p2InsHead('Precautions'),
        for (final p in l('precautions')) _p2Bullet(p),
        const SizedBox(height: FFDesign.spaceLg),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Foods to include',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  for (final f in l('foodsInclude')) _p2Bullet(f),
                ],
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Foods to limit',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  for (final f in l('foodsLimit')) _p2Bullet(f),
                ],
              ),
            ),
          ],
        ),
        _p2InsHead('Exercise'),
        Text(
          p2s(ins['exercise']),
          style: const TextStyle(
            color: FFColors.muted,
            height: 1.5,
            fontSize: FFDesign.textBody,
          ),
        ),
        _p2InsHead('Hydration'),
        Text(
          p2s(ins['hydration']),
          style: const TextStyle(
            color: FFColors.muted,
            height: 1.5,
            fontSize: FFDesign.textBody,
          ),
        ),
        _p2InsHead('Sleep'),
        Text(
          p2s(ins['sleep']),
          style: const TextStyle(
            color: FFColors.muted,
            height: 1.5,
            fontSize: FFDesign.textBody,
          ),
        ),
        const SizedBox(height: FFDesign.spaceLg),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          decoration: BoxDecoration(
            color: const Color(0xFF2A1D05),
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: const Color(0xFF92400E)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Doctor review',
                style: TextStyle(
                  color: FFColors.warning,
                  fontWeight: FontWeight.w800,
                  fontSize: FFDesign.textBody,
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                p2s(ins['doctorReview']),
                style: const TextStyle(
                  color: FFColors.warningPale,
                  height: 1.5,
                  fontSize: FFDesign.textBody,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Prototype Health Summary gauge: 259° arc with the gap centred at
/// the bottom, stroke 15, lime = within range, red = out of range,
/// dotted inner circle. Fractions are of judged values
/// (within + out); unjudged/recorded values do not dilute the arc.
class _HealthGaugePainter extends CustomPainter {
  const _HealthGaugePainter({
    required this.normalFrac,
    required this.attentionFrac,
  });
  final double normalFrac;
  final double attentionFrac;

  static const _sweepDeg = 259.0;
  // Gap (101°) centred at the bottom (90°): arc starts bottom-left
  // at 140.5° and runs clockwise over the top to bottom-right.
  static const _startDeg = 90 + (360 - _sweepDeg) / 2;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 15.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.width - stroke,
    );
    Paint arc(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final start = _startDeg * math.pi / 180;
    final sweep = _sweepDeg * math.pi / 180;
    canvas.drawArc(rect, start, sweep, false, arc(FFColors.barTrack));
    var cursor = start;
    final normalSweep = sweep * normalFrac.clamp(0, 1);
    if (normalSweep > 0) {
      canvas.drawArc(rect, cursor, normalSweep, false, arc(FFColors.accent));
      cursor += normalSweep;
    }
    final attentionSweep = sweep * attentionFrac.clamp(0, 1);
    if (attentionSweep > 0) {
      canvas.drawArc(
        rect,
        cursor,
        attentionSweep,
        false,
        arc(const Color(0xFFEF4444)),
      );
    }
    // Dotted inner circle, just inside the arc.
    final centre = Offset(size.width / 2, size.width / 2);
    final dotRadius = size.width / 2 - stroke - 13;
    final dotPaint = Paint()..color = FFColors.muted.withValues(alpha: .45);
    const dots = 48;
    for (var i = 0; i < dots; i++) {
      final a = i * 2 * math.pi / dots;
      canvas.drawCircle(
        centre + Offset(math.cos(a) * dotRadius, math.sin(a) * dotRadius),
        1.6,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_HealthGaugePainter old) =>
      old.normalFrac != normalFrac || old.attentionFrac != attentionFrac;
}

/// Dashed rounded border (prototype "See affecting factors" button).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter(this.color, this.radius);
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + 6, metric.length)),
          paint,
        );
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

class Phase2HealthSection extends StatefulWidget {
  const Phase2HealthSection({
    super.key,
    required this.store,
    this.initialSeg = 'Overview',
    this.body,
  });
  final FFStore store;
  final String initialSeg;

  /// Existing Body content (weight/measurements/photos/workouts),
  /// shown under the Body pill only.
  final Widget? body;
  @override
  State<Phase2HealthSection> createState() => Phase2HealthSectionState();
}

class Phase2HealthSectionState extends State<Phase2HealthSection> {
  late String _seg = widget.initialSeg;
  String _filter = 'All';
  bool _sortByUpload = false;
  String? _selectedTest, _cmpEarlierId, _cmpLaterId, _expandedFor;
  bool _warningExpanded = false, _warningShowAll = false;
  final Set<String> _expanded = {};
  FFStore get store => widget.store;
  List<Map<String, dynamic>> get reports =>
      store
          .list('medicalReports')
          .where((r) => r['phone'] == store.phone)
          .toList()
        ..sort((a, b) => p2s(b['date']).compareTo(p2s(a['date'])));
  List<Map<String, dynamic>> _valuesOf(Map<String, dynamic>? r) =>
      mapList(r?['values']);
  Map<String, dynamic>? _previousOf(Map<String, dynamic> r) {
    final rs = reports;
    final i = rs.indexWhere((e) => e['id'] == r['id']);
    return i >= 0 && i + 1 < rs.length ? rs[i + 1] : null;
  }

  // ---------- Add report ----------
  /// Background analyses in flight (Continue closes the sheet; the
  /// report is analysed and added automatically — no review step).
  int _analyzing = 0;

  /// Entry point for the floating Add Document button (User shell,
  /// above the bottom nav on every Health tab).
  Future<void> addDocument() => _addReport();

  Future<void> _addReport() async {
    final title = TextEditingController(text: 'Medical report');
    final lab = TextEditingController();
    final notes = TextEditingController();
    final text = TextEditingController();
    var date = todayKey(), type = 'Blood tests';
    var reportFiles = <P2ReportFile>[];
    var warnings = <String>[];
    String error = '';
    await showFFSheet(
      context,
      title: 'Add medical report',
      child: StatefulBuilder(
        builder: (c, setLocal) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(FFDesign.cardPadding),
                decoration: BoxDecoration(
                  color: FFColors.accentSoft,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.border),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.lock,
                      size: FFDesign.iconSm,
                      color: FFColors.accent2,
                    ),
                    SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Private by default. Share full health data only inside the app with your assigned trainer if you choose. Values are read-only.',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          height: 1.45,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceLg),
              ffFullBtn(
                OutlinedButton.icon(
                  style: ffSecondaryStyle(),
                  icon: const Icon(LucideIcons.fileUp, size: FFDesign.iconMd),
                  label: ffBtnText('Upload report'),
                  onPressed: () async {
                    final picked = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
                      allowMultiple: true,
                      withData: true,
                    );
                    if (picked == null) return;
                    final accepted = <P2ReportFile>[];
                    var skipped = 0, oversize = 0, total = 0;
                    for (final f in picked.files) {
                      final bytes = f.bytes;
                      if (bytes == null || accepted.length >= 8) {
                        skipped++;
                        continue;
                      }
                      final mime = p2ReportFileMime(bytes);
                      if (mime == null) {
                        skipped++;
                        continue;
                      }
                      if (bytes.length > p2ReportMaxFileBytes ||
                          total + bytes.length > p2ReportMaxTotalBytes) {
                        oversize++;
                        continue;
                      }
                      total += bytes.length;
                      accepted.add(P2ReportFile(f.name, bytes, mime));
                    }
                    setLocal(() {
                      warnings = [
                        if (picked.files.length > 8) 'Only the first 8 pages/files are read. Add the rest as another report if needed.',
                        if (skipped > 0) 'Some files were skipped — only real PDF, JPG, PNG or WebP report files are accepted.',
                        if (oversize > 0) 'Some files were too large (max 10 MB each, 18 MB total) and were skipped.',
                      ];
                      reportFiles = accepted;
                    });
                  },
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              const Text(
                'PDF, scanned pages or clear photos · multiple files · max 8',
                style: TextStyle(
                  color: FFColors.muted,
                  fontSize: FFDesign.textCaption,
                ),
              ),
              for (var i = 0; i < reportFiles.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const Icon(
                        LucideIcons.clipboardList,
                        size: FFDesign.iconSm,
                        color: FFColors.accent2,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          reportFiles[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: FFDesign.textBody),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove file',
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 36,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(
                          LucideIcons.x,
                          size: FFDesign.iconSm,
                          color: FFColors.muted,
                        ),
                        onPressed: () =>
                            setLocal(() => reportFiles.removeAt(i)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: FFDesign.spaceMd),
              TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: title,
                decoration: const InputDecoration(labelText: 'Report title'),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              DropdownButtonFormField<String>(
                isExpanded: true,
                alignment: Alignment.centerLeft,
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Report type'),
                items: [
                  for (final t in p2ReportFilters.skip(1))
                    DropdownMenuItem(value: t, child: Text(t, maxLines: 1)),
                ],
                onChanged: (v) => setLocal(() => type = v ?? type),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              ffDateRow(
                start: OutlinedButton(
                  style: ffSecondaryStyle(),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: c,
                      initialDate: parseKey(date),
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (d != null) setLocal(() => date = dateKey(d));
                  },
                  child: ffBtnText(fmtDate(date)),
                ),
                end: TextField(
                  textAlign: TextAlign.left,
                  textAlignVertical: TextAlignVertical.center,
                  controller: lab,
                  decoration: const InputDecoration(
                    labelText: 'Lab (optional)',
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: text,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Or paste report values',
                  hintText: 'HbA1c 6.1 % 4.2 - 5.7\nTotal Cholesterol 148 mg/dl < 200',
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional, private)',
                ),
              ),
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    w,
                    style: const TextStyle(
                      color: FFColors.warning,
                      fontSize: FFDesign.textCaption,
                      height: 1.45,
                    ),
                  ),
                ),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error,
                    style: const TextStyle(
                      color: FFColors.danger,
                      fontSize: FFDesign.textBody,
                    ),
                  ),
                ),
              const SizedBox(height: FFDesign.spaceLg),
              const Text(
                'Tap Continue and keep using the app — the report is '
                'analysed in the background and added automatically, '
                'including any body data (weight, height, BMI) it '
                'contains. No review step.',
                style: TextStyle(
                  color: FFColors.muted,
                  fontSize: FFDesign.textCaption,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              ffFullBtn(
                FilledButton(
                  style: ffPrimaryStyle(),
                  onPressed: () {
                    if (title.text.trim().isEmpty) {
                      setLocal(() => error = 'Add a report title.');
                      return;
                    }
                    if (reportFiles.isEmpty && text.text.trim().isEmpty) {
                      setLocal(
                        () => error = 'Upload a PDF / photos, or paste report values first.',
                      );
                      return;
                    }
                    // Snapshot, close, analyse in the background.
                    final snapshot = (
                      title: title.text.trim(),
                      lab: lab.text.trim(),
                      notes: notes.text.trim(),
                      pasted: text.text,
                      date: date,
                      type: type,
                      files: List<P2ReportFile>.of(reportFiles),
                      warnings: List<String>.of(warnings),
                    );
                    Navigator.pop(c);
                    toast(
                      context,
                      'Analysing in the background — your report will be added automatically.',
                    );
                    _analyzeInBackground(snapshot);
                  },
                  child: ffBtnText('Continue'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Background analysis + automatic addition: read values exactly as
  /// printed, build insights, capture body data, save privately. The
  /// user never reviews or confirms values.
  Future<void> _analyzeInBackground(
    ({
      String title,
      String lab,
      String notes,
      String pasted,
      String date,
      String type,
      List<P2ReportFile> files,
      List<String> warnings,
    })
    input,
  ) async {
    if (mounted) setState(() => _analyzing++);
    // Let the sheet close and the analysing banner show first.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    var title = input.title, lab = input.lab, date = input.date;
    var summary = '';
    var questions = <String>[];
    Map<String, dynamic>? aiInsights;
    var warnings = List<String>.of(input.warnings);
    var values = p2ParseReportText(input.pasted);
    for (final f in input.files.where((e) => e.mime == 'application/pdf')) {
      final local = p2ParseReportText(p2ExtractPdfText(f.bytes));
      if (local.length > values.length) values = local;
    }
    if (input.files.isNotEmpty) {
      try {
        final ai = await p2AnalyzeMedicalFiles(input.files);
        final aiValues = p2NormaliseAiValues(ai['values']);
        if (aiValues.isNotEmpty) values = aiValues;
        if (p2s(ai['title']).isNotEmpty && title == 'Medical report') {
          title = p2s(ai['title']);
        }
        if (p2s(ai['lab']).isNotEmpty && lab.isEmpty) lab = p2s(ai['lab']);
        if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(p2s(ai['date']))) {
          date = p2s(ai['date']);
        }
        summary = p2s(ai['summary']);
        questions = [
          for (final q in (ai['doctorQuestions'] as List? ?? const [])) '$q',
        ];
        final ins = ai['insights'];
        aiInsights = ins is Map ? ins.cast<String, dynamic>() : null;
        if (values.any((v) => v['verify'] == true)) {
          warnings = [
            ...warnings,
            'Some values were unclear in the scan — they are marked “Check — unclear”.',
          ];
        }
      } catch (_) {
        warnings = [
          ...warnings,
          values.isEmpty
              ? 'AI reading did not finish. Documents saved privately — try clearer page photos for values.'
              : 'AI reading did not finish. Values read on this device were added.',
        ];
      }
    }
    final prev = reports.firstOrNull;
    final captured = p2CaptureBodyData(store, values, date);
    store.addTo('medicalReports', <String, dynamic>{
      'id': p2id('mr'),
      'phone': store.phone,
      'title': title,
      'lab': lab,
      'date': date,
      'type': input.type,
      'values': values,
      'files': input.files.map((e) => e.name).toList(),
      'notes': input.notes,
      'summary': summary,
      'doctorQuestions': questions,
      'private': true,
      'autoAdded': true,
      if (warnings.isNotEmpty) 'warnings': warnings,
      if (captured.isNotEmpty) 'bodyCaptured': captured,
      'createdAt': DateTime.now().toIso8601String(),
      'insights': p2BuildInsights(
        values: values,
        summary: summary,
        doctorQuestions: questions,
        previousValues: _valuesOf(prev),
        ai: aiInsights,
      ),
    });
    store.save();
    if (!mounted) return;
    setState(() {
      _analyzing = _analyzing > 0 ? _analyzing - 1 : 0;
      _seg = 'Overview';
    });
    ScaffoldMessenger.of(context).clearSnackBars();
    toast(
      context,
      captured.isEmpty
          ? 'Report added automatically.'
          : 'Report added automatically — body data updated.',
    );
  }

  Widget _statusPill(Map<String, dynamic> v) {
    final st = p2IsAttention(v) && p2Status(v) == 'Recorded'
        ? p2s(v['textValue'])
        : p2Status(v);
    final color = p2IsNormal(v)
        ? FFColors.accent2
        : p2IsAttention(v)
        ? FFColors.warning
        : FFColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        border: Border.all(color: color.withValues(alpha: .5)),
      ),
      child: Text(
        st,
        maxLines: 1,
        style: TextStyle(
          color: color,
          fontSize: 11,
          height: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _valueRow(
    Map<String, dynamic> v, {
    VoidCallback? onTap,
    Map<String, dynamic>? previous,
    bool showBar = false,
  }) {
    final cur = asDouble(v['value'], double.nan);
    final prev = previous == null
        ? double.nan
        : asDouble(previous['value'], double.nan);
    final delta = (!cur.isNaN && !prev.isNaN && cur != prev)
        ? '${cur > prev ? 'Up' : 'Down'} ${(cur - prev).abs().toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')} since previous'
        : (!cur.isNaN && !prev.isNaN)
        ? 'Same as previous'
        : '';
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p2s(v['name']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        if (p2s(v['rangeText']).isNotEmpty)
                          'Lab range: ${v['rangeText']} ${v['unit'] ?? ''}',
                        p2ValueCategory(v),
                        if (v['verify'] == true) 'Check — unclear',
                        if (p2s(v['source']).isNotEmpty) p2s(v['source']),
                        if (delta.isNotEmpty) delta,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: FFColors.muted,
                        fontSize: FFDesign.textCaption,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${v['displayValue'] ?? v['textValue'] ?? v['value'] ?? ''} ${v['unit'] ?? ''}'
                        .trim(),
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceXs),
                  _statusPill(v),
                ],
              ),
              if (onTap != null)
                const Padding(
                  padding: EdgeInsets.only(left: 2),
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: FFDesign.iconSm,
                    color: FFColors.muted,
                  ),
                ),
            ],
          ),
          if (showBar) _P2RangeBar(v),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(FFDesign.radiusInner),
      child: row,
    );
  }

  Widget _stat(String v, String label) => Column(
    children: [
      FFCountUp(
        int.tryParse(v) ?? 0,
        style: const TextStyle(
          fontSize: 18,
          height: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );

  /// Prototype gauge (~230, max 260): 38% / 12 Within Range centred
  /// in the dotted inner circle.
  Widget _healthGauge(int normal, int attention) {
    final judged = normal + attention;
    return SizedBox(
      width: 230,
      height: 214,
      child: Stack(
        children: [
          CustomPaint(
            size: const Size(230, 230),
            painter: _HealthGaugePainter(
              normalFrac: judged <= 0 ? 0 : normal / judged,
              attentionFrac: judged <= 0 ? 0 : attention / judged,
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      judged <= 0 ? '—' : '${(normal * 100 / judged).round()}%',
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w800,
                        height: 1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Within Range',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: FFColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// No biological-age calculation exists in the app. This is an
  /// educational estimate only, derived from the within-range share
  /// of judged values and the profile age: at 80% within range the
  /// estimate equals actual age, each 10 points below/above shifts
  /// it about 1.2 years older/younger (clamped -5..+12 years).
  /// Returns null (tiles omitted honestly) when age is unknown or
  /// nothing was judged.
  ({double bioAge, double pace, double age})? _bioAgeEstimate(
    int normal,
    int attention,
  ) {
    final age = asDouble(store.me?['age']);
    final judged = normal + attention;
    if (age < 10 || age > 110 || judged <= 0) return null;
    final frac = normal / judged;
    final delta = ((0.80 - frac) * 12).clamp(-5.0, 12.0);
    final pace = (1 + (0.80 - frac) * 0.5).clamp(0.80, 1.40);
    return (bioAge: age + delta, pace: pace, age: age);
  }

  void _openFactorsSheet({
    required int normal,
    required List<Map<String, dynamic>> attention,
    required Map<String, dynamic> latest,
    required int essentialMissing,
    required bool stale,
  }) {
    final est = _bioAgeEstimate(normal, attention.length);
    final judged = normal + attention.length;
    showFFSheet(
      context,
      title: 'Factors affecting your summary',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (est != null)
            Text(
              'Biological Age ${est.bioAge.toStringAsFixed(1)} yrs and '
              'Speed of Aging ${est.pace.toStringAsFixed(2)}× are '
              'educational estimates from your age '
              '(${est.age.round()} yrs) and the share of judged values '
              'within range — not a medical measurement or diagnosis.',
              style: const TextStyle(
                color: FFColors.muted,
                fontSize: 14,
                height: 1.5,
              ),
            )
          else
            const Text(
              'Add your age in your profile to see an educational '
              'Biological Age estimate here.',
              style: TextStyle(
                color: FFColors.muted,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          const SizedBox(height: FFDesign.spaceMd),
          _factorRow(
            LucideIcons.circleCheck,
            FFColors.accent2,
            'Within range',
            judged <= 0
                ? 'No judged values yet'
                : '$normal of $judged judged values '
                      '(${(normal * 100 / judged).round()}%)',
          ),
          _factorRow(
            LucideIcons.triangleAlert,
            FFColors.warning,
            'Out of range',
            attention.isEmpty
                ? 'None in your latest report'
                : '${attention.length} value${attention.length == 1 ? '' : 's'} '
                      'need attention',
          ),
          if (essentialMissing > 0)
            _factorRow(
              LucideIcons.flaskConical,
              FFColors.warning,
              'Essential tests missing',
              '$essentialMissing not in your reports yet — more data '
                  'makes this summary more complete',
            ),
          _factorRow(
            LucideIcons.calendarDays,
            FFColors.muted,
            'Latest report',
            '${fmtDate(p2s(latest['date']))}'
                '${stale ? ' — over a year old, a fresh checkup would update this' : ''}',
          ),
          if (attention.isNotEmpty) ...[
            const SectionTitle('Out-of-range values'),
            for (final v in attention)
              _valueRow(v, onTap: () => _openTest(v, latest)),
          ],
          _disclaimer(),
        ],
      ),
    );
  }

  Widget _factorRow(IconData icon, Color color, String title, String body) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: FFDesign.iconMd, color: color),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    body,
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _bioTile(String label, String value, String sub, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: FFColors.well,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: FFColors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: FFColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      );

  /// Range slider for a Warning row: track, lime healthy band,
  /// red marker at the value, lab-range caption below.
  Widget _warningSlider(Map<String, dynamic> v) {
    final val = asDouble(v['value'], double.nan);
    final lo = asDouble(v['low'], double.nan),
        hi = asDouble(v['high'], double.nan);
    if (val.isNaN || (lo.isNaN && hi.isNaN)) {
      return const SizedBox.shrink();
    }
    var min = lo.isNaN ? math.min(val, hi) : math.min(val, lo);
    var max = hi.isNaN ? math.max(val, lo) : math.max(val, hi);
    final pad = (max - min).abs() * 0.3 + 0.001;
    min -= pad;
    max += pad;
    double frac(double x) => ((x - min) / (max - min)).clamp(0.0, 1.0);
    final bandL = lo.isNaN ? 0.0 : frac(lo), bandR = hi.isNaN ? 1.0 : frac(hi);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(
        builder: (_, c) => SizedBox(
          height: 14,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 6,
                decoration: BoxDecoration(
                  color: FFColors.barTrack,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                ),
              ),
              Positioned(
                left: bandL * c.maxWidth,
                width: math.max(6, (bandR - bandL) * c.maxWidth),
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: FFColors.accent.withValues(alpha: .55),
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                ),
              ),
              Positioned(
                left: (frac(val) * c.maxWidth - 7).clamp(0, c.maxWidth - 14),
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    shape: BoxShape.circle,
                    border: Border.all(color: FFColors.bg, width: 2),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Graphical Warning row: name 13, value 24, status pill, slider.
  /// Tap opens the test detail (preserved).
  Widget _warningRow(
    Map<String, dynamic> v,
    Map<String, dynamic> latest,
    Map<String, dynamic>? prev,
  ) {
    final prevV = _prevValue(p2s(v['name']), prev);
    final cur = asDouble(v['value'], double.nan);
    final before = prevV == null
        ? double.nan
        : asDouble(prevV['value'], double.nan);
    final delta = (!cur.isNaN && !before.isNaN && cur != before)
        ? '${cur > before ? 'Up' : 'Down'} '
              '${(cur - before).abs().toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')} since previous'
        : '';
    return InkWell(
      onTap: () => _openTest(v, latest),
      borderRadius: BorderRadius.circular(FFDesign.radiusInner),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p2s(v['name']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                      Text(
                        [
                          if (p2s(v['rangeText']).isNotEmpty)
                            'Range ${v['rangeText']} ${v['unit'] ?? ''}'.trim(),
                          if (delta.isNotEmpty) delta,
                          if (v['verify'] == true) 'Check — unclear',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${v['displayValue'] ?? v['textValue'] ?? v['value'] ?? ''} ${v['unit'] ?? ''}'
                          .trim(),
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF450A0A),
                        borderRadius: BorderRadius.circular(
                          FFDesign.radiusPill,
                        ),
                        border: Border.all(
                          color: const Color(0xFFEF4444).withValues(alpha: .6),
                        ),
                      ),
                      child: Text(
                        p2Status(v) == 'Recorded'
                            ? p2s(v['textValue'], 'Out of range')
                            : p2Status(v),
                        maxLines: 1,
                        style: const TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: 11,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 2, top: 4),
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: FFDesign.iconSm,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
            _warningSlider(v),
          ],
        ),
      ),
    );
  }

  Widget _countTile(int count, String label, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              height: 1.1,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: FFColors.muted, fontSize: 12),
          ),
        ],
      ),
    ),
  );

  void _openEssentialMissingSheet() {
    final groups = <String, List<String>>{};
    for (final cat in p2Categories) {
      final missing = [
        for (final t in _missingIn(cat))
          if (t.$2) t.$1,
      ];
      if (missing.isNotEmpty) groups[cat] = missing;
    }
    showFFSheet(
      context,
      title: 'Essential tests missing',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'These important tests are not in your reports yet. '
            'Which tests you need depends on your history — ask your '
            'doctor before ordering any test.',
            style: TextStyle(color: FFColors.muted, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (final e in groups.entries)
            InkWell(
              onTap: () => _openCategory(e.key),
              borderRadius: BorderRadius.circular(FFDesign.radiusInner),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      _categoryIcon(e.key),
                      size: FFDesign.iconMd,
                      color: FFColors.accent,
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.key,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            e.value.join(' · '),
                            style: const TextStyle(
                              color: FFColors.muted,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: FFDesign.iconSm,
                      color: FFColors.muted,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Prototype Health Summary card (r24, lime tint): gauge, date,
  /// Biological Age / Speed of Aging estimate tiles, dashed factors
  /// button, Warning block (health alerts folded in), Within/Out
  /// count tiles, essential-missing pill.
  Widget _healthSummaryCard({
    required Map<String, dynamic> latest,
    required Map<String, dynamic>? prev,
    required int normal,
    required List<Map<String, dynamic>> attention,
    required bool stale,
  }) {
    final est = _bioAgeEstimate(normal, attention.length);
    var essentialMissing = 0;
    for (final cat in p2Categories) {
      essentialMissing += _missingIn(cat).where((t) => t.$2).length;
    }
    void openFactors() => _openFactorsSheet(
      normal: normal,
      attention: attention,
      latest: latest,
      essentialMissing: essentialMissing,
      stale: stale,
    );
    final hasWarning = attention.isNotEmpty || stale;
    final shownWarnings = _warningShowAll
        ? attention
        : attention.take(3).toList();
    final names = attention.take(3).map((v) => p2s(v['name'])).join(', ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [FFColors.accentSoft, FFColors.surface],
          stops: [0, 0.55],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: FFColors.accent.withValues(alpha: .35)),
      ),
      child: Column(
        children: [
          _healthGauge(normal, attention.length),
          const SizedBox(height: FFDesign.spaceXs),
          Text(
            'Last report date: ${fmtDate(p2s(latest['date']))}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: FFColors.muted,
              fontSize: 13,
              height: 1.3,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (est != null) ...[
            const SizedBox(height: FFDesign.spaceLg),
            Row(
              children: [
                _bioTile(
                  'Biological Age (est.)',
                  '${est.bioAge.toStringAsFixed(1)} yrs',
                  'Actual age ${est.age.round()} yrs',
                  openFactors,
                ),
                const SizedBox(width: FFDesign.spaceMd),
                _bioTile(
                  'Speed of Aging (est.)',
                  '${est.pace.toStringAsFixed(2)}×',
                  est.pace < 0.98
                      ? 'Slower than average'
                      : est.pace > 1.02
                      ? 'Faster than average'
                      : 'About average pace',
                  openFactors,
                ),
              ],
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          InkWell(
            onTap: openFactors,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            child: CustomPaint(
              foregroundPainter: _DashedBorderPainter(
                FFColors.accent.withValues(alpha: .55),
                FFDesign.fieldRadius,
              ),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: const Text(
                  'See affecting factors',
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    color: FFColors.accent2,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceLg),
          // Warning block — the old Health alerts card folded in.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: hasWarning ? const Color(0xFF2A1D05) : FFColors.well,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(
                color: hasWarning
                    ? FFColors.warning.withValues(alpha: .45)
                    : FFColors.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      hasWarning
                          ? LucideIcons.triangleAlert
                          : LucideIcons.circleCheck,
                      size: FFDesign.iconMd,
                      color: hasWarning ? FFColors.warning : FFColors.accent2,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Text(
                      hasWarning ? 'Warning' : 'All within range',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        color: hasWarning ? FFColors.warning : FFColors.accent2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  attention.isNotEmpty
                      ? '${attention.length} value${attention.length == 1 ? ' is' : 's are'} '
                            'out of range: $names'
                            '${attention.length > 3 ? ' and ${attention.length - 3} more' : ''}.'
                            '${attention.any(p2Significant) ? ' At least one is well outside the lab range — please discuss it with your doctor soon.' : ''}'
                            '${stale ? ' Your latest report is over a year old — a fresh checkup will give a current picture.' : ''}'
                      : stale
                      ? 'Your latest report is over a year old. A fresh '
                            'checkup will give a current picture — discuss '
                            'timing with your doctor.'
                      : 'No health alerts. Values in your latest report '
                            'are within the lab range.',
                  style: const TextStyle(fontSize: 14, height: 1.5),
                ),
                if (attention.isNotEmpty) ...[
                  if (_warningExpanded) ...[
                    const SizedBox(height: FFDesign.spaceXs),
                    for (final (i, v) in shownWarnings.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      _warningRow(v, latest, prev),
                    ],
                    if (attention.length > 3)
                      TextButton(
                        onPressed: () =>
                            setState(() => _warningShowAll = !_warningShowAll),
                        child: Text(
                          _warningShowAll
                              ? 'Show less'
                              : 'Show all ${attention.length}',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                  ],
                  TextButton(
                    onPressed: () => setState(() {
                      _warningExpanded = !_warningExpanded;
                      if (!_warningExpanded) _warningShowAll = false;
                    }),
                    child: Text(
                      _warningExpanded ? 'Read less' : 'Read more',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                  const Text(
                    'Educational only, not a diagnosis. Please discuss '
                    'abnormal values with your doctor.',
                    style: TextStyle(
                      color: FFColors.muted,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              _countTile(normal, 'Within Range', FFColors.accent2),
              const SizedBox(width: FFDesign.spaceMd),
              _countTile(
                attention.length,
                'Out of Range',
                const Color(0xFFFCA5A5),
              ),
            ],
          ),
          if (essentialMissing > 0) ...[
            const SizedBox(height: FFDesign.spaceMd),
            InkWell(
              onTap: _openEssentialMissingSheet,
              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF451A03),
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  border: Border.all(
                    color: FFColors.warning.withValues(alpha: .5),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.flaskConical,
                      size: FFDesign.iconSm,
                      color: FFColors.warning,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Flexible(
                      child: Text(
                        '$essentialMissing essential test${essentialMissing == 1 ? '' : 's'} missing',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: FFColors.warning,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: FFDesign.iconSm,
                      color: FFColors.warning,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _disclaimer() => const Padding(
    padding: EdgeInsets.only(top: 16),
    child: Text(
      p2HealthDisclaimer,
      style: TextStyle(
        color: FFColors.muted,
        fontSize: FFDesign.textCaption,
        height: 1.5,
      ),
    ),
  );
  Map<String, dynamic>? _prevValue(
    String name,
    Map<String, dynamic>? prevReport,
  ) {
    for (final v in _valuesOf(prevReport)) {
      if (p2s(v['name']).toLowerCase() == name.toLowerCase()) return v;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: FFColors.well,
            borderRadius: BorderRadius.circular(FFDesign.sheetRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              for (final (idx, seg) in ['Overview', 'Reports', 'Body'].indexed)
                Expanded(
                  flex: idx == 0
                      ? 85
                      : idx == 1
                      ? 140
                      : 75,
                  child: Padding(
                    padding: EdgeInsets.only(left: idx == 0 ? 0 : 4),
                    child: GestureDetector(
                      onTap: () => setState(() => _seg = seg),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 56),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _seg == seg
                              ? FFColors.surface2
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(
                            FFDesign.cardRadius,
                          ),
                        ),
                        child: Text(
                          seg == 'Overview'
                              ? 'Summary'
                              : seg == 'Reports'
                              ? 'Health Timeline'
                              : seg,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                            color: _seg == seg ? FFColors.text : FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_analyzing > 0) ...[
          const SizedBox(height: FFDesign.spaceMd),
          FFCard(
            child: Row(
              children: [
                const SizedBox(
                  width: FFDesign.iconSm,
                  height: FFDesign.iconSm,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Text(
                    _analyzing == 1
                        ? 'Analysing your report in the background — it will be added automatically.'
                        : 'Analysing $_analyzing reports in the background — they will be added automatically.',
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textBody,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: FFDesign.spaceXl),
        if (_seg == 'Body')
          widget.body ??
              const Text(
                'Your weight, measurements and photos are below.',
                style: TextStyle(color: FFColors.muted),
              )
        else if (_seg == 'Reports')
          _reportsSeg()
        else
          _overviewSeg(),
        // Clearance for the floating Add report button (48 high,
        // floating 40 above the bottom nav in the User shell) so it
        // never covers the last row/pill at the end of the scroll.
        const SizedBox(height: 112),
      ],
    );
  }

  // ---------- Vital Health Overview / categories / missed tests ----------
  static const _catalogue = <String, List<(String, bool)>>{
    'Blood Profile': [
      ('Hemoglobin', true),
      ('RBC Count', true),
      ('WBC Count', true),
      ('Platelet Count', true),
      ('ESR', false),
      ('Vitamin B12', false),
    ],
    'Diabetes': [
      ('HbA1c', true),
      ('Fasting Glucose', true),
      ('Postprandial Glucose', false),
      ('Insulin', false),
    ],
    'Cholesterol & Lipid': [
      ('Total Cholesterol', true),
      ('LDL Cholesterol', true),
      ('HDL Cholesterol', true),
      ('Triglycerides', true),
      ('VLDL Cholesterol', false),
    ],
    'Liver Function': [
      ('SGPT (ALT)', true),
      ('SGOT (AST)', true),
      ('Bilirubin Total', true),
      ('Alkaline Phosphatase', false),
      ('Albumin', false),
    ],
    'Kidney Function': [
      ('Creatinine', true),
      ('Urea', true),
      ('Uric Acid', false),
      ('eGFR', false),
      ('Sodium', false),
      ('Potassium', false),
    ],
    'Thyroid': [
      ('TSH', true),
      ('T3', false),
      ('T4', false),
      ('Free T4', false),
    ],
    'Vitamins & Minerals': [
      ('Vitamin D', true),
      ('Vitamin B12', true),
      ('Ferritin', false),
      ('Iron', false),
      ('Calcium', false),
    ],
    'Body & BMI': [
      ('BMI', true),
      ('Weight', false),
      ('Body Fat', false),
      ('Waist', false),
    ],
    'Heart': [
      ('Blood Pressure', true),
      ('Resting Heart Rate', false),
      ('ECG', false),
      ('CRP', false),
    ],
    'Other Tests': [
      ('Urine Routine', false),
      ('Testosterone', false),
      ('Prolactin', false),
    ],
  };

  IconData _categoryIcon(String cat) => switch (cat) {
    'Blood Profile' => LucideIcons.droplets,
    'Diabetes' => LucideIcons.candy,
    'Cholesterol & Lipid' => LucideIcons.layers,
    'Liver Function' => LucideIcons.leaf,
    'Kidney Function' => LucideIcons.bean,
    'Thyroid' => LucideIcons.zap,
    'Vitamins & Minerals' => LucideIcons.magnet,
    'Body & BMI' => LucideIcons.scale,
    'Heart' => LucideIcons.heartPulse,
    _ => LucideIcons.layoutGrid,
  };

  String _normTest(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  bool _testPresent(String name, Set<String> present) {
    final n = _normTest(name);
    if (present.contains(n)) return true;
    // Alias tolerant: HbA1c, SGPT (ALT) vs ALT, LDL Cholesterol vs LDL.
    final core = n
        .replaceAll('cholesterol', '')
        .replaceAll('count', '')
        .replaceAll('total', '');
    return present.any((p) {
      final pc = p
          .replaceAll('cholesterol', '')
          .replaceAll('count', '')
          .replaceAll('total', '');
      return core.isNotEmpty &&
          pc.isNotEmpty &&
          (pc.contains(core) || core.contains(pc));
    });
  }

  /// Latest value per test name across all reports, grouped by category.
  Map<String, List<Map<String, dynamic>>> _latestByCategory() {
    final seen = <String>{};
    final out = <String, List<Map<String, dynamic>>>{};
    for (final r in reports) {
      for (final v in _valuesOf(r)) {
        final key = _normTest(p2s(v['name']));
        if (key.isEmpty || seen.contains(key)) continue;
        seen.add(key);
        out.putIfAbsent(p2ValueCategory(v), () => []).add({
          ...v,
          '_report': r,
          '_date': r['date'],
        });
      }
    }
    return out;
  }

  Set<String> get _presentTests => {
    for (final r in reports)
      for (final v in _valuesOf(r)) _normTest(p2s(v['name'])),
  };

  List<(String, bool)> _missingIn(String cat) {
    final present = _presentTests;
    return [
      for (final t in _catalogue[cat] ?? const <(String, bool)>[])
        if (!_testPresent(t.$1, present)) t,
    ];
  }

  String _agoLabel(String date) {
    try {
      final days = DateTime.now().difference(parseKey(date)).inDays;
      if (days <= 0) return 'Today';
      if (days == 1) return 'Yesterday';
      if (days < 30) return '$days days ago';
      if (days < 365) return '${(days / 30).floor()} mo ago';
      return '${(days / 365).floor()} yr ago';
    } catch (_) {
      return fmtDate(date);
    }
  }

  Widget _categoryTile(String cat, List<Map<String, dynamic>> values) {
    final within = values.where(p2IsNormal).length;
    final out = values.where(p2IsAttention).length;
    final latestDate = values.isEmpty
        ? ''
        : values
              .map((v) => p2s(v['_date']))
              .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    return InkWell(
      onTap: () => _openCategory(cat),
      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      child: Container(
        padding: const EdgeInsets.all(FFDesign.cardPadding),
        decoration: BoxDecoration(
          color: FFColors.surface,
          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
          border: Border.all(color: FFColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: FFColors.accentSoft2,
                  child: Icon(
                    _categoryIcon(cat),
                    size: FFDesign.iconMd,
                    color: FFColors.accent,
                  ),
                ),
                if (out > 0)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF451A03),
                          borderRadius: BorderRadius.circular(
                            FFDesign.radiusPill,
                          ),
                        ),
                        child: Text(
                          '$out out of Range',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.warning,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              cat,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              values.isEmpty ? 'No data yet' : _agoLabel(latestDate),
              style: const TextStyle(
                color: FFColors.muted,
                fontSize: FFDesign.textCaption,
              ),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            if (values.isEmpty)
              const Text(
                'Upload report',
                style: TextStyle(
                  color: FFColors.accent,
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w800,
                ),
              )
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                child: Row(
                  children: [
                    if (within > 0)
                      Expanded(
                        flex: within,
                        child: Container(height: 6, color: FFColors.accent),
                      ),
                    if (out > 0)
                      Expanded(
                        flex: out,
                        child: Container(height: 6, color: FFColors.warning),
                      ),
                    if (within == 0 && out == 0)
                      Expanded(
                        child: Container(height: 6, color: FFColors.well),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                out == 0 && within > 0
                    ? 'All in range'
                    : '$within in · $out out',
                style: const TextStyle(
                  color: FFColors.muted,
                  fontSize: FFDesign.textCaption,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _vitalGrid() {
    final byCat = _latestByCategory();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Vital Health Overview'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.05,
          children: [
            for (final cat in p2Categories)
              _categoryTile(cat, byCat[cat] ?? const []),
          ],
        ),
      ],
    );
  }

  Widget _missedSections() {
    final essential = <String, List<(String, bool)>>{};
    final nonEssential = <String, List<(String, bool)>>{};
    var essentialCount = 0, nonCount = 0;
    for (final cat in p2Categories) {
      final missing = _missingIn(cat);
      final e = missing.where((t) => t.$2).toList();
      final n = missing.where((t) => !t.$2).toList();
      if (e.isNotEmpty) {
        essential[cat] = e;
        essentialCount += e.length;
      }
      if (n.isNotEmpty) {
        nonEssential[cat] = n;
        nonCount += n.length;
      }
    }
    Widget section(
      String title,
      String sub,
      Map<String, List<(String, bool)>> groups,
    ) {
      if (groups.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(title),
          Text(
            sub,
            style: const TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textCaption,
              height: 1.45,
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceMd,
            runSpacing: FFDesign.spaceMd,
            children: [
              for (final e in groups.entries)
                InkWell(
                  onTap: () => _openCategory(e.key),
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  child: Container(
                    width: 160,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: FFColors.surface,
                      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                      border: Border.all(color: FFColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _categoryIcon(e.key),
                          size: FFDesign.iconMd,
                          color: FFColors.accent,
                        ),
                        const SizedBox(height: FFDesign.spaceSm),
                        Text(
                          e.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${e.value.length} test${e.value.length == 1 ? '' : 's'} missing',
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        section(
          'Missed but essential ($essentialCount)',
          'Some important tests are missing from your reports. Testing them can provide deeper insights.',
          essential,
        ),
        section(
          'Missed but non-essential ($nonCount)',
          'The following tests are not mandatory, but they can improve your insights.',
          nonEssential,
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Text(
          'Which tests you need depends on your history — ask your doctor before ordering any test.',
          style: TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textCaption,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  void _openCategory(String cat) {
    final values = _latestByCategory()[cat] ?? const [];
    final within = values.where(p2IsNormal).length;
    final out = values.where(p2IsAttention).length;
    final unknown = values.length - within - out;
    final missing = _missingIn(cat);
    var irregularOnly = false;
    showFFSheet(
      context,
      title: cat,
      child: StatefulBuilder(
        builder: (c, setLocal) {
          final shown = irregularOnly
              ? values.where(p2IsAttention).toList()
              : values;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                child: Row(
                  children: [
                    if (within > 0)
                      Expanded(
                        flex: within,
                        child: Container(height: 8, color: FFColors.accent),
                      ),
                    if (out > 0)
                      Expanded(
                        flex: out,
                        child: Container(height: 8, color: FFColors.warning),
                      ),
                    if (unknown > 0)
                      Expanded(
                        flex: unknown,
                        child: Container(height: 8, color: FFColors.well),
                      ),
                    if (values.isEmpty)
                      Expanded(
                        child: Container(height: 8, color: FFColors.well),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: FFCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(
                            '$within',
                            style: const TextStyle(
                              fontSize: FFDesign.textSection,
                              fontWeight: FontWeight.w800,
                              color: FFColors.accent2,
                            ),
                          ),
                          const Text(
                            'Within Range',
                            style: TextStyle(
                              color: FFColors.muted,
                              fontSize: FFDesign.textCaption,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: FFCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(
                            '$out',
                            style: const TextStyle(
                              fontSize: FFDesign.textSection,
                              fontWeight: FontWeight.w800,
                              color: FFColors.warning,
                            ),
                          ),
                          const Text(
                            'Out of Range',
                            style: TextStyle(
                              color: FFColors.muted,
                              fontSize: FFDesign.textCaption,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              FFCard(
                padding: const EdgeInsets.all(FFDesign.cardPadding),
                child: Text(
                  values.isEmpty
                      ? 'No results yet — upload a report with $cat tests to see them here.'
                      : out > 0
                      ? 'Needs attention — $out value${out == 1 ? '' : 's'} outside the lab range. Please discuss with your doctor.'
                      : within > 0
                      ? 'Healthy — all judged values are within the lab range.'
                      : 'Results saved — no lab range to judge these values against.',
                  style: const TextStyle(
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (out > 0)
                Material(
                  type: MaterialType.transparency,
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Show only irregular values ($out)'),
                    value: irregularOnly,
                    onChanged: (v) => setLocal(() => irregularOnly = v),
                  ),
                ),
              const SizedBox(height: FFDesign.spaceSm),
              if (shown.isEmpty && values.isNotEmpty)
                const Text(
                  'No irregular values.',
                  style: TextStyle(color: FFColors.muted),
                ),
              for (final v in shown)
                FFCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: _valueRow(
                    v,
                    showBar: true,
                    onTap: () => _openTest(
                      v,
                      (v['_report'] as Map<String, dynamic>?) ?? reports.first,
                    ),
                  ),
                ),
              if (missing.isNotEmpty) ...[
                const SectionTitle('Not in your reports yet'),
                Wrap(
                  spacing: FFDesign.spaceSm,
                  runSpacing: FFDesign.spaceSm,
                  children: [
                    for (final t in missing)
                      Chip(
                        label: Text(
                          t.$2 ? '${t.$1} · essential' : t.$1,
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              _disclaimer(),
            ],
          );
        },
      ),
    );
  }

  Widget _overviewSeg() {
    final rs = reports;
    if (rs.isEmpty) {
      final me = store.me;
      final weights =
          store.list('weights').where((w) => w['phone'] == store.phone).toList()
            ..sort((a, b) => p2s(a['date']).compareTo(p2s(b['date'])));
      final weightKg = weights.isNotEmpty
          ? asDouble(weights.last['kg'])
          : asDouble(me?['weightKg']);
      final bmi = p2Bmi(asDouble(me?['heightCm']), weightKg);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Medical reports'),
                const SizedBox(height: FFDesign.spaceMd),
                const Text(
                  'Understand your medical reports',
                  style: TextStyle(
                    fontSize: FFDesign.textSection,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                for (final (n, t) in [
                  (
                    '1',
                    'Tap Add Document and upload the full report — PDF, scanned pages or photos.',
                  ),
                  (
                    '2',
                    'Values are read exactly as printed, with the lab range.',
                  ),
                  (
                    '3',
                    'Understand them in simple words and track trends over time.',
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: FFColors.accentSoft2,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            n,
                            style: const TextStyle(
                              color: FFColors.accent2,
                              fontWeight: FontWeight.w800,
                              fontSize: FFDesign.textBody,
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Expanded(
                          child: Text(t, style: const TextStyle(height: 1.5)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (bmi != null) ...[
            const SectionTitle('BMI today'),
            FFCard(
              child: Row(
                children: [
                  Text(
                    bmi.toStringAsFixed(1),
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p2BmiLabel(bmi),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'From your height and latest weight (${weightKg.toStringAsFixed(1)} kg).',
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          _vitalGrid(),
          _missedSections(),
          _disclaimer(),
        ],
      );
    }
    final latest = rs.first;
    final values = _valuesOf(latest);
    final prev = rs.length > 1 ? rs[1] : null;
    final attention = values.where(p2IsAttention).toList();
    final normal = values.where(p2IsNormal).length;
    // Auto-expand categories that need attention (once per latest report).
    if (_expandedFor != '${latest['id']}') {
      _expandedFor = '${latest['id']}';
      _expanded
        ..clear()
        ..addAll({for (final v in attention) p2ValueCategory(v)});
    }
    final numeric = values
        .where((v) => !asDouble(v['value'], double.nan).isNaN)
        .toList();
    final names = <String>{for (final v in numeric) p2s(v['name'])}.toList();
    final selectedName = names.contains(_selectedTest)
        ? _selectedTest!
        : (attention.where((v) => names.contains(p2s(v['name']))).firstOrNull !=
                  null
              ? p2s(
                  attention.firstWhere(
                    (v) => names.contains(p2s(v['name'])),
                  )['name'],
                )
              : names.firstOrNull);
    final selected = selectedName == null
        ? null
        : numeric.firstWhere((v) => p2s(v['name']) == selectedName);
    final history = selectedName == null
        ? const <Map<String, dynamic>>[]
        : p2TestHistory(rs, selectedName);
    final verdicts = prev == null
        ? const <Map<String, dynamic>>[]
        : p2CompareVerdicts(_valuesOf(prev), values);
    final stale = p2IsStale(p2s(latest['date']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Health Summary — exact prototype card; health alerts are
        // folded into its Warning block (no separate alerts card,
        // no 4-stat row).
        _healthSummaryCard(
          latest: latest,
          prev: prev,
          normal: normal,
          attention: attention,
          stale: stale,
        ),
        _vitalGrid(),
        _missedSections(),
        // Selected test trend
        if (selected != null) ...[
          const SectionTitle('Test trend'),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  alignment: Alignment.centerLeft,
                  initialValue: selectedName,
                  decoration: const InputDecoration(labelText: 'Select test'),
                  items: [
                    for (final n in names)
                      DropdownMenuItem(
                        value: n,
                        child: Text(
                          n,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _selectedTest = v),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${selected['displayValue'] ?? selected['value']} ${selected['unit'] ?? ''}'
                            .trim(),
                        style: const TextStyle(
                          fontSize: FFDesign.textTitle,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _statusPill(selected),
                  ],
                ),
                if (p2s(selected['rangeText']).isNotEmpty)
                  Text(
                    'Lab range: ${selected['rangeText']} ${selected['unit'] ?? ''}',
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textCaption,
                    ),
                  ),
                _P2RangeBar(selected),
                const SizedBox(height: FFDesign.spaceMd),
                Text(
                  p2TestInfo(
                    p2s(selected['name']),
                    p2ValueCategory(selected),
                  )['measures']!,
                  style: const TextStyle(
                    color: FFColors.muted,
                    height: 1.5,
                    fontSize: FFDesign.textBody,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _P2TrendChart(
                  [for (final h in history) asDouble(h['value'], double.nan)]
                      .where((e) => !e.isNaN)
                      .toList(),
                  low: asDouble(selected['low'], double.nan).isNaN
                      ? null
                      : asDouble(selected['low']),
                  high: asDouble(selected['high'], double.nan).isNaN
                      ? null
                      : asDouble(selected['high']),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                const Text(
                  'Shaded band = lab range. Latest 6 results:',
                  style: TextStyle(
                    color: FFColors.muted,
                    fontSize: FFDesign.textCaption,
                  ),
                ),
                for (final h in history.reversed.take(6))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            fmtDate(p2s(h['date'])),
                            style: const TextStyle(
                              color: FFColors.muted,
                              fontSize: FFDesign.textBody,
                            ),
                          ),
                        ),
                        Text(
                          '${h['displayValue'] ?? h['value']} ${h['unit'] ?? ''}'
                              .trim(),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        _statusPill(h),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        // Since previous report
        if (prev != null) ...[
          const SectionTitle('Since previous report'),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (verdicts.isEmpty)
                  const Text(
                    'No common values to compare yet.',
                    style: TextStyle(color: FFColors.muted, height: 1.5),
                  ),
                for (final v in verdicts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(
                          v['verdict'] == 'improved'
                              ? LucideIcons.trendingDown
                              : v['verdict'] == 'worsened'
                              ? LucideIcons.trendingUp
                              : LucideIcons.check,
                          size: FFDesign.iconSm,
                          color: v['verdict'] == 'improved'
                              ? FFColors.accent2
                              : v['verdict'] == 'worsened'
                              ? FFColors.warning
                              : FFColors.muted,
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: Text(
                            p2VerdictText(v),
                            style: const TextStyle(
                              height: 1.45,
                              fontSize: FFDesign.textBody,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        // Latest insights
        const SectionTitle('Latest insights'),
        p2InsightsCard(
          p2ReportInsights(latest, previousValues: _valuesOf(prev)),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        ffFullBtn(
          OutlinedButton(
            style: ffSecondaryStyle(),
            onPressed: () => _openReport(latest),
            child: ffBtnText('Open latest report'),
          ),
        ),
        // Recent reports
        SectionTitle(
          'Recent reports',
          action: TextButton(
            onPressed: () => setState(() => _seg = 'Reports'),
            child: const Text('View all', maxLines: 1),
          ),
        ),
        for (final r in rs.take(3)) _reportRow(r),
        _disclaimer(),
      ],
    );
  }

  Widget _reportRow(Map<String, dynamic> r) {
    final values = _valuesOf(r);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FFCard(
        onTap: () => _openReport(r),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Color(0xFF3A2410),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.flaskConical,
                size: 26,
                color: FFColors.warning,
              ),
            ),
            const SizedBox(width: FFDesign.spaceLg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p2s(r['title']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: FFDesign.textSection,
                    ),
                  ),
                  Text(
                    '${fmtDate(p2s(r['date']))}'
                    '${p2s(r['lab']).isEmpty ? '' : ' · ${r['lab']}'} · ${p2ReportType(r)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textCaption,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            FFDesign.radiusPill,
                          ),
                          child: LinearProgressIndicator(
                            value: values.isEmpty
                                ? 0
                                : values.where(p2IsNormal).length /
                                      values.length,
                            minHeight: 6,
                            backgroundColor: const Color(0xFFF87171),
                            color: FFColors.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Flexible(
                        child: Text(
                          '${values.length} results · ${values.where(p2IsAttention).length} out',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(LucideIcons.chevronRight, color: FFColors.muted),
          ],
        ),
      ),
    );
  }

  Widget _reportsSeg() {
    final rs = reports;
    final sorted = [...rs]
      ..sort(
        (a, b) => _sortByUpload
            ? p2s(b['createdAt']).compareTo(p2s(a['createdAt']))
            : p2s(b['date']).compareTo(p2s(a['date'])),
      );
    final filtered = _filter == 'All'
        ? sorted
        : sorted.where((r) => p2ReportType(r) == _filter).toList();
    final earlier =
        rs.where((r) => r['id'] == _cmpEarlierId).firstOrNull ??
        (rs.length > 1 ? rs[1] : null);
    final later =
        rs.where((r) => r['id'] == _cmpLaterId).firstOrNull ?? rs.firstOrNull;
    final verdicts =
        (earlier == null || later == null || earlier['id'] == later['id'])
        ? const <Map<String, dynamic>>[]
        : p2CompareVerdicts(_valuesOf(earlier), _valuesOf(later));
    DropdownButtonFormField<String> reportPicker(
      String label,
      Map<String, dynamic>? value,
      void Function(String?) onChanged,
    ) => DropdownButtonFormField<String>(
      isExpanded: true,
      alignment: Alignment.centerLeft,
      initialValue: value?['id'] as String?,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final r in rs)
          DropdownMenuItem(
            value: '${r['id']}',
            child: Text(
              '${r['title']} · ${fmtDate(p2s(r['date']))}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: GestureDetector(
                onTap: () {
                  final i = p2ReportFilters.indexOf(_filter);
                  setState(
                    () => _filter =
                        p2ReportFilters[(i + 1) % p2ReportFilters.length],
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.well,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _filter == 'All' ? 'Filters' : _filter,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      const Icon(
                        LucideIcons.slidersHorizontal,
                        size: FFDesign.iconMd,
                        color: FFColors.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Flexible(
              child: GestureDetector(
                onTap: () => setState(() => _sortByUpload = !_sortByUpload),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.well,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _sortByUpload ? 'Upload Date' : 'Report Date',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      const Icon(
                        LucideIcons.chevronDown,
                        size: FFDesign.iconMd,
                        color: FFColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceLg),
        Text(
          '${filtered.length} report${filtered.length == 1 ? '' : 's'} · newest first · private, only you',
          style: const TextStyle(
            color: FFColors.muted,
            fontSize: FFDesign.textBody,
          ),
        ),
        const SizedBox(height: FFDesign.spaceLg),
        if (rs.isEmpty)
          EmptyState(
            icon: LucideIcons.heartPulse,
            title: 'No medical reports yet',
            body: 'Tap Add Document to upload a blood test or health report. Values show exactly as printed, in simple words.',
          )
        else if (filtered.isEmpty)
          Text(
            'No $_filter reports yet.',
            style: const TextStyle(color: FFColors.muted, height: 1.5),
          )
        else
          for (var i = 0; i < filtered.length; i++) ...[
            if (i == 0 ||
                p2s(filtered[i]['date']).substring(0, 4) !=
                    p2s(filtered[i - 1]['date']).substring(0, 4))
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 14, bottom: 10),
                child: Text(
                  p2s(filtered[i]['date']).length >= 4
                      ? p2s(filtered[i]['date']).substring(0, 4)
                      : 'Reports',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            _reportRow(filtered[i]),
          ],
        if (rs.length > 1) ...[
          const SectionTitle('Compare two reports'),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                reportPicker(
                  'Earlier report',
                  earlier,
                  (v) => setState(() => _cmpEarlierId = v),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                reportPicker(
                  'Later report',
                  later,
                  (v) => setState(() => _cmpLaterId = v),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (earlier?['id'] == later?['id'])
                  const Text(
                    'Pick two different reports to compare.',
                    style: TextStyle(color: FFColors.muted, height: 1.5),
                  )
                else if (verdicts.isEmpty)
                  const Text(
                    'No common values to compare yet.',
                    style: TextStyle(color: FFColors.muted, height: 1.5),
                  )
                else
                  for (final v in verdicts)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Text(
                        p2VerdictText(v),
                        style: const TextStyle(
                          height: 1.45,
                          fontSize: FFDesign.textBody,
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
        _disclaimer(),
      ],
    );
  }

  // ---------- Report detail ----------
  void _openReport(Map<String, dynamic> r) {
    showFFSheet(
      context,
      title: p2s(r['title']),
      child: StatefulBuilder(
        builder: (c, setLocal) {
          final values = _valuesOf(r);
          final prev = _previousOf(r);
          final ins = p2ReportInsights(r, previousValues: _valuesOf(prev));
          final files = [
            for (final f in (r['files'] as List? ?? const [])) '$f',
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${fmtDate(p2s(r['date']))}'
                '${p2s(r['lab']).isEmpty ? '' : ' · ${r['lab']}'} · ${p2ReportType(r)}',
                style: const TextStyle(color: FFColors.muted),
              ),
              if (p2s(r['notes']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    p2s(r['notes']),
                    style: const TextStyle(height: 1.5),
                  ),
                ),
              const SizedBox(height: FFDesign.spaceLg),
              Row(
                children: [
                  Expanded(
                    child: _stat(
                      '${values.where((v) => p2Status(v) == 'Normal' || p2IsNormal(v)).length}',
                      'Normal',
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Expanded(
                    child: _stat(
                      '${values.where((v) => p2Status(v) == 'High').length}',
                      'High',
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Expanded(
                    child: _stat(
                      '${values.where((v) => p2Status(v) == 'Low').length}',
                      'Low',
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Expanded(child: _stat('${values.length}', 'Total')),
                ],
              ),
              const SectionTitle('Documents'),
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (files.isEmpty)
                      const Text(
                        'No documents attached to this report.',
                        style: TextStyle(color: FFColors.muted, height: 1.5),
                      ),
                    for (final f in files)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.clipboardList,
                              size: FFDesign.iconSm,
                              color: FFColors.accent2,
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Expanded(
                              child: Text(
                                f,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (values.any(p2IsAttention)) ...[
                const SectionTitle('Needs Attention'),
                FFCard(
                  child: Column(
                    children: [
                      for (final v in values.where(p2IsAttention))
                        _valueRow(
                          v,
                          showBar: true,
                          previous: _prevValue(p2s(v['name']), prev),
                          onTap: () => _openTest(v, r),
                        ),
                    ],
                  ),
                ),
              ],
              _vitalGrid(),
              const SectionTitle('Complete analysis'),
              if (values.isEmpty)
                const Text(
                  'No values were read from this report yet.',
                  style: TextStyle(color: FFColors.muted, height: 1.5),
                ),
              for (final cat in p2CategoryOrder(values)) ...[
                Text(
                  cat,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                FFCard(
                  child: Column(
                    children: [
                      for (final v in values.where(
                        (e) => p2ValueCategory(e) == cat,
                      ))
                        _valueRow(
                          v,
                          showBar: true,
                          previous: _prevValue(p2s(v['name']), prev),
                          onTap: () => _openTest(v, r),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
              ],
              p2InsightsCard(ins),
              const SizedBox(height: FFDesign.spaceLg),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: ffSecondaryStyle(),
                      icon: const Icon(
                        LucideIcons.pencil,
                        size: FFDesign.iconSm,
                      ),
                      label: ffBtnText('Edit details'),
                      onPressed: () => _editReport(r, () => setLocal(() {})),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: ffSecondaryStyle(),
                      icon: const Icon(
                        LucideIcons.refreshCw,
                        size: FFDesign.iconSm,
                      ),
                      label: ffBtnText('Refresh'),
                      onPressed: () {
                        r['insights'] = p2BuildInsights(
                          values: values,
                          summary: p2s(r['summary']),
                          doctorQuestions: [
                            for (final q
                                in (r['doctorQuestions'] as List? ?? const []))
                              '$q',
                          ],
                          previousValues: _valuesOf(prev),
                        );
                        store.save();
                        setLocal(() {});
                        toast(c, 'Insights refreshed.');
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              ffFullBtn(
                OutlinedButton(
                  style: ffDangerStyle(),
                  onPressed: () async {
                    if (await ffConfirm(
                      c,
                      title: 'Delete this report?',
                      body: 'This report, its values and insights will be removed. This cannot be undone.',
                      confirm: 'Delete',
                    )) {
                      (store.db['medicalReports'] as List).remove(r);
                      store.save();
                      if (c.mounted) Navigator.pop(c);
                      if (mounted) setState(() {});
                    }
                  },
                  child: ffBtnText('Delete report'),
                ),
              ),
              _disclaimer(),
            ],
          );
        },
      ),
    );
  }

  void _editReport(Map<String, dynamic> r, VoidCallback refresh) {
    final title = TextEditingController(text: p2s(r['title']));
    final lab = TextEditingController(text: p2s(r['lab']));
    final notes = TextEditingController(text: p2s(r['notes']));
    var date = p2s(r['date']).isEmpty ? todayKey() : p2s(r['date']);
    var type = p2ReportType(r);
    var error = '';
    showFFSheet(
      context,
      title: 'Edit details',
      child: StatefulBuilder(
        builder: (c, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Values and lab ranges stay read-only, exactly as printed. Only these details can change.',
              style: TextStyle(
                color: FFColors.muted,
                fontSize: FFDesign.textBody,
                height: 1.5,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: title,
              decoration: const InputDecoration(labelText: 'Report title'),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            DropdownButtonFormField<String>(
              isExpanded: true,
              alignment: Alignment.centerLeft,
              initialValue: type,
              decoration: const InputDecoration(labelText: 'Report type'),
              items: [
                for (final t in p2ReportFilters.skip(1))
                  DropdownMenuItem(value: t, child: Text(t, maxLines: 1)),
              ],
              onChanged: (v) => setLocal(() => type = v ?? type),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            ffDateRow(
              start: OutlinedButton(
                style: ffSecondaryStyle(),
                onPressed: () async {
                  final d = await showDatePicker(
                    context: c,
                    initialDate: parseKey(date),
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setLocal(() => date = dateKey(d));
                },
                child: ffBtnText(fmtDate(date)),
              ),
              end: TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: lab,
                decoration: const InputDecoration(labelText: 'Lab (optional)'),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notes (optional, private)',
              ),
            ),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: const TextStyle(
                    color: FFColors.danger,
                    fontSize: FFDesign.textBody,
                  ),
                ),
              ),
            const SizedBox(height: FFDesign.spaceLg),
            ffFullBtn(
              FilledButton(
                style: ffPrimaryStyle(),
                onPressed: () {
                  if (title.text.trim().isEmpty) {
                    setLocal(() => error = 'Add a report title.');
                    return;
                  }
                  r['title'] = title.text.trim();
                  r['lab'] = lab.text.trim();
                  r['notes'] = notes.text.trim();
                  r['date'] = date;
                  r['type'] = type;
                  store.save();
                  refresh();
                  if (mounted) setState(() {});
                  Navigator.pop(c);
                  toast(context, 'Details updated.');
                },
                child: ffBtnText('Save details'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- Test detail ----------
  void _openTest(Map<String, dynamic> v, Map<String, dynamic> report) {
    final history = p2TestHistory(reports, p2s(v['name']));
    final prev = _prevValue(p2s(v['name']), _previousOf(report));
    final verdict = prev == null
        ? null
        : p2CompareVerdicts([prev], [v]).firstOrNull;
    final info = p2TestInfo(p2s(v['name']), p2ValueCategory(v));
    showFFSheet(
      context,
      title: p2s(v['name']),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${v['displayValue'] ?? v['textValue'] ?? v['value'] ?? ''} ${v['unit'] ?? ''}'
                      .trim(),
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _statusPill(v),
            ],
          ),
          Text(
            '${fmtDate(p2s(report['date']))} · ${report['title']}'
            '${p2s(v['source']).isEmpty ? '' : ' · Source: ${v['source']}'}',
            style: const TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textCaption,
            ),
          ),
          if (p2s(v['rangeText']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Lab range: ${v['rangeText']} ${v['unit'] ?? ''} (exactly as printed)',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          _P2RangeBar(v),
          if (prev != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Previous: ${prev['displayValue'] ?? prev['textValue'] ?? prev['value']} '
                '${prev['unit'] ?? ''}'
                '${verdict == null ? '' : ' · ${verdict['direction']} · ${verdict['verdict']}'
                          '${verdict['significant'] == true ? ' · significant change' : ''}'}',
                style: const TextStyle(height: 1.5),
              ),
            ),
          for (final (head, body) in [
            ('What this measures', info['measures']!),
            ('What it may indicate', info['mayIndicate']!),
            ('Factors that can affect it', info['factors']!),
            ('Follow up', info['followUp']!),
          ]) ...[
            _p2InsHead(head),
            Text(
              body,
              style: const TextStyle(
                color: FFColors.muted,
                height: 1.55,
                fontSize: FFDesign.textBody,
              ),
            ),
          ],
          if (p2s(v['explanation']).isNotEmpty) ...[
            _p2InsHead('From your report reading'),
            Text(
              p2s(v['explanation']),
              style: const TextStyle(
                color: FFColors.muted,
                height: 1.55,
                fontSize: FFDesign.textBody,
              ),
            ),
          ],
          const SectionTitle('History'),
          FFCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _P2TrendChart(
                  [for (final h in history) asDouble(h['value'], double.nan)]
                      .where((e) => !e.isNaN)
                      .toList(),
                  low: asDouble(v['low'], double.nan).isNaN
                      ? null
                      : asDouble(v['low']),
                  high: asDouble(v['high'], double.nan).isNaN
                      ? null
                      : asDouble(v['high']),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                const Text(
                  'Shaded band = lab range. Latest 6 results:',
                  style: TextStyle(
                    color: FFColors.muted,
                    fontSize: FFDesign.textCaption,
                  ),
                ),
                for (final h in history.reversed.take(6))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            fmtDate(p2s(h['date'])),
                            style: const TextStyle(
                              color: FFColors.muted,
                              fontSize: FFDesign.textBody,
                            ),
                          ),
                        ),
                        Text(
                          '${h['displayValue'] ?? h['textValue'] ?? h['value']} ${h['unit'] ?? ''}'
                              .trim(),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        _statusPill(h),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          _disclaimer(),
        ],
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

// ---------- own plans + medication/supplements ----------
String p2DemoType(String url) {
  final u = url.trim().toLowerCase();
  if (u.isEmpty) return '';
  if (u.startsWith('assets/exercises/media/')) return 'bundled_animation';
  if (u.contains('youtube.com') || u.contains('youtu.be')) return 'youtube';
  if (u.contains('.gif')) return 'gif';
  if (RegExp(r'\.(mp4|mov|webm)(\?|#|$)').hasMatch(u)) return 'video';
  return 'image';
}

/// One exercise being built in the user's own workout plan — same
/// shape the trainer builder produces, so the record player, plan
/// chips and prescription labels all read it unchanged:
/// sets: [{kg, reps, done}], setDetails: [{weight, reps}], rest (sec),
/// instructions, demo/demoType/demoUrl.
class _P2ExDraft {
  _P2ExDraft({
    String name = '',
    String rest = '60s',
    String instructions = '',
    this.demoType = '',
    String demoUrl = '',
    List<({String kg, String reps})>? sets,
  }) : name = TextEditingController(text: name),
       rest = TextEditingController(text: rest),
       instructions = TextEditingController(text: instructions),
       demoUrl = TextEditingController(text: demoUrl),
       sets =
           (sets ??
                   const [
                     (kg: '', reps: '10'),
                     (kg: '', reps: '10'),
                     (kg: '', reps: '10'),
                   ])
               .map(
                 (s) => (
                   kg: TextEditingController(text: s.kg),
                   reps: TextEditingController(text: s.reps),
                 ),
               )
               .toList();
  final TextEditingController name, rest, instructions, demoUrl;
  String demoType;
  final List<({TextEditingController kg, TextEditingController reps})> sets;
  void dispose() {
    name.dispose();
    rest.dispose();
    instructions.dispose();
    demoUrl.dispose();
    for (final s in sets) {
      s.kg.dispose();
      s.reps.dispose();
    }
  }
}

int _p2RestSeconds(String rest) {
  final n = double.tryParse(RegExp(r'[\d.]+').firstMatch(rest)?.group(0) ?? '');
  if (n == null || n <= 0) return 60;
  return (rest.contains('min') ? n * 60 : n).round().clamp(5, 600).toInt();
}

String? _p2YoutubeId(String url) => RegExp(
  r'(?:(?:[a-z]+\.)?youtube(?:-nocookie)?\.com/(?:watch\?[^#]*v=|shorts/|embed/|live/|v/)|youtu\.be/)([A-Za-z0-9_-]{6,})',
  caseSensitive: false,
).firstMatch(url.trim())?.group(1);

class _P2MealDraft {
  _P2MealDraft({
    String title = '',
    String time = '08:00',
    String alternative = '',
    List<Map<String, dynamic>>? items,
  }) : title = TextEditingController(text: title),
       time = TextEditingController(text: time),
       alternative = TextEditingController(text: alternative),
       items = items ?? [];
  final TextEditingController title, time, alternative;
  final List<Map<String, dynamic>> items;
  void dispose() {
    title.dispose();
    time.dispose();
    alternative.dispose();
  }
}

class _P2SuppDraft {
  _P2SuppDraft([Map<String, dynamic>? m])
    : name = TextEditingController(text: p2s(m?['name'])),
      dose = TextEditingController(text: p2s(m?['dose'])),
      note = TextEditingController(text: p2s(m?['note'])),
      instruction = p2s(m?['instruction'], 'After food'),
      times = (m?['times'] as List? ?? const ['09:00'])
          .map((e) => '$e')
          .toList(),
      days =
          (m?['days'] as List? ??
                  const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
              .map((e) => '$e')
              .toList(),
      startDate = p2s(m?['startDate']),
      endDate = p2s(m?['endDate']),
      active = m?['active'] != false,
      id = p2s(m?['id']);
  final TextEditingController name, dose, note;
  String instruction, startDate, endDate, id;
  List<String> times, days;
  bool active;
  void dispose() {
    name.dispose();
    dose.dispose();
    note.dispose();
  }
}

/// Prototype My workout plans / My diet plan: multi-plan list, paused
/// plans, replaced-by-trainer list with View exercises/meals, Edit /
/// Pause / Activate / Delete controls, Start from a template.
class Phase2OwnPlanCard extends StatelessWidget {
  const Phase2OwnPlanCard({super.key, required this.store, required this.kind});
  final FFStore store;
  final String kind; // workout | diet

  String get _key => kind == 'diet' ? 'dietPlans' : 'workoutPlans';
  bool get _isDiet => kind == 'diet';

  int _countOf(Map<String, dynamic> p) =>
      mapList(p[_isDiet ? 'meals' : 'exercises']).length;
  String _countLabel(Map<String, dynamic> p) =>
      '${_countOf(p)} ${_isDiet ? 'meal' : 'exercise'}${_countOf(p) == 1 ? '' : 's'}';

  Widget _controls(
    BuildContext context,
    Map<String, dynamic> p, {
    required bool canManage,
  }) => Padding(
    padding: const EdgeInsets.only(left: 48, top: 4),
    child: Wrap(
      spacing: FFDesign.spaceLg,
      runSpacing: 0,
      children: [
        if (canManage) ...[
          TextButton(
            onPressed: () => _create(context, existing: p),
            child: const Text(
              'Edit plan',
              style: TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w700,
                color: FFColors.accent,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              p['active'] = p['active'] == false;
              if (p['active'] == true) p['replaced'] = false;
              store.save();
              toast(
                context,
                p['active'] == true
                    ? '"${p2s(p['title'])}" is back in your rotation.'
                    : '"${p2s(p['title'])}" paused — it stays saved below and can be reactivated anytime.',
              );
            },
            child: Text(
              p['active'] == false ? 'Activate' : 'Pause',
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w700,
                color: FFColors.muted,
              ),
            ),
          ),
        ],
        TextButton(
          onPressed: () async {
            if (await ffConfirm(
              context,
              title: 'Delete my plan "${p2s(p['title'])}"?',
              body: _isDiet
                  ? 'Recorded meals stay in history.'
                  : 'Recorded workouts stay in history.',
              confirm: 'Yes, delete',
            )) {
              (store.db[_key] as List).remove(p);
              store.save();
              if (context.mounted) {
                toast(context, 'My $kind plan "${p2s(p['title'])}" deleted.');
              }
            }
          },
          child: const Text(
            'Delete',
            style: TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w700,
              color: FFColors.danger,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _planRow(
    BuildContext context,
    Map<String, dynamic> p, {
    required bool canManage,
    required bool replaced,
  }) {
    final paused = p['active'] == false;
    final replacedAt = p2s(p['replacedByTrainerAt']).isNotEmpty
        ? p2s(p['replacedByTrainerAt'])
        : p2s(p['replacedAt']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: FFColors.surface2,
                shape: BoxShape.circle,
              ),
              child: Icon(
                replaced
                    ? LucideIcons.lock
                    : paused
                    ? LucideIcons.pause
                    : LucideIcons.check,
                size: FFDesign.iconSm,
                color: FFColors.muted,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p2s(p['title']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    replaced
                        ? '${_countLabel(p)} · My plan${replacedAt.isNotEmpty ? ' · replaced by trainer plan on ${fmtDate(replacedAt)}' : ' · paused'}'
                        : paused
                        ? 'Paused · ${_countLabel(p)} · My plan${replacedAt.isNotEmpty ? ' · was replaced on ${fmtDate(replacedAt)}' : ''}'
                        : '${_countLabel(p)} · My plan',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textCaption,
                    ),
                  ),
                ],
              ),
            ),
            if (replaced)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: FFColors.border),
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                ),
                child: const Text(
                  'Replaced',
                  style: TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    color: FFColors.muted,
                  ),
                ),
              ),
          ],
        ),
        if (replaced)
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: Text(
                  _isDiet ? 'View meals' : 'View exercises',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    color: FFColors.accent,
                  ),
                ),
                children: [
                  for (final (i, e) in mapList(
                    p[_isDiet ? 'meals' : 'exercises'],
                  ).indexed)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.surface2,
                        borderRadius: BorderRadius.circular(
                          FFDesign.fieldRadius,
                        ),
                      ),
                      child: Text(
                        '${i + 1}. ${p2s(e['name']).isEmpty ? p2s(e['title']) : p2s(e['name'])}',
                        style: const TextStyle(fontSize: FFDesign.textBody),
                      ),
                    ),
                ],
              ),
            ),
          ),
        _controls(context, p, canManage: canManage),
      ],
    );
  }

  void _addTemplate(BuildContext context, String title, VoidCallback add) {
    final phone = store.phone ?? '';
    final dup = store
        .list(_key)
        .any(
          (p) =>
              p['clientPhone'] == phone &&
              p['active'] != false &&
              p2s(p['title']).toLowerCase() == title.toLowerCase(),
        );
    if (dup) {
      toast(
        context,
        'You already have "$title" in your rotation — edit that plan instead.',
      );
      return;
    }
    add();
    store.save();
    toast(
      context,
      _isDiet
          ? '"$title" added to my diet plans.'
          : '"$title" added to my workout plans. It joins your rotation — one workout plan per day.',
    );
  }

  Widget _templates(BuildContext context) {
    final phone = store.phone ?? '';
    final addedTitles = store
        .list(_key)
        .where((p) => p['clientPhone'] == phone && p['active'] != false)
        .map((p) => p2s(p['title']).toLowerCase())
        .toSet();
    bool added(String title) => addedTitles.contains(title.toLowerCase());
    return FFCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          title: const Text(
            'Start from a template',
            style: TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w800,
              color: FFColors.accent,
            ),
          ),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _isDiet
                    ? finalDietTemplates.length
                    : finalWorkoutTemplates.length,
                itemBuilder: (context, i) {
                  if (_isDiet) {
                    final t = finalDietTemplates[i];
                    return Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const CircleAvatar(
                          backgroundColor: FFColors.accentSoft2,
                          child: Icon(
                            LucideIcons.salad,
                            size: FFDesign.iconMd,
                            color: FFColors.accent,
                          ),
                        ),
                        title: Text(
                          t.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${t.kcal} kcal/day · ${t.meals.length} meals',
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                        trailing: OutlinedButton(
                          onPressed: added(t.name)
                              ? null
                              : () => _addTemplate(context, t.name, () {
                                  store.addTo('dietPlans', {
                                    'id': p2id('dp'),
                                    'clientPhone': phone,
                                    'origin': 'self',
                                    'selfPlan': true,
                                    'title': t.name,
                                    'meals': [
                                      for (final (i, m) in t.meals.indexed)
                                        m.toMap(i),
                                    ],
                                    'supplements': [],
                                    'startDate': todayKey(),
                                    'endDate': dateKey(
                                      DateTime.now().add(
                                        const Duration(days: 29),
                                      ),
                                    ),
                                    'active': true,
                                    'replaced': false,
                                    'version': 1,
                                    'assignedBy': 'You',
                                  });
                                }),
                          child: Text(added(t.name) ? 'Added' : 'Add'),
                        ),
                      ),
                    );
                  }
                  final t = finalWorkoutTemplates[i];
                  return Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        backgroundColor: FFColors.accentSoft2,
                        child: Icon(
                          LucideIcons.dumbbell,
                          size: FFDesign.iconMd,
                          color: FFColors.accent,
                        ),
                      ),
                      title: Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${t.focus} · ${t.minutes} min · ${t.exercises.length}',
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                        ),
                      ),
                      trailing: OutlinedButton(
                        onPressed: added(t.name)
                            ? null
                            : () => _addTemplate(context, t.name, () {
                                store.addTo('workoutPlans', {
                                  'id': p2id('wp'),
                                  'clientPhone': phone,
                                  'origin': 'self',
                                  'selfPlan': true,
                                  'title': t.name,
                                  'focus': t.focus,
                                  'minutes': t.minutes,
                                  'exercises': [
                                    for (final e in t.exercises) e.toMap(),
                                  ],
                                  'date': todayKey(),
                                  'startDate': todayKey(),
                                  'active': true,
                                  'replaced': false,
                                  'assignedBy': 'You',
                                });
                              }),
                        child: Text(added(t.name) ? 'Added' : 'Add'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = store.phone ?? '';
    final own = store
        .list(_key)
        .where((p) => p['clientPhone'] == phone && p2IsOwn(p))
        .toList();
    final trainerAssigned = p2TrainerAssigned(store, kind, phone);
    final active = own.where((p) => p['active'] != false).toList();
    final inactive = own.where((p) => p['active'] == false).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isDiet ? 'My diet plans' : 'My workout plans',
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.25,
                    ),
                  ),
                  Text(
                    trainerAssigned
                        ? "Replaced by your trainer's plan"
                        : 'Created and managed by you',
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textCaption,
                    ),
                  ),
                ],
              ),
            ),
            if (!trainerAssigned && own.isNotEmpty)
              OutlinedButton.icon(
                style: ffSecondaryStyle().copyWith(
                  minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
                ),
                onPressed: () => _create(context),
                icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
                label: const Text('Create plan', maxLines: 1, softWrap: false),
              ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (trainerAssigned)
          FFCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: FFColors.accentSoft2,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.users,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    const Expanded(
                      child: Text(
                        'Trainer plan active',
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (inactive.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(
                            FFDesign.radiusPill,
                          ),
                        ),
                        child: Text(
                          '${inactive.length} yours saved',
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                  ],
                ),
                if (inactive.isNotEmpty) ...[
                  const SizedBox(height: FFDesign.spaceLg),
                  const Divider(height: 1),
                  const SizedBox(height: FFDesign.spaceLg),
                  for (final p in inactive) ...[
                    _planRow(context, p, canManage: false, replaced: true),
                    const SizedBox(height: FFDesign.spaceMd),
                  ],
                ],
              ],
            ),
          )
        else ...[
          if (active.isNotEmpty)
            FFCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                children: [
                  for (final (i, p) in active.indexed) ...[
                    if (i > 0) const Divider(height: 24),
                    _planRow(context, p, canManage: true, replaced: false),
                  ],
                ],
              ),
            ),
          if (inactive.isNotEmpty) ...[
            if (active.isNotEmpty) const SizedBox(height: FFDesign.spaceMd),
            FFCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'PAUSED PLANS',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: FFColors.muted,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  for (final (i, p) in inactive.indexed) ...[
                    if (i > 0) const Divider(height: 24),
                    Opacity(
                      opacity: 0.85,
                      child: _planRow(
                        context,
                        p,
                        canManage: true,
                        replaced: false,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (own.isEmpty) ...[
            ffFullBtn(
              FilledButton.icon(
                style: ffPrimaryStyle(),
                onPressed: () => _create(context),
                icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
                label: ffBtnText(
                  _isDiet ? 'Create my diet plan' : 'Create my workout plan',
                ),
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ] else
            const SizedBox(height: FFDesign.spaceMd),
          _templates(context),
        ],
      ],
    );
  }

  /// Public entry for the debug screenshot harness.
  Future<void> createPlan(BuildContext context) => _create(context);

  Future<void> _create(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    if (existing == null && p2TrainerAssigned(store, kind, store.phone ?? '')) {
      toast(
        context,
        'Your trainer plan is active — own ${kind} plan creation is off.',
      );
      return;
    }
    final title = TextEditingController(
      text: existing != null
          ? p2s(existing['title'])
          : kind == 'diet'
          ? ''
          : 'My workout plan',
    );
    final exs = <_P2ExDraft>[
      if (existing != null && mapList(existing['exercises']).isNotEmpty)
        for (final e in mapList(existing['exercises']))
          _P2ExDraft(
            name: p2s(e['name']),
            sets: [
              for (final s in mapList(e['sets']))
                (
                  kg: asDouble(s['kg']) > 0 ? '${asDouble(s['kg'])}' : '',
                  reps: '${s['reps'] ?? 10}',
                ),
              if (mapList(e['sets']).isEmpty) (kg: '', reps: '10'),
            ],
            rest: p2s(e['rest']),
            instructions: p2s(e['instructions']),
            demoType: p2s(e['demoType']),
            demoUrl: p2s(e['demoUrl']).isNotEmpty
                ? p2s(e['demoUrl'])
                : p2s(e['demo']),
          )
      else ...[
        _P2ExDraft(
          name: 'Squats',
          sets: const [
            (kg: '', reps: '12'),
            (kg: '', reps: '12'),
            (kg: '', reps: '12'),
          ],
        ),
        _P2ExDraft(
          name: 'Push-ups',
          sets: const [
            (kg: '', reps: '10'),
            (kg: '', reps: '10'),
            (kg: '', reps: '10'),
          ],
        ),
      ],
    ];
    var error = '';
    String? validateWorkout() {
      if (title.text.trim().isEmpty) return 'Add a plan name.';
      final named = exs.where((x) => x.name.text.trim().isNotEmpty).toList();
      if (named.isEmpty) return 'Add at least one exercise.';
      for (final x in named) {
        for (var si = 0; si < x.sets.length; si++) {
          final s = x.sets[si];
          if (s.reps.text.trim().isEmpty) {
            return '"${x.name.text.trim()}" set ${si + 1}: mention how many reps for this set.';
          }
          final kg = s.kg.text.trim();
          if (kg.isNotEmpty && !RegExp(r'^\d+(\.\d+)?$').hasMatch(kg)) {
            return '"${x.name.text.trim()}" set ${si + 1}: weight must be a number in kg (e.g. 60), or leave it blank for bodyweight.';
          }
        }
        final url = x.demoUrl.text.trim();
        if (url.isEmpty) continue;
        final type = _p2YoutubeId(url) != null
            ? 'youtube'
            : x.demoType.isNotEmpty
            ? x.demoType
            : p2DemoType(url);
        if (type == 'youtube' && _p2YoutubeId(url) == null) {
          return '"${x.name.text.trim()}": paste a valid YouTube link (youtube.com/watch, youtu.be or Shorts), or upload a video/GIF instead.';
        }
        if (!url.startsWith('http') &&
            !url.startsWith('/') &&
            !url.startsWith('assets/exercises/media/') &&
            !File(url).existsSync()) {
          return '"${x.name.text.trim()}": the preview link must start with https:// — or upload the video/GIF/image instead.';
        }
      }
      return null;
    }

    // ---- Own diet builder (prototype DietPlanSheet, self mode) ----
    var dietStart = p2s(existing?['startDate']).isNotEmpty
        ? p2s(existing?['startDate'])
        : todayKey();
    var dietEnd = p2s(existing?['endDate']).isNotEmpty
        ? p2s(existing?['endDate'])
        : dateKey(DateTime.now().add(const Duration(days: 29)));
    final mealDrafts = <_P2MealDraft>[
      if (existing != null && mapList(existing['meals']).isNotEmpty)
        for (final m in mapList(existing['meals']))
          _P2MealDraft(
            title: p2s(m['title']).isNotEmpty
                ? p2s(m['title'])
                : p2s(m['slot'], 'Meal'),
            time: p2s(m['time'], '08:00'),
            alternative: p2s(m['alternative']),
            items: [
              for (final it in mapList(m['items']))
                Map<String, dynamic>.from(it),
              if (mapList(m['items']).isEmpty && p2s(m['name']).isNotEmpty)
                {
                  'name': p2s(m['name']),
                  'qty': 1,
                  'unit': 'serving',
                  'kcal': asDouble(m['kcal']),
                  'protein': asDouble(m['protein']),
                  'carbs': asDouble(m['carbs']),
                  'fat': asDouble(m['fat']),
                  'fibre': asDouble(m['fibre']),
                },
            ],
          )
      else ...[
        _P2MealDraft(title: 'Breakfast', time: '08:00'),
        _P2MealDraft(title: 'Lunch', time: '13:00'),
        _P2MealDraft(title: 'Snacks', time: '16:00'),
        _P2MealDraft(title: 'Dinner', time: '20:00'),
      ],
    ];
    final suppDrafts = <_P2SuppDraft>[
      for (final s in mapList(existing?['supplements'])) _P2SuppDraft(s),
    ];
    const suppPresets = [
      ('Zinc', '1 tablet', 'After food', '09:00'),
      ('Magnesium', '1 tablet', 'After food', '22:00'),
      ('Vitamin D', '1 tablet', 'After food', '09:00'),
      ('Omega-3', '1 capsule', 'With food', '13:00'),
      ('Multivitamin', '1 tablet', 'After food', '09:00'),
      ('Creatine', '5 g', 'Any time', '17:00'),
    ];
    double itemNum(Map<String, dynamic> it, String k) => asDouble(it[k]);
    Future<void> addFood(_P2MealDraft meal, StateSetter setLocal) async {
      final phone = store.phone ?? '';
      final text = TextEditingController();
      var mode = 'write';
      var sheetError = '';
      await showFFSheet(
        context,
        title:
            'Add food to ${meal.title.text.trim().isEmpty ? 'meal' : meal.title.text.trim()}',
        child: StatefulBuilder(
          builder: (context, setSheet) {
            final favs = store
                .list('favourites')
                .where((f) => f['phone'] == phone)
                .toList();
            final recipes = store
                .list('recipes')
                .where((r) => r['phone'] == phone)
                .toList();
            void addItems(List<Map<String, dynamic>> items) {
              setLocal(
                () => meal.items.addAll([
                  for (final it in items) Map<String, dynamic>.from(it),
                ]),
              );
              Navigator.pop(context);
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: FFDesign.spaceSm,
                  children: [
                    for (final (v, l) in [
                      ('write', 'Write / AI'),
                      ('favourites', 'Favourites'),
                      ('recipes', 'Recipes'),
                    ])
                      ChoiceChip(
                        label: Text(l),
                        selected: mode == v,
                        onSelected: (_) => setSheet(() => mode = v),
                      ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (mode == 'write') ...[
                  TextField(
                    controller: text,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'What is in this meal?',
                      hintText: 'e.g. 2 idli, sambar, filter coffee',
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  ffFullBtn(
                    FilledButton(
                      style: ffPrimaryStyle(),
                      onPressed: () {
                        final est = ai.estimateMealText(text.text);
                        if (est.items.isEmpty) {
                          setSheet(
                            () => sheetError =
                                'Type the food items, e.g. 2 idli, sambar.',
                          );
                          return;
                        }
                        addItems(est.items);
                      },
                      child: ffBtnText('Add items'),
                    ),
                  ),
                ] else if (mode == 'favourites') ...[
                  const Text(
                    'My favourites',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  if (favs.isEmpty)
                    const Text(
                      'No favourites yet — add one from a meal item menu.',
                      style: TextStyle(
                        color: FFColors.muted,
                        fontSize: FFDesign.textCaption,
                      ),
                    ),
                  for (final f in favs)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(p2s(f['name'])),
                        subtitle: Text(
                          '${asDouble(f['kcal']).round()} kcal · P ${asDouble(f['protein']).round()}g',
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                        trailing: const Icon(
                          LucideIcons.plus,
                          size: FFDesign.iconMd,
                        ),
                        onTap: () => addItems([f]),
                      ),
                    ),
                ] else ...[
                  const Text(
                    'My recipes',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  if (recipes.isEmpty)
                    const Text(
                      'No recipes yet — save a meal as a recipe first.',
                      style: TextStyle(
                        color: FFColors.muted,
                        fontSize: FFDesign.textCaption,
                      ),
                    ),
                  for (final r in recipes)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(p2s(r['name'])),
                        subtitle: Text(
                          '${mapList(r['items']).length} items · ${asDouble(r['kcal']).round()} kcal',
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                        trailing: const Icon(
                          LucideIcons.plus,
                          size: FFDesign.iconMd,
                        ),
                        onTap: () => addItems(mapList(r['items'])),
                      ),
                    ),
                ],
                if (sheetError.isNotEmpty) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  Text(
                    sheetError,
                    style: const TextStyle(
                      color: FFColors.danger,
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      );
      text.dispose();
    }

    Widget dietBuilder(StateSetter setLocal) {
      final dayKcal = mealDrafts.fold(
        0.0,
        (a, m) => a + m.items.fold(0.0, (b, it) => b + itemNum(it, 'kcal')),
      );
      double dayMacro(String k) => mealDrafts.fold(
        0.0,
        (a, m) => a + m.items.fold(0.0, (b, it) => b + itemNum(it, k)),
      );
      final periodDays =
          DateTime.parse(dietEnd).difference(DateTime.parse(dietStart)).inDays +
          1;
      Widget stepTitle(String n, String t, String sub) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: FFColors.accentSoft2,
                shape: BoxShape.circle,
              ),
              child: Text(
                n,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: FFColors.accent,
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    sub,
                    style: const TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textCaption,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Build your plan meal by meal — Breakfast, Lunch, Snacks and Dinner, each with a time. Tick each meal after eating; a trainer's diet replaces yours automatically.",
            style: TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textCaption,
            ),
          ),
          stepTitle('1', 'Plan details', 'Title and plan period.'),
          TextField(
            controller: title,
            decoration: const InputDecoration(
              labelText: 'Plan title',
              hintText: 'e.g. High-protein Indian plan',
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: ffSecondaryStyle(),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: DateTime.parse(dietStart),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (d != null) setLocal(() => dietStart = dateKey(d));
                  },
                  child: ffBtnText('Start ${fmtDate(dietStart)}'),
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: OutlinedButton(
                  style: ffSecondaryStyle(),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: DateTime.parse(dietEnd),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (d != null) setLocal(() => dietEnd = dateKey(d));
                  },
                  child: ffBtnText('End ${fmtDate(dietEnd)}'),
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceSm,
            children: [
              for (final d in [7, 14, 30, 60, 90])
                ChoiceChip(
                  label: Text('$d days'),
                  selected: periodDays == d,
                  onSelected: (_) => setLocal(
                    () => dietEnd = dateKey(
                      DateTime.parse(dietStart).add(Duration(days: d - 1)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            periodDays < 1
                ? 'Pick a start date and an end date on or after it.'
                : '${fmtDate(dietStart)} → ${fmtDate(dietEnd)} · $periodDays days · meals ticked daily',
            style: TextStyle(
              color: periodDays < 1 ? FFColors.danger : FFColors.muted,
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w700,
            ),
          ),
          stepTitle(
            '2',
            'Meals',
            'Tap a meal title to change it (e.g. Dinner). Tap Add food on a meal — type items, use favourites or recipes.',
          ),
          for (var mi = 0; mi < mealDrafts.length; mi++) ...[
            Builder(
              builder: (context) {
                final meal = mealDrafts[mi];
                final mkcal = meal.items.fold(
                  0.0,
                  (a, it) => a + itemNum(it, 'kcal'),
                );
                return FFCard(
                  padding: const EdgeInsets.all(FFDesign.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: meal.title,
                              decoration: const InputDecoration(
                                labelText: 'Meal title',
                              ),
                            ),
                          ),
                          if (mealDrafts.length > 1)
                            IconButton(
                              tooltip: 'Remove meal',
                              icon: const Icon(
                                LucideIcons.trash2,
                                size: FFDesign.iconMd,
                                color: FFColors.muted,
                              ),
                              onPressed: () async {
                                if (meal.items.isNotEmpty &&
                                    !await ffConfirm(
                                      context,
                                      title:
                                          'Remove ${meal.title.text.trim()}?',
                                      body:
                                          'Its ${meal.items.length} food items will be removed from this plan.',
                                      confirm: 'Remove meal',
                                    )) {
                                  return;
                                }
                                setLocal(() {
                                  mealDrafts[mi].dispose();
                                  mealDrafts.removeAt(mi);
                                });
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        meal.items.isEmpty
                            ? 'No items yet'
                            : '${meal.items.length} items · ${mkcal.round()} kcal',
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      TextField(
                        controller: meal.time,
                        decoration: const InputDecoration(
                          labelText: 'Meal time (HH:MM)',
                          hintText: '08:00',
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      if (meal.items.isEmpty)
                        const Text(
                          'No food items yet — tap Add food below.',
                          style: TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                      for (var ii = 0; ii < meal.items.length; ii++)
                        Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              p2s(meal.items[ii]['name']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${meal.items[ii]['qty'] ?? 1} ${p2s(meal.items[ii]['unit'], 'serving')} · P ${itemNum(meal.items[ii], 'protein').round()}g · C ${itemNum(meal.items[ii], 'carbs').round()}g · F ${itemNum(meal.items[ii], 'fat').round()}g',
                              style: const TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textCaption,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${itemNum(meal.items[ii], 'kcal').round()} kcal',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Item options',
                                  icon: const Icon(
                                    LucideIcons.ellipsis,
                                    size: FFDesign.iconMd,
                                  ),
                                  onPressed: () async {
                                    final it = meal.items[ii];
                                    final qty = TextEditingController(
                                      text: '${it['qty'] ?? 1}',
                                    );
                                    final action = await showModalBottomSheet<String>(
                                      context: context,
                                      builder: (context) => SafeArea(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Material(
                                              type: MaterialType.transparency,
                                              child: ListTile(
                                                title: Text(p2s(it['name'])),
                                                subtitle: const Text(
                                                  'Edit quantity, favourite or delete',
                                                ),
                                              ),
                                            ),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 16,
                                                  ),
                                              child: TextField(
                                                controller: qty,
                                                keyboardType:
                                                    const TextInputType.numberWithOptions(
                                                      decimal: true,
                                                    ),
                                                decoration: InputDecoration(
                                                  labelText:
                                                      'Quantity (${p2s(it['unit'], 'serving')})',
                                                ),
                                              ),
                                            ),
                                            Material(
                                              type: MaterialType.transparency,
                                              child: ListTile(
                                                leading: const Icon(
                                                  LucideIcons.check,
                                                ),
                                                title: const Text(
                                                  'Save quantity',
                                                ),
                                                onTap: () => Navigator.pop(
                                                  context,
                                                  'qty',
                                                ),
                                              ),
                                            ),
                                            Material(
                                              type: MaterialType.transparency,
                                              child: ListTile(
                                                leading: const Icon(
                                                  LucideIcons.star,
                                                ),
                                                title: const Text(
                                                  'Add to favourites',
                                                ),
                                                onTap: () => Navigator.pop(
                                                  context,
                                                  'fav',
                                                ),
                                              ),
                                            ),
                                            Material(
                                              type: MaterialType.transparency,
                                              child: ListTile(
                                                leading: const Icon(
                                                  LucideIcons.trash2,
                                                  color: FFColors.danger,
                                                ),
                                                title: const Text('Delete'),
                                                onTap: () => Navigator.pop(
                                                  context,
                                                  'delete',
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                    if (action == 'qty') {
                                      final n = double.tryParse(qty.text);
                                      final old = asDouble(it['qty']) == 0
                                          ? 1.0
                                          : asDouble(it['qty']);
                                      if (n != null && n > 0) {
                                        setLocal(() {
                                          for (final k in [
                                            'kcal',
                                            'protein',
                                            'carbs',
                                            'fat',
                                            'fibre',
                                          ]) {
                                            it[k] = asDouble(it[k]) * n / old;
                                          }
                                          it['qty'] = n;
                                        });
                                      }
                                    } else if (action == 'fav') {
                                      store.addTo('favourites', {
                                        ...it,
                                        'id': p2id('fav'),
                                        'phone': store.phone ?? '',
                                      });
                                      store.save();
                                      if (context.mounted) {
                                        toast(
                                          context,
                                          '${p2s(it['name'])} added to favourites.',
                                        );
                                      }
                                    } else if (action == 'delete') {
                                      setLocal(() => meal.items.removeAt(ii));
                                    }
                                    qty.dispose();
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        '${mkcal.round()} kcal · P ${meal.items.fold(0.0, (a, it) => a + itemNum(it, 'protein')).round()}g · C ${meal.items.fold(0.0, (a, it) => a + itemNum(it, 'carbs')).round()}g · F ${meal.items.fold(0.0, (a, it) => a + itemNum(it, 'fat')).round()}g · Fibre ${meal.items.fold(0.0, (a, it) => a + itemNum(it, 'fibre')).round()}g · estimates',
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      Wrap(
                        spacing: FFDesign.spaceSm,
                        children: [
                          FilledButton.icon(
                            style: ffPrimaryStyle().copyWith(
                              minimumSize: const WidgetStatePropertyAll(
                                Size(0, 44),
                              ),
                            ),
                            onPressed: () => addFood(meal, setLocal),
                            icon: const Icon(
                              LucideIcons.plus,
                              size: FFDesign.iconSm,
                            ),
                            label: const Text('Add food'),
                          ),
                          OutlinedButton(
                            style: ffSecondaryStyle().copyWith(
                              minimumSize: const WidgetStatePropertyAll(
                                Size(0, 44),
                              ),
                            ),
                            onPressed: meal.items.isEmpty
                                ? null
                                : () {
                                    final name = TextEditingController(
                                      text: meal.title.text.trim(),
                                    );
                                    showFFSheet(
                                      context,
                                      title:
                                          'Save ${meal.title.text.trim().toLowerCase()} as recipe',
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          TextField(
                                            controller: name,
                                            decoration: const InputDecoration(
                                              labelText: 'Recipe name',
                                            ),
                                          ),
                                          const SizedBox(
                                            height: FFDesign.spaceMd,
                                          ),
                                          ffFullBtn(
                                            FilledButton(
                                              style: ffPrimaryStyle(),
                                              onPressed: () {
                                                store.addTo('recipes', {
                                                  'id': p2id('rec'),
                                                  'phone': store.phone ?? '',
                                                  'name': name.text.trim(),
                                                  'items': [
                                                    for (final it in meal.items)
                                                      Map<String, dynamic>.from(
                                                        it,
                                                      ),
                                                  ],
                                                  'kcal': mkcal,
                                                });
                                                store.save();
                                                Navigator.pop(context);
                                                toast(
                                                  context,
                                                  'Recipe "${name.text.trim()}" saved.',
                                                );
                                              },
                                              child: ffBtnText('Save recipe'),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                            child: const Text('Recipe'),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      TextField(
                        controller: meal.alternative,
                        decoration: const InputDecoration(
                          labelText: 'Alternative (optional)',
                          hintText: 'e.g. Masala Dosa instead',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
          ffFullBtn(
            OutlinedButton.icon(
              style: ffSecondaryStyle(),
              onPressed: () => setLocal(() {
                const presets = [
                  '08:00',
                  '11:00',
                  '13:00',
                  '16:00',
                  '19:00',
                  '21:00',
                ];
                mealDrafts.add(
                  _P2MealDraft(
                    title: 'Meal ${mealDrafts.length + 1}',
                    time: presets[mealDrafts.length.clamp(0, 5)],
                  ),
                );
              }),
              icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
              label: ffBtnText('Add meal'),
            ),
          ),
          stepTitle(
            '3',
            'Medication & supplements (optional)',
            'Add by dose time — each dose appears in your diet timeline between meals; mark Taken in Diet.',
          ),
          Wrap(
            spacing: FFDesign.spaceSm,
            runSpacing: FFDesign.spaceSm,
            children: [
              for (final pr in suppPresets)
                ActionChip(
                  label: Text(pr.$1),
                  onPressed: () => setLocal(
                    () => suppDrafts.add(
                      _P2SuppDraft({
                        'name': pr.$1,
                        'dose': pr.$2,
                        'instruction': pr.$3,
                        'times': [pr.$4],
                      }),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (var si = 0; si < suppDrafts.length; si++) ...[
            Builder(
              builder: (context) {
                final s = suppDrafts[si];
                return FFCard(
                  padding: const EdgeInsets.all(FFDesign.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: s.name,
                              decoration: const InputDecoration(
                                labelText: 'Name',
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remove supplement',
                            icon: const Icon(
                              LucideIcons.trash2,
                              size: FFDesign.iconMd,
                              color: FFColors.muted,
                            ),
                            onPressed: () => setLocal(() {
                              suppDrafts[si].dispose();
                              suppDrafts.removeAt(si);
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: s.dose,
                              decoration: const InputDecoration(
                                labelText: 'Dose',
                              ),
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: s.instruction,
                              decoration: const InputDecoration(
                                labelText: 'When',
                              ),
                              items:
                                  const [
                                        'Before food',
                                        'With food',
                                        'After food',
                                        'Empty stomach',
                                        'Any time',
                                      ]
                                      .map(
                                        (v) => DropdownMenuItem(
                                          value: v,
                                          child: Text(v, maxLines: 1),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (v) => setLocal(
                                () => s.instruction = v ?? 'After food',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      Wrap(
                        spacing: FFDesign.spaceSm,
                        children: [
                          for (final t in s.times)
                            Chip(
                              label: Text(t),
                              onDeleted: s.times.length <= 1
                                  ? null
                                  : () => setLocal(() => s.times.remove(t)),
                            ),
                          ActionChip(
                            label: const Text('+ Add time'),
                            onPressed: s.times.length >= 6
                                ? null
                                : () => setLocal(() {
                                    const presets = [
                                      '08:00',
                                      '13:00',
                                      '20:00',
                                      '22:00',
                                      '06:00',
                                      '17:00',
                                    ];
                                    s.times.add(
                                      presets.firstWhere(
                                        (t) => !s.times.contains(t),
                                        orElse: () => '09:00',
                                      ),
                                    );
                                    s.times.sort();
                                  }),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Wrap(
                        spacing: FFDesign.spaceSm,
                        children: [
                          for (final d in const [
                            'Mon',
                            'Tue',
                            'Wed',
                            'Thu',
                            'Fri',
                            'Sat',
                            'Sun',
                          ])
                            FilterChip(
                              label: Text(d),
                              selected: s.days.contains(d),
                              onSelected: (v) => setLocal(
                                () => v ? s.days.add(d) : s.days.remove(d),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      TextField(
                        controller: s.note,
                        decoration: const InputDecoration(
                          labelText: 'Note (optional)',
                          hintText: 'e.g. With warm water',
                        ),
                      ),
                      Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Active'),
                          value: s.active,
                          onChanged: (v) => setLocal(() => s.active = v),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: FFDesign.spaceMd),
          ],
          ffFullBtn(
            OutlinedButton.icon(
              style: ffSecondaryStyle(),
              onPressed: () => setLocal(() => suppDrafts.add(_P2SuppDraft())),
              icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
              label: ffBtnText('Add medication'),
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          const Text(
            'Supplements are estimates for planning — follow your doctor\'s advice for medication.',
            style: TextStyle(
              color: FFColors.muted,
              fontSize: FFDesign.textCaption,
            ),
          ),
          const SizedBox(height: FFDesign.spaceLg),
          FFCard(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            child: Text(
              '${dayKcal.round()} kcal/day · P ${dayMacro('protein').round()}g · C ${dayMacro('carbs').round()}g · F ${dayMacro('fat').round()}g · Fibre ${dayMacro('fibre').round()}g',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    }

    Widget exerciseCard(int i, StateSetter setLocal) {
      final x = exs[i];
      final url = x.demoUrl.text.trim();
      final detected = url.isEmpty
          ? ''
          : _p2YoutubeId(url) != null
          ? 'youtube'
          : x.demoType.isNotEmpty
          ? x.demoType
          : p2DemoType(url);
      return FFCard(
        padding: const EdgeInsets.all(FFDesign.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Exercise ${i + 1}',
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (exs.length > 1)
                  IconButton(
                    tooltip: 'Remove exercise',
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      LucideIcons.trash2,
                      size: FFDesign.iconMd,
                      color: FFColors.muted,
                    ),
                    onPressed: () => setLocal(() {
                      exs[i].dispose();
                      exs.removeAt(i);
                    }),
                  ),
              ],
            ),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: x.name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Exercise name',
                hintText: 'e.g. Barbell Squat',
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        LucideIcons.dumbbell,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          'Sets — add each set with its weight & reps',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  const Row(
                    children: [
                      SizedBox(
                        width: 32,
                        child: Text(
                          'Set',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w700,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                      SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          'Weight (kg)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w700,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                      SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          'Reps',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w700,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                      SizedBox(width: 40),
                    ],
                  ),
                  for (var si = 0; si < x.sets.length; si++)
                    Padding(
                      padding: EdgeInsets.only(top: si == 0 ? 6 : 8),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 50,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: FFColors.accentSoft2,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${si + 1}',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                                color: FFColors.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                          Expanded(
                            child: TextField(
                              controller: x.sets[si].kg,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              textInputAction: TextInputAction.next,
                              textAlign: TextAlign.center,
                              textAlignVertical: TextAlignVertical.center,
                              decoration: const InputDecoration(
                                hintText: 'e.g. 60',
                              ),
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                          Expanded(
                            child: TextField(
                              controller: x.sets[si].reps,
                              textInputAction: TextInputAction.next,
                              textAlign: TextAlign.center,
                              textAlignVertical: TextAlignVertical.center,
                              decoration: const InputDecoration(
                                hintText: 'e.g. 12',
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 40,
                            child: IconButton(
                              tooltip: 'Remove set',
                              constraints: const BoxConstraints(
                                minWidth: 40,
                                minHeight: 40,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: x.sets.length <= 1
                                  ? null
                                  : () => setLocal(() {
                                      x.sets[si].kg.dispose();
                                      x.sets[si].reps.dispose();
                                      x.sets.removeAt(si);
                                    }),
                              icon: Icon(
                                LucideIcons.trash2,
                                size: FFDesign.iconSm,
                                color: x.sets.length <= 1
                                    ? FFColors.placeholder
                                    : FFColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: FFDesign.spaceMd),
                  ffFullBtn(
                    OutlinedButton(
                      style: ffSecondaryStyle(),
                      onPressed: () => setLocal(() {
                        final last = x.sets.isEmpty
                            ? (kg: '', reps: '10')
                            : (
                                kg: x.sets.last.kg.text,
                                reps: x.sets.last.reps.text,
                              );
                        x.sets.add((
                          kg: TextEditingController(text: last.kg),
                          reps: TextEditingController(text: last.reps),
                        ));
                      }),
                      child: ffBtnText('+ Add set'),
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  const Text(
                    'Weight blank = bodyweight or not fixed. Reps can be 12, 8-10, 12 / leg or 45s.',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      color: FFColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    controller: x.rest,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Rest between sets',
                      hintText: 'e.g. 60s',
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: TextField(
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    controller: x.instructions,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Instructions (optional)',
                      hintText: 'Form cues',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        LucideIcons.video,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          'Workout preview — YouTube / video / GIF / image',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    alignment: Alignment.centerLeft,
                    initialValue:
                        x.demoType.isEmpty || x.demoType == 'bundled_animation'
                        ? 'none'
                        : x.demoType,
                    decoration: const InputDecoration(
                      labelText: 'Preview type',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'none',
                        child: Text('No preview', maxLines: 1),
                      ),
                      DropdownMenuItem(
                        value: 'youtube',
                        child: Text('YouTube link', maxLines: 1),
                      ),
                      DropdownMenuItem(
                        value: 'video',
                        child: Text('Upload video', maxLines: 1),
                      ),
                      DropdownMenuItem(
                        value: 'gif',
                        child: Text('GIF', maxLines: 1),
                      ),
                      DropdownMenuItem(
                        value: 'image',
                        child: Text('Preview image', maxLines: 1),
                      ),
                    ],
                    onChanged: (v) => setLocal(
                      () => x.demoType = v == 'none' ? '' : (v ?? ''),
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  TextField(
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    controller: x.demoUrl,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setLocal(() {}),
                    decoration: InputDecoration(
                      labelText: 'Preview link',
                      hintText: switch (x.demoType) {
                        'youtube' => 'Paste YouTube link…',
                        'video' => 'Paste video link or upload below…',
                        'gif' => 'Paste GIF link or upload below…',
                        'image' => 'Paste image link or upload below…',
                        'bundled_animation' => 'Bundled exercise animation',
                        _ => 'Paste a YouTube / GIF / image link…',
                      },
                    ),
                  ),
                  if (const {'video', 'gif', 'image'}.contains(x.demoType)) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    ffFullBtn(
                      OutlinedButton.icon(
                        style: ffSecondaryStyle(),
                        icon: Icon(
                          x.demoType == 'video'
                              ? LucideIcons.video
                              : LucideIcons.imagePlus,
                          size: FFDesign.iconSm,
                          color: FFColors.accent,
                        ),
                        label: ffBtnText(
                          'Upload ${x.demoType == 'video'
                              ? 'video'
                              : x.demoType == 'gif'
                              ? 'GIF'
                              : 'preview image'}',
                        ),
                        onPressed: () async {
                          final picker = ImagePicker();
                          final picked = x.demoType == 'video'
                              ? await picker.pickVideo(
                                  source: ImageSource.gallery,
                                )
                              : await picker.pickImage(
                                  source: ImageSource.gallery,
                                );
                          if (picked == null) return;
                          final maxBytes = x.demoType == 'video'
                              ? 25 * 1024 * 1024
                              : 5 * 1024 * 1024;
                          if (await File(picked.path).length() > maxBytes) {
                            setLocal(
                              () => error = x.demoType == 'video'
                                  ? 'Video is too large — max 25 MB. Pick a shorter clip.'
                                  : 'File is too large — max 5 MB.',
                            );
                            return;
                          }
                          setLocal(() {
                            x.demoUrl.text = picked.path;
                            error = '';
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Text(
                      x.demoType == 'video'
                          ? 'Short clip, MP4/WebM/MOV, max 25 MB — loops in the app'
                          : 'Max 5 MB · stored on this device in the test build',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: FFColors.muted,
                      ),
                    ),
                  ],
                  if (detected.isNotEmpty) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.circleCheck,
                          size: FFDesign.iconSm,
                          color: FFColors.accent,
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: Text(
                            'Preview attached · ${detected == 'youtube'
                                ? 'YouTube — plays inside FitFreaker'
                                : detected == 'bundled_animation'
                                ? 'Exercise animation — loops in the app'
                                : detected.toUpperCase()}',
                            style: const TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w700,
                              color: FFColors.muted,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setLocal(() {
                            x.demoType = '';
                            x.demoUrl.clear();
                          }),
                          child: const Text('Remove', maxLines: 1),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    await showFFSheet(
      context,
      title: existing != null
          ? (kind == 'diet' ? 'Edit my diet plan' : 'Edit my workout plan')
          : (kind == 'diet' ? 'Create my diet plan' : 'Create workout plan'),
      child: StatefulBuilder(
        builder: (context, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (kind == 'diet')
              dietBuilder(setLocal)
            else ...[
              TextField(
                textAlign: TextAlign.left,
                textAlignVertical: TextAlignVertical.center,
                controller: title,
                decoration: const InputDecoration(labelText: 'Plan name'),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              for (var i = 0; i < exs.length; i++) ...[
                exerciseCard(i, setLocal),
                const SizedBox(height: FFDesign.spaceMd),
              ],
              ffFullBtn(
                OutlinedButton(
                  style: ffSecondaryStyle(),
                  onPressed: () => setLocal(() => exs.add(_P2ExDraft())),
                  child: ffBtnText('+ Add exercise'),
                ),
              ),
            ],
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: FFColors.dangerBg,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.dangerBorder),
                ),
                child: Text(
                  error,
                  style: const TextStyle(
                    color: FFColors.dangerSoft,
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceLg),
            ffFullBtn(
              FilledButton(
                style: ffPrimaryStyle(),
                onPressed: () {
                  final phone = store.phone ?? '';
                  if (p2TrainerAssigned(store, kind, phone)) {
                    setLocal(
                      () => error =
                          'Your trainer has assigned your $kind plan, so your own $kind plan cannot be created.',
                    );
                    return;
                  }
                  if (kind == 'diet') {
                    if (title.text.trim().isEmpty) {
                      setLocal(() => error = 'Add a plan title.');
                      return;
                    }
                    if (dietEnd.compareTo(dietStart) < 0) {
                      setLocal(
                        () => error =
                            'Pick a start date and an end date on or after it.',
                      );
                      return;
                    }
                    if (mealDrafts.every((m) => m.items.isEmpty)) {
                      setLocal(
                        () => error = 'Add food to at least one meal — tap Add food on a meal.',
                      );
                      return;
                    }
                    final meals = <Map<String, dynamic>>[
                      for (var i = 0; i < mealDrafts.length; i++)
                        {
                          'slot': 'Meal ${i + 1}',
                          'title': mealDrafts[i].title.text.trim().isEmpty
                              ? 'Meal ${i + 1}'
                              : mealDrafts[i].title.text.trim(),
                          'time':
                              RegExp(r'^\d{1,2}:\d{2}$')
                                  .hasMatch(mealDrafts[i].time.text.trim())
                              ? mealDrafts[i].time.text.trim()
                              : '08:00',
                          'name': mealDrafts[i].items
                              .map((e) => p2s(e['name']))
                              .join(', '),
                          'items': [
                            for (final it in mealDrafts[i].items)
                              Map<String, dynamic>.from(it),
                          ],
                          'kcal': mealDrafts[i].items.fold(
                            0.0,
                            (a, e) => a + asDouble(e['kcal']),
                          ),
                          'protein': mealDrafts[i].items.fold(
                            0.0,
                            (a, e) => a + asDouble(e['protein']),
                          ),
                          'carbs': mealDrafts[i].items.fold(
                            0.0,
                            (a, e) => a + asDouble(e['carbs']),
                          ),
                          'fat': mealDrafts[i].items.fold(
                            0.0,
                            (a, e) => a + asDouble(e['fat']),
                          ),
                          'fibre': mealDrafts[i].items.fold(
                            0.0,
                            (a, e) => a + asDouble(e['fibre']),
                          ),
                          'alternative': mealDrafts[i].alternative.text.trim(),
                        },
                    ];
                    final supplements = <Map<String, dynamic>>[
                      for (final s in suppDrafts)
                        if (s.name.text.trim().isNotEmpty)
                          {
                            'id': s.id.isEmpty ? p2id('sup') : s.id,
                            'name': s.name.text.trim(),
                            'dose': s.dose.text.trim(),
                            'instruction': s.instruction,
                            'when': s.instruction,
                            'times': s.times,
                            'days': s.days,
                            'startDate': s.startDate.isEmpty
                                ? dietStart
                                : s.startDate,
                            'endDate': s.endDate,
                            'note': s.note.text.trim(),
                            'active': s.active,
                          },
                    ];
                    if (existing != null) {
                      existing['title'] = title.text.trim();
                      existing['meals'] = meals;
                      existing['supplements'] = supplements;
                      existing['startDate'] = dietStart;
                      existing['endDate'] = dietEnd;
                      existing['version'] =
                          (existing['version'] as num? ?? 1) + 1;
                    } else {
                      store.addTo('dietPlans', {
                        'id': p2id('dp'),
                        'clientPhone': phone,
                        'origin': 'self',
                        'selfPlan': true,
                        'title': title.text.trim(),
                        'meals': meals,
                        'supplements': supplements,
                        'startDate': dietStart,
                        'endDate': dietEnd,
                        'active': true,
                        'replaced': false,
                        'version': 1,
                        'assignedBy': 'You',
                      });
                    }
                  } else {
                    final problem = validateWorkout();
                    if (problem != null) {
                      setLocal(() => error = problem);
                      return;
                    }
                    final exercises = exs
                        .where((x) => x.name.text.trim().isNotEmpty)
                        .map((x) {
                          final url = x.demoUrl.text.trim();
                          final type = url.isEmpty
                              ? ''
                              : _p2YoutubeId(url) != null
                              ? 'youtube'
                              : x.demoType.isNotEmpty
                              ? x.demoType
                              : p2DemoType(url);
                          return <String, dynamic>{
                            'name': x.name.text.trim(),
                            'rest': _p2RestSeconds(x.rest.text.trim()),
                            'instructions': x.instructions.text.trim(),
                            'demo': url,
                            'demoType': type,
                            'demoUrl': url,
                            'sets': x.sets
                                .map(
                                  (s) => <String, dynamic>{
                                    'kg':
                                        double.tryParse(s.kg.text.trim()) ??
                                        0.0,
                                    'reps':
                                        int.tryParse(
                                          RegExp(r'\d+')
                                                  .firstMatch(s.reps.text)
                                                  ?.group(0) ??
                                              '',
                                        ) ??
                                        10,
                                    'done': false,
                                  },
                                )
                                .toList(),
                            'setDetails': x.sets
                                .map(
                                  (s) => <String, dynamic>{
                                    'weight': s.kg.text.trim(),
                                    'reps': s.reps.text.trim(),
                                  },
                                )
                                .toList(),
                          };
                        })
                        .toList();
                    if (existing != null) {
                      existing['title'] = title.text.trim();
                      existing['exercises'] = exercises;
                    } else
                      store.addTo('workoutPlans', {
                        'id': p2id('wp'),
                        'clientPhone': phone,
                        'origin': 'self',
                        'selfPlan': true,
                        'title': title.text.trim(),
                        'focus': 'My plan',
                        'minutes': 45,
                        'exercises': exercises,
                        'date': todayKey(),
                        'startDate': todayKey(),
                        'active': true,
                        'replaced': false,
                        'assignedBy': 'You',
                      });
                  }
                  store.save();
                  Navigator.pop(context);
                  toast(
                    context,
                    existing != null
                        ? '"${title.text.trim()}" saved.'
                        : kind == 'diet'
                        ? 'My diet plan "${title.text.trim()}" created.'
                        : '"${title.text.trim()}" added to my workout plans. It joins your rotation — one workout plan per day.',
                  );
                },
                child: ffBtnText(
                  kind == 'diet'
                      ? (existing != null
                            ? 'Save my diet plan'
                            : 'Create my diet plan')
                      : (existing != null ? 'Save plan' : 'Create plan'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Phase2MedicationCard extends StatelessWidget {
  const Phase2MedicationCard({super.key, required this.store});
  final FFStore store;
  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  bool _dueToday(Map<String, dynamic> m, String today) {
    final start = p2s(m['startDate']), end = p2s(m['endDate']);
    if (start.isNotEmpty && start.compareTo(today) > 0) return false;
    if (end.isNotEmpty && end.compareTo(today) < 0) return false;
    final days = m['days'];
    if (days is List &&
        days.isNotEmpty &&
        !days
            .map((e) => '$e')
            .contains(_dayNames[DateTime.now().weekday - 1])) {
      return false;
    }
    return true;
  }

  String _scheduleLabel(Map<String, dynamic> m) {
    final start = p2s(m['startDate']), end = p2s(m['endDate']);
    final days = (m['days'] as List? ?? const []).map((e) => '$e').toList();
    final parts = <String>[
      if (start.isNotEmpty && end.isNotEmpty)
        '${fmtDate(start)} – ${fmtDate(end)}'
      else if (start.isNotEmpty)
        'From ${fmtDate(start)}'
      else if (end.isNotEmpty)
        'Until ${fmtDate(end)}',
      if (days.length == 7)
        'Every day'
      else if (days.isNotEmpty)
        days.join(' · '),
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final phone = store.phone ?? '', today = todayKey();
    final plan = store
        .list('dietPlans')
        .where((p) => p['clientPhone'] == phone && p2Governs(p))
        .lastOrNull;
    final selfPlan = plan != null && p2IsOwn(plan);
    final supps = mapList(plan?['supplements']);
    // Paused own medication stays visible/editable (prototype).
    final meds = store
        .list('medications')
        .where((m) => m['phone'] == phone)
        .toList();
    var dueCount = 0, takenCount = 0;
    for (final m in [...supps, ...meds]) {
      if (m['active'] == false || !_dueToday(m, today)) continue;
      for (final t in (m['times'] as List? ?? const [])) {
        dueCount++;
        if (p2DoseTaken(store, p2s(m['id']), today, '$t')) takenCount++;
      }
    }
    String fmt12(String t) {
      final parts = t.split(':');
      if (parts.length != 2) return t;
      var h = int.tryParse(parts[0]) ?? 0;
      final suffix = h >= 12 ? 'PM' : 'AM';
      h = h % 12 == 0 ? 12 : h % 12;
      return '$h:${parts[1]} $suffix';
    }

    Widget row(Map<String, dynamic> m, {required bool supplement}) {
      final times = (m['times'] as List? ?? const [])
          .map((e) => fmt12('$e'))
          .join(' · ');
      final instruction = p2s(m['instruction']).isNotEmpty
          ? p2s(m['instruction'])
          : p2s(m['when']);
      final meta = [
        if (supplement)
          selfPlan ? 'In your plan' : 'By trainer'
        else
          'Private · only you',
        if (instruction.isNotEmpty && instruction != 'Any time') instruction,
        if (p2s(m['startDate']).isNotEmpty &&
            p2s(m['startDate']).compareTo(today) > 0)
          'from ${fmtDate(p2s(m['startDate']))}',
        if (p2s(m['endDate']).isNotEmpty) 'until ${fmtDate(p2s(m['endDate']))}',
        if (m['active'] == false) 'Paused',
        if (p2s(m['note']).isNotEmpty) p2s(m['note']),
      ].join(' · ');
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(FFDesign.cardPadding),
        decoration: BoxDecoration(
          color: FFColors.surface2,
          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
          border: Border.all(color: FFColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          border: Border.all(color: FFColors.accent),
                          borderRadius: BorderRadius.circular(
                            FFDesign.radiusSmall,
                          ),
                        ),
                        child: const Icon(
                          LucideIcons.pill,
                          size: FFDesign.iconSm,
                          color: FFColors.accent,
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          '${p2s(m['name'])}${p2s(m['dose']).isNotEmpty ? ' · ${p2s(m['dose'])}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Wrap(
                    spacing: FFDesign.spaceSm,
                    runSpacing: FFDesign.spaceSm,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(
                            FFDesign.radiusPill,
                          ),
                        ),
                        child: Text(
                          times,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(
                            FFDesign.radiusPill,
                          ),
                        ),
                        child: Text(
                          _scheduleLabel(m).isEmpty
                              ? 'Every day'
                              : _scheduleLabel(m),
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  const Divider(height: 1),
                  const SizedBox(height: FFDesign.spaceSm),
                  Row(
                    children: [
                      if (!supplement) ...[
                        const Icon(
                          LucideIcons.lock,
                          size: FFDesign.iconSm,
                          color: FFColors.muted,
                        ),
                        const SizedBox(width: FFDesign.spaceXs),
                      ],
                      Expanded(
                        child: Text(
                          meta,
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (!supplement) ...[
              IconButton(
                tooltip: 'Edit ${p2s(m['name'])}',
                icon: const Icon(
                  LucideIcons.pencil,
                  size: FFDesign.iconSm,
                  color: FFColors.muted,
                ),
                onPressed: () => _add(context, existing: m),
              ),
              IconButton(
                tooltip: 'Remove ${p2s(m['name'])}',
                icon: const Icon(
                  LucideIcons.trash2,
                  size: FFDesign.iconSm,
                  color: FFColors.muted,
                ),
                onPressed: () async {
                  if (await ffConfirm(
                    context,
                    title: 'Remove ${p2s(m['name'])}?',
                    body: 'Its doses will stop appearing in your diet plan.',
                    confirm: 'Yes, remove',
                  )) {
                    (store.db['medications'] as List).remove(m);
                    store.save();
                    if (context.mounted)
                      toast(context, '${p2s(m['name'])} removed.');
                  }
                },
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              LucideIcons.pill,
              size: FFDesign.iconMd,
              color: FFColors.accent,
            ),
            const SizedBox(width: FFDesign.spaceSm),
            const Text(
              'Medication',
              style: TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (dueCount > 0) ...[
              const SizedBox(width: FFDesign.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: FFColors.accentSoft,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                ),
                child: Text(
                  '$takenCount/$dueCount taken',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    color: FFColors.accent2,
                  ),
                ),
              ),
            ],
            const Spacer(),
            OutlinedButton.icon(
              style: ffSecondaryStyle().copyWith(
                minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
              ),
              onPressed: () => _add(context),
              icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
              label: const Text('Add medication', maxLines: 1, softWrap: false),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (supps.isEmpty && meds.isEmpty)
          Container(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.well,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: FFColors.accentSoft2,
                  child: Icon(
                    LucideIcons.pill,
                    size: FFDesign.iconMd,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No medicines added',
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        "Add your own, or your trainer can add it with your diet plan — doses appear in today's plan by time, between meals.",
                        style: TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else ...[
          for (final s in supps) row(s, supplement: true),
          for (final m in meds) row(m, supplement: false),
        ],
        const SizedBox(height: FFDesign.spaceXs),
        const Row(
          children: [
            Icon(
              LucideIcons.lock,
              size: FFDesign.iconSm,
              color: FFColors.muted,
            ),
            SizedBox(width: FFDesign.spaceSm),
            Expanded(
              child: Text(
                'Your medication is private — your trainer never sees it. Trainer-added doses are marked By your trainer.',
                style: TextStyle(
                  color: FFColors.muted,
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Public entry for the debug screenshot harness.
  Future<void> addMedication(BuildContext context) => _add(context);

  Future<void> _add(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    final name = TextEditingController(text: p2s(existing?['name'])),
        doseC = TextEditingController(text: p2s(existing?['dose'])),
        noteC = TextEditingController(text: p2s(existing?['note']));
    var when = p2s(existing?['instruction']).isNotEmpty
        ? p2s(existing?['instruction'])
        : p2s(existing?['when'], 'After food');
    TimeOfDay parseT(String s) {
      final parts = s.split(':');
      return TimeOfDay(
        hour: int.tryParse(parts.first) ?? 9,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      );
    }

    var times = <TimeOfDay>[
      for (final e in (existing?['times'] as List? ?? const ['09:00']))
        parseT('$e'),
    ];
    var days = <String>[
      for (final e in (existing?['days'] as List? ?? _dayNames)) '$e',
    ];
    var startDate = p2s(existing?['startDate']).isNotEmpty
        ? p2s(existing?['startDate'])
        : todayKey();
    var endDate = p2s(existing?['endDate']);
    var active = existing?['active'] != false;
    var error = '';
    String fmtTime(TimeOfDay t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    Widget dateBtn(
      BuildContext c,
      String label,
      String value,
      ValueChanged<String> onPick,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.88,
            color: FFColors.muted,
          ),
        ),
        const SizedBox(height: FFDesign.spaceSm),
        ffFullBtn(
          OutlinedButton(
            style: ffSecondaryStyle(),
            onPressed: () async {
              final picked = await showDatePicker(
                context: c,
                initialDate: value.isEmpty ? DateTime.now() : parseKey(value),
                firstDate: DateTime(2000),
                lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
              );
              if (picked != null) onPick(dateKey(picked));
            },
            child: ffBtnText(value.isEmpty ? 'No end date' : fmtDate(value)),
          ),
        ),
      ],
    );
    await showFFSheet(
      context,
      title: existing == null
          ? 'Add medication'
          : 'Edit ${p2s(existing['name'])}',
      child: StatefulBuilder(
        builder: (c, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  LucideIcons.lock,
                  size: FFDesign.iconSm,
                  color: FFColors.muted,
                ),
                SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    'Private · only you. Doses appear in your diet plan by time, between meals.',
                    style: TextStyle(
                      color: FFColors.muted,
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            const Text(
              'Quick add',
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                color: FFColors.muted,
              ),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            Wrap(
              spacing: FFDesign.spaceSm,
              runSpacing: FFDesign.spaceSm,
              children: [
                for (final s in const [
                  ('Zinc', '1 tablet', 'After food', '09:00'),
                  ('Magnesium', '1 tablet', 'After food', '22:00'),
                  ('Vitamin D', '1 tablet', 'After food', '09:00'),
                  ('Omega-3', '1 capsule', 'With food', '13:00'),
                  ('Multivitamin', '1 tablet', 'After food', '09:00'),
                  ('Creatine', '5 g', 'Any time', '17:00'),
                ])
                  ChoiceChip(
                    label: Text(s.$1, maxLines: 1),
                    selected: name.text == s.$1,
                    onSelected: (_) => setLocal(() {
                      name.text = s.$1;
                      doseC.text = s.$2;
                      when = s.$3;
                      times = [parseT(s.$4)];
                    }),
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Omega-3',
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              textAlign: TextAlign.left,
              textAlignVertical: TextAlignVertical.center,
              controller: doseC,
              decoration: const InputDecoration(
                labelText: 'Dose',
                hintText: '1 tablet',
              ),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            ffDateRow(
              start: dateBtn(
                c,
                'Start date',
                startDate,
                (v) => setLocal(() => startDate = v),
              ),
              end: dateBtn(
                c,
                'End date (optional)',
                endDate,
                (v) => setLocal(() => endDate = v),
              ),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            const Text(
              'DAYS',
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.88,
                color: FFColors.muted,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: FFDesign.spaceSm,
              runSpacing: FFDesign.spaceSm,
              children: [
                for (final d in _dayNames)
                  ChoiceChip(
                    label: Text(d, maxLines: 1),
                    selected: days.contains(d),
                    onSelected: (sel) => setLocal(() {
                      if (sel) {
                        days = [...days, d];
                      } else {
                        days = days.where((e) => e != d).toList();
                      }
                      days.sort(
                        (a, b) => _dayNames
                            .indexOf(a)
                            .compareTo(_dayNames.indexOf(b)),
                      );
                    }),
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceLg),
            const Text(
              'TIMES',
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.88,
                color: FFColors.muted,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            for (var i = 0; i < times.length; i++) ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: ffSecondaryStyle(),
                      onPressed: () async {
                        final t = await showTimePicker(
                          context: c,
                          initialTime: times[i],
                        );
                        if (t != null) setLocal(() => times[i] = t);
                      },
                      child: ffBtnText(times[i].format(c)),
                    ),
                  ),
                  if (times.length > 1) ...[
                    const SizedBox(width: FFDesign.spaceSm),
                    IconButton(
                      tooltip: 'Remove time',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: const Icon(
                        LucideIcons.trash2,
                        size: FFDesign.iconMd,
                        color: FFColors.muted,
                      ),
                      onPressed: () => setLocal(() => times.removeAt(i)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            ffFullBtn(
              OutlinedButton(
                style: ffSecondaryStyle(),
                onPressed: times.length >= 6
                    ? null
                    : () async {
                        final t = await showTimePicker(
                          context: c,
                          initialTime: parseT(
                            const [
                              '08:00',
                              '13:00',
                              '20:00',
                              '22:00',
                              '06:00',
                              '17:00',
                            ].firstWhere(
                              (e) => !times.map(fmtTime).contains(e),
                              orElse: () => '09:00',
                            ),
                          ),
                        );
                        if (t == null) return;
                        if (times.any((e) => fmtTime(e) == fmtTime(t))) {
                          if (c.mounted)
                            toast(c, '${t.format(c)} is already added.');
                          return;
                        }
                        setLocal(
                          () => times = [...times, t]
                            ..sort((a, b) => fmtTime(a).compareTo(fmtTime(b))),
                        );
                      },
                child: ffBtnText('+ Add time'),
              ),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            Text(
              days.length == 7
                  ? 'Every day'
                  : days.isEmpty
                  ? 'Select at least one day'
                  : days.join(' · '),
              style: const TextStyle(
                color: FFColors.muted,
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            const Text(
              'WHEN TO TAKE',
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.88,
                color: FFColors.muted,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: FFDesign.spaceSm,
              runSpacing: FFDesign.spaceSm,
              children: [
                for (final v in const [
                  'Before food',
                  'With food',
                  'After food',
                  'Empty stomach',
                  'Any time',
                ])
                  ChoiceChip(
                    label: Text(v, maxLines: 1),
                    selected: when == v,
                    onSelected: (_) => setLocal(() => when = v),
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              controller: noteC,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. With warm water',
              ),
            ),
            if (existing != null)
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Medication active'),
                  value: active,
                  onChanged: (v) => setLocal(() => active = v ?? true),
                ),
              ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                error,
                style: const TextStyle(
                  color: FFColors.danger,
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceLg),
            ffFullBtn(
              FilledButton(
                style: ffPrimaryStyle(),
                onPressed: () {
                  if (name.text.trim().isEmpty) {
                    setLocal(() => error = 'Enter the medication name.');
                    return;
                  }
                  if (times.isEmpty) {
                    setLocal(() => error = 'Add at least one dose time.');
                    return;
                  }
                  if (days.isEmpty) {
                    setLocal(() => error = 'Select at least one day.');
                    return;
                  }
                  if (endDate.isNotEmpty && endDate.compareTo(startDate) < 0) {
                    setLocal(
                      () => error = "End date can't be before the start date.",
                    );
                    return;
                  }
                  final timeLabels = times.map(fmtTime).toList()..sort();
                  if (existing != null) {
                    existing.addAll({
                      'name': name.text.trim(),
                      'dose': doseC.text.trim(),
                      'when': when,
                      'instruction': when,
                      'times': timeLabels,
                      'days': days,
                      'startDate': startDate,
                      'endDate': endDate,
                      'note': noteC.text.trim(),
                      'active': active,
                      'private': true,
                    });
                  } else {
                    store.addTo('medications', {
                      'id': p2id('med'),
                      'phone': store.phone,
                      'name': name.text.trim(),
                      'dose': doseC.text.trim(),
                      'when': when,
                      'instruction': when,
                      'times': timeLabels,
                      'days': days,
                      'startDate': startDate,
                      'endDate': endDate,
                      'note': noteC.text.trim(),
                      'active': true,
                      'private': true,
                    });
                  }
                  store.save();
                  Navigator.pop(c);
                  toast(
                    context,
                    existing != null
                        ? '${name.text.trim()} updated — doses sit in your diet plan by time.'
                        : '${name.text.trim()} added to your diet plan at ${timeLabels.join(', ')}.',
                  );
                },
                child: ffBtnText(
                  existing == null ? 'Add to diet plan' : 'Save changes',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension _LastOrNull<T> on Iterable<T> {
  T? get lastOrNull => isEmpty ? null : last;
}

// ---------- diet-only monitor: routing, history, medication ----------

/// Diet-only client: enrolled for nutrition/diet coaching without
/// workout coaching. Explicit flags win; otherwise the enrollment
/// category/plan key must say nutrition/diet and must not say
/// fitness/personal/training/workout/muscle/hybrid (those include
/// workout coaching, e.g. "Fitness & Nutrition").
bool p2IsDietOnlyEnrollment(Map<String, dynamic> e) {
  if (e['dietOnly'] == true) return true;
  final service = p2s(e['serviceType']).toLowerCase();
  if (service == 'diet' || service == 'nutrition') return true;
  final text = [
    p2s(e['planKey']),
    p2s(e['category']),
    p2s(e['planTitle']),
  ].join(' ').toLowerCase();
  if (!text.contains('nutrition') && !text.contains('diet')) return false;
  return !RegExp(r'fitness|personal|training|workout|muscle|hybrid|strength')
      .hasMatch(text);
}

bool p2IsDietOnlyClient(FFStore store, String clientPhone) => store
    .list('enrollments')
    .where((e) => e['clientPhone'] == clientPhone)
    .any(p2IsDietOnlyEnrollment);

/// Monitor tabs for a client: diet-only clients never see the workout
/// monitor; everyone else keeps overview/diet/workout/health.
List<String> p2MonitorTabs(FFStore store, String clientPhone) =>
    p2IsDietOnlyClient(store, clientPhone)
    ? const ['overview', 'diet', 'health']
    : const ['overview', 'diet', 'workout', 'health'];

/// Tab a client monitor should open on.
String p2MonitorInitialTab(FFStore store, String clientPhone) =>
    p2IsDietOnlyClient(store, clientPhone) ? 'diet' : 'overview';

bool _p2AteDifferent(Map<String, dynamic> log) {
  var src = p2s(log['source']);
  if (src.isEmpty) {
    src = switch (p2s(log['kind'])) {
      'planned' => 'plan',
      'photo' => 'ai_photo',
      'different' => 'different',
      _ => 'plan',
    };
  }
  return src != 'plan';
}

const _p2DayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

bool _p2DueOn(Map<String, dynamic> m, String date) {
  final start = p2s(m['startDate']), end = p2s(m['endDate']);
  if (start.isNotEmpty && start.compareTo(date) > 0) return false;
  if (end.isNotEmpty && end.compareTo(date) < 0) return false;
  final days = m['days'];
  if (days is List && days.isNotEmpty) {
    final weekday = parseKey(date).weekday;
    if (!days.map((e) => '$e').contains(_p2DayNames[weekday - 1])) {
      return false;
    }
  }
  return true;
}

/// Medication/supplement doses a trainer may monitor for one day:
/// trainer-assigned supplements on the diet plan plus trainer-added
/// medication. User-added medication is private (Mahesh rule) and is
/// never included here.
List<Map<String, dynamic>> p2MedicationMonitor(
  FFStore store,
  String clientPhone,
  String date,
) {
  final plan = store.dietPlanFor(clientPhone, date);
  final items = <(Map<String, dynamic>, bool)>[
    for (final s in mapList(plan?['supplements']))
      if (s['active'] != false) (s, true),
    for (final m in store.medicationsFor(clientPhone))
      if (m['byTrainer'] == true || p2s(m['trainerPhone']).isNotEmpty)
        (m, true),
  ];
  final out = <Map<String, dynamic>>[];
  for (final (m, byTrainer) in items) {
    if (!_p2DueOn(m, date)) continue;
    for (final t in (m['times'] as List? ?? const [])) {
      out.add({
        'id': p2s(m['id']),
        'name': p2s(m['name']),
        'dose': p2s(m['dose']),
        'when': p2s(m['when']),
        'time': '$t',
        'byTrainer': byTrainer,
        'taken': p2DoseTaken(store, p2s(m['id']), date, '$t'),
      });
    }
  }
  out.sort((a, b) => p2s(a['time']).compareTo(p2s(b['time'])));
  return out;
}

/// One day of diet monitoring: planned vs ticked meals, adherence,
/// kcal/macros eaten, water and medication doses.
Map<String, dynamic> p2DietDaySummary(
  FFStore store,
  String clientPhone,
  String date,
) {
  final plan = store.dietPlanFor(clientPhone, date);
  final meals = p2Meals(plan);
  final logs = store.mealLogsOn(clientPhone, date);
  var ticked = 0, asPerPlan = 0, ateDifferent = 0;
  final mealRows = <Map<String, dynamic>>[];
  for (final m in meals) {
    final log = store.mealLogForMeal(clientPhone, date, m);
    if (log != null) {
      ticked++;
      if (_p2AteDifferent(log)) {
        ateDifferent++;
      } else {
        asPerPlan++;
      }
    }
    mealRows.add({
      'meal': m,
      'log': log,
      'ticked': log != null,
      'ateDifferent': log != null && _p2AteDifferent(log),
    });
  }
  final matchedKeys = <String>{
    for (final m in meals) ...[p2s(m['slot']), p2s(m['name'])],
  };
  final alsoAte = logs
      .where((l) => !matchedKeys.contains(p2s(l['_mealKey'])))
      .toList();
  int sumLogs(String k) => logs.fold(0, (a, l) => a + asInt(l[k]));
  int sumMeals(String k) => meals.fold(0, (a, m) => a + asInt(m[k]));
  final meds = p2MedicationMonitor(store, clientPhone, date);
  return {
    'date': date,
    'plan': plan,
    'meals': mealRows,
    'alsoAte': alsoAte,
    'mealCount': meals.length,
    'ticked': ticked,
    'asPerPlan': asPerPlan,
    'ateDifferent': ateDifferent,
    'missed': meals.length - ticked,
    'adherencePct': meals.isEmpty
        ? null
        : (ticked / meals.length * 100).round(),
    'plannedKcal': sumMeals('kcal'),
    'eatenKcal': sumLogs('kcal'),
    'plannedProtein': sumMeals('protein'),
    'eatenProtein': sumLogs('protein'),
    'waterMl': store.waterFor(clientPhone, date),
    'medication': meds,
    'medicationDue': meds.length,
    'medicationTaken': meds.where((m) => m['taken'] == true).length,
  };
}

/// Diet history, newest first, for the monitor history list. Days with
/// no plan and no logs are skipped unless [includeEmpty].
List<Map<String, dynamic>> p2DietHistory(
  FFStore store,
  String clientPhone, {
  int days = 30,
  String? endDate,
  bool includeEmpty = false,
}) {
  final end = endDate == null ? DateTime.now() : parseKey(endDate);
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < days; i++) {
    final date = dateKey(end.subtract(Duration(days: i)));
    final summary = p2DietDaySummary(store, clientPhone, date);
    if (!includeEmpty &&
        summary['plan'] == null &&
        (summary['ticked'] as int) == 0) {
      continue;
    }
    out.add(summary);
  }
  return out;
}

/// Trainer-facing medication adherence for one day (trainer-assigned
/// supplements/medication only — see [p2MedicationMonitor]).
class P2MedicationMonitorCard extends StatelessWidget {
  const P2MedicationMonitorCard({
    super.key,
    required this.store,
    required this.clientPhone,
    required this.date,
  });
  final FFStore store;
  final String clientPhone;
  final String date;

  @override
  Widget build(BuildContext context) {
    final doses = p2MedicationMonitor(store, clientPhone, date);
    final taken = doses.where((d) => d['taken'] == true).length;
    return FFCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Eyebrow('Medication & supplements'),
          const SizedBox(height: FFDesign.spaceSm),
          if (doses.isEmpty)
            const Text(
              'No trainer-assigned medication or supplements due this day.',
              style: TextStyle(color: FFColors.muted, height: 1.45),
            )
          else ...[
            Text(
              '$taken/${doses.length} doses taken',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            for (final d in doses)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Icon(
                      d['taken'] == true
                          ? LucideIcons.circleCheck
                          : LucideIcons.circle,
                      size: FFDesign.iconMd,
                      color: d['taken'] == true
                          ? FFColors.accent
                          : FFColors.muted,
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Text(
                        '${d['name']} · ${d['dose']} · ${d['when']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      p2s(d['time']),
                      style: const TextStyle(color: FFColors.muted),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// History day sheet: one day's meals (planned vs eaten), water,
/// medication and date-wise diet comments. Open from a history row or
/// a calendar/date-strip tap in the diet monitor.
Future<void> showP2DietHistoryDaySheet(
  BuildContext context,
  FFStore store,
  String clientPhone,
  String date,
) {
  final s = p2DietDaySummary(store, clientPhone, date);
  final adherence = s['adherencePct'];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: FFColors.sheet,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(FFDesign.sheetRadius),
      ),
    ),
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Text(
            fmtDate(date),
            style: const TextStyle(
              fontSize: FFDesign.textSection,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: FFDesign.spaceXs),
          Text(
            s['plan'] == null
                ? 'No diet plan on this day.'
                : '${s['ticked']}/${s['mealCount']} meals · '
                      '${adherence ?? 0}% adherence · '
                      '${s['eatenKcal']} of ${s['plannedKcal']} kcal · '
                      'water ${s['waterMl']} ml',
            style: const TextStyle(color: FFColors.muted, height: 1.45),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (final row in (s['meals'] as List).cast<Map<String, dynamic>>())
            Builder(
              builder: (_) {
                final meal = (row['meal'] as Map).cast<String, dynamic>();
                final log = row['log'] as Map<String, dynamic>?;
                final title = p2s(meal['title']).isEmpty
                    ? p2s(meal['slot'])
                    : '${p2s(meal['slot'])} · ${p2s(meal['title'])}';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FFCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              row['ticked'] == true
                                  ? LucideIcons.circleCheck
                                  : LucideIcons.circle,
                              size: FFDesign.iconMd,
                              color: row['ticked'] == true
                                  ? FFColors.accent
                                  : FFColors.muted,
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Expanded(
                              child: Text(
                                '$title · ${p2s(meal['time'])}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              '${asInt(meal['kcal'])} kcal',
                              style: const TextStyle(color: FFColors.muted),
                            ),
                          ],
                        ),
                        const SizedBox(height: FFDesign.spaceSm),
                        Text(
                          p2s(meal['itemsText'], p2s(meal['name'])),
                          style: const TextStyle(
                            color: FFColors.muted,
                            height: 1.4,
                          ),
                        ),
                        if (log != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              row['ateDifferent'] == true
                                  ? 'Ate different: ${p2s(log['name'], p2s(log['detail']))} · ${asInt(log['kcal'])} kcal'
                                  : 'Ate as planned',
                              style: TextStyle(
                                color: row['ateDifferent'] == true
                                    ? const Color(0xFFFEF08A)
                                    : FFColors.accent2,
                                fontWeight: FontWeight.w700,
                                fontSize: FFDesign.textCaption,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          if ((s['alsoAte'] as List).isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceXs),
            const Eyebrow('Also ate'),
            const SizedBox(height: FFDesign.spaceSm),
            for (final l in (s['alsoAte'] as List).cast<Map<String, dynamic>>())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${p2s(l['name'], p2s(l['detail'], 'Meal'))} · ${asInt(l['kcal'])} kcal',
                  style: const TextStyle(color: FFColors.muted),
                ),
              ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          P2MedicationMonitorCard(
            store: store,
            clientPhone: clientPhone,
            date: date,
          ),
          const SizedBox(height: FFDesign.spaceXl),
          FinalDietComments(store: store, clientPhone: clientPhone, date: date),
        ],
      ),
    ),
  );
}

// ---------- trainer approval gate + daily slots ----------
bool p2TrainerApproved(FFStore store) {
  final me = store.me;
  if (me == null) return false;
  // Existing onboarded trainers (incl. labelled TEST) stay live; new
  // Phase 2 signups carry approvalStatus pending until Admin approves.
  final st = p2s(me['approvalStatus']);
  return st.isEmpty || st == 'approved' || st == 'active';
}

class Phase2ApprovalGate extends StatelessWidget {
  const Phase2ApprovalGate({
    super.key,
    required this.store,
    required this.onSignOut,
  });
  final FFStore store;
  final VoidCallback onSignOut;
  @override
  Widget build(BuildContext context) {
    final me = store.me ?? {}, st = p2s(me['approvalStatus']);
    return Scaffold(
      body: FFBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: FFDesign.spaceXxl),
              const Icon(
                LucideIcons.hourglass,
                size: 44,
                color: FFColors.accent,
              ),
              const SizedBox(height: FFDesign.spaceXl),
              Text(
                st == 'rejected'
                    ? 'Application needs changes'
                    : 'Waiting for Admin approval',
                style: const TextStyle(
                  fontSize: FFDesign.textTitle,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                st == 'rejected' ? 'Update your application and submit again.' : 'Your trainer profile will go live after Admin approval. Clients, bookings, plans, chat and earnings unlock then.',
                style: const TextStyle(color: FFColors.muted, height: 1.55),
              ),
              const SizedBox(height: FFDesign.spaceXl),
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (label, done) in [
                      ('Profile details', p2s(me['name']).isNotEmpty),
                      ('Specialty', p2s(me['specialty']).isNotEmpty),
                      (
                        'Daily slots',
                        (me['slots'] as List?)?.isNotEmpty == true,
                      ),
                      (
                        'Service area',
                        p2s(me['city']).isNotEmpty ||
                            p2s(me['area']).isNotEmpty,
                      ),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Icon(
                              done
                                  ? LucideIcons.circleCheck
                                  : LucideIcons.circle,
                              color: done ? FFColors.accent : FFColors.muted,
                              size: FFDesign.iconMd,
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Expanded(child: Text(label, maxLines: 1)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceXl),
              if (st == 'rejected')
                ffFullBtn(
                  FilledButton(
                    style: ffPrimaryStyle(),
                    onPressed: () {
                      me['approvalStatus'] = 'pending';
                      store.save();
                      toast(context, 'Submitted for approval again.');
                    },
                    child: ffBtnText('Submit again'),
                  ),
                ),
              const SizedBox(height: FFDesign.spaceMd),
              ffFullBtn(
                OutlinedButton(
                  style: ffSecondaryStyle(),
                  onPressed: () => toast(
                    context,
                    'Status checked. Still waiting for Admin.',
                  ),
                  child: ffBtnText('Check status'),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              ffFullBtn(
                OutlinedButton(
                  style: ffSecondaryStyle(),
                  onPressed: onSignOut,
                  child: ffBtnText('Log out'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keep adding daily slots (any time), sorted, duplicates blocked.
class Phase2AddSlot extends StatelessWidget {
  const Phase2AddSlot({
    super.key,
    required this.store,
    required this.slots,
    required this.onChanged,
  });
  final FFStore store;
  final List<String> slots;
  final ValueChanged<List<String>> onChanged;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          style: ffSecondaryStyle(),
          icon: const Icon(LucideIcons.plus, size: FFDesign.iconMd),
          label: ffBtnText('Add slot'),
          onPressed: () async {
            final t = await showTimePicker(
              context: context,
              initialTime: const TimeOfDay(hour: 9, minute: 30),
            );
            if (t == null || !context.mounted) return;
            final label = t.format(context);
            if (slots.contains(label)) {
              toast(context, '$label is already a daily slot.');
              return;
            }
            final next = [...slots, label]
              ..sort((a, b) => _slotMin(a).compareTo(_slotMin(b)));
            onChanged(next);
            toast(context, 'Slot added — clients can book $label.');
          },
        ),
      ),
    ],
  );
  int _slotMin(String s) {
    final m = RegExp(
      r'(\d+):(\d+)\s*(AM|PM)?',
      caseSensitive: false,
    ).firstMatch(s);
    if (m == null) return 0;
    var h = int.parse(m.group(1)!);
    final pm = (m.group(3) ?? '').toUpperCase() == 'PM';
    if (pm && h < 12) h += 12;
    if (!pm && h == 12) h = 0;
    return h * 60 + int.parse(m.group(2)!);
  }
}

String p2Json(Object? v) => jsonEncode(v);
double p2Max(double a, double b) => math.max(a, b);
