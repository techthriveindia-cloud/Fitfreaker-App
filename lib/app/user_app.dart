import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import '../core/theme.dart';
import '../data/store.dart';
import '../features/nutrition/ai_nutrition.dart' as ai_nutrition;
import 'chat.dart';
import 'coach.dart';
import 'common.dart';
import 'final_sync.dart';
import 'phase2.dart';

/* =====================================================================
   User app — exact prototype parity port (Space fitfreaker-new-app).
   Home / Coach / Workout / Diet / Progress + Account.
   Data shapes stay compatible with the existing native store:
   workoutPlans / workoutSessions / tracker / dietPlans / mealLogs /
   water / weights / enrollments / bookings, extended with
   workoutDraft, waterEntries, progressPhotos, supportTickets.
   AI meal logging runs on-device (local nutrition estimator below);
   every AI value is labelled an estimate and stays editable.
   ===================================================================== */

// ---------------- small helpers ----------------

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

String _s(dynamic v) => v == null ? '' : '$v'.trim();

String _fmt1(num v) {
  final r = (v * 10).round() / 10;
  return r == r.roundToDouble() ? '${r.round()}' : r.toStringAsFixed(1);
}

/// Indian digit grouping without the rupee sign: 1,20,000
String _indian(num v) {
  final s = v.round().abs().toString();
  if (s.length <= 3) return '${v < 0 ? '-' : ''}$s';
  final tail = s.substring(s.length - 3);
  var head = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (head.length > 2) {
    parts.insert(0, head.substring(head.length - 2));
    head = head.substring(0, head.length - 2);
  }
  if (head.isNotEmpty) parts.insert(0, head);
  return '${v < 0 ? '-' : ''}${parts.join(',')},$tail';
}

String _clock(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

String _addDays(String key, int days) =>
    dateKey(parseKey(key).add(Duration(days: days)));

/// Prototype fmtDate: "Tue, 29 Dec 2026" (common fmtDate omits the year).
String _fmtDateY(String key) {
  if (key.length < 10) return key.isEmpty ? '—' : key;
  final d = parseKey(key.substring(0, 10));
  return '${daysShort[d.weekday - 1]}, ${d.day} ${monthsShort[d.month - 1]} ${d.year}';
}

const _amberBg = Color(0xFF2A2105);
const _amberText = FFColors.warningSoft;

Widget _gap(double h) => SizedBox(height: h);

void _callDialog(BuildContext context, String type) {
  showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('$type call'),
      content: const Text(
        'Native voice and video calling connects with the release build. '
        'Chat works now; call buttons unlock here for enrolled clients.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

TextStyle _dim([double size = FFDesign.textBody]) =>
    TextStyle(color: FFColors.muted, fontSize: size, height: 1.45);

/// Button standard (review bugs 8/9/14): primary, secondary and
/// danger actions are all 52 high with 15px one-line text. Standalone
/// actions span the full card/sheet width via [_fullBtn]; paired
/// actions share the row equally via Expanded. Only compact inline
/// chips (Modify, Resume…) pass a smaller minHeight explicitly.
const double _btnHeight = FFDesign.buttonHeight;
ButtonStyle _btnStyle({double minHeight = _btnHeight, double fontSize = FFDesign.buttonFontSize}) =>
    FilledButton.styleFrom(
      minimumSize: Size(0, minHeight),
      padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
      overlayColor: ffPressOverlay(WidgetStateProperty.all(FFColors.onAccent)),
      textStyle: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800),
    );
ButtonStyle _dangerStyle({double minHeight = _btnHeight}) =>
    OutlinedButton.styleFrom(
      minimumSize: Size(0, minHeight),
      padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
      foregroundColor: FFColors.danger,
      backgroundColor: FFColors.dangerBg.withValues(alpha: 0.4),
      side: const BorderSide(color: FFColors.dangerBorder),
      overlayColor: ffPressOverlay(WidgetStateProperty.all(FFColors.danger)),
      textStyle: const TextStyle(fontSize: FFDesign.buttonFontSize, fontWeight: FontWeight.w800),
    );
ButtonStyle _ghostStyle({double minHeight = _btnHeight}) =>
    OutlinedButton.styleFrom(
      minimumSize: Size(0, minHeight),
      padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
      overlayColor: ffPressOverlay(WidgetStateProperty.all(FFColors.text)),
      textStyle: const TextStyle(fontSize: FFDesign.buttonFontSize, fontWeight: FontWeight.w800),
    );

/// Standalone action: always spans the card/sheet width, aligned with
/// the actions above/below it (never shrink-wraps to its label).
Widget _fullBtn(Widget button) =>
    SizedBox(width: double.infinity, child: button);

/// Header actions (prototype 2026-12-31): chat + notifications only,
/// at most two 40px circles. Account opens from the Home avatar.
Widget _headerBtn(
  IconData icon,
  String label,
  VoidCallback onTap, {
  int badge = 0,
}) => Stack(
  clipBehavior: Clip.none,
  children: [
    GestureDetector(
      onTap: onTap,
      child: Container(
        width: FFDesign.headerActionSize,
        height: FFDesign.headerActionSize,
        decoration: BoxDecoration(
          color: FFColors.surface,
          shape: BoxShape.circle,
          border: Border.all(color: FFColors.border),
        ),
        child: Icon(icon, size: FFDesign.iconMd, color: FFColors.text, semanticLabel: label),
      ),
    ),
    if (badge > 0)
      Positioned(
        right: -4,
        top: -4,
        child: Container(
          constraints: const BoxConstraints(minWidth: 18),
          height: 18,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: FFColors.accent,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$badge',
            style: const TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w800,
              height: 1,
              color: FFColors.onAccent,
            ),
          ),
        ),
      ),
  ],
);

Widget _topActions(
  BuildContext context,
  FFStore store, {
  required VoidCallback onChat,
  VoidCallback? onAccount,
}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    _headerBtn(
      LucideIcons.messageCircle,
      'Chat',
      onChat,
      badge: ffTotalChatUnread(store),
    ),
    const SizedBox(width: FFDesign.spaceSm),
    _headerBtn(
      LucideIcons.bell,
      'Notifications',
      () => showFFNotificationsSheet(context, store),
      badge: ffUnreadNotifications(store),
    ),
  ],
);

/// Tab header (prototype TopHeader): title only, 20px w800, one line,
/// at most two actions. Subtitle kept at call sites, not rendered.
Widget _tabHeader(
  BuildContext context,
  FFStore store,
  String title,
  String subtitle, {
  required VoidCallback onChat,
  VoidCallback? onAccount,
}) => SizedBox(
  height: FFDesign.headerActionSize,
  child: Row(
    children: [
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: FFDesign.textSection,
            fontWeight: FontWeight.w800,
            height: 1.15,
            letterSpacing: -0.3,
          ),
        ),
      ),
      const SizedBox(width: FFDesign.spaceMd),
      _topActions(context, store, onChat: onChat, onAccount: onAccount),
    ],
  ),
);

/// Section head: 17px w800, mt-0.5 12px sub, mb-3 (prototype sectionHead).
Widget _sectionHead2(String title, String sub, [Widget? action]) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w700,
                height: 1.2,
                letterSpacing: -0.25,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w600,
                  color: FFColors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
      if (action != null) ...[const SizedBox(width: FFDesign.spaceMd), action],
    ],
  ),
);

Widget _sourceBadge(String source) {
  final (label, bg, fg) = switch (source) {
    'ai_photo' => (
      'AI photo',
      const Color(0xFF2A2A12),
      const Color(0xFFFEF08A),
    ),
    'ai_text' => ('AI log', FFColors.accentSoft, FFColors.accent2),
    'different' => ('Ate different', const Color(0xFF33240A), _amberText),
    'plan' ||
    'planned' => ('As per plan', FFColors.accentSoft2, FFColors.accent2),
    'catalogue' => ('Catalogue', FFColors.surface2, FFColors.muted),
    'favourite' => (
      'Favourite',
      const Color(0xFF2A1218),
      const Color(0xFFFDA4AF),
    ),
    'recipe' => ('Recipe', const Color(0xFF12202A), const Color(0xFF7DD3FC)),
    _ => ('', FFColors.surface2, FFColors.muted),
  };
  if (label.isEmpty) return const SizedBox.shrink();
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (source.startsWith('ai') ||
            source == 'favourite' ||
            source == 'recipe') ...[
          Icon(
            source == 'favourite'
                ? LucideIcons.heart
                : source == 'recipe'
                ? LucideIcons.salad
                : LucideIcons.sparkles,
            size: FFDesign.iconSm,
            color: fg,
          ),
          const SizedBox(width: FFDesign.spaceXs),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ],
    ),
  );
}

// ---------------- targets / profile ----------------

class _Targets {
  const _Targets(this.kcal, this.protein, this.carbs, this.fat, this.waterMl);
  final int kcal;
  final int protein;
  final int carbs;
  final int fat;
  final int waterMl;
}

_Targets _targets(FFStore store) {
  final me = store.me;
  final kcal = asInt(me?['calorieTarget'], 2200);
  final protein = asInt(me?['proteinTarget'], 160);
  final carbs = asInt(me?['carbsTarget'], (kcal * 0.4 / 4).round());
  final fat = asInt(me?['fatTarget'], (kcal * 0.25 / 9).round());
  var water = asInt(me?['waterTargetMl']);
  if (water <= 0) water = asInt(me?['waterTarget'], 8) * 250;
  return _Targets(kcal, protein, carbs, fat, water);
}

/// Prototype estimateTargets (Mifflin-St Jeor + activity + goal adjust).
({int bmr, int tdee, int kcal, int protein, int carbs, int fat})
_estimateTargets(Map<String, dynamic> f) {
  final age = asDouble(f['age'], 30) == 0 ? 30 : asDouble(f['age']);
  final h = asDouble(f['heightCm'], 170) == 0 ? 170 : asDouble(f['heightCm']);
  final w = asDouble(f['weightKg'], 70) == 0 ? 70 : asDouble(f['weightKg']);
  final bmr =
      (10 * w + 6.25 * h - 5 * age + (f['gender'] == 'Female' ? -161 : 5))
          .round();
  final factor = switch (_s(f['activity'])) {
    'Sedentary' => 1.2,
    'Light' => 1.375,
    'Active' => 1.725,
    'Athlete' => 1.9,
    _ => 1.55,
  };
  final tdee = (bmr * factor).round();
  final goal = _s(f['goal']).toLowerCase();
  final adjust = RegExp(r'loss|fat').hasMatch(goal)
      ? -400
      : RegExp(r'gain|muscle').hasMatch(goal)
      ? 300
      : 0;
  final kcal = math.max(1200, tdee + adjust);
  final protein =
      (w * (RegExp(r'muscle|gain|strength').hasMatch(goal) ? 2 : 1.6)).round();
  final fat = (kcal * 0.25 / 9).round();
  final carbs = math.max(50, ((kcal - protein * 4 - fat * 9) / 4).round());
  return (
    bmr: bmr,
    tdee: tdee,
    kcal: kcal,
    protein: protein,
    carbs: carbs,
    fat: fat,
  );
}

String _gymName(FFStore store) {
  final me = store.me;
  final g = me?['gym'];
  if (g is Map) return _s(g['name']);
  return _s(me?['gymName']);
}

String _gymAddress(FFStore store) {
  final me = store.me;
  final g = me?['gym'];
  if (g is Map) return _s(g['address']);
  return _s(me?['gymAddress']);
}

/// Latest enrollment + computed expiry (coach.dart stores package + date).
Map<String, dynamic>? _activeEnrollment(FFStore store) {
  final phone = store.phone ?? '';
  final list = store.enrollmentsForClient(phone);
  if (list.isEmpty) return null;
  final e = Map<String, dynamic>.from(list.last);
  if (_s(e['expiry']).isEmpty) {
    final start = _s(e['date']).isEmpty ? todayKey() : _s(e['date']);
    final pkg = _s(e['package']);
    var months = 0;
    for (final d in Catalogue.durations) {
      if (d['label'] == pkg) months = d['months'] as int;
    }
    if (months == 0) {
      e['expiry'] = start;
    } else {
      final d0 = parseKey(start);
      e['expiry'] = dateKey(DateTime(d0.year, d0.month + months, d0.day));
    }
  }
  e['planTitle'] = _s(e['planTitle']).isEmpty
      ? _s(e['package'])
      : e['planTitle'];
  return e;
}

// ---------------- workout plan model ----------------

const _rotationLabels = {'Legs & Glutes': 'Leg Day'};

/// All assigned plans for the client, one row per title (latest wins),
/// in assignment order — the prototype rotation.
List<Map<String, dynamic>> _assignedPlans(FFStore store) {
  final phone = store.phone ?? '';
  final byTitle = <String, Map<String, dynamic>>{};
  for (final p in store.list('workoutPlans')) {
    if (p['clientPhone'] != phone) continue;
    if (p['active'] == false) continue;
    byTitle[_s(p['title']).isEmpty ? "Today's workout" : _s(p['title'])] = p;
  }
  final all = byTitle.values.toList();
  final trainer = all.where((p) => !p2IsOwn(p)).toList();
  return trainer.isNotEmpty ? trainer : all;
}

List<Map<String, dynamic>> _mySessions(FFStore store) {
  final phone = store.phone ?? '';
  final list =
      store
          .list('workoutSessions')
          .where((s) => s['clientPhone'] == phone)
          .toList()
        ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));
  return list;
}

List<Map<String, dynamic>> _trackerEntries(FFStore store) {
  final phone = store.phone ?? '';
  final list =
      store.list('tracker').where((t) => t['clientPhone'] == phone).toList()
        ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));
  return list;
}

/// Prototype onePlanPerDay: today's one plan, ordered rotation, status.
({
  List<Map<String, dynamic>> ordered,
  Map<String, dynamic>? todayPlan,
  Map<String, dynamic>? tomorrowPlan,
  int roundDone,
  bool doneToday,
})
_onePlanPerDay(FFStore store) {
  final assigned = _assignedPlans(store);
  final sessions = _mySessions(store);
  final today = todayKey();
  final todaySession = store.workoutSessionFor(store.phone ?? '', today);
  final doneToday = todaySession != null;
  if (assigned.isEmpty) {
    return (
      ordered: const [],
      todayPlan: null,
      tomorrowPlan: null,
      roundDone: 0,
      doneToday: doneToday,
    );
  }
  final titles = assigned.map((p) => _s(p['title'])).toList();
  Map<String, dynamic>? todayPlan;
  if (doneToday) {
    todayPlan = assigned
        .where((p) => _s(p['title']) == _s(todaySession['title']))
        .firstOrNull;
  }
  final draft = store.db['workoutDraft'];
  if (todayPlan == null && draft is Map && _s(draft['date']) == today) {
    todayPlan = assigned
        .where((p) => _s(p['title']) == _s(draft['title']))
        .firstOrNull;
  }
  // Rotation: next title after the last recorded assigned workout.
  final doneTitles = sessions.reversed.map((s) => _s(s['title'])).toList();
  var lastIdx = -1;
  for (final t in doneTitles) {
    final i = titles.indexOf(t);
    if (i >= 0) {
      lastIdx = i;
      break;
    }
  }
  final nextIdx = lastIdx >= 0 ? (lastIdx + 1) % assigned.length : 0;
  todayPlan ??= assigned[nextIdx];
  final todayIdx = assigned.indexOf(todayPlan);
  final ordered = List.generate(
    assigned.length,
    (i) => assigned[(todayIdx + i) % assigned.length],
  );
  final roundSet = <String>{};
  for (final t in doneTitles) {
    if (!titles.contains(t)) continue;
    if (roundSet.contains(t)) break;
    roundSet.add(t);
    if (roundSet.length >= assigned.length) break;
  }
  return (
    ordered: ordered,
    todayPlan: todayPlan,
    tomorrowPlan: ordered.length > 1 ? ordered[1] : ordered[0],
    roundDone: roundSet.length,
    doneToday: doneToday,
  );
}

String _planStatusLabel(int index, bool doneToday) {
  if (doneToday)
    return index == 0
        ? 'Done today'
        : index == 1
        ? 'Tomorrow'
        : 'Later';
  return index == 0
      ? 'Not completed yet'
      : index == 1
      ? 'Tomorrow'
      : 'Later';
}

/// Normalise any exercise shape into recordable sets [{kg, reps, done}].
/// Prototype set types (SET_TYPE_META): label / short / help.
const _setTypeMeta = <String, (String, String, String)>{
  'working': ('Working set', 'WORK', 'Normal set — counts for volume and PR.'),
  'warmup': (
    'Warm-up set',
    'WARM',
    'Light set — no volume, no PR, short rest.',
  ),
  'superset': (
    'Superset set',
    'SUPER',
    'Go straight to the paired exercise, then rest.',
  ),
  'drop': ('Drop set', 'DROP', 'Reduce the weight and keep going, no rest.'),
  'timed': ('Timed set', 'TIME', 'Hold or work for seconds instead of reps.'),
  'cardio': ('Cardio set', 'CARDIO', 'Distance in km and time in minutes.'),
  'bodyweight': (
    'Bodyweight set',
    'BODY',
    'Reps at bodyweight; weight is added kg only.',
  ),
};

String _setType(Map<String, dynamic> s) =>
    _setTypeMeta.containsKey(_s(s['type'])) ? _s(s['type']) : 'working';

List<Map<String, dynamic>> _exerciseSets(
  Map<String, dynamic> e, {
  bool markDone = false,
}) {
  final sets = e['sets'];
  if (sets is List && sets.isNotEmpty && sets.first is Map) {
    return mapList(sets)
        .map(
          (s) => <String, dynamic>{
            'kg': asDouble(s['kg'] ?? s['weight']),
            'reps': asInt(s['reps'], 10),
            'done': s['done'] == true || markDone,
            'type': _setType(s),
          },
        )
        .toList();
  }
  final details = mapList(e['setDetails']);
  if (details.isNotEmpty) {
    return details
        .map(
          (s) => <String, dynamic>{
            'kg': asDouble(s['weight']),
            'reps': asInt(s['reps'], asInt(e['reps'], 10)),
            'done': markDone,
            'type': _setType(s),
          },
        )
        .toList();
  }
  final count = math.min(20, math.max(1, asInt(sets, 3)));
  final loadMatch = RegExp(r'^(\d+(?:\.\d+)?)\s*kg').firstMatch(_s(e['load']));
  final kg = loadMatch == null ? 0.0 : double.parse(loadMatch.group(1)!);
  final reps = asInt(RegExp(r'\d+').firstMatch(_s(e['reps']))?.group(0), 10);
  return List.generate(
    count,
    (_) => <String, dynamic>{
      'kg': kg,
      'reps': reps,
      'done': markDone,
      'type': 'working',
    },
  );
}

int _restSeconds(dynamic rest) {
  if (rest is num) return rest.toInt().clamp(5, 600).toInt();
  final s = _s(rest);
  final n = double.tryParse(RegExp(r'[\d.]+').firstMatch(s)?.group(0) ?? '');
  if (n == null || n <= 0) return 90;
  return (s.contains('min') ? n * 60 : n).round().clamp(5, 600).toInt();
}

String _repsLabel(String reps) =>
    RegExp(r'[a-zA-Z]').hasMatch(reps) ? reps : '$reps reps';

String _planSetLabel(Map<String, dynamic> s, int i) =>
    'Set ${i + 1} · ${_s(s['weight']).isNotEmpty ? '${_s(s['weight'])} kg × ' : ''}${_repsLabel(_s(s['reps']))}';

/// PlanSetChips: trainer per-set rows as lime chips (ml-11 handled by caller).
Widget _planSetChips(Map<String, dynamic> e) {
  final details = mapList(e['setDetails']);
  if (details.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Wrap(
      spacing: FFDesign.spaceSm,
      runSpacing: FFDesign.spaceSm,
      children: details
          .asMap()
          .entries
          .map(
            (en) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: FFColors.accentSoft2,
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
              ),
              child: Text(
                _planSetLabel(en.value, en.key),
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.accent2,
                ),
              ),
            ),
          )
          .toList(),
    ),
  );
}

({String type, String url})? _demoOf(Map<String, dynamic> e) {
  var url = _s(e['demoUrl']).isNotEmpty ? _s(e['demoUrl']) : _s(e['demo']);
  final t = _s(e['demoType']);
  // Bundled open-exercises-3d animation (catalogue/template exercises):
  // resolve from animationId when the asset path was not carried over.
  if (t == 'bundled_animation' || url.startsWith('assets/exercises/media/')) {
    if (url.isEmpty && _s(e['animationId']).isNotEmpty) {
      url =
          'assets/exercises/media/${_s(e['animationId'])}/'
          '${e['hold'] == true ? 'still' : 'animation'}.webp';
    }
    if (url.isNotEmpty) return (type: 'bundled_animation', url: url);
  }
  if (url.isEmpty) return null;
  if (_youtubeId(url) != null ||
      RegExp(r'youtube\.com|youtu\.be').hasMatch(url)) {
    return (type: 'youtube', url: url);
  }
  if (['video', 'gif', 'image', 'youtube'].contains(t))
    return (type: t, url: url);
  if (RegExp(
    r'\.(mp4|webm|mov|m4v)(\?|#|$)',
    caseSensitive: false,
  ).hasMatch(url)) {
    return (type: 'video', url: url);
  }
  return (type: url.toLowerCase().contains('.gif') ? 'gif' : 'image', url: url);
}

String _demoKindLabel(String t) => t == 'youtube'
    ? 'YouTube'
    : t == 'video'
    ? 'Video'
    : t == 'gif'
    ? 'GIF'
    : t == 'bundled_animation'
    ? 'Animation'
    : 'Image';

String? _youtubeId(String url) => RegExp(
  r'(?:(?:[a-z]+\.)?youtube(?:-nocookie)?\.com/(?:watch\?[^#]*v=|shorts/|embed/|live/|v/)|youtu\.be/)([A-Za-z0-9_-]{6,})',
  caseSensitive: false,
).firstMatch(url.trim())?.group(1);

const _exerciseMeta = <String, (String, String)>{
  'Cable Lat Pulldown': ('Lats', 'Cable'),
  'Lat Pulldown': ('Lats', 'Cable'),
  'Pull-Ups / Lat Pulldown': ('Lats', 'Bodyweight'),
  'Barbell Bent Over Row': ('Upper back', 'Barbell'),
  'Barbell Row': ('Upper back', 'Barbell'),
  'Cable Rope Seated Row': ('Upper back', 'Cable'),
  'Seated Cable Row': ('Upper back', 'Cable'),
  'One-Arm DB Row': ('Lats', 'Dumbbell'),
  'Deadlift': ('Posterior chain', 'Barbell'),
  'Face Pull': ('Rear delts', 'Cable'),
  'Barbell Curl': ('Biceps', 'Barbell'),
  'Dumbbell Hammer Curl': ('Biceps', 'Dumbbell'),
  'Incline DB Curl': ('Biceps', 'Dumbbell'),
  'Barbell Bench Press': ('Chest', 'Barbell'),
  'Incline DB Press': ('Chest', 'Dumbbell'),
  'Incline Dumbbell Press': ('Chest', 'Dumbbell'),
  'Cable Fly': ('Chest', 'Cable'),
  'Shoulder Press': ('Shoulders', 'Dumbbell'),
  'Overhead Press': ('Shoulders', 'Barbell'),
  'Lateral Raises': ('Shoulders', 'Dumbbell'),
  'Tricep Pushdown': ('Triceps', 'Cable'),
  'Push-Ups': ('Chest', 'Bodyweight'),
  'Barbell Squat': ('Quads', 'Barbell'),
  'Goblet Squat': ('Quads', 'Dumbbell'),
  'Leg Press': ('Quads', 'Machine'),
  'Romanian Deadlift': ('Hamstrings', 'Barbell'),
  'Walking Lunges': ('Glutes', 'Dumbbell'),
  'Hip Thrust': ('Glutes', 'Barbell'),
  'Standing Calf Raises': ('Calves', 'Machine'),
  'Leg Extension': ('Quads', 'Machine'),
  'Seated Leg Curl': ('Hamstrings', 'Machine'),
  'Plank': ('Core', 'Bodyweight'),
};

(String, String) _metaFor(String name) =>
    _exerciseMeta[name] ?? ('Full body', 'Bodyweight');

/// Prototype EXERCISE_LIBRARY: EXERCISE_META entries (3 x 10, rest 90s)
/// plus the extra machine/cable moves with their own sets/reps/rest.
typedef _LibEx = ({String name, int sets, String reps, String rest});
const _exerciseLibrary = <_LibEx>[
  (name: 'Cable Lat Pulldown', sets: 3, reps: '10', rest: '90s'),
  (name: 'Lat Pulldown', sets: 3, reps: '10', rest: '90s'),
  (name: 'Pull-Ups / Lat Pulldown', sets: 3, reps: '10', rest: '90s'),
  (name: 'Barbell Bent Over Row', sets: 3, reps: '10', rest: '90s'),
  (name: 'Barbell Row', sets: 3, reps: '10', rest: '90s'),
  (name: 'Cable Rope Seated Row', sets: 3, reps: '10', rest: '90s'),
  (name: 'Seated Cable Row', sets: 3, reps: '10', rest: '90s'),
  (name: 'One-Arm DB Row', sets: 3, reps: '10', rest: '90s'),
  (name: 'Deadlift', sets: 3, reps: '10', rest: '90s'),
  (name: 'Face Pull', sets: 3, reps: '10', rest: '90s'),
  (name: 'Barbell Curl', sets: 3, reps: '10', rest: '90s'),
  (name: 'Dumbbell Hammer Curl', sets: 3, reps: '10', rest: '90s'),
  (name: 'Incline DB Curl', sets: 3, reps: '10', rest: '90s'),
  (name: 'Barbell Bench Press', sets: 3, reps: '10', rest: '90s'),
  (name: 'Incline DB Press', sets: 3, reps: '10', rest: '90s'),
  (name: 'Incline Dumbbell Press', sets: 3, reps: '10', rest: '90s'),
  (name: 'Cable Fly', sets: 3, reps: '10', rest: '90s'),
  (name: 'Shoulder Press', sets: 3, reps: '10', rest: '90s'),
  (name: 'Overhead Press', sets: 3, reps: '10', rest: '90s'),
  (name: 'Lateral Raises', sets: 3, reps: '10', rest: '90s'),
  (name: 'Tricep Pushdown', sets: 3, reps: '10', rest: '90s'),
  (name: 'Push-Ups', sets: 3, reps: '10', rest: '90s'),
  (name: 'Barbell Squat', sets: 3, reps: '10', rest: '90s'),
  (name: 'Goblet Squat', sets: 3, reps: '10', rest: '90s'),
  (name: 'Leg Press', sets: 3, reps: '10', rest: '90s'),
  (name: 'Romanian Deadlift', sets: 3, reps: '10', rest: '90s'),
  (name: 'Walking Lunges', sets: 3, reps: '10', rest: '90s'),
  (name: 'Hip Thrust', sets: 3, reps: '10', rest: '90s'),
  (name: 'Standing Calf Raises', sets: 3, reps: '10', rest: '90s'),
  (name: 'Leg Extension', sets: 3, reps: '10', rest: '90s'),
  (name: 'Seated Leg Curl', sets: 3, reps: '10', rest: '90s'),
  (name: 'Plank', sets: 3, reps: '10', rest: '90s'),
  (name: 'Chest Press Machine', sets: 3, reps: '10', rest: '90s'),
  (name: 'Pec Deck Fly', sets: 3, reps: '12', rest: '60s'),
  (name: 'Assisted Pull-Up', sets: 3, reps: '8', rest: '90s'),
  (name: 'Smith Machine Squat', sets: 4, reps: '8', rest: '120s'),
  (name: 'Cable Lateral Raise', sets: 3, reps: '15', rest: '45s'),
  (name: 'Overhead Cable Extension', sets: 3, reps: '12', rest: '60s'),
  (name: 'Preacher Curl', sets: 3, reps: '10', rest: '60s'),
  (name: 'Cable Crunch', sets: 3, reps: '15', rest: '45s'),
  (name: 'Hanging Leg Raise', sets: 3, reps: '12', rest: '60s'),
];

({double weight, int reps})? _lastLogged(
  FFStore store,
  String name, {
  bool excludeToday = false,
}) {
  for (final s in _mySessions(store).reversed) {
    if (excludeToday && _s(s['date']) == todayKey()) continue;
    for (final a in mapList(s['actuals'])) {
      if (_s(a['name']) != name) continue;
      final detail = mapList(a['setsDetail']);
      if (detail.isNotEmpty) {
        final done = detail.where((x) => x['done'] == true).toList();
        final pool = done.isNotEmpty ? done : detail;
        final best = pool.reduce(
          (x, y) => asDouble(x['weight']) >= asDouble(y['weight']) ? x : y,
        );
        if (asDouble(best['weight']) > 0) {
          return (weight: asDouble(best['weight']), reps: asInt(best['reps']));
        }
      }
      if (asDouble(a['weight']) > 0) {
        return (weight: asDouble(a['weight']), reps: asInt(a['reps']));
      }
    }
  }
  return null;
}

String _recordedSummary(Map<String, dynamic>? session) {
  if (session == null) return '';
  final parts = <String>[];
  if (session['exercisesDone'] != null) {
    parts.add('${asInt(session['exercisesDone'])} exercises');
  }
  if (asInt(session['setsTotal']) > 0) {
    parts.add(
      '${asInt(session['setsDone'])}/${asInt(session['setsTotal'])} sets',
    );
  } else if (asInt(session['setsDone']) > 0) {
    parts.add('${asInt(session['setsDone'])} sets');
  }
  if (asDouble(session['volumeKg']) > 0) {
    parts.add('${_indian(asDouble(session['volumeKg']))} kg volume');
  }
  if (asInt(session['durationSec']) > 0) {
    parts.add(_clock(asInt(session['durationSec'])));
  } else if (asInt(session['minutes']) > 0) {
    parts.add('${asInt(session['minutes'])} min');
  }
  return parts.join(' · ');
}

/// "Edited Mon, 28 Dec 2026 · 11:42 pm (2 edits)" — full date + time.
String _editedLabel(Map<String, dynamic>? session) {
  if (session == null) return '';
  final editedAt = _s(session['editedAt']);
  final modified = _s(session['modifiedDate']);
  if (editedAt.isEmpty && modified.isEmpty) return '';
  final d = editedAt.isEmpty ? null : DateTime.tryParse(editedAt)?.toLocal();
  final datePart = modified.isNotEmpty
      ? _fmtDateY(modified)
      : d != null
      ? _fmtDateY(dateKey(d))
      : '';
  var timePart = '';
  if (d != null) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    timePart =
        '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'pm' : 'am'}';
  }
  final count = asInt(session['editCount']);
  final base = [datePart, timePart].where((x) => x.isNotEmpty).join(' · ');
  return base.isEmpty
      ? 'Edited after finishing'
      : 'Edited $base${count > 1 ? ' ($count edits)' : ''}';
}

// ---------------- food catalogue + on-device AI estimator ----------------

/* Indian food catalogue (prototype FOODS). Values are estimates per
   stated serving. */
class _Food {
  const _Food(
    this.name,
    this.category,
    this.serving,
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.alternative,
  );
  final String name;
  final String category;
  final String serving;
  final int kcal;
  final int protein;
  final int carbs;
  final int fat;
  final String alternative;
}

const _foods = <_Food>[
  _Food(
    'Idli + Sambar',
    'South Indian',
    '3 idli + 1 bowl sambar',
    330,
    11,
    58,
    5,
    'Masala Dosa',
  ),
  _Food(
    'Masala Dosa',
    'South Indian',
    '1 dosa + chutney + sambar',
    420,
    9,
    62,
    14,
    'Idli + Sambar',
  ),
  _Food('Poha', 'Traditional', '1 plate (150 g)', 300, 7, 52, 7, 'Upma'),
  _Food('Upma', 'Traditional', '1 bowl (180 g)', 320, 8, 50, 9, 'Poha'),
  _Food(
    'Oats with Milk',
    'Vegetarian',
    '40 g oats + 200 ml milk',
    290,
    12,
    42,
    8,
    'Curd Rice',
  ),
  _Food(
    'Roti + Dal + Sabzi',
    'North Indian',
    '2 roti + 1 bowl dal + sabzi',
    520,
    19,
    78,
    14,
    'Rice + Dal + Sabzi',
  ),
  _Food(
    'Rice + Dal + Sabzi',
    'North Indian',
    '1.5 cup rice + dal + sabzi',
    560,
    18,
    92,
    12,
    'Roti + Dal + Sabzi',
  ),
  _Food(
    'Rajma + Rice + Curd',
    'North Indian',
    '1 bowl rajma + 1.5 cup rice',
    600,
    22,
    95,
    13,
    'Roti + Dal + Sabzi',
  ),
  _Food(
    'Paneer Bhurji + Roti',
    'High-protein',
    '100 g paneer + 2 roti',
    540,
    30,
    42,
    26,
    'Tofu Stir-fry + Rice',
  ),
  _Food(
    'Tofu Stir-fry + Rice',
    'Vegan',
    '120 g tofu + 1 cup rice',
    470,
    24,
    55,
    16,
    'Sprouts Salad',
  ),
  _Food(
    'Egg Omelette + Toast',
    'High-protein',
    '3 eggs + 2 toast',
    410,
    24,
    30,
    20,
    'Paneer Bhurji + Roti',
  ),
  _Food(
    'Grilled Chicken + Rice',
    'Non-vegetarian',
    '150 g chicken + 1 cup rice',
    580,
    48,
    58,
    14,
    'Chicken Curry + Roti',
  ),
  _Food(
    'Chicken Curry + Roti',
    'Non-vegetarian',
    '150 g chicken + 2 roti',
    600,
    44,
    50,
    22,
    'Grilled Chicken + Rice',
  ),
  _Food(
    'Sprouts Salad',
    'Vegan',
    '1 bowl (150 g)',
    210,
    13,
    30,
    4,
    'Roasted Chana + Buttermilk',
  ),
  _Food(
    'Curd Rice',
    'South Indian',
    '1 bowl (250 g)',
    380,
    10,
    60,
    10,
    'Rice + Dal + Sabzi',
  ),
  _Food(
    'Roasted Chana + Buttermilk',
    'Snacks',
    '50 g chana + 200 ml buttermilk',
    240,
    12,
    32,
    6,
    'Sprouts Salad',
  ),
  _Food(
    'Whey Protein Shake',
    'High-protein',
    '1 scoop + water',
    120,
    24,
    3,
    2,
    'Egg Omelette + Toast',
  ),
  _Food(
    'Dal + Quinoa + Veg',
    'Vegetarian',
    '1 bowl dal + 1 cup quinoa',
    510,
    24,
    68,
    13,
    'Roti + Dal + Sabzi',
  ),
];

bool _foodVeg(_Food f) =>
    f.category != 'Non-vegetarian' &&
    !RegExp(r'egg|chicken|fish|mutton', caseSensitive: false).hasMatch(f.name);

/* On-device nutrition estimator (the prototype calls a cloud AI; the
   native build estimates locally from this standard-values table so
   the AI log works offline). Per-serving values; grams = weight of one
   serving for g/ml scaling; micros per serving where known. */
class _Nutri {
  const _Nutri(
    this.name,
    this.aliases,
    this.unit,
    this.grams,
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre, [
    this.micros = const {},
  ]);
  final String name;
  final List<String> aliases;
  final String unit;
  final double grams;
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
  final double fibre;
  final Map<String, double> micros;
}

const _nutriDb = <_Nutri>[
  _Nutri(
    'Boiled Egg',
    ['boiled egg', 'egg'],
    'piece',
    50,
    78,
    6.3,
    0.6,
    5.3,
    0,
    {
      'vitaminD_mcg': 1.1,
      'vitaminB12_mcg': 0.6,
      'vitaminA_mcg': 80,
      'calcium_mg': 28,
      'iron_mg': 0.9,
      'sodium_mg': 62,
      'saturatedFat': 1.6,
    },
  ),
  _Nutri(
    'Boiled Egg White',
    ['egg white', 'egg whites'],
    'piece',
    33,
    17,
    3.6,
    0.2,
    0.1,
    0,
    {'sodium_mg': 55, 'potassium_mg': 54},
  ),
  _Nutri(
    'Egg Omelette',
    ['omelette', 'omlette', 'omelet'],
    'piece',
    60,
    110,
    7,
    1,
    8.5,
    0,
    {
      'vitaminD_mcg': 1,
      'vitaminB12_mcg': 0.5,
      'sodium_mg': 160,
      'saturatedFat': 2.6,
    },
  ),
  _Nutri(
    'Raw Oats',
    ['oats', 'oatmeal'],
    'g',
    40,
    156,
    5.3,
    26.5,
    2.8,
    4.2,
    {'iron_mg': 1.9, 'magnesium_mg': 71, 'zinc_mg': 1.6, 'potassium_mg': 173},
  ),
  _Nutri(
    'Milk',
    ['milk'],
    'ml',
    200,
    122,
    6.4,
    9.6,
    6.6,
    0,
    {
      'calcium_mg': 226,
      'vitaminB12_mcg': 0.9,
      'vitaminD_mcg': 0.2,
      'potassium_mg': 300,
      'totalSugar': 9.6,
      'saturatedFat': 4.2,
    },
  ),
  _Nutri(
    'Curd / Yogurt',
    ['curd', 'yogurt', 'yoghurt', 'dahi'],
    'bowl',
    150,
    92,
    5.3,
    7,
    4.9,
    0,
    {
      'calcium_mg': 165,
      'vitaminB12_mcg': 0.6,
      'potassium_mg': 234,
      'totalSugar': 7,
    },
  ),
  _Nutri(
    'Buttermilk',
    ['buttermilk', 'chaas'],
    'ml',
    200,
    62,
    3.3,
    5.4,
    2.2,
    0,
    {'calcium_mg': 116, 'sodium_mg': 210, 'potassium_mg': 180},
  ),
  _Nutri(
    'Paneer',
    ['paneer'],
    'g',
    100,
    265,
    18,
    3.6,
    20.8,
    0,
    {
      'calcium_mg': 480,
      'vitaminB12_mcg': 0.8,
      'saturatedFat': 13,
      'sodium_mg': 40,
    },
  ),
  _Nutri(
    'Tofu',
    ['tofu', 'soya paneer'],
    'g',
    100,
    83,
    8,
    1.7,
    4.8,
    0.3,
    {'calcium_mg': 350, 'iron_mg': 2.7, 'magnesium_mg': 30},
  ),
  _Nutri(
    'Raw Chicken',
    ['chicken breast', 'chicken'],
    'g',
    100,
    120,
    22.5,
    0,
    2.6,
    0,
    {
      'vitaminB12_mcg': 0.3,
      'potassium_mg': 334,
      'sodium_mg': 45,
      'saturatedFat': 0.7,
    },
  ),
  _Nutri(
    'Chicken Curry',
    ['chicken curry'],
    'bowl',
    200,
    320,
    30,
    8,
    18,
    1.5,
    {'iron_mg': 1.8, 'sodium_mg': 520, 'saturatedFat': 5},
  ),
  _Nutri(
    'Fish Curry',
    ['fish curry', 'fish'],
    'piece',
    120,
    210,
    24,
    4,
    10,
    0.8,
    {
      'vitaminD_mcg': 4,
      'vitaminB12_mcg': 2.4,
      'calcium_mg': 60,
      'sodium_mg': 380,
    },
  ),
  _Nutri(
    'Cooked Rice',
    ['rice'],
    'bowl',
    150,
    195,
    4,
    42,
    0.5,
    0.6,
    {'magnesium_mg': 18, 'potassium_mg': 53, 'sodium_mg': 5},
  ),
  _Nutri(
    'Brown Rice',
    ['brown rice'],
    'bowl',
    150,
    168,
    3.5,
    35,
    1.4,
    2.7,
    {'magnesium_mg': 64, 'iron_mg': 0.8},
  ),
  _Nutri(
    'Roti / Chapati',
    ['roti', 'chapati', 'phulka'],
    'piece',
    30,
    104,
    3,
    18,
    2.5,
    2.2,
    {'iron_mg': 1.1, 'magnesium_mg': 28, 'sodium_mg': 120},
  ),
  _Nutri(
    'Paratha',
    ['paratha', 'parantha'],
    'piece',
    60,
    210,
    4,
    28,
    9,
    2.8,
    {'sodium_mg': 260, 'saturatedFat': 3.4},
  ),
  _Nutri(
    'Bread Slice',
    ['bread', 'toast'],
    'slice',
    25,
    66,
    2.2,
    12,
    0.9,
    0.7,
    {'sodium_mg': 120, 'calcium_mg': 40},
  ),
  _Nutri('Idli', ['idli'], 'piece', 40, 58, 2, 12, 0.4, 0.8, {'sodium_mg': 90}),
  _Nutri(
    'Dosa',
    ['masala dosa', 'dosa'],
    'piece',
    120,
    280,
    6,
    42,
    9,
    2.4,
    {'sodium_mg': 420, 'iron_mg': 1.4},
  ),
  _Nutri(
    'Sambar',
    ['sambar'],
    'bowl',
    200,
    130,
    6,
    18,
    3.6,
    4,
    {'iron_mg': 1.6, 'potassium_mg': 380, 'sodium_mg': 480, 'folate_mcg': 60},
  ),
  _Nutri(
    'Dal',
    ['dal', 'daal', 'lentil'],
    'bowl',
    200,
    180,
    11,
    24,
    4.5,
    6,
    {
      'iron_mg': 3.2,
      'folate_mcg': 140,
      'potassium_mg': 560,
      'magnesium_mg': 60,
      'sodium_mg': 380,
    },
  ),
  _Nutri(
    'Rajma',
    ['rajma', 'kidney beans'],
    'bowl',
    200,
    230,
    13,
    36,
    4,
    10,
    {
      'iron_mg': 3.6,
      'folate_mcg': 180,
      'potassium_mg': 720,
      'magnesium_mg': 90,
    },
  ),
  _Nutri(
    'Chole',
    ['chole', 'chana masala', 'chickpea curry'],
    'bowl',
    200,
    270,
    12,
    38,
    8,
    9,
    {'iron_mg': 3.4, 'folate_mcg': 200, 'potassium_mg': 620},
  ),
  _Nutri(
    'Sabzi / Veg Curry',
    ['sabzi', 'vegetable curry', 'veg curry', 'bhindi', 'aloo gobi'],
    'bowl',
    150,
    140,
    3.5,
    14,
    7.5,
    4.5,
    {
      'vitaminC_mg': 28,
      'vitaminA_mcg': 180,
      'potassium_mg': 460,
      'sodium_mg': 420,
    },
  ),
  _Nutri(
    'Poha',
    ['poha'],
    'plate',
    150,
    300,
    7,
    52,
    7,
    3.4,
    {'iron_mg': 2.4, 'sodium_mg': 520},
  ),
  _Nutri('Upma', ['upma'], 'bowl', 180, 320, 8, 50, 9, 4, {'sodium_mg': 560}),
  _Nutri(
    'Quinoa',
    ['quinoa'],
    'cup',
    185,
    222,
    8,
    39,
    3.6,
    5.2,
    {'magnesium_mg': 118, 'iron_mg': 2.8, 'folate_mcg': 78},
  ),
  _Nutri(
    'Whey Protein',
    ['whey', 'protein shake', 'protein powder'],
    'scoop',
    30,
    120,
    24,
    3,
    1.5,
    0.5,
    {'calcium_mg': 130, 'sodium_mg': 110},
  ),
  _Nutri(
    'Peanut Butter',
    ['peanut butter'],
    'tbsp',
    16,
    95,
    4,
    3.5,
    8,
    1,
    {'magnesium_mg': 26, 'potassium_mg': 104, 'saturatedFat': 1.6},
  ),
  _Nutri(
    'Banana',
    ['banana'],
    'piece',
    118,
    105,
    1.3,
    27,
    0.4,
    3.1,
    {
      'vitaminC_mg': 10,
      'potassium_mg': 422,
      'totalSugar': 14.4,
      'magnesium_mg': 32,
    },
  ),
  _Nutri(
    'Apple',
    ['apple'],
    'piece',
    182,
    95,
    0.5,
    25,
    0.3,
    4.4,
    {'vitaminC_mg': 8.4, 'potassium_mg': 195, 'totalSugar': 19},
  ),
  _Nutri(
    'Sprouts Salad',
    ['sprouts', 'sprout salad'],
    'bowl',
    150,
    210,
    13,
    30,
    4,
    7,
    {'vitaminC_mg': 22, 'folate_mcg': 120, 'iron_mg': 2.8, 'potassium_mg': 540},
  ),
  _Nutri(
    'Roasted Chana',
    ['roasted chana', 'chana'],
    'g',
    50,
    182,
    9.5,
    29,
    2.9,
    8.5,
    {'iron_mg': 2.4, 'folate_mcg': 140, 'magnesium_mg': 57},
  ),
  _Nutri(
    'Peanuts',
    ['peanuts', 'groundnut'],
    'g',
    30,
    170,
    7.8,
    4.8,
    14.7,
    2.6,
    {'magnesium_mg': 50, 'potassium_mg': 212, 'folate_mcg': 73},
  ),
  _Nutri(
    'Almonds',
    ['almonds', 'badam'],
    'piece',
    12,
    70,
    2.6,
    2.6,
    6,
    1.5,
    {'calcium_mg': 32, 'magnesium_mg': 32, 'vitaminA_mcg': 0},
  ),
  _Nutri(
    'Soya Chunks',
    ['soya chunks', 'soya'],
    'g',
    50,
    173,
    26,
    16.5,
    0.5,
    6.5,
    {'iron_mg': 10, 'calcium_mg': 175, 'magnesium_mg': 145},
  ),
  _Nutri(
    'Sugar',
    ['sugar'],
    'tsp',
    4,
    16,
    0,
    4,
    0,
    0,
    {'totalSugar': 4, 'addedSugar': 4},
  ),
  _Nutri(
    'Ghee / Oil',
    ['ghee', 'oil', 'butter'],
    'tbsp',
    14,
    126,
    0,
    0,
    14,
    0,
    {'saturatedFat': 8.7, 'vitaminA_mcg': 84},
  ),
  _Nutri(
    'Tea / Coffee with Milk',
    ['tea', 'chai', 'coffee'],
    'cup',
    150,
    60,
    2,
    8,
    2.2,
    0,
    {'calcium_mg': 70, 'totalSugar': 6, 'addedSugar': 6},
  ),
  _Nutri(
    'Fruit Juice',
    ['juice'],
    'ml',
    200,
    94,
    1.4,
    21,
    0.4,
    0.4,
    {'vitaminC_mg': 50, 'potassium_mg': 360, 'totalSugar': 18},
  ),
  _Nutri(
    'Biryani',
    ['biryani'],
    'plate',
    350,
    620,
    24,
    78,
    22,
    4,
    {'iron_mg': 2.8, 'sodium_mg': 980, 'saturatedFat': 6},
  ),
  _Nutri(
    'Khichdi',
    ['khichdi'],
    'bowl',
    250,
    330,
    10,
    52,
    8,
    5,
    {'iron_mg': 2.2, 'folate_mcg': 90, 'sodium_mg': 520},
  ),
  _Nutri(
    'Curd Rice',
    ['curd rice'],
    'bowl',
    250,
    380,
    10,
    60,
    10,
    1.6,
    {'calcium_mg': 180, 'sodium_mg': 540},
  ),
  _Nutri(
    'Salad',
    ['salad', 'cucumber', 'tomato'],
    'bowl',
    150,
    45,
    1.8,
    8,
    0.5,
    2.8,
    {
      'vitaminC_mg': 24,
      'vitaminA_mcg': 240,
      'potassium_mg': 420,
      'folate_mcg': 50,
    },
  ),
  _Nutri(
    'Sweet Potato',
    ['sweet potato'],
    'piece',
    130,
    112,
    2,
    26,
    0.1,
    3.9,
    {'vitaminA_mcg': 961, 'vitaminC_mg': 3.1, 'potassium_mg': 438},
  ),
  _Nutri(
    'Potato',
    ['potato', 'aloo'],
    'piece',
    150,
    116,
    3,
    26,
    0.2,
    3.3,
    {'vitaminC_mg': 19.7, 'potassium_mg': 620},
  ),
  _Nutri(
    'Cheese',
    ['cheese'],
    'slice',
    20,
    70,
    4,
    0.5,
    5.6,
    0,
    {'calcium_mg': 140, 'sodium_mg': 340, 'saturatedFat': 3.6},
  ),
  _Nutri(
    'Dates',
    ['dates', 'khajoor'],
    'piece',
    24,
    66,
    0.4,
    18,
    0,
    1.6,
    {'potassium_mg': 167, 'totalSugar': 16},
  ),
];

const _microSections = <(String, List<(String, String, String)>)>[
  (
    'Carbs',
    [
      ('Total Sugar', 'totalSugar', 'g'),
      ('Added Sugar', 'addedSugar', 'g'),
      ('Dietary Fiber', 'fibre', 'g'),
    ],
  ),
  (
    'Fat',
    [
      ('Saturated fat', 'saturatedFat', 'g'),
      ('Unsaturated fat', 'unsaturatedFat', 'g'),
      ('Trans fat', 'transFat', 'g'),
    ],
  ),
  (
    'Vitamins',
    [
      ('Vitamin A', 'vitaminA_mcg', 'µg'),
      ('Vitamin B7 (Biotin)', 'vitaminB7_mcg', 'µg'),
      ('Vitamin C', 'vitaminC_mg', 'mg'),
      ('Vitamin D', 'vitaminD_mcg', 'µg'),
      ('Vitamin B12', 'vitaminB12_mcg', 'µg'),
      ('Folate', 'folate_mcg', 'µg'),
    ],
  ),
  (
    'Minerals',
    [
      ('Calcium', 'calcium_mg', 'mg'),
      ('Iron', 'iron_mg', 'mg'),
      ('Magnesium', 'magnesium_mg', 'mg'),
      ('Potassium', 'potassium_mg', 'mg'),
      ('Zinc', 'zinc_mg', 'mg'),
      ('Sodium', 'sodium_mg', 'mg'),
    ],
  ),
];

Map<String, double> _sumMicros(List<Map<String, dynamic>> items) {
  final out = <String, double>{};
  for (final it in items) {
    final m = it['micros'];
    if (m is Map) {
      m.forEach((k, v) => out['$k'] = (out['$k'] ?? 0) + asDouble(v));
    }
  }
  return out;
}

/// Parse free text into estimated items via the shared AI nutrition
/// engine (Indian food table, Hindi quantities, combos, confidence).
({
  List<Map<String, dynamic>> items,
  String confidence,
  String note,
  List<String> questions,
})
_estimateMealText(String text) {
  final r = ai_nutrition.estimateMealText(text);
  return (
    items: r.items,
    confidence: r.confidence,
    note: r.note,
    questions: r.questions,
  );
}

double _round1(double v) => (v * 10).round() / 10;

// ---------------- diet plan model ----------------

/// Current plan: prefer one covering today, else the latest assigned.
Map<String, dynamic>? _currentDietPlan(FFStore store) {
  final phone = store.phone ?? '';
  final plans = store
      .list('dietPlans')
      .where(
        (p) =>
            p['clientPhone'] == phone &&
            p['active'] != false &&
            p['replaced'] != true,
      )
      .toList();
  if (plans.isEmpty) return null;
  final today = todayKey();
  final covering = plans.where((p) {
    final start = _s(p['startDate']);
    final end = _s(p['endDate']);
    return start.isNotEmpty &&
        start.compareTo(today) <= 0 &&
        today.compareTo(end) <= 0;
  }).toList();
  final pool = covering.isNotEmpty ? covering : plans;
  final trainer = pool.where((p) => !p2IsOwn(p)).toList();
  return (trainer.isNotEmpty ? trainer : pool).last;
}

String _mealSlot(Map<String, dynamic> meal) =>
    _s(meal['slot']).isNotEmpty ? _s(meal['slot']) : _s(meal['name']);

String _mealName(Map<String, dynamic> meal) =>
    _s(meal['name']).isNotEmpty ? _s(meal['name']) : _mealSlot(meal);

/// Trainer-set meal time, always shown as a clear 12-hour time
/// ("08:00" / "8:00 AM" / "13:30" -> "8:00 AM" / "1:30 PM").
String _fmtMealTime(dynamic v) {
  final s = _s(v);
  final m = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])?$').firstMatch(s);
  if (m == null) return s;
  var h = int.parse(m.group(1)!);
  final min = m.group(2)!;
  final suffix = (m.group(3) ?? '').toUpperCase();
  if (suffix == 'PM' && h < 12) h += 12;
  if (suffix == 'AM' && h == 12) h = 0;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$min ${h < 12 ? 'AM' : 'PM'}';
}

/// When the user ticked/logged the meal (eaten time), from the log's
/// timestamp. Empty for legacy logs saved without one.
String _loggedTimeLabel(Map<String, dynamic> log) {
  final raw = _s(log['eatenAt']).isNotEmpty
      ? _s(log['eatenAt'])
      : _s(log['loggedAt']).isNotEmpty
      ? _s(log['loggedAt'])
      : _s(log['ts']).isNotEmpty
      ? _s(log['ts'])
      : _s(log['at']);
  final dt = DateTime.tryParse(raw);
  if (dt == null) return '';
  final local = dt.toLocal();
  final time = _fmtMealTime(
    '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}',
  );
  final logDate = _s(log['date']);
  return logDate.isNotEmpty && logDate != dateKey(local)
      ? '$time · ${fmtDate(dateKey(local))}'
      : time;
}

/// Clear timestamp pill for meal cards (trainer time / eaten time).
Widget _mealTimePill(IconData icon, String label, {bool done = false}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: done ? FFColors.accentSoft2 : FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        border: Border.all(
          color: done
              ? FFColors.accent.withValues(alpha: 0.5)
              : FFColors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: FFDesign.iconSm, color: FFColors.accent2),
          const SizedBox(width: FFDesign.spaceSm),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w800,
              color: FFColors.accent2,
            ),
          ),
        ],
      ),
    );

/// Plan meal items as maps (advanced builder shape); empty for legacy
/// string-items meals.
List<Map<String, dynamic>> _mealItems(Map<String, dynamic> meal) =>
    mapList(meal['items']);

double _mealMacro(Map<String, dynamic> meal, String key) {
  final direct = asDouble(meal[key]);
  if (direct > 0) return direct;
  var sum = 0.0;
  for (final it in _mealItems(meal)) {
    sum += asDouble(it[key]);
  }
  return sum;
}

String _cardForSlot(String slot) {
  final s = slot.toLowerCase();
  if (s.contains('breakfast') || s.contains('early')) return 'Breakfast';
  if (s.contains('lunch')) return 'Lunch';
  if (s.contains('dinner') || s.contains('before bed') || s.contains('night')) {
    return 'Dinner';
  }
  return 'Snacks';
}

/// Meal log lookup keeping the legacy key (phone|date|mealName) that
/// the trainer monitor reads, with a slot-scoped fallback key.
Map<String, dynamic>? _mealLogFor(
  FFStore store,
  String date,
  Map<String, dynamic> meal,
) {
  final phone = store.phone ?? '';
  final logs = store.mapOf('mealLogs');
  final secondary = logs['$phone|$date|${_mealSlot(meal)}:${_mealName(meal)}'];
  if (secondary is Map) return secondary.cast<String, dynamic>();
  final primary = logs['$phone|$date|${_mealName(meal)}'];
  // Phase 2 renames slots to Meal 1, Meal 2… — a log saved under the old
  // slot name (Breakfast…) still belongs to this meal (keyed by name).
  if (primary is Map) return primary.cast<String, dynamic>();
  return null;
}

void _saveMealLog(
  FFStore store,
  String date,
  Map<String, dynamic> meal,
  Map<String, dynamic> log,
) {
  final phone = store.phone ?? '';
  final logs = store.mapOf('mealLogs');
  final primaryKey = '$phone|$date|${_mealName(meal)}';
  final existing = logs[primaryKey];
  final clash =
      existing is Map &&
      _s(existing['slot']).isNotEmpty &&
      _s(existing['slot']) != _mealSlot(meal);
  logs[clash
          ? '$phone|$date|${_mealSlot(meal)}:${_mealName(meal)}'
          : primaryKey] =
      log;
  store.save();
}

void _deleteMealLog(FFStore store, String date, Map<String, dynamic> meal) {
  final phone = store.phone ?? '';
  final logs = store.mapOf('mealLogs');
  final primary = logs['$phone|$date|${_mealName(meal)}'];
  if (primary is Map &&
      (_s(primary['slot']).isEmpty || _s(primary['slot']) == _mealSlot(meal))) {
    logs.remove('$phone|$date|${_mealName(meal)}');
  }
  logs.remove('$phone|$date|${_mealSlot(meal)}:${_mealName(meal)}');
  store.save();
}

/// All meal logs for a date (for totals + what-you-ate cards).
List<Map<String, dynamic>> _dayMealLogs(FFStore store, String date) {
  final phone = store.phone ?? '';
  final out = <Map<String, dynamic>>[];
  store.mapOf('mealLogs').forEach((k, v) {
    final parts = k.split('|');
    if (parts.length >= 3 &&
        parts[0] == phone &&
        parts[1] == date &&
        v is Map) {
      out.add(v.cast<String, dynamic>());
    }
  });
  return out;
}

void _addWater(FFStore store, String date, int ml) {
  final phone = store.phone ?? '';
  store.mapOf('water')['$phone|$date'] = store.waterFor(phone, date) + ml;
  store.addTo('waterEntries', <String, dynamic>{
    'clientPhone': phone,
    'date': date,
    'ml': ml,
    'at': DateTime.now().toIso8601String(),
  });
  store.save();
}

bool _hasWaterEntry(FFStore store, String date) {
  final entries = store.db['waterEntries'];
  return entries is List &&
      entries.any(
        (e) => e is Map && e['clientPhone'] == store.phone && e['date'] == date,
      );
}

bool _removeLastWater(FFStore store, String date) {
  final phone = store.phone ?? '';
  final entries = store.db['waterEntries'];
  if (entries is List) {
    for (var i = entries.length - 1; i >= 0; i--) {
      final e = entries[i];
      if (e is Map && e['clientPhone'] == phone && e['date'] == date) {
        final ml = asInt(e['ml']);
        entries.removeAt(i);
        final left = store.waterFor(phone, date) - ml;
        store.mapOf('water')['$phone|$date'] = left < 0 ? 0 : left;
        store.save();
        return true;
      }
    }
  }
  return false;
}

// ---------------- shell ----------------

class UserShell extends StatefulWidget {
  const UserShell({super.key, required this.store, this.initialTab = 0});
  final FFStore store;
  final int initialTab; // screenshot harness (debug) only
  @override
  State<UserShell> createState() => _UserShellState();
}

class _UserShellState extends State<UserShell> {
  late int _tab = widget.initialTab.clamp(0, 4);
  final _tabGen = List<int>.filled(5, 0);

  /// Health section handle for the floating Add Document button.
  final _healthKey = GlobalKey<Phase2HealthSectionState>();

  void _openChat() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ChatListPage(store: widget.store)),
  );

  void _openAccount() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AccountPage(store: widget.store, onChat: _openChat),
    ),
  );

  // Bottom nav: re-tapping the current tab reloads it from its root
  // (scroll top, sub-state reset); switching tabs preserves state
  // (IndexedStack). In-app shortcuts (goCoach/goDiet/...) still land
  // on that tab's root via _go.
  void _go(int tab) => setState(() {
    _tab = tab;
    _tabGen[tab]++;
  });

  void _navSelect(int tab) => setState(() {
    _tabGen[tab]++; // Mahesh: every nav tap reloads tab root
    _tab = tab;
  });

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      // Keyboard resizes the body (search/diet/workout inputs stay
      // visible); bottom nav is outside the body so it never overlaps
      // content. No floating bars above the nav (prototype rule).
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: store,
                builder: (context, _) => GestureDetector(
                  // Tap outside a field dismisses the keyboard; child
                  // buttons/fields still win the gesture arena.
                  behavior: HitTestBehavior.translucent,
                  onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                  child: MediaQuery(
                    // Clamp extreme text scaling so fixed rows/pills do not
                    // clip at 375-430 widths; layout still wraps/truncates.
                    data: MediaQuery.of(context).copyWith(
                      textScaler: MediaQuery.textScalerOf(context)
                          .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.25),
                    ),
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        _HomeTab(
                          key: ValueKey('user-tab-0-${_tabGen[0]}'),
                          store: store,
                          onChat: _openChat,
                          onAccount: _openAccount,
                          goCoach: () => _go(1),
                          goWorkout: () => _go(2),
                          goDiet: () => _go(3),
                          goProgress: () => _go(4),
                        ),
                        CoachTab(
                          key: ValueKey('user-tab-1-${_tabGen[1]}'),
                          store: store,
                          onChat: _openChat,
                        ),
                        WorkoutTab(
                          key: ValueKey('user-tab-2-${_tabGen[2]}'),
                          store: store,
                          onChat: _openChat,
                          onAccount: _openAccount,
                          goCoach: () => _go(1),
                          goProgress: () => _go(4),
                        ),
                        DietTab(
                          key: ValueKey('user-tab-3-${_tabGen[3]}'),
                          store: store,
                          onChat: _openChat,
                          onAccount: _openAccount,
                          goCoach: () => _go(1),
                        ),
                        ProgressTab(
                          key: ValueKey('user-tab-4-${_tabGen[4]}'),
                          store: store,
                          onChat: _openChat,
                          onAccount: _openAccount,
                          goCoach: () => _go(1),
                          healthKey: _healthKey,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      // Add Document floats above the bottom nav on the Health tab
      // (all Health sub-tabs: Summary / Health Timeline / Body).
      floatingActionButton: _tab == 4
          ? Padding(
              padding: const EdgeInsets.only(bottom: 40),
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: () => _healthKey.currentState?.addDocument(),
                  icon: const Icon(LucideIcons.fileUp, size: FFDesign.iconMd),
                  label: const Text(
                    'Add report',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    side: BorderSide(
                      color: Colors.black.withValues(alpha: 0.25),
                    ),
                    elevation: 8,
                  ),
                ),
              ),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: FFBottomNav(
        index: _tab,
        onSelect: _navSelect,
        items: const [
          (icon: LucideIcons.home, label: 'Home'),
          (icon: LucideIcons.users, label: 'Coach'),
          (icon: LucideIcons.dumbbell, label: 'Workout'),
          (icon: LucideIcons.apple, label: 'Diet'),
          (icon: LucideIcons.heartPulse, label: 'Health'),
        ],
      ),
    );
  }
}

Future<void> _openRecordWorkout(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> plan,
  Map<String, dynamic>? session, {
  VoidCallback? onFinished,
}) async {
  final result = await Navigator.push<String>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          RecordWorkoutPage(store: store, plan: plan, session: session),
    ),
  );
  if (result == 'progress') onFinished?.call();
}

// ---------------- home ----------------

/// Prototype FtueChecklistCard: "Finish setting up" on Home until every
/// item is done or the user dismisses it (ftueChecklistDismissedAt).
/// Items: goal & targets, gym, profile & cover photos, Get a Coach.
Widget _ftueChecklist(
  BuildContext context,
  FFStore store, {
  required VoidCallback onAccount,
  required VoidCallback goCoach,
}) {
  final me = store.me;
  if (me == null || _s(me['ftueChecklistDismissedAt']).isNotEmpty) {
    return const SizedBox.shrink();
  }
  final assessed = _s(me['assessedAt']).isNotEmpty;
  final gym = _gymName(store);
  final hasPhoto =
      _s(me['photoPath']).isNotEmpty || _s(me['photoBase64']).isNotEmpty;
  final enrollment = _activeEnrollment(store);
  final items = <(IconData, String, String, bool, VoidCallback)>[
    (
      LucideIcons.target,
      'Set goal & targets',
      assessed
          ? '${_s(me['goal']).isEmpty ? 'Goal set' : _s(me['goal'])} · ${_indian(_targets(store).kcal)} kcal/day'
          : 'Sets your daily targets',
      assessed,
      onAccount,
    ),
    (
      LucideIcons.mapPin,
      'Select your gym',
      gym.isNotEmpty ? gym : 'For trainers who visit your gym',
      gym.isNotEmpty,
      onAccount,
    ),
    (
      LucideIcons.camera,
      'Profile & cover photos',
      hasPhoto ? 'Your trainer can recognise you' : 'So your trainer knows you',
      hasPhoto,
      onAccount,
    ),
    (
      LucideIcons.users,
      'Get a Coach',
      enrollment != null
          ? 'Coaching with ${Catalogue.trainerName}'
          : "Create your own plans now — a trainer's plans replace them",
      enrollment != null,
      goCoach,
    ),
  ];
  final done = items.where((i) => i.$4).length;
  if (done == items.length) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: FFCard(
      padding: const EdgeInsets.all(FFDesign.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: FFColors.accent,
                  borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                ),
                child: const Icon(
                  LucideIcons.sparkles,
                  size: FFDesign.iconMd,
                  color: FFColors.onAccent,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Finish setting up',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Semantics(
                      label: 'Setup: $done of ${items.length} steps done',
                      child: Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            Container(
                              width: 22,
                              height: 6,
                              margin: EdgeInsets.only(
                                right: i == items.length - 1 ? 0 : 5,
                              ),
                              decoration: BoxDecoration(
                                color: i < done
                                    ? FFColors.accent
                                    : FFColors.barTrack,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Dismiss setup checklist',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                onPressed: () {
                  me['ftueChecklistDismissedAt'] = todayKey();
                  store.save();
                  toast(
                    context,
                    'Setup checklist hidden. Replay the first-time guide anytime from Account.',
                  );
                },
                icon: const Icon(
                  LucideIcons.x,
                  size: FFDesign.iconSm,
                  color: FFColors.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceSm),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            InkWell(
              onTap: items[i].$5,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: items[i].$4
                            ? FFColors.accent
                            : FFColors.accentSoft2,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        items[i].$4 ? LucideIcons.check : items[i].$1,
                        size: FFDesign.iconSm,
                        color: items[i].$4
                            ? FFColors.onAccent
                            : FFColors.accent,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items[i].$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                              color: items[i].$4 ? FFColors.muted : null,
                              decoration: items[i].$4
                                  ? TextDecoration.lineThrough
                                  : null,
                              decorationColor: FFColors.accent,
                            ),
                          ),
                          Text(
                            items[i].$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _dim(FFDesign.textCaption),
                          ),
                        ],
                      ),
                    ),
                    if (!items[i].$4)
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
        ],
      ),
    ),
  );
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({
    super.key,
    required this.store,
    required this.onChat,
    required this.onAccount,
    required this.goCoach,
    required this.goWorkout,
    required this.goDiet,
    required this.goProgress,
  });
  final FFStore store;
  final VoidCallback onChat;
  final VoidCallback onAccount;
  final VoidCallback goCoach;
  final VoidCallback goWorkout;
  final VoidCallback goDiet;
  final VoidCallback goProgress;

  @override
  Widget build(BuildContext context) {
    final phone = store.phone ?? '';
    final today = todayKey();
    final me = store.me;
    final day = _onePlanPerDay(store);
    final todayPlan = day.todayPlan;
    final session = store.workoutSessionFor(phone, today);
    final doneToday = session != null;
    final logs = _dayMealLogs(store, today);
    double sum(String k) => logs.fold(0.0, (a, l) => a + asDouble(l[k]));
    final kcal = sum('kcal');
    final targets = _targets(store);
    final enrollment = _activeEnrollment(store);
    final weights = store
        .list('weights')
        .where((w) => w['phone'] == phone)
        .toList();
    final latest = weights.isEmpty ? null : weights.last;
    final upcoming = store
        .list('bookings')
        .where(
          (b) =>
              b['clientPhone'] == phone &&
              const [
                'pending',
                'accepted',
                'payment_pending',
                'confirmed',
                'in_progress',
              ].contains(_s(b['status'])),
        )
        .toList();
    final exercises = mapList(todayPlan?['exercises']);

    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Morning'
        : hour < 17
        ? 'Afternoon'
        : 'Evening';
    final targetKg = asDouble(me?['targetWeightKg']);
    final latestKg = latest == null ? 0.0 : asDouble(latest['kg']);
    final expiry = _s(enrollment?['expiry']);
    final startDate = _s(enrollment?['start']);
    int daysBetween(String a, String b) {
      try {
        return parseKey(b).difference(parseKey(a)).inDays;
      } catch (_) {
        return 0;
      }
    }

    final pkgDaysLeft = enrollment == null
        ? 0
        : daysBetween(today, expiry).clamp(0, 100000);
    final pkgTotal = enrollment == null
        ? 1
        : daysBetween(
            startDate.isEmpty ? today : startDate,
            expiry,
          ).clamp(1, 100000);
    Widget progressTile({
      required IconData icon,
      required String label,
      required String value,
      String? unit,
      required double pct,
      required String foot,
      required VoidCallback onTap,
    }) => FFCard(
      onTap: onTap,
      radius: 18,
      padding: const EdgeInsets.all(FFDesign.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: FFDesign.spaceLg,
            child: Row(
              children: [
                Icon(icon, size: FFDesign.iconSm, color: FFColors.accent),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.96,
                      height: 1,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          SizedBox(
            height: 28,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    letterSpacing: -0.36,
                  ),
                ),
                if (unit != null) ...[
                  const SizedBox(width: FFDesign.spaceSm),
                  Flexible(
                    child: Text(
                      unit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          ClipRRect(
            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            child: Container(
              height: 6,
              color: FFColors.barTrack,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: (pct / 100).clamp(0, 1).toDouble(),
                child: Container(color: FFColors.accent),
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            foot,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w700,
              height: 1,
              color: FFColors.muted,
            ),
          ),
        ],
      ),
    );

    // Prototype UserHome: space-y-5 sections; Today space-y-[14px].
    return FFPage(
      children: [
        SizedBox(
          height: FFDesign.headerActionSize,
          child: Row(
            children: [
              GestureDetector(
                onTap: onAccount,
                child: _ProfileAvatar(store: store, size: 40),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Text(
                  '$greeting, ${store.myName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FFDesign.textTitle,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              _topActions(context, store, onChat: onChat),
            ],
          ),
        ),
        _gap(FFDesign.spaceMd),
        _ftueChecklist(context, store, onAccount: onAccount, goCoach: goCoach),
        FinalTodayWorkoutCard(
          name: todayPlan == null ? 'Create your plan' : _s(todayPlan['title']),
          done: doneToday,
          hasPlan: todayPlan != null,
          progressPct: doneToday ? 100 : 0,
          muscles: _musclesOf(exercises),
          onStart: goWorkout,
        ),
        _gap(FFDesign.spaceMd),
        FinalNutritionWidget(
          consumed: kcal.round(),
          target: targets.kcal,
          protein: sum('protein').round(),
          proteinTarget: targets.protein,
          onTap: goDiet,
        ),
        _gap(FFDesign.spaceMd),
        const Text(
          'Your progress',
          style: TextStyle(
            fontSize: FFDesign.textSection,
            fontWeight: FontWeight.w700,
            height: 1.25,
            letterSpacing: -0.24,
          ),
        ),
        _gap(FFDesign.spaceMd),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: progressTile(
                icon: LucideIcons.trendingUp,
                label: 'Weight',
                value: latest == null ? '—' : _fmt1(latestKg),
                unit: latest == null ? null : 'kg',
                pct: targetKg > 0 && latestKg > 0
                    ? (targetKg / latestKg * 100).clamp(4, 100).toDouble()
                    : 0,
                foot: targetKg > 0 && latest != null
                    ? 'Target ${_fmt1(targetKg)} kg'
                    : latest != null
                    ? 'Set a target'
                    : 'Log weight',
                onTap: goProgress,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: progressTile(
                icon: LucideIcons.badgeCheck,
                label: 'Package',
                value: enrollment == null ? '—' : '$pkgDaysLeft',
                unit: enrollment == null ? null : 'days left',
                pct: enrollment == null
                    ? 0
                    : (pkgDaysLeft / pkgTotal * 100).clamp(0, 100).toDouble(),
                foot: enrollment == null
                    ? 'Browse coaches'
                    : _s(enrollment['planTitle']).isEmpty
                    ? 'Package'
                    : _s(enrollment['planTitle']),
                onTap: goCoach,
              ),
            ),
          ],
        ),
        _gap(FFDesign.spaceMd),
        const Text(
          'Coach & sessions',
          style: TextStyle(
            fontSize: FFDesign.textSection,
            fontWeight: FontWeight.w700,
            height: 1.25,
            letterSpacing: -0.24,
          ),
        ),
        if (upcoming.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Upcoming sessions',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.24,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: goCoach,
                  child: const Text(
                    'Find a trainer',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w700,
                      color: FFColors.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _gap(FFDesign.spaceSm),
          ...upcoming
              .take(3)
              .map(
                (b) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _BookingCard(
                    store: store,
                    booking: b,
                    onChat: onChat,
                    goCoach: goCoach,
                  ),
                ),
              ),
        ] else
          _gap(FFDesign.spaceMd),
        if (enrollment != null)
          FFCard(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'YOUR TRAINER',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.48,
                          height: 1.35,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: goCoach,
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(LucideIcons.arrowRight, size: FFDesign.iconLg),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Row(
                  children: [
                    const Avatar(Catalogue.trainerName, size: 44),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            Catalogue.trainerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: FFDesign.textSection,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              letterSpacing: -0.3,
                            ),
                          ),
                          Text(
                            _s(enrollment['planTitle']),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w600,
                              color: FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: FFDesign.buttonHeight,
                        child: FilledButton.icon(
                          onPressed: onChat,
                          icon: const Icon(LucideIcons.messageCircle, size: FFDesign.iconSm),
                          label: const Text(
                            'Chat',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            textStyle: const TextStyle(
                              fontSize: FFDesign.buttonFontSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: SizedBox(
                        height: FFDesign.buttonHeight,
                        child: OutlinedButton.icon(
                          onPressed: () => _callDialog(context, 'Voice'),
                          icon: const Icon(LucideIcons.phone, size: FFDesign.iconSm),
                          label: const Text(
                            'Call',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            textStyle: const TextStyle(
                              fontSize: FFDesign.buttonFontSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: SizedBox(
                        height: FFDesign.buttonHeight,
                        child: OutlinedButton.icon(
                          onPressed: () => _callDialog(context, 'Video'),
                          icon: const Icon(LucideIcons.video, size: FFDesign.iconSm),
                          label: const Text(
                            'Video',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            textStyle: const TextStyle(
                              fontSize: FFDesign.buttonFontSize,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          FFCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: FFColors.accentSoft2,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.users,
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
                        'Your trainer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Workout + diet plan, chat, call & video',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: goCoach,
                    child: const Text(
                      'Get a Coach',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Prototype BookingCard (user view): compact one-line row
/// (avatar, name, date · slot · mode, status); tap expands
/// package detail, pay/cancel/join/call and history.
class _BookingCard extends StatefulWidget {
  const _BookingCard({
    required this.store,
    required this.booking,
    required this.onChat,
    required this.goCoach,
  });
  final FFStore store;
  final Map<String, dynamic> booking;
  final VoidCallback onChat;
  final VoidCallback goCoach;
  @override
  State<_BookingCard> createState() => _BookingCardState();
}

class _BookingCardState extends State<_BookingCard> {
  // Compact one-line row by default; tap expands detail + actions.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final status = _s(b['status']);
    final offline = _s(b['mode']) == 'offline' || _s(b['service']) == 'offline';
    final slot = _s(b['slot']).isNotEmpty ? _s(b['slot']) : _s(b['time']);
    final total = asDouble(b['total'] ?? b['amount']);
    final paid = _s(b['paymentStatus']) == 'paid';
    final included = b['includedInPackage'] == true;
    final sessions = asInt(b['sessions'], 1);
    void cancel() {
      b['status'] = paid ? 'refund_pending' : 'cancelled';
      final history = b['history'];
      final line = paid
          ? 'Cancelled by user — refund pending'
          : 'Cancelled by user';
      if (history is List) {
        history.add(line);
      } else {
        b['history'] = <dynamic>[line];
      }
      widget.store.save();
      toast(context, line);
    }

    Widget action(Widget w) => Expanded(child: w);
    final actions = <Widget>[
      if ((status == 'accepted' || status == 'payment_pending') && !paid)
        action(
          FilledButton(
            style: _btnStyle(),
            // Test payment lives in Get a Coach (labelled TEST there).
            onPressed: widget.goCoach,
            child: Text(
              'Pay ${inr(total)} to confirm',
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
      if (const [
        'pending',
        'accepted',
        'payment_pending',
        'confirmed',
      ].contains(status))
        action(
          OutlinedButton(
            style: _ghostStyle(),
            onPressed: cancel,
            child: const Text('Cancel booking', maxLines: 1, softWrap: false),
          ),
        ),
      if (!offline && const ['confirmed', 'in_progress'].contains(status)) ...[
        action(
          FilledButton.icon(
            style: _btnStyle(),
            onPressed: () => _callDialog(context, 'Video'),
            icon: const Icon(LucideIcons.video, size: FFDesign.iconSm),
            label: const Text(
              'Join video session',
              maxLines: 1,
              softWrap: false,
            ),
          ),
        ),
        action(
          OutlinedButton.icon(
            style: _ghostStyle(),
            onPressed: () => _callDialog(context, 'Voice'),
            icon: const Icon(LucideIcons.phone, size: FFDesign.iconSm),
            label: const Text('Call', maxLines: 1, softWrap: false),
          ),
        ),
      ],
    ];
    final when =
        '${_s(b['date']) == todayKey() ? 'Today' : fmtDate(_s(b['date']))}'
        '${slot.isNotEmpty ? ' · $slot' : ''} · ${offline ? 'Offline' : 'Online'}';
    return FFCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: () => setState(() => _expanded = !_expanded),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Avatar(Catalogue.trainerName, size: 36),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _s(b['proName']).isEmpty
                          ? Catalogue.trainerName
                          : _s(b['proName']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    Text(
                      when,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _dim(FFDesign.textCaption),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              StatusPill(status),
              const SizedBox(width: FFDesign.spaceXs),
              Icon(
                _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: FFDesign.iconMd,
                color: FFColors.muted,
              ),
            ],
          ),
          if (_expanded) ...[
            _gap(FFDesign.spaceMd),
            Text(
              '${offline && _s(b['gymName']).isNotEmpty ? '${_s(b['gymName'])} · ' : ''}'
              '${included ? 'Included in ${_s(b['packageTitle']).isEmpty ? 'package' : _s(b['packageTitle'])}' : '${inr(total)}${paid ? ' · paid' : ''}'}'
              '${sessions > 1 ? ' · $sessions sessions' : ''}'
              '${_s(b['checkedInAt']).isNotEmpty ? ' · checked in ${_s(b['checkedInAt'])}' : ''}',
              style: _dim(FFDesign.textCaption),
            ),
            if (actions.isNotEmpty) ...[
              _gap(FFDesign.spaceMd),
              Row(
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: FFDesign.spaceSm),
                    actions[i],
                  ],
                ],
              ),
            ],
            if (_s(b['sessionNote']).isNotEmpty) ...[
              _gap(FFDesign.spaceSm),
              Text('Session note: ${_s(b['sessionNote'])}', style: _dim(FFDesign.textBody)),
            ],
            _gap(FFDesign.spaceSm),
            const Divider(height: 1),
            _gap(FFDesign.spaceSm),
            Text(
              'Ref ${_s(b['ref']).isEmpty ? _s(b['id']) : _s(b['ref'])}'
              '${_s(b['gymAddress']).isNotEmpty ? ' · ${_s(b['gymAddress'])}' : ''}'
              '${_s(b['noShowBy']).isNotEmpty ? ' · no-show: ${_s(b['noShowBy'])}' : ''}',
              style: _dim(FFDesign.textCaption),
            ),
            ...(_s(b['history']).isNotEmpty
                    ? [_s(b['history'])]
                    : (b['history'] is List
                          ? (b['history'] as List).map((h) => '$h').toList()
                          : <String>[]))
                .map((h) => Text('• $h', style: _dim(FFDesign.textCaption))),
          ],
        ],
      ),
    );
  }
}

Widget _stripCell(String value, String label) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 12),
  child: Column(
    children: [
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: FFDesign.textSection,
          fontWeight: FontWeight.w800,
          height: 1.25,
          letterSpacing: -0.4,
        ),
      ),
      const SizedBox(height: FFDesign.spaceXs),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w700,
            color: FFColors.muted,
          ),
        ),
      ),
    ],
  ),
);

Widget _dietPeriodLine(Map<String, dynamic> plan) {
  final start = _s(plan['startDate']);
  final end = _s(plan['endDate']);
  if (start.isEmpty || end.isEmpty) return const SizedBox.shrink();
  final days = parseKey(end).difference(parseKey(start)).inDays + 1;
  final today = todayKey();
  String status;
  var ended = false;
  if (today.compareTo(start) < 0) {
    final n = parseKey(start).difference(parseKey(today)).inDays;
    status = n == 1 ? 'Starts tomorrow' : 'Starts in $n days';
  } else if (today.compareTo(end) > 0) {
    ended = true;
    final n = parseKey(today).difference(parseKey(end)).inDays;
    status = n == 1 ? 'Ended yesterday' : 'Ended $n days ago';
  } else {
    final dayNo = parseKey(today).difference(parseKey(start)).inDays + 1;
    final left = parseKey(end).difference(parseKey(today)).inDays;
    status = left == 0
        ? 'Day $dayNo/$days · last day'
        : 'Day $dayNo/$days · $left day${left == 1 ? '' : 's'} left';
  }
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text.rich(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      TextSpan(
        style: TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w700,
          color: ended ? _amberText : FFColors.accent2,
        ),
        children: [
          TextSpan(text: '${fmtDate(start)} → ${fmtDate(end)}'),
          TextSpan(
            text: ' · $status',
            style: const TextStyle(
              color: FFColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Profile photo (saved path / base64) with first-letter fallback.
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.store, this.size = 48});
  final FFStore store;
  final double size;
  @override
  Widget build(BuildContext context) {
    final me = store.me;
    final b64 = _s(me?['photoBase64']);
    final path = _s(me?['photoPath']);
    Widget? img;
    if (b64.isNotEmpty) {
      try {
        img = Image.memory(
          base64Decode(b64),
          cacheWidth: (size * 3).round(),
          fit: BoxFit.cover,
        );
      } catch (_) {
        img = null;
      }
    } else if (path.isNotEmpty && File(path).existsSync()) {
      img = Image.file(
        File(path),
        cacheWidth: (size * 3).round(),
        fit: BoxFit.cover,
      );
    }
    if (img == null) return Avatar(store.myName, size: size);
    return ClipOval(
      child: SizedBox(width: size, height: size, child: img),
    );
  }
}

// ---------------- workout tab ----------------

/// Target muscles for the compact front/back muscle image on rotation
/// and history cards (prototype MuscleBodyPair, h-[54px]).
List<String> _musclesOf(List<Map<String, dynamic>> exercises) {
  final out = <String>{};
  for (final e in exercises) {
    final raw = _s(e['muscle']).isEmpty
        ? _metaFor(_s(e['name'])).$1
        : _s(e['muscle']);
    final m = raw.toLowerCase();
    if (m.contains('chest')) out.add('chest');
    if (m.contains('lat') || m.contains('back')) out.add('back');
    if (m.contains('trap')) out.add('traps');
    if (m.contains('shoulder') || m.contains('delt')) out.add('shoulders');
    if (m.contains('bicep')) out.add('biceps');
    if (m.contains('tricep')) out.add('triceps');
    if (m.contains('quad')) out.add('quads');
    if (m.contains('hamstring')) out.add('hamstrings');
    if (m.contains('glute')) out.add('glutes');
    if (m.contains('calf') || m.contains('calves')) out.add('calves');
    if (m.contains('core') || m.contains('abs')) out.add('core');
    if (m.contains('leg')) out.add('legs');
    if (m.contains('full body')) out.addAll(['chest', 'back', 'legs']);
  }
  return out.toList();
}

/// Dashed-border painter for the Add extra workout module
/// (prototype border-dashed accent/50 on accent-soft).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(FFDesign.cardRadius)),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}

class WorkoutTab extends StatefulWidget {
  const WorkoutTab({
    super.key,
    required this.store,
    required this.onChat,
    this.onAccount,
    this.goCoach,
    this.goProgress,
  });
  final FFStore store;
  final VoidCallback onChat;
  final VoidCallback? onAccount;
  final VoidCallback? goCoach;
  final VoidCallback? goProgress;
  @override
  State<WorkoutTab> createState() => _WorkoutTabState();
}

class _WorkoutTabState extends State<WorkoutTab> {
  /// Add extra workout module (prototype): dashed accent card inside
  /// today's workout; opens the exercise library, picks join today
  /// as Extra (same session/history, even after finishing).
  Widget _addExtraModule({required bool doneToday, required String title}) =>
      GestureDetector(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FinalExerciseLibraryPage(store: store),
          ),
        ),
        child: CustomPaint(
          painter: _DashedBorderPainter(FFColors.accent.withValues(alpha: 0.5)),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: FFColors.accentSoft,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: FFColors.accent,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.plus,
                    size: FFDesign.iconMd,
                    color: FFColors.onAccent,
                    semanticLabel: 'Add extra workout',
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Add extra workout',
                        style: TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceXs),
                      Text(
                        'From exercise library · adds to today',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                          color: FFColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  LucideIcons.chevronRight,
                  size: FFDesign.iconMd,
                  color: FFColors.muted,
                ),
              ],
            ),
          ),
        ),
      );

  FFStore get store => widget.store;

  void _openRotationDetail(
    Map<String, dynamic> pl,
    String status,
    String statusText,
    bool draftToday,
    Map<String, dynamic>? session,
  ) {
    final exs = mapList(pl['exercises']);
    final own = p2IsOwn(pl);
    showFFSheet(
      context,
      title: _rotationLabels[_s(pl['title'])] ?? _s(pl['title']),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FFCard(
            padding: const EdgeInsets.all(FFDesign.spaceMd),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: FFColors.accent,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    status == 'done'
                        ? LucideIcons.check
                        : status == 'today'
                        ? LucideIcons.play
                        : LucideIcons.lock,
                    size: FFDesign.iconMd,
                    color: FFColors.onAccent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _rotationLabels[_s(pl['title'])] ?? _s(pl['title']),
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      Text(
                        '${exs.length} exercises · $statusText',
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                        ),
                      ),
                      Text(
                        [
                          if (_s(pl['focus']).isNotEmpty) _s(pl['focus']),
                          own ? 'Your plan' : 'Trainer plan',
                        ].join(' · '),
                        style: const TextStyle(
                          color: FFColors.muted,
                          fontSize: FFDesign.textCaption,
                        ),
                      ),
                    ],
                  ),
                ),
                FinalMuscleBody(muscles: _musclesOf(exs), height: 54),
              ],
            ),
          ),
          const SectionTitle('Workouts inside · tap for animation'),
          for (var i = 0; i < exs.length; i++) ...[
            _exerciseRow(i + 1, exs[i], doneToday: false),
            const SizedBox(height: FFDesign.spaceMd),
          ],
          if (status == 'today')
            _fullBtn(
              FilledButton.icon(
                style: _btnStyle(),
                onPressed: () {
                  Navigator.pop(context);
                  _openRecordWorkout(
                    context,
                    store,
                    pl,
                    null,
                    onFinished: widget.goProgress,
                  );
                },
                icon: const Icon(LucideIcons.play, size: FFDesign.iconSm),
                label: Text(
                  draftToday ? 'Resume workout' : 'Start workout',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            )
          else if (status == 'done')
            _fullBtn(
              OutlinedButton.icon(
                style: _ghostStyle(),
                onPressed: () {
                  Navigator.pop(context);
                  _openRecordWorkout(context, store, pl, session);
                },
                icon: const Icon(LucideIcons.pencil, size: FFDesign.iconSm),
                label: const Text('Modify / add data'),
              ),
            )
          else
            Row(
              children: [
                const Icon(LucideIcons.lock, size: FFDesign.iconSm, color: FFColors.muted),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    status == 'tomorrow'
                        ? "Tomorrow's workout — one plan per day."
                        : 'Later in your rotation — one plan per day.',
                    style: const TextStyle(color: FFColors.muted, fontSize: FFDesign.textCaption),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _openHistoryDetail(
    Map<String, dynamic> s,
    Map<String, dynamic>? todayPlan,
  ) {
    final exs = mapList(s['exercises']);
    final isToday = _s(s['date']) == todayKey();
    final minutes = asInt(s['durationSec']) > 0
        ? (asInt(s['durationSec']) / 60).ceil()
        : asInt(s['minutes']);
    showFFSheet(
      context,
      title: _s(s['title']),
      child: StatefulBuilder(
        builder: (c, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FFCard(
              padding: const EdgeInsets.all(FFDesign.spaceMd),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: FFColors.accent,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(
                      LucideIcons.check,
                      size: FFDesign.iconMd,
                      color: FFColors.onAccent,
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _s(s['title']),
                          maxLines: 2,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        Text(
                          '${exs.length} exercises · ${isToday ? 'Today' : _fmtDateY(_s(s['date']))} · Done',
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                        Text(
                          [
                            if (minutes > 0) '$minutes min',
                            if (asInt(s['setsDone']) > 0)
                              '${asInt(s['setsDone'])} sets',
                            if (asDouble(s['volumeKg']) > 0)
                              '${_indian(asDouble(s['volumeKg']))} kg volume',
                            if (_editedLabel(s).isNotEmpty) _editedLabel(s),
                          ].join(' · '),
                          style: const TextStyle(
                            color: FFColors.muted,
                            fontSize: FFDesign.textCaption,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FinalMuscleBody(muscles: _musclesOf(exs), height: 54),
                ],
              ),
            ),
            if (_s(s['note']).isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              FFCard(
                padding: const EdgeInsets.all(FFDesign.cardPadding),
                child: Text(_s(s['note']), style: const TextStyle(height: 1.5)),
              ),
            ],
            const SectionTitle('Workouts inside · tap for animation'),
            for (var i = 0; i < exs.length; i++) ...[
              _exerciseRow(
                i + 1,
                exs[i],
                recorded: exs[i],
                doneToday: true,
                addedByUser: exs[i]['addedByUser'] == true,
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            if (isToday) ...[
              _fullBtn(
                OutlinedButton.icon(
                  style: _ghostStyle(),
                  onPressed: () {
                    Navigator.pop(c);
                    _openRecordWorkout(
                      context,
                      store,
                      todayPlan ??
                          <String, dynamic>{
                            'title': _s(s['title']),
                            'exercises': s['exercises'] ?? [],
                          },
                      s,
                    );
                  },
                  icon: const Icon(LucideIcons.pencil, size: FFDesign.iconSm),
                  label: const Text('Modify / add data'),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
            ],
            _fullBtn(
              OutlinedButton.icon(
                style: _dangerStyle(),
                onPressed: () async {
                  if (await ffConfirm(
                    c,
                    title: 'Delete this workout record?',
                    body:
                        '${_s(s['title'])} on ${_fmtDateY(_s(s['date']))} will be removed from your history. This cannot be undone.',
                    confirm: 'Delete record',
                  )) {
                    final list = store.db['workoutSessions'];
                    if (list is List) list.remove(s);
                    store.save();
                    if (c.mounted) Navigator.pop(c);
                    if (mounted) setState(() {});
                  }
                },
                icon: const Icon(LucideIcons.trash2, size: FFDesign.iconSm),
                label: const Text('Delete record'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// History sparkline, prototype 112x30.
  Widget _volumeSpark(List<Map<String, dynamic>> all) {
    final values = [
      for (final s in all.reversed.take(14).toList().reversed)
        asDouble(s['volumeKg']) > 0
            ? asDouble(s['volumeKg'])
            : asInt(s['setsDone']) > 0
            ? asInt(s['setsDone']).toDouble()
            : 1.0,
    ];
    if (values.isEmpty) return const SizedBox.shrink();
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final barW = (112 - (values.length - 1) * 3) / values.length;
    return Semantics(
      label: 'Recent workout volume: ${all.length} recorded workouts',
      child: SizedBox(
        width: 112,
        height: 30,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Container(
                width: barW,
                height: 4 + 26 * (maxV <= 0 ? 0 : values[i] / maxV),
                margin: EdgeInsets.only(left: i == 0 ? 0 : 3),
                decoration: BoxDecoration(
                  color: FFColors.accent,
                  borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _statusPill(String label, String status) {
    final (bg, fg, border) = switch (status) {
      'done' => (FFColors.accent, FFColors.onAccent, null),
      'today' => (_amberBg, _amberText, null),
      _ => (Colors.transparent, FFColors.muted, FFColors.border),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: FFDesign.textCaption, fontWeight: FontWeight.w800, color: fg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = store.phone ?? '';
    final today = todayKey();
    final day = _onePlanPerDay(store);
    final assigned = _assignedPlans(store);
    final todayPlan = day.todayPlan;
    final session = store.workoutSessionFor(phone, today);
    final doneToday = session != null;
    final draft = store.db['workoutDraft'];
    final draftToday =
        !doneToday &&
        draft is Map &&
        _s(draft['date']) == today &&
        todayPlan != null &&
        _s(draft['title']) == _s(todayPlan['title']);
    final exercises = mapList(todayPlan?['exercises']);
    final allSessions = _mySessions(store);
    final history = allSessions.reversed.take(5).toList();

    return FFPage(
      children: [
        _tabHeader(
          context,
          store,
          'Workout',
          "Today's assigned plan and your rotation.",
          onChat: widget.onChat,
          onAccount: widget.onAccount,
        ),
        _gap(FFDesign.spaceXl),
        Phase2OwnPlanCard(store: store, kind: 'workout'),
        _gap(FFDesign.spaceLg),
        if (assigned.isEmpty) ...[
          if (doneToday)
            EmptyState(
              icon: LucideIcons.sparkles,
              title: "Today's workout complete",
              body:
                  '${_s(session!['title']).isEmpty ? 'Your workout' : _s(session!['title'])} is done for today — one workout per day. '
                  'Your next assigned plan unlocks tomorrow. Forgot a set or entered a wrong weight? '
                  "You can still modify or add today's data.",
              action: FilledButton.icon(
                style: _btnStyle(),
                onPressed: () =>
                    _openRecordWorkout(context, store, <String, dynamic>{
                      'title': _s(session!['title']),
                      'exercises': session!['exercises'] ?? [],
                    }, session),
                icon: const Icon(LucideIcons.pencil, size: FFDesign.iconSm),
                label: const Text('Modify / add data'),
              ),
            )
          else
            EmptyState(
              icon: LucideIcons.sparkles,
              title: 'No workout assigned yet',
              body: "Your trainer assigns your workout plans. Today's plan will appear here, ready to record.",
              action: Wrap(
                spacing: FFDesign.spaceSm,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton(
                    style: _btnStyle(),
                    onPressed: widget.goCoach,
                    child: const Text('Get a Coach'),
                  ),
                  if (_activeEnrollment(store) != null)
                    OutlinedButton(
                      style: _ghostStyle(),
                      onPressed: widget.onChat,
                      child: Text(
                        'Chat with ${Catalogue.trainerName.split(' ').first}',
                      ),
                    ),
                ],
              ),
            ),
          _gap(FFDesign.spaceMd),
          _addExtraModule(
            doneToday: doneToday,
            title: _s(session?['title']).isEmpty
                ? 'workout'
                : _s(session?['title']),
          ),
        ] else ...[
          // 1 · Today (prototype): eyebrow COMPLETED + date, small
          // Done pill, title24/subtitle15, accent-soft Done banner
          // (40 lime check, tomorrow + recorded chips), full-width
          // ghost Modify. No muscle pair on this card.
          if (todayPlan != null) ...[
            FFCard(
              highlight: !doneToday,
              padding: const EdgeInsets.all(FFDesign.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Eyebrow(
                          doneToday
                              ? 'Completed · ${fmtDate(today)}'
                              : draftToday
                              ? 'Today · in progress · ${fmtDate(today)}'
                              : 'Today · ${fmtDate(today)}',
                        ),
                      ),
                      _statusPill(
                        doneToday ? 'Done' : 'Pending',
                        doneToday ? 'done' : 'today',
                      ),
                    ],
                  ),
                  _gap(FFDesign.spaceSm),
                  Text(
                    _s(todayPlan['title']),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                  _gap(FFDesign.spaceXs),
                  Text(
                    [
                      if (_s(todayPlan['focus']).isNotEmpty)
                        _s(todayPlan['focus']),
                      '${asInt(todayPlan['minutes'], 45)} min',
                      '${exercises.length} exercises',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      color: FFColors.muted,
                    ),
                  ),
                  if (doneToday) ...[
                    _gap(FFDesign.spaceMd),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(FFDesign.spaceMd),
                      decoration: BoxDecoration(
                        color: FFColors.accentSoft,
                        borderRadius: BorderRadius.circular(
                          FFDesign.fieldRadius,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: FFColors.accent,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              LucideIcons.check,
                              size: FFDesign.iconMd,
                              color: FFColors.onAccent,
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Done for today',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceXs),
                                Text(
                                  day.tomorrowPlan != null
                                      ? 'Tomorrow: ${_rotationLabels[_s(day.tomorrowPlan!['title'])] ?? _s(day.tomorrowPlan!['title'])}'
                                      : 'Your next plan unlocks tomorrow',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    height: 1.3,
                                    color: FFColors.muted,
                                  ),
                                ),
                                if (_recordedSummary(session).isNotEmpty ||
                                    _editedLabel(session).isNotEmpty) ...[
                                  _gap(FFDesign.spaceSm),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final part
                                          in _recordedSummary(
                                            session,
                                          ).split(' · '))
                                        if (part.isNotEmpty)
                                          Container(
                                            padding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 4,
                                                ),
                                            decoration: BoxDecoration(
                                              color: FFColors.accentSoft2,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    FFDesign.radiusPill,
                                                  ),
                                            ),
                                            child: Text(
                                              part,
                                              style: const TextStyle(
                                                fontSize:
                                                    FFDesign.textCaption,
                                                fontWeight: FontWeight.w700,
                                                height: 1.2,
                                                color: FFColors.accent2,
                                              ),
                                            ),
                                          ),
                                      if (_editedLabel(session).isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: FFColors.accentSoft2,
                                            borderRadius: BorderRadius.circular(
                                              FFDesign.radiusPill,
                                            ),
                                          ),
                                          child: Text(
                                            _editedLabel(session),
                                            style: const TextStyle(
                                              fontSize: FFDesign.textCaption,
                                              fontWeight: FontWeight.w700,
                                              height: 1.2,
                                              color: FFColors.accent2,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  _gap(FFDesign.spaceMd),
                  if (doneToday)
                    _fullBtn(
                      OutlinedButton.icon(
                        style: _ghostStyle(),
                        onPressed: () => _openRecordWorkout(
                          context,
                          store,
                          todayPlan,
                          session,
                        ),
                        icon: const Icon(
                          LucideIcons.pencil,
                          size: FFDesign.iconSm,
                        ),
                        label: const Text(
                          'Modify / add data',
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: _btnStyle(),
                            onPressed: () => _openRecordWorkout(
                              context,
                              store,
                              todayPlan,
                              null,
                              onFinished: widget.goProgress,
                            ),
                            icon: const Icon(
                              LucideIcons.play,
                              size: FFDesign.iconSm,
                            ),
                            label: Text(
                              draftToday ? 'Resume' : 'Start & record',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                        if (draftToday)
                          IconButton(
                            tooltip: 'Discard in-progress workout',
                            onPressed: () {
                              store.db['workoutDraft'] = null;
                              store.save();
                            },
                            icon: const Icon(
                              LucideIcons.trash2,
                              size: FFDesign.iconMd,
                              color: FFColors.muted,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            if (exercises.isNotEmpty) ...[
              _gap(FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      doneToday
                          ? "Today's recorded data"
                          : "Today's exercises",
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                  ),
                  const Text(
                    'tap for animation',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w600,
                      color: FFColors.muted,
                    ),
                  ),
                ],
              ),
              _gap(FFDesign.spaceSm),
              ...exercises.asMap().entries.map((en) {
                final e = en.value;
                final recorded = doneToday
                    ? mapList(session!['exercises'])
                          .where((x) => _s(x['name']) == _s(e['name']))
                          .firstOrNull
                    : null;
                return Padding(
                  padding: const EdgeInsets.only(bottom: FFDesign.spaceMd),
                  child: _exerciseRow(
                    en.key + 1,
                    e,
                    recorded: recorded,
                    doneToday: doneToday,
                  ),
                );
              }),
              if (doneToday)
                ...mapList(session!['exercises'])
                    .where(
                      (x) =>
                          !exercises.any((e) => _s(e['name']) == _s(x['name'])),
                    )
                    .map(
                      (x) => Padding(
                        padding: const EdgeInsets.only(
                          bottom: FFDesign.spaceMd,
                        ),
                        child: _exerciseRow(
                          0,
                          x,
                          recorded: x,
                          doneToday: true,
                          addedByUser: true,
                        ),
                      ),
                    ),
            ] else
              _gap(FFDesign.spaceMd),
            _addExtraModule(
              doneToday: doneToday,
              title: _s(todayPlan['title']),
            ),
          ],
          _gap(FFDesign.spaceLg),

          // 2 · Your rotation (prototype): DotRow + 12px plan label,
          // cards p12/gap12, 44 tile r13 glyph24 per-kind, title17,
          // meta13, muscle54, chevron18. Tap opens detail sheet.
          const Text(
            'Your rotation',
            style: TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          _gap(FFDesign.spaceSm),
          Row(
            children: [
              for (var d = 0; d < assigned.length; d++)
                Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(right: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: d < day.roundDone
                        ? FFColors.accent
                        : FFColors.well,
                  ),
                  child: d < day.roundDone
                      ? const Icon(
                          LucideIcons.check,
                          size: 14,
                          color: FFColors.onAccent,
                        )
                      : null,
                ),
              const SizedBox(width: FFDesign.spaceXs),
              Text(
                assigned.any(p2IsOwn) && !assigned.any((p) => !p2IsOwn(p))
                    ? 'Your plan'
                    : 'Trainer plan',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
            ],
          ),
          _gap(FFDesign.spaceMd),
          ...day.ordered.asMap().entries.map((en) {
            final i = en.key;
            final pl = en.value;
            final label = _planStatusLabel(i, doneToday);
            final status = label == 'Done today'
                ? 'done'
                : label == 'Not completed yet'
                ? 'today'
                : label.toLowerCase();
            final exs = mapList(pl['exercises']);
            final when = DateTime.now().add(Duration(days: i));
            final dayAbbrev = _s(pl['day']).length >= 2
                ? _s(pl['day']).substring(0, 2)
                : daysShort[when.weekday - 1];
            final statusText = status == 'done'
                ? 'Done today'
                : status == 'today'
                ? (draftToday ? 'In progress' : 'Today')
                : status == 'tomorrow'
                ? 'Tomorrow'
                : dayAbbrev;
            return Padding(
              padding: const EdgeInsets.only(bottom: FFDesign.spaceMd),
              child: FFCard(
                padding: const EdgeInsets.all(FFDesign.spaceMd),
                onTap: () => _openRotationDetail(
                  pl,
                  status,
                  statusText,
                  draftToday,
                  session,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: FFColors.accent,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: FFRotationGlyph(
                        title:
                            _rotationLabels[_s(pl['title'])] ??
                            _s(pl['title']),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _rotationLabels[_s(pl['title'])] ??
                                _s(pl['title']),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceXs),
                          Text(
                            '${exs.length} exercise${exs.length == 1 ? '' : 's'} · $statusText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: status == 'done' || status == 'today'
                                  ? FFColors.accent2
                                  : FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    FinalMuscleBody(muscles: _musclesOf(exs), height: 54),
                    const SizedBox(width: FFDesign.spaceXs),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: FFColors.muted,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
        _gap(FFDesign.spaceLg),

        // 4 · History — same cards as rotation, latest 5, spark112x30.
        Row(
          children: [
            const Expanded(
              child: Text(
                'Workout history',
                style: TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                ),
              ),
            ),
            _volumeSpark(allSessions),
          ],
        ),
        _gap(FFDesign.spaceMd),
        if (history.isEmpty)
          const EmptyState(
            icon: LucideIcons.sparkles,
            title: 'Your first workout will show here',
            body: 'Finish today\'s workout to start your history.',
          )
        else
          ...history.asMap().entries.map((en) {
            final s = en.value;
            final isToday = _s(s['date']) == today;
            final sessionExs = mapList(s['exercises']);
            return Padding(
              padding: const EdgeInsets.only(bottom: FFDesign.spaceMd),
              child: FFCard(
                padding: const EdgeInsets.all(FFDesign.spaceMd),
                onTap: () => _openHistoryDetail(s, todayPlan),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: FFColors.accent,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: FFRotationGlyph(title: _s(s['title']), size: 24),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _s(s['title']),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceXs),
                          Text(
                            '${sessionExs.length} exercises · ${isToday ? 'Today' : _fmtDateY(_s(s['date']))}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    FinalMuscleBody(
                      muscles: _musclesOf(sessionExs),
                      height: 54,
                    ),
                    const SizedBox(width: FFDesign.spaceXs),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: 18,
                      color: FFColors.muted,
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  /// Exercise row (prototype): r20 surface2 p12, thumb56 badge24,
  /// name16, meta13, chevron; set chips wrap at ml68, px12 py6,
  /// text12 ('1 · 40kg×10'). Tap opens the animation sheet — no
  /// Planned line, no Watch preview chip.
  Widget _exerciseRow(
    int number,
    Map<String, dynamic> e, {
    Map<String, dynamic>? recorded,
    required bool doneToday,
    bool addedByUser = false,
  }) {
    final meta = _metaFor(_s(e['name']));
    final sets = _exerciseSets(e);
    final recordedSets = recorded == null
        ? const <Map<String, dynamic>>[]
        : _exerciseSets(recorded);
    final details = mapList(e['setDetails']);
    final setCount = addedByUser
        ? recordedSets.where((x) => x['done'] == true).length
        : details.isNotEmpty
        ? details.length
        : asInt(e['sets'], sets.length);
    final rest = e['rest'] is num
        ? '${asInt(e['rest'])}s'
        : _s(e['rest']).isEmpty
        ? '${_restSeconds(e['rest'])}s'
        : _s(e['rest']);
    final metaLine = addedByUser
        ? 'Added by you · $setCount sets'
        : doneToday
        ? '${meta.$1} · ${meta.$2} · $setCount sets · rest $rest'
        : '${meta.$1} · ${meta.$2} · $setCount × '
              '${_repsLabel(_s(e['reps']).isEmpty ? '10' : _s(e['reps']))}'
              '${details.isEmpty && _s(e['load']).isNotEmpty ? ' · ${_s(e['load'])}' : ''}'
              ' · rest $rest';
    Widget chip(String label, {required bool done}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: done ? FFColors.accentSoft2 : FFColors.surface,
        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w700,
          height: 1.2,
          color: done ? FFColors.accent2 : FFColors.muted,
          decoration: done ? null : TextDecoration.lineThrough,
        ),
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showFFSheet(
        context,
        title: _s(e['name']).isEmpty ? 'Exercise' : _s(e['name']),
        child: _DemoPreview(exercise: e, top: true),
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(FFDesign.spaceMd),
        decoration: BoxDecoration(
          color: FFColors.surface2,
          borderRadius: BorderRadius.circular(FFDesign.cardRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    FinalExerciseThumb(
                      exercise: e,
                      muscle: meta.$1,
                      size: 56,
                    ),
                    Positioned(
                      left: -4,
                      top: -4,
                      child: Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: addedByUser ? _amberBg : FFColors.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          addedByUser ? '+' : '$number',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            height: 1,
                            color: addedByUser
                                ? _amberText
                                : FFColors.onAccent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _s(e['name']),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: FFDesign.spaceXs),
                      Text(
                        metaLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.3,
                          color: FFColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                const Icon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: FFColors.muted,
                ),
              ],
            ),
            if (doneToday) ...[
              _gap(FFDesign.spaceSm),
              Padding(
                padding: const EdgeInsets.only(left: 68),
                child: recordedSets.isEmpty
                    ? const Text(
                        'Not recorded yet',
                        style: TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w600,
                          color: FFColors.muted,
                        ),
                      )
                    : Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: recordedSets.asMap().entries.map((en) {
                          final st = en.value;
                          final kg = asDouble(st['kg']);
                          return chip(
                            kg > 0
                                ? '${en.key + 1} · ${_fmt1(kg)}kg×${asInt(st['reps'])}'
                                : '${en.key + 1} · ${asInt(st['reps'])} reps',
                            done: st['done'] == true,
                          );
                        }).toList(),
                      ),
              ),
            ] else if (details.isNotEmpty) ...[
              _gap(FFDesign.spaceSm),
              Padding(
                padding: const EdgeInsets.only(left: 68),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: details.asMap().entries.map((en) {
                    final w = _s(en.value['weight']);
                    return chip(
                      '${en.key + 1} · ${w.isNotEmpty ? '${w}kg×' : ''}${_s(en.value['reps'])}',
                      done: true,
                    );
                  }).toList(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Exercise preview, prototype ExerciseAnimation + ExerciseDemo:
/// the bundled animation card always plays first (resolved by
/// animationId or exercise name, so seed/custom exercises work);
/// trainer-attached GIF/video/image replaces it inside the card;
/// an attached YouTube video renders below the card and never
/// replaces the animation. Shown expanded in the row-tap sheet
/// and at the top of the record screen — no preview chip.
class _DemoPreview extends StatefulWidget {
  const _DemoPreview({required this.exercise, this.top = false});
  final Map<String, dynamic> exercise;
  final bool top; // kept for call sites; always expanded
  @override
  State<_DemoPreview> createState() => _DemoPreviewState();
}

class _DemoPreviewState extends State<_DemoPreview> {
  bool _mediaError = false;

  @override
  void didUpdateWidget(_DemoPreview old) {
    super.didUpdateWidget(old);
    if (_demoOf(old.exercise)?.url != _demoOf(widget.exercise)?.url ||
        _s(old.exercise['name']) != _s(widget.exercise['name'])) {
      _mediaError = false;
    }
  }

  Widget _attachedMedia(({String type, String url}) demo, String name) {
    if (_mediaError) {
      return Container(
        color: FFColors.well,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Text(
          'This ${_demoKindLabel(demo.type).toLowerCase()} preview could not load. Ask your trainer to re-attach it.',
          textAlign: TextAlign.center,
          style: _dim(),
        ),
      );
    }
    void fail() => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_mediaError) setState(() => _mediaError = true);
    });
    if (demo.type == 'video') return _EmbeddedVideo(url: demo.url, name: name);
    if (!demo.url.startsWith('http')) {
      return Image.file(
        File(demo.url),
        cacheHeight: demo.type == 'gif' ? null : 720,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) {
          fail();
          return const SizedBox.shrink();
        },
      );
    }
    return Image.network(
      demo.url,
      cacheHeight: demo.type == 'gif' ? null : 720,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) {
        fail();
        return const SizedBox.shrink();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final demo = _demoOf(widget.exercise);
    final name = _s(widget.exercise['name']).isEmpty
        ? 'exercise'
        : _s(widget.exercise['name']);
    final meta = _metaFor(name);
    final muscle = _s(widget.exercise['muscle']).isEmpty
        ? meta.$1
        : _s(widget.exercise['muscle']);
    final equipment = _s(widget.exercise['equipment']).isEmpty
        ? meta.$2
        : _s(widget.exercise['equipment']);
    final isYoutube = demo?.type == 'youtube';
    final attached =
        demo != null && !isYoutube && demo.type != 'bundled_animation'
        ? _attachedMedia(demo, name)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FinalExerciseAnimationCard(
          key: ValueKey('anim-$name-${demo?.url ?? ''}'),
          exercise: widget.exercise,
          muscle: muscle,
          equipment: equipment,
          attached: attached,
        ),
        if (isYoutube) ...[
          _gap(FFDesign.spaceMd),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: _youtubeId(demo!.url) != null
                ? FinalEmbeddedYouTube(videoId: _youtubeId(demo.url)!)
                : Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 24,
                    ),
                    child: Text(
                      'This YouTube link is not valid, so it cannot play in the app. Ask your trainer to re-attach a youtube.com/watch, youtu.be or Shorts link.',
                      textAlign: TextAlign.center,
                      style: _dim(),
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

class _EmbeddedVideo extends StatefulWidget {
  const _EmbeddedVideo({required this.url, required this.name});
  final String url;
  final String name;
  @override
  State<_EmbeddedVideo> createState() => _EmbeddedVideoState();
}

class _EmbeddedVideoState extends State<_EmbeddedVideo> {
  VideoPlayerController? _c;
  bool _failed = false;
  @override
  void initState() {
    super.initState();
    _c = widget.url.startsWith('http')
        ? VideoPlayerController.networkUrl(Uri.parse(widget.url))
        : VideoPlayerController.file(File(widget.url));
    _c!
        .initialize()
        .then((_) {
          if (!mounted) return;
          _c!
            ..setLooping(true)
            ..setVolume(0)
            ..play();
          setState(() {});
        })
        .catchError((_) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (_failed || c == null || !c.value.isInitialized) {
      return Container(
        height: 200,
        width: double.infinity,
        color: Colors.black,
        alignment: Alignment.center,
        child: Text(
          _failed ? 'Preview could not load' : 'Loading preview…',
          style: _dim(FFDesign.textCaption),
        ),
      );
    }
    return GestureDetector(
      onTap: () => setState(() => c.value.isPlaying ? c.pause() : c.play()),
      child: AspectRatio(
        aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio,
        child: VideoPlayer(c),
      ),
    );
  }
}

/// Prototype <input type="date">: label + tappable date, max today.
class _DateField extends StatelessWidget {
  const _DateField({required this.controller, required this.label});
  final TextEditingController controller;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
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
      GestureDetector(
        onTap: () async {
          final now = DateTime.now();
          DateTime initial;
          try {
            initial = parseKey(controller.text.trim());
          } catch (_) {
            initial = now;
          }
          if (initial.isAfter(now)) initial = now;
          final picked = await showDatePicker(
            context: context,
            initialDate: initial,
            firstDate: DateTime(now.year - 5),
            lastDate: now,
          );
          if (picked != null) controller.text = dateKey(picked);
        },
        child: Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: FFColors.well,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (_, v, __) => Text(
                    v.text.isEmpty ? 'Select date' : _fmtDateY(v.text),
                    maxLines: 1,
                    textAlign: TextAlign.left,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: FFDesign.textBody),
                  ),
                ),
              ),
              const Icon(
                LucideIcons.calendarDays,
                size: FFDesign.iconMd,
                color: FFColors.muted,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

// ---------------- record workout player ----------------

/// Prototype SessionPlayer: exercise animation, sets kg/reps steppers,
/// check-to-rest-timer, prev/next, add set/exercise, note, finish
/// summary, draft autosave + resume, modify-after-done editing.
/// Editable stepper value: keeps its own controller so typing a
/// decimal (72.5) is not reset by the parent rebuild.
class _StepperField extends StatefulWidget {
  const _StepperField({
    required this.value,
    required this.decimal,
    required this.onChange,
  });
  final String value;
  final bool decimal;
  final ValueChanged<double> onChange;
  @override
  State<_StepperField> createState() => _StepperFieldState();
}

class _StepperFieldState extends State<_StepperField> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(_StepperField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _controller.text != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: Center(
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        textAlign: TextAlign.center,
        textAlignVertical: TextAlignVertical.center,
        keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
        textInputAction: TextInputAction.done,
        scrollPadding: const EdgeInsets.only(bottom: 140),
        style: const TextStyle(
          fontSize: FFDesign.textBody,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          filled: false,
          contentPadding: EdgeInsets.symmetric(vertical: 12),
        ),
        onChanged: (v) => widget.onChange(
          math.max(
            0,
            double.tryParse(v.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0,
          ),
        ),
      ),
    ),
  );
}

class RecordWorkoutPage extends StatefulWidget {
  const RecordWorkoutPage({
    super.key,
    required this.store,
    required this.plan,
    required this.session,
    this.debugFinishSheet = false,
  });
  final FFStore store;
  final Map<String, dynamic> plan;
  final Map<String, dynamic>? session;

  /// Debug screenshot harness only: open the finish sheet on load.
  final bool debugFinishSheet;
  @override
  State<RecordWorkoutPage> createState() => _RecordWorkoutPageState();
}

class _RecordWorkoutPageState extends State<RecordWorkoutPage> {
  late List<Map<String, dynamic>> _exercises;
  int _index = 0;
  String _note = '';
  int _seconds = 0;
  Timer? _elapsedTimer;
  int? _restLeft;
  int _restTotal = 0;
  bool _restPaused = false;
  String? _restNextLabel;
  Timer? _restTimer;

  String _initialEdit = '';

  bool get _editing => widget.session != null;

  bool get _editDirty =>
      _editing &&
      _initialEdit.isNotEmpty &&
      jsonEncode({
            'exercises': _exercises,
            'note': _note,
            'seconds': _seconds,
          }) !=
          _initialEdit;
  String get _title => _s(widget.plan['title']).isEmpty
      ? _s(widget.session?['title'])
      : _s(widget.plan['title']);

  @override
  void initState() {
    super.initState();
    final planExercises = mapList(widget.plan['exercises']);
    if (_editing) {
      _note = _s(widget.session!['note']);
      _seconds = asInt(widget.session!['durationSec']) > 0
          ? asInt(widget.session!['durationSec'])
          : asInt(
                  widget.session!['minutes'],
                  asInt(widget.plan['minutes'], 45),
                ) *
                60;
      var recorded = mapList(widget.session!['exercises']);
      if (recorded.isEmpty) {
        recorded = mapList(widget.session!['actuals'])
            .map(
              (a) => <String, dynamic>{
                ...a,
                'sets': mapList(a['setsDetail'])
                    .map(
                      (st) => <String, dynamic>{
                        'kg': asDouble(st['weight']),
                        'reps': asInt(st['reps']),
                        'done': st['done'] == true,
                        'type': _setType(st),
                      },
                    )
                    .toList(),
              },
            )
            .toList();
      }
      _exercises = recorded.map((r) {
        final plan = planExercises
            .where((e) => _s(e['name']) == _s(r['name']))
            .firstOrNull;
        return _buildExercise(r, plan: plan, fromRecord: true);
      }).toList();
      for (final e in planExercises) {
        if (!_exercises.any((x) => _s(x['name']) == _s(e['name']))) {
          _exercises.add(_buildExercise(e));
        }
      }
      if (_exercises.isEmpty) {
        _exercises = planExercises.map(_buildExercise).toList();
      }
    } else {
      final draft = widget.store.db['workoutDraft'];
      final resumed =
          draft is Map &&
          _s(draft['date']) == todayKey() &&
          _s(draft['title']) == _title &&
          mapList(draft['exercises']).isNotEmpty;
      if (resumed) {
        _exercises = mapList(draft['exercises'])
            .map((e) => _buildExercise(e, fromRecord: true))
            .toList();
        _index = asInt(draft['index']).clamp(0, _exercises.length - 1).toInt();
        _note = _s(draft['note']);
        final savedAt = asInt(draft['savedAt']);
        final extra = savedAt > 0
            ? math.max(
                0,
                (DateTime.now().millisecondsSinceEpoch - savedAt) ~/ 1000,
              )
            : 0;
        _seconds = asInt(draft['elapsed']) + extra;
      } else {
        _exercises = planExercises.map(_buildExercise).toList();
      }
      _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds++);
      });
    }
    if (_exercises.isEmpty) {
      _exercises = [
        <String, dynamic>{
          'name': 'Exercise',
          'rest': 90,
          'restLabel': '90s',
          'planReps': '10',
          'planSets': 1,
          'sets': [
            <String, dynamic>{'kg': 0.0, 'reps': 10, 'done': false},
          ],
        },
      ];
    }
    if (_editing) {
      _initialEdit = jsonEncode({
        'exercises': _exercises,
        'note': _note,
        'seconds': _seconds,
      });
    }
    if (widget.debugFinishSheet) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showFinishSheet();
      });
    }
  }

  void _closeEdit() {
    if (!_editDirty) {
      Navigator.pop(context);
      return;
    }
    showFFSheet(
      context,
      title: 'Discard changes?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "You changed today's workout data but haven't saved yet. Discard those changes, or keep editing and tap Save?",
            style: _dim(),
          ),
          _gap(FFDesign.spaceLg),
          _fullBtn(
            FilledButton(
              style: _btnStyle(),
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep editing'),
            ),
          ),
          _gap(FFDesign.spaceSm),
          _fullBtn(
            OutlinedButton(
              style: _dangerStyle(),
              onPressed: () {
                Navigator.pop(context);
                Navigator.pop(context);
              },
              child: const Text('Discard changes'),
            ),
          ),
        ],
      ),
    );
  }

  void _discardWorkout() {
    widget.store.db['workoutDraft'] = null;
    widget.store.save();
    Navigator.pop(context);
    toast(context, 'Workout discarded.');
  }

  Map<String, dynamic> _buildExercise(
    Map<String, dynamic> e, {
    Map<String, dynamic>? plan,
    bool fromRecord = false,
  }) {
    final source = plan ?? e;
    var sets = _exerciseSets(e);
    if (!fromRecord) {
      // Blank prescribed weight falls back to the last logged weight.
      final last = _lastLogged(widget.store, _s(e['name']));
      if (last != null) {
        sets = sets
            .map(
              (s) => <String, dynamic>{
                'kg': asDouble(s['kg']) > 0 ? asDouble(s['kg']) : last.weight,
                'reps': asInt(s['reps']),
                'done': false,
                'type': _setType(s),
              },
            )
            .toList();
      }
    }
    final meta = _metaFor(_s(e['name']));
    return <String, dynamic>{
      'name': _s(e['name']).isEmpty ? 'Exercise' : _s(e['name']),
      'muscle': _s(e['muscle']).isEmpty ? meta.$1 : _s(e['muscle']),
      'equipment': _s(e['equipment']).isEmpty ? meta.$2 : _s(e['equipment']),
      'rest': _restSeconds(e['rest'] ?? source['rest']),
      'restLabel': _s(e['rest']).isNotEmpty
          ? _s(e['rest'])
          : _s(source['rest']).isNotEmpty
          ? _s(source['rest'])
          : '${_restSeconds(e['rest'] ?? source['rest'])}s',
      'planReps': _s(e['planReps']).isNotEmpty
          ? _s(e['planReps'])
          : _s(source['reps']).isNotEmpty
          ? _s(source['reps'])
          : '10',
      'demo': _s(e['demo']).isNotEmpty ? e['demo'] : source['demo'],
      'demoType': _s(e['demoType']).isNotEmpty
          ? e['demoType']
          : source['demoType'],
      'demoUrl': _s(e['demoUrl']).isNotEmpty ? e['demoUrl'] : source['demoUrl'],
      'instructions': e['instructions'] ?? source['instructions'],
      'load': source['load'],
      'setDetails': source['setDetails'],
      'planSets': _exerciseSets(source).length,
      'addedByUser': e['addedByUser'] == true,
      'supersetWith': _s(e['supersetWith']),
      'swappedFrom': _s(e['swappedFrom']),
      'kind': _s(e['kind']).isEmpty ? 'weighted' : _s(e['kind']),
      'sets': sets,
    };
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _restTimer?.cancel();
    super.dispose();
  }

  Map<String, dynamic> get _ex =>
      _exercises[_index.clamp(0, _exercises.length - 1).toInt()];
  List<Map<String, dynamic>> get _sets => mapList(_ex['sets']);

  int get _totalSets =>
      _exercises.fold(0, (a, e) => a + mapList(e['sets']).length);
  int get _doneSets => _exercises.fold(
    0,
    (a, e) => a + mapList(e['sets']).where((s) => s['done'] == true).length,
  );
  int get _doneExercises => _exercises.where((e) {
    final sets = mapList(e['sets']);
    return sets.isNotEmpty && sets.every((s) => s['done'] == true);
  }).length;
  // Volume counts working / superset / drop sets only (prototype).
  double get _volume => _exercises.fold(
    0.0,
    (a, e) =>
        a +
        mapList(e['sets'])
            .where(
              (s) =>
                  s['done'] == true &&
                  const {'working', 'superset', 'drop'}.contains(_setType(s)),
            )
            .fold(0.0, (x, s) => x + asDouble(s['kg']) * asInt(s['reps'])),
  );

  void _saveDraft() {
    if (_editing) return;
    widget.store.db['workoutDraft'] = <String, dynamic>{
      'phone': widget.store.phone,
      'title': _title,
      'date': todayKey(),
      'elapsed': _seconds,
      'savedAt': DateTime.now().millisecondsSinceEpoch,
      'index': _index,
      'note': _note,
      'exercises': _exercises,
    };
    widget.store.save();
  }

  void _patchSet(int i, Map<String, dynamic> patch) {
    final sets = _sets;
    sets[i] = {...sets[i], ...patch};
    setState(() => _ex['sets'] = sets);
    _saveDraft();
  }

  void _toggleSet(int i) {
    final nowDone = _sets[i]['done'] != true;
    final type = _setType(_sets[i]);
    _patchSet(i, {'done': nowDone});
    if (!nowDone || _editing) return;
    if (type == 'drop') {
      _restTimer?.cancel();
      setState(() {
        _restLeft = null;
        _restNextLabel = null;
      });
      return;
    }
    final nextEx = _index + 1 < _exercises.length
        ? _exercises[_index + 1]
        : null;
    final allDone = _sets.every((x) => x['done'] == true);
    _restNextLabel = type == 'superset' && nextEx != null
        ? 'Superset next: ${_s(nextEx['name'])}'
        : allDone && nextEx != null
        ? 'Next: ${_s(nextEx['name'])}'
        : null;
    _startRest(
      type == 'warmup' || type == 'superset' ? 30 : asInt(_ex['rest'], 90),
    );
  }

  void _showSetTypeSheet(int i) {
    final current = _setType(_sets[i]);
    showFFSheet(
      context,
      title: 'Set ${i + 1} type',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in _setTypeMeta.entries) ...[
            _fullBtn(
              OutlinedButton(
                style: entry.key == current ? _btnStyle() : _ghostStyle(),
                onPressed: () {
                  _patchSet(i, {'type': entry.key});
                  Navigator.pop(context);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            entry.value.$1,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            entry.value.$3,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w600,
                              color: entry.key == current
                                  ? FFColors.onAccent.withValues(alpha: 0.75)
                                  : FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      entry.value.$2,
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _gap(FFDesign.spaceSm),
          ],
        ],
      ),
    );
  }

  void _startRest(int seconds) {
    _restTimer?.cancel();
    setState(() {
      _restLeft = seconds;
      _restTotal = seconds;
      _restPaused = false;
    });
    _restTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_restPaused || _restLeft == null) return;
      setState(() => _restLeft = math.max(0, _restLeft! - 1));
      if (_restLeft == 0) {
        HapticFeedback.vibrate();
        t.cancel();
      }
    });
  }

  void _finish() {
    final store = widget.store;
    final phone = store.phone ?? '';
    final today = todayKey();
    final exercises = _exercises
        .map(
          (e) => <String, dynamic>{
            'name': e['name'],
            'rest': e['rest'],
            'demo': e['demo'],
            'demoType': e['demoType'],
            'demoUrl': e['demoUrl'],
            'instructions': e['instructions'],
            'addedByUser': e['addedByUser'] == true,
            'supersetWith': _s(e['supersetWith']),
            'swappedFrom': _s(e['swappedFrom']),
            'kind': _s(e['kind']),
            'sets': mapList(e['sets']),
          },
        )
        .toList();
    final actuals = _exercises.map((e) {
      final sets = mapList(e['sets']);
      final done = sets.where((s) => s['done'] == true).toList();
      return <String, dynamic>{
        'name': e['name'],
        'muscle': e['muscle'],
        'equipment': e['equipment'],
        'done': sets.isNotEmpty && done.length == sets.length,
        'planSets': e['planSets'],
        'planReps': e['planReps'],
        'planSetDetails': e['setDetails'],
        'rest': e['restLabel'],
        'demoType': e['demoType'] ?? '',
        'demoUrl': e['demoUrl'] ?? '',
        'addedByUser': e['addedByUser'] == true,
        'supersetWith': _s(e['supersetWith']),
        'swappedFrom': _s(e['swappedFrom']),
        'kind': _s(e['kind']),
        'sets': done.length,
        'reps': done.isEmpty ? e['planReps'] : asInt(done.first['reps']),
        'weight': done.isEmpty
            ? 0
            : done.map((s) => asDouble(s['kg'])).reduce(math.max),
        'setsDetail': sets
            .map(
              (s) => <String, dynamic>{
                'weight': asDouble(s['kg']),
                'reps': asInt(s['reps']),
                'done': s['done'] == true,
                'type': _setType(s),
              },
            )
            .toList(),
      };
    }).toList();
    final result = <String, dynamic>{
      'title': _title,
      'minutes': math.max(1, (_seconds / 60).round()),
      'durationSec': _seconds,
      'exercisesDone': _doneExercises,
      'setsDone': _doneSets,
      'setsTotal': _totalSets,
      'volumeKg': _volume.round(),
      'note': _note.trim(),
      'exercises': exercises,
      'actuals': actuals,
    };
    final existing = store.workoutSessionFor(phone, today);
    if (existing != null && _editing) {
      final editedAt = DateTime.now().toUtc().toIso8601String();
      final history = existing['editHistory'];
      final entry = <String, dynamic>{
        'date': today,
        'at': editedAt,
        'setsDone': result['setsDone'],
        'setsTotal': result['setsTotal'],
        'volumeKg': result['volumeKg'],
      };
      final nextHistory = <dynamic>[if (history is List) ...history, entry];
      final editCount = asInt(existing['editCount']) + 1;
      existing.addAll(result);
      existing['title'] = _s(widget.session!['title']).isEmpty
          ? _title
          : _s(widget.session!['title']);
      existing['date'] = today;
      existing['modifiedDate'] = today;
      existing['editedAt'] = editedAt;
      existing['editCount'] = editCount;
      existing['editHistory'] = nextHistory;
    } else if (existing != null) {
      // One workout per day: a second finish today is never saved.
      store.db['workoutDraft'] = null;
      store.save();
      Navigator.pop(context);
      toast(
        context,
        "One workout per day — ${_s(existing['title'])} is already completed today. Tap Modify / add data to update its sets, weights or note.",
      );
      return;
    } else {
      store.addTo('workoutSessions', <String, dynamic>{
        'clientPhone': phone,
        'date': today,
        'completedAt': DateTime.now().toIso8601String(),
        'editHistory': <dynamic>[],
        ...result,
      });
    }
    store.db['workoutDraft'] = null;
    store.save();
    Navigator.pop(context, _editing ? null : 'progress');
    toast(
      context,
      _editing
          ? "Today's workout updated — $_doneSets sets · ${_indian(_volume)} kg volume. Modified date saved: ${_fmtDateY(today)}. Same workout for today, and your trainer sees the updated data."
          : '$_title complete — $_doneSets sets · ${_indian(_volume)} kg volume saved. That\'s today\'s one workout.',
    );
  }

  void _showFinishSheet() {
    showFFSheet(
      context,
      title: _editing ? "Save today's updated data" : 'Finish workout',
      child: StatefulBuilder(
        builder: (sheetContext, setSheet) {
          Widget stat(String label, String value) => Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: FFColors.well,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              ),
              child: Column(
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
                  const SizedBox(height: FFDesign.spaceXs),
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: FFDesign.textSection,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  stat('Duration', _clock(_seconds)),
                  const SizedBox(width: FFDesign.spaceSm),
                  stat('Volume', '${_indian(_volume)} kg'),
                ],
              ),
              _gap(FFDesign.spaceSm),
              Row(
                children: [
                  stat('Sets done', '$_doneSets/$_totalSets'),
                  const SizedBox(width: FFDesign.spaceSm),
                  stat(
                    'Exercises done',
                    '$_doneExercises/${_exercises.length}',
                  ),
                ],
              ),
              if (_editing) ...[
                _gap(FFDesign.spaceLg),
                FFField(
                  controller: TextEditingController(
                    text:
                        '${_seconds > 0 ? math.max(1, (_seconds / 60).round()) : 0}',
                  ),
                  label: 'Workout duration (minutes)',
                  keyboardType: TextInputType.number,
                  onChanged: (v) =>
                      setState(() => _seconds = math.max(0, asInt(v)) * 60),
                ),
              ],
              if (_note.isNotEmpty) ...[
                _gap(FFDesign.spaceMd),
                Text('Note: “$_note”', style: _dim()),
              ],
              if (_editing) ...[
                _gap(FFDesign.spaceMd),
                Text(
                  "This updates today's completed $_title — still one workout for today, and your trainer sees the updated sets, weights and reps.",
                  style: _dim(),
                ),
              ],
              if (_doneSets == 0) ...[
                _gap(FFDesign.spaceMd),
                Text(
                  _editing
                      ? "No sets are ticked — tick at least one set you did today, or discard your changes."
                      : 'No sets are checked yet — check at least one set, or discard this workout.',
                  style: const TextStyle(
                    color: _amberText,
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              _gap(FFDesign.spaceLg),
              _fullBtn(
                FilledButton(
                  style: _btnStyle(),
                  onPressed: _doneSets == 0
                      ? null
                      : () {
                          Navigator.pop(sheetContext);
                          _finish();
                        },
                  child: Text(_editing ? 'Save changes' : 'Save workout'),
                ),
              ),
              _gap(FFDesign.spaceSm),
              _fullBtn(
                OutlinedButton(
                  style: _ghostStyle(),
                  onPressed: () => Navigator.pop(sheetContext),
                  child: Text(_editing ? 'Keep editing' : 'Keep training'),
                ),
              ),
              if (!_editing) ...[
                _gap(FFDesign.spaceSm),
                _fullBtn(
                  OutlinedButton(
                    style: _dangerStyle(),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _discardWorkout();
                    },
                    child: const Text('Discard workout'),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _showNoteSheet() {
    final controller = TextEditingController(text: _note);
    showFFSheet(
      context,
      title: 'Session note',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            textAlign: TextAlign.left,
            textAlignVertical: TextAlignVertical.center,
            controller: controller,
            maxLines: 4,
            textInputAction: TextInputAction.newline,
            scrollPadding: const EdgeInsets.only(bottom: 140),
            style: const TextStyle(fontSize: FFDesign.textBody, height: 1.45),
            decoration: const InputDecoration(
              hintText: 'How the session went as a whole.',
            ),
          ),
          _gap(FFDesign.spaceLg),
          _fullBtn(
            FilledButton(
              style: _btnStyle(),
              onPressed: () {
                setState(() => _note = controller.text.trim());
                _saveDraft();
                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ),
        ],
      ),
    );
  }

  void _showAddExercise() {
    final controller = TextEditingController();
    var error = '';
    showFFSheet(
      context,
      title: "Add exercise to today's workout",
      child: StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final taken = _exercises
              .map((e) => _s(e['name']).toLowerCase())
              .toSet();
          final query = controller.text.trim().toLowerCase();
          final suggestions = _exerciseLibrary
              .where(
                (x) =>
                    !taken.contains(x.name.toLowerCase()) &&
                    (query.isEmpty || x.name.toLowerCase().contains(query)),
              )
              .take(8)
              .toList();
          void submit(String value) {
            final clean = value.trim();
            if (clean.isEmpty) {
              setSheet(
                () => error = 'Type the exercise name, or pick one below.',
              );
              return;
            }
            if (taken.contains(clean.toLowerCase())) {
              setSheet(
                () => error =
                    '"$clean" is already in today\'s workout — open it and add a set instead.',
              );
              return;
            }
            final lib = _exerciseLibrary
                .where((x) => x.name.toLowerCase() == clean.toLowerCase())
                .firstOrNull;
            final meta = _metaFor(lib?.name ?? clean);
            setState(() {
              _exercises.add(<String, dynamic>{
                'name': lib?.name ?? clean,
                'muscle': meta.$1,
                'equipment': meta.$2,
                'rest': _restSeconds(lib?.rest ?? '90s'),
                'restLabel': lib?.rest ?? '90s',
                'addedByUser': true,
                'planSets': lib?.sets ?? 3,
                'planReps': lib?.reps ?? '10',
                'sets': List.generate(
                  lib?.sets ?? 3,
                  (_) => <String, dynamic>{
                    'kg': 0.0,
                    'reps': int.tryParse(lib?.reps ?? '10') ?? 10,
                    'done': _editing,
                    'type': 'working',
                  },
                ),
              });
              _index = _exercises.length - 1;
            });
            _saveDraft();
            Navigator.pop(sheetContext);
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FFField(
                controller: controller,
                label: 'Exercise name',
                hint: 'e.g. Cable Crunch',
                onChanged: (_) => setSheet(() => error = ''),
              ),
              if (error.isNotEmpty) ...[
                _gap(FFDesign.spaceMd),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.dangerBg.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    border: Border.all(color: FFColors.dangerBorder),
                  ),
                  child: Text(
                    error,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w600,
                      color: FFColors.danger,
                    ),
                  ),
                ),
              ],
              _gap(FFDesign.spaceMd),
              _fullBtn(
                FilledButton(
                  style: _btnStyle(),
                  onPressed: () => submit(controller.text),
                  child: const Text('Add exercise'),
                ),
              ),
              if (suggestions.isNotEmpty) ...[
                _gap(FFDesign.spaceMd),
                const Text(
                  'Or pick one',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
                ),
                _gap(FFDesign.spaceSm),
                Wrap(
                  spacing: FFDesign.spaceSm,
                  runSpacing: FFDesign.spaceSm,
                  children: suggestions
                      .map(
                        (x) => GestureDetector(
                          onTap: () => submit(x.name),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              border: Border.all(color: FFColors.border),
                            ),
                            child: Text(
                              x.name,
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              _gap(FFDesign.spaceMd),
              Text(
                "It's added to today's record with 3 sets ticked — adjust weight, reps and sets, then tap Save. Your trainer sees it marked as added by you.",
                style: _dim(FFDesign.textCaption),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showSwapExercise() {
    final controller = TextEditingController();
    showFFSheet(
      context,
      title: 'Swap exercise',
      child: StatefulBuilder(
        builder: (sheetContext, setSheet) {
          final query = controller.text.trim().toLowerCase();
          final suggestions = _exerciseLibrary
              .where(
                (x) =>
                    x.name.toLowerCase() != _s(_ex['name']).toLowerCase() &&
                    (query.isEmpty || x.name.toLowerCase().contains(query)),
              )
              .take(8)
              .toList();
          void swap(String name) {
            final meta = _metaFor(name);
            setState(() {
              _exercises[_index] = <String, dynamic>{
                ..._ex,
                'name': name,
                'muscle': meta.$1,
                'equipment': meta.$2,
                'swappedFrom': _s(_ex['name']),
                // The old exercise's attached demo/IDs must not follow
                // the swap; the new name resolves its own animation.
                'demo': '',
                'demoType': '',
                'demoUrl': '',
                'exerciseId': '',
                'animationId': '',
              };
            });
            _saveDraft();
            Navigator.pop(sheetContext);
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FFField(
                controller: controller,
                label: 'Swap ${_s(_ex['name'])} with',
                hint: 'Search exercises',
                onChanged: (_) => setSheet(() {}),
              ),
              _gap(FFDesign.spaceMd),
              Wrap(
                spacing: FFDesign.spaceSm,
                runSpacing: FFDesign.spaceSm,
                children: suggestions
                    .map(
                      (x) => GestureDetector(
                        onTap: () => swap(x.name),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            border: Border.all(color: FFColors.border),
                          ),
                          child: Text(
                            x.name,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              _gap(FFDesign.spaceMd),
              Text(
                'Sets stay as they are. The swap is recorded on the workout.',
                style: _dim(FFDesign.textCaption),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showMenu() {
    final hasNext = _index + 1 < _exercises.length;
    final superset = _s(_ex['supersetWith']).isNotEmpty;
    Widget item(
      IconData icon,
      String label,
      VoidCallback onTap, {
      bool danger = false,
    }) => _fullBtn(
      OutlinedButton.icon(
        style: danger ? _dangerStyle() : _ghostStyle(),
        onPressed: () {
          Navigator.pop(context);
          onTap();
        },
        icon: Icon(icon, size: FFDesign.iconSm, color: danger ? null : FFColors.accent),
        label: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    showFFSheet(
      context,
      title: _s(_ex['name']),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          item(LucideIcons.arrowLeftRight, 'Swap exercise', _showSwapExercise),
          _gap(FFDesign.spaceSm),
          item(LucideIcons.plus, '+ Add extra exercise', _showAddExercise),
          if (hasNext) ...[
            _gap(FFDesign.spaceSm),
            item(
              LucideIcons.layers,
              superset
                  ? 'Remove superset'
                  : 'Superset with ${_s(_exercises[_index + 1]['name'])}',
              () {
                setState(() {
                  _ex['supersetWith'] = superset
                      ? ''
                      : _s(_exercises[_index + 1]['name']);
                  _ex['sets'] = _sets
                      .map(
                        (s) => <String, dynamic>{
                          ...s,
                          'type': superset ? 'working' : 'superset',
                        },
                      )
                      .toList();
                });
                _saveDraft();
              },
            ),
          ],
          _gap(FFDesign.spaceSm),
          item(LucideIcons.clipboardList, 'Session note', _showNoteSheet),
          _gap(FFDesign.spaceSm),
          if (_editing) ...[
            Text(
              "Modifying today's completed workout. Changes save to the same record — the plan itself doesn't change.",
              style: _dim(),
            ),
            if (_exercises.length > 1) ...[
              _gap(FFDesign.spaceSm),
              item(
                LucideIcons.trash2,
                "Remove ${_s(_ex['name'])} from today's record",
                () => setState(() {
                  _exercises.removeAt(_index);
                  _index = math.max(0, _index - 1);
                }),
                danger: true,
              ),
            ],
          ] else
            item(
              LucideIcons.trash2,
              'Discard workout',
              _discardWorkout,
              danger: true,
            ),
        ],
      ),
    );
  }

  Widget _setAction(String label, VoidCallback onTap, {bool muted = false}) =>
      GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: muted ? FontWeight.w700 : FontWeight.w800,
              color: muted ? FFColors.muted : FFColors.accent,
            ),
          ),
        ),
      );

  /// Prototype stepper: surface2 rounded-2xl, − / editable value / +.
  Widget _stepper(
    String label,
    String value,
    bool decimal,
    ValueChanged<double> onChange,
  ) {
    return Expanded(
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: FFColors.surface2,
          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: () {
                final v = double.tryParse(value) ?? 0;
                final step = decimal ? 2.5 : 1.0;
                onChange(math.max(0, ((v - step) * 10).round() / 10));
              },
              child: SizedBox(
                width: MediaQuery.sizeOf(context).width >= 400 ? 36 : 28,
                height: 44,
                child: const Center(
                  child: Text(
                    '−',
                    style: TextStyle(
                      fontSize: FFDesign.textSection,
                      fontWeight: FontWeight.w800,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _StepperField(
                value: value,
                decimal: decimal,
                onChange: onChange,
              ),
            ),
            GestureDetector(
              onTap: () {
                final v = double.tryParse(value) ?? 0;
                final step = decimal ? 2.5 : 1.0;
                onChange(((v + step) * 10).round() / 10);
              },
              child: SizedBox(
                width: MediaQuery.sizeOf(context).width >= 400 ? 36 : 28,
                height: 44,
                child: const Center(
                  child: Text(
                    '+',
                    style: TextStyle(
                      fontSize: FFDesign.textSection,
                      fontWeight: FontWeight.w800,
                      color: FFColors.muted,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ex = _ex;
    final sets = _sets;
    final meta = (
      _s(ex['muscle']).isEmpty ? _metaFor(_s(ex['name'])).$1 : _s(ex['muscle']),
      _s(ex['equipment']).isEmpty
          ? _metaFor(_s(ex['name'])).$2
          : _s(ex['equipment']),
    );
    final last = _lastLogged(
      widget.store,
      _s(ex['name']),
      excludeToday: _editing,
    );
    final doneCurrent = sets.where((x) => x['done'] == true).length;
    return Scaffold(
      backgroundColor: FFColors.bg,
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Sticky header: close/minimize, title + status, volume, Save/Finish,
              // progress bar, numbered exercise circles.
              Container(
                color: FFColors.bg.withValues(alpha: 242 / 255),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () {
                            if (_editing) {
                              _closeEdit();
                            } else {
                              _saveDraft();
                              Navigator.pop(context);
                            }
                          },
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              color: FFColors.surface,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _editing
                                  ? LucideIcons.x
                                  : LucideIcons.chevronDown,
                              size: FFDesign.iconMd,
                              color: FFColors.text,
                              semanticLabel: _editing
                                  ? "Close editing today's workout"
                                  : 'Minimize workout',
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                _title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                ),
                              ),
                              Text(
                                '${_editing ? 'Completed today · modifying data' : _clock(_seconds)} · $_doneSets/$_totalSets sets'
                                '${_editDirty ? ' · unsaved changes' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w600,
                                  color: FFColors.muted,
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
                              '${_indian(_volume)} kg',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Text(
                              'volume',
                              style: TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w700,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        FilledButton(
                          style: _btnStyle().copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
                            ),
                          ),
                          onPressed: _showFinishSheet,
                          child: Text(
                            _editing ? 'Save' : 'Finish',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ],
                    ),
                    _gap(FFDesign.spaceSm),
                    FFBar(_totalSets == 0 ? 0 : _doneSets / _totalSets * 100),
                    _gap(FFDesign.spaceMd),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _exercises.asMap().entries.map((en) {
                          final s = mapList(en.value['sets']);
                          final done =
                              s.isNotEmpty && s.every((x) => x['done'] == true);
                          final selected = en.key == _index;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: GestureDetector(
                              onTap: () => setState(() => _index = en.key),
                              child: Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: done
                                      ? FFColors.accent
                                      : selected
                                      ? Colors.transparent
                                      : FFColors.surface2,
                                  shape: BoxShape.circle,
                                  border: selected && !done
                                      ? Border.all(
                                          color: FFColors.accent,
                                          width: 2,
                                        )
                                      : null,
                                ),
                                child: Text(
                                  '${en.key + 1}',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    color: done
                                        ? FFColors.onAccent
                                        : selected
                                        ? FFColors.text
                                        : FFColors.muted,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    176 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  children: [
                    if (_editing) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.accentSoft,
                          borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                          border: Border.all(
                            color: FFColors.accent.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Icon(
                                LucideIcons.pencil,
                                size: FFDesign.iconMd,
                                color: FFColors.accent,
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceMd),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    height: 1.45,
                                  ),
                                  children: [
                                    const TextSpan(
                                      text: "Modify or add today's data",
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    TextSpan(
                                      text:
                                          "\nEdit weights, reps, sets or the note. Saving updates today's workout, saves the modified date (${_fmtDateY(todayKey())}), and your trainer sees it."
                                          '${_editedLabel(widget.session).isNotEmpty ? ' Last ${_editedLabel(widget.session).toLowerCase()}.' : ''}',
                                      style: const TextStyle(
                                        color: FFColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _gap(FFDesign.spaceMd),
                    ],
                    _DemoPreview(exercise: ex, top: true),
                    _gap(FFDesign.spaceMd),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _s(ex['name']),
                                style: const TextStyle(
                                  fontSize: FFDesign.textTitle,
                                  fontWeight: FontWeight.w800,
                                  height: 1.25,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              _gap(FFDesign.spaceXs),
                              Wrap(
                                spacing: FFDesign.spaceSm,
                                runSpacing: FFDesign.spaceXs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    ex['addedByUser'] == true
                                        ? "Added by you to today's workout"
                                        : 'Plan: ${mapList(ex['setDetails']).isNotEmpty ? '${asInt(ex['planSets'])} sets, weight & reps per set below' : '${asInt(ex['planSets'])} × ${_s(ex['planReps'])}${_s(ex['load']).isNotEmpty ? ' · ${_s(ex['load'])}' : ''}'} · rest ${_s(ex['restLabel'])}',
                                    style: _dim(FFDesign.textBody),
                                  ),
                                  _metaChip(meta.$1),
                                  _metaChip(meta.$2),
                                  if (_s(ex['supersetWith']).isNotEmpty)
                                    _metaChip(
                                      'Superset: ${_s(ex['supersetWith'])}',
                                    ),
                                  if (_s(ex['swappedFrom']).isNotEmpty)
                                    _metaChip(
                                      'Swapped from ${_s(ex['swappedFrom'])}',
                                    ),
                                ],
                              ),
                              _planSetChips(<String, dynamic>{
                                'setDetails': ex['setDetails'],
                              }),
                              _gap(FFDesign.spaceSm),
                              if (_editing)
                                Text.rich(
                                  TextSpan(
                                    style: _dim(FFDesign.textBody),
                                    children: [
                                      const TextSpan(text: 'Recorded today: '),
                                      TextSpan(
                                        text:
                                            '$doneCurrent of ${sets.length} sets done',
                                        style: const TextStyle(
                                          color: FFColors.text,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (last != null)
                                        TextSpan(
                                          text:
                                              ' · before today, last was ${_fmt1(last.weight)} kg × ${last.reps}',
                                        ),
                                      const TextSpan(
                                        text: ". Tick a set to add it, untick to remove it from today's data.",
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Text.rich(
                                  TextSpan(
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      height: 1.45,
                                    ),
                                    children: [
                                      const TextSpan(
                                        text: '↗ Linear progression',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: FFColors.accent,
                                        ),
                                      ),
                                      TextSpan(
                                        text: last != null
                                            ? ' · Last time ${_fmt1(last.weight)} kg × ${last.reps}. Beat it by a rep, then add 2.5 kg.'
                                            : ' · Nothing logged yet, so this session sets the baseline.',
                                        style: const TextStyle(
                                          color: FFColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (_s(ex['instructions']).isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    _s(ex['instructions']),
                                    style: _dim(FFDesign.textCaption),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        GestureDetector(
                          onTap: _showMenu,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              color: FFColors.surface,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.ellipsis,
                              size: FFDesign.iconMd,
                              color: FFColors.text,
                              semanticLabel: '${_s(ex['name'])} options',
                            ),
                          ),
                        ),
                      ],
                    ),
                    _gap(FFDesign.spaceMd),
                    FFCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 44,
                                child: Text(
                                  'Set · type',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w700,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              Expanded(
                                child: Text(
                                  _s(ex['kind']) == 'cardio'
                                      ? 'Distance (km)'
                                      : _s(ex['kind']) == 'bodyweight'
                                      ? 'Added (kg)'
                                      : 'Weight (kg)',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w700,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              Expanded(
                                child: Text(
                                  _s(ex['kind']) == 'timed'
                                      ? 'Seconds'
                                      : _s(ex['kind']) == 'cardio'
                                      ? 'Minutes'
                                      : 'Reps',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textCaption,
                                    fontWeight: FontWeight.w700,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceSm),
                              const SizedBox(width: 44),
                              if (_editing) const SizedBox(width: 28),
                            ],
                          ),
                          _gap(FFDesign.spaceSm),
                          ...sets.asMap().entries.map((en) {
                            final i = en.key;
                            final s = en.value;
                            final done = s['done'] == true;
                            final type = _setType(s);
                            final isCurrent =
                                !done &&
                                sets.indexWhere((x) => x['done'] != true) == i;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: isCurrent
                                  ? const EdgeInsets.all(6)
                                  : EdgeInsets.zero,
                              decoration: isCurrent
                                  ? BoxDecoration(
                                      color: FFColors.accentSoft,
                                      borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                                    )
                                  : null,
                              child: Opacity(
                                opacity: done ? 0.75 : 1,
                                child: Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () => _showSetTypeSheet(i),
                                      child: Container(
                                        width: 44,
                                        height: 44,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: done
                                              ? FFColors.accent
                                              : FFColors.surface2,
                                          borderRadius: BorderRadius.circular(
                                            FFDesign.fieldRadius,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${i + 1}',
                                              style: TextStyle(
                                                fontSize: FFDesign.textBody,
                                                fontWeight: FontWeight.w800,
                                                height: 1,
                                                color: done
                                                    ? FFColors.onAccent
                                                    : FFColors.text,
                                              ),
                                            ),
                                            const SizedBox(height: FFDesign.spaceXs),
                                            Text(
                                              _setTypeMeta[type]!.$2,
                                              style: TextStyle(
                                                fontSize: FFDesign.textCaption,
                                                fontWeight: FontWeight.w800,
                                                height: 1,
                                                letterSpacing: 0.4,
                                                color: done
                                                    ? FFColors.onAccent
                                                    : FFColors.accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: FFDesign.spaceSm),
                                    _stepper(
                                      '${_s(ex['name'])} set ${i + 1} ${type == 'cardio'
                                          ? 'distance km'
                                          : type == 'bodyweight'
                                          ? 'added kg'
                                          : 'weight kg'}',
                                      _fmt1(asDouble(s['kg'])),
                                      true,
                                      (v) => _patchSet(i, {'kg': v}),
                                    ),
                                    const SizedBox(width: FFDesign.spaceSm),
                                    _stepper(
                                      '${_s(ex['name'])} set ${i + 1} ${type == 'timed'
                                          ? 'seconds'
                                          : type == 'cardio'
                                          ? 'minutes'
                                          : 'reps'}',
                                      '${asInt(s['reps'])}',
                                      false,
                                      (v) => _patchSet(i, {'reps': v.round()}),
                                    ),
                                    const SizedBox(width: FFDesign.spaceSm),
                                    GestureDetector(
                                      onTap: () => _toggleSet(i),
                                      child: Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: done
                                              ? FFColors.accent
                                              : Colors.transparent,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: done || isCurrent
                                                ? FFColors.accent
                                                : FFColors.border,
                                            width: 2,
                                          ),
                                        ),
                                        child: Icon(
                                          LucideIcons.check,
                                          size: FFDesign.iconMd,
                                          color: done
                                              ? FFColors.onAccent
                                              : Colors.transparent,
                                        ),
                                      ),
                                    ),
                                    if (_editing)
                                      IconButton(
                                        tooltip:
                                            "Delete ${_s(ex['name'])} set ${i + 1} from today's workout",
                                        constraints: const BoxConstraints(
                                          minWidth: 28,
                                          minHeight: 36,
                                        ),
                                        padding: EdgeInsets.zero,
                                        onPressed: sets.length <= 1
                                            ? null
                                            : () {
                                                final next = _sets..removeAt(i);
                                                setState(
                                                  () => _ex['sets'] = next,
                                                );
                                              },
                                        icon: const Icon(
                                          LucideIcons.trash2,
                                          size: FFDesign.iconSm,
                                          color: FFColors.muted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: FFDesign.spaceLg,
                              runSpacing: FFDesign.spaceXs,
                              children: [
                                _setAction('+ Add set', () {
                                  final next = _sets;
                                  next.add(
                                    next.isEmpty
                                        ? <String, dynamic>{
                                            'kg': 0.0,
                                            'reps': 10,
                                            'done': _editing,
                                            'type': 'working',
                                          }
                                        : {...next.last, 'done': _editing},
                                  );
                                  setState(() => _ex['sets'] = next);
                                  _saveDraft();
                                }),
                                _setAction('+ Warm-up', () {
                                  final firstKg = _sets
                                      .map((s) => asDouble(s['kg']))
                                      .where((kg) => kg > 0)
                                      .firstOrNull;
                                  final kg =
                                      (((firstKg ?? 20) * 0.5) / 2.5).round() *
                                      2.5;
                                  setState(
                                    () => _ex['sets'] = [
                                      <String, dynamic>{
                                        'kg': kg,
                                        'reps': 10,
                                        'done': false,
                                        'type': 'warmup',
                                      },
                                      ..._sets,
                                    ],
                                  );
                                  _saveDraft();
                                }),
                                _setAction('+ Drop set', () {
                                  final lastSet = _sets.isEmpty
                                      ? <String, dynamic>{'kg': 0.0, 'reps': 10}
                                      : _sets.last;
                                  final kg =
                                      ((asDouble(lastSet['kg']) * 0.8) / 2.5)
                                          .round() *
                                      2.5;
                                  setState(
                                    () => _ex['sets'] = [
                                      ..._sets,
                                      <String, dynamic>{
                                        'kg': kg,
                                        'reps': asInt(lastSet['reps'], 10),
                                        'done': false,
                                        'type': 'drop',
                                      },
                                    ],
                                  );
                                  _saveDraft();
                                }),
                                if (sets.length > 1)
                                  _setAction('Remove last', () {
                                    final next = _sets..removeLast();
                                    setState(() => _ex['sets'] = next);
                                    _saveDraft();
                                  }, muted: true),
                                _setAction(
                                  '+ Add extra exercise',
                                  _showAddExercise,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _gap(FFDesign.spaceMd),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          style: _ghostStyle(minHeight: FFDesign.buttonHeight)
                              .copyWith(
                                padding: const WidgetStatePropertyAll(
                                  EdgeInsets.symmetric(horizontal: 16),
                                ),
                              ),
                          onPressed: _index == 0
                              ? null
                              : () => setState(() => _index--),
                          icon: const Icon(LucideIcons.chevronLeft, size: FFDesign.iconMd),
                          label: const Text('Prev'),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: _index < _exercises.length - 1
                              ? FilledButton.icon(
                                  style: _btnStyle(
                                    minHeight: FFDesign.buttonHeight,
                                  ),
                                  onPressed: () => setState(() => _index++),
                                  icon: const Icon(
                                    LucideIcons.chevronRight,
                                    size: FFDesign.iconMd,
                                  ),
                                  label: Text(
                                    'Next exercise',
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )
                              : FilledButton.icon(
                                  style: _btnStyle(
                                    minHeight: FFDesign.buttonHeight,
                                  ),
                                  onPressed: _showFinishSheet,
                                  icon: const Icon(LucideIcons.check, size: FFDesign.iconMd),
                                  label: Text(
                                    _editing
                                        ? 'Save changes'
                                        : 'Finish workout',
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                ),
                        ),
                      ],
                    ),
                    _gap(FFDesign.spaceSm),
                    Text(
                      'Exercise ${_index + 1} of ${_exercises.length} · $doneCurrent/${sets.length} sets done',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w700,
                        color: FFColors.muted,
                      ),
                    ),
                    _gap(FFDesign.spaceXs),
                    FFCard(
                      padding: EdgeInsets.zero,
                      child: GestureDetector(
                        onTap: _showNoteSheet,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.clipboardList,
                                size: FFDesign.iconMd,
                                color: FFColors.muted,
                              ),
                              const SizedBox(width: FFDesign.spaceMd),
                              Expanded(
                                child: Text(
                                  _note.isEmpty ? 'Add session note' : _note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w700,
                                  ),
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
                    ),
                    _gap(FFDesign.spaceXs),
                    GestureDetector(
                      onTap: _showFinishSheet,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          _editing
                              ? "Save today's updated data · $_doneSets/$_totalSets sets · $_doneExercises/${_exercises.length} exercises"
                              : 'Finish for today',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w600,
                            color: FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_restLeft != null)
                Container(
                  decoration: BoxDecoration(
                    color: FFColors.sheet.withValues(alpha: 247 / 255),
                    border: Border(top: BorderSide(color: FFColors.border)),
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        height: FFDesign.spaceXs,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: _restTotal == 0
                                ? 0
                                : (_restLeft! / _restTotal)
                                      .clamp(0, 1)
                                      .toDouble(),
                            child: Container(color: FFColors.accent),
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          12 + MediaQuery.viewPaddingOf(context).bottom,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 74,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _clock(_restLeft!),
                                    style: const TextStyle(
                                      fontSize: FFDesign.textTitle,
                                      fontWeight: FontWeight.w800,
                                      height: 1,
                                    ),
                                  ),
                                  Text(
                                    _restLeft! <= 0
                                        ? 'Rest done. Next set when ready.'
                                        : _restNextLabel ?? 'Rest',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: FFDesign.textCaption,
                                      fontWeight: FontWeight.w700,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() {
                                _restLeft = math.max(0, _restLeft! - 15);
                                _restTotal = math.max(15, _restTotal - 15);
                              }),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '−15s',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() {
                                _restLeft = _restLeft! + 15;
                                _restTotal += 15;
                              }),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '+15s',
                                  style: TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w800,
                                    color: FFColors.muted,
                                  ),
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () =>
                                  setState(() => _restPaused = !_restPaused),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: const BoxDecoration(
                                  color: FFColors.surface2,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _restPaused
                                      ? LucideIcons.play
                                      : LucideIcons.pause,
                                  size: FFDesign.iconMd,
                                  color: FFColors.text,
                                ),
                              ),
                            ),
                            const Spacer(),
                            FilledButton(
                              style: _btnStyle().copyWith(
                                padding: const WidgetStatePropertyAll(
                                  EdgeInsets.symmetric(horizontal: 28),
                                ),
                              ),
                              onPressed: () {
                                final goNext =
                                    _restNextLabel != null &&
                                    _index + 1 < _exercises.length;
                                _restTimer?.cancel();
                                setState(() {
                                  _restLeft = null;
                                  _restNextLabel = null;
                                  if (goNext) _index++;
                                });
                              },
                              child: Text(
                                _restNextLabel != null &&
                                        _index + 1 < _exercises.length
                                    ? 'Next'
                                    : 'Skip',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: FFColors.surface2,
      borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
    ),
    child: Text(
      label,
      style: const TextStyle(fontSize: FFDesign.textCaption, fontWeight: FontWeight.w800),
    ),
  );
}

class DietTab extends StatefulWidget {
  const DietTab({
    super.key,
    required this.store,
    required this.onChat,
    this.onAccount,
    this.goCoach,
  });
  final FFStore store;
  final VoidCallback onChat;
  final VoidCallback? onAccount;
  final VoidCallback? goCoach;
  @override
  State<DietTab> createState() => _DietTabState();
}

class _DietTabState extends State<DietTab> {
  String _date = todayKey();

  FFStore get store => widget.store;

  void _help() {
    showFFSheet(
      context,
      title: 'How diet tracking works',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _helpPara(
            'Your meals:',
            ' Breakfast, Lunch, Snacks and Dinner, each at its set time. Tap an item circle to mark it consumed, tap its quantity to edit it, or use its options to replace, copy, favourite or delete it.',
          ),
          _helpPara(
            'You just track:',
            ' after eating, tap the tick on the meal and choose ate as per plan, ate something different (type what you ate and the AI log calculates calories, protein, carbs and fat), or upload a meal photo for AI calories.',
          ),
          _helpPara(
            'Trackers on top:',
            ' Nutri Score, calories, protein, carbs, fat and water for the selected date are always at the top of this page. Use Set Macros to change your targets, and the date strip to review or fix any day. Only consumed items count.',
          ),
          _helpPara(
            'Trainer monitors:',
            ' your trainer sees exactly what you had in each meal and adjusts your plan from there.',
          ),
          Text(
            'All nutrition values are estimates — actual values vary by recipe, brand and cooking oil.',
            style: _dim(),
          ),
        ],
      ),
    );
  }

  Widget _helpPara(String bold, String rest) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text.rich(
      TextSpan(
        style: _dim(),
        children: [
          TextSpan(
            text: bold,
            style: const TextStyle(
              color: FFColors.text,
              fontWeight: FontWeight.w800,
            ),
          ),
          TextSpan(text: rest),
        ],
      ),
    ),
  );

  int _timeMins(dynamic v) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])?$').firstMatch(_s(v));
    if (m == null) return 12 * 60;
    var h = int.parse(m.group(1)!);
    final suffix = (m.group(3) ?? '').toUpperCase();
    if (suffix == 'PM' && h < 12) h += 12;
    if (suffix == 'AM' && h == 12) h = 0;
    return h * 60 + int.parse(m.group(2)!);
  }

  /// Medication doses for the selected date, inserted into the diet
  /// timeline between meals by time (prototype). Own medication is
  /// private; trainer-added is marked and monitored.
  List<(Map<String, dynamic>, String, bool)> _dosesForDate(
    Map<String, dynamic>? plan,
  ) {
    final phone = store.phone ?? '';
    final dayName = daysShort[parseKey(_date).weekday - 1];
    bool due(Map<String, dynamic> m) {
      final start = _s(m['startDate']);
      final end = _s(m['endDate']);
      if (start.isNotEmpty && start.compareTo(_date) > 0) return false;
      if (end.isNotEmpty && end.compareTo(_date) < 0) return false;
      final days = m['days'];
      if (days is List &&
          days.isNotEmpty &&
          !days.map((e) => '$e').contains(dayName)) {
        return false;
      }
      return true;
    }

    final out = <(Map<String, dynamic>, String, bool)>[];
    for (final m in mapList(plan?['supplements'])) {
      if (!due(m)) continue;
      for (final time in (m['times'] as List? ?? const [])) {
        out.add((m, '$time', true));
      }
    }
    for (final m
        in store
            .list('medications')
            .where((m) => m['phone'] == phone && m['active'] != false)) {
      if (!due(m)) continue;
      for (final time in (m['times'] as List? ?? const [])) {
        out.add((m, '$time', false));
      }
    }
    out.sort((a, b) => _timeMins(a.$2).compareTo(_timeMins(b.$2)));
    return out;
  }

  Widget _doseRow((Map<String, dynamic>, String, bool) dose) {
    final (med, time, byTrainer) = dose;
    final taken = p2DoseTaken(store, _s(med['id']), _date, time);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FFCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            GestureDetector(
              onTap: () {
                if (taken) {
                  (store.db['medicationLogs'] as List?)?.removeWhere(
                    (l) =>
                        l is Map &&
                        l['medId'] == med['id'] &&
                        l['date'] == _date &&
                        l['time'] == time,
                  );
                } else {
                  store.addTo('medicationLogs', <String, dynamic>{
                    'medId': med['id'],
                    'phone': store.phone,
                    'date': _date,
                    'time': time,
                    'taken': true,
                    'byTrainer': byTrainer,
                    'takenAt': DateTime.now().toIso8601String(),
                  });
                }
                store.save();
                setState(() {});
              },
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: taken ? FFColors.accent : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: taken ? FFColors.accent : FFColors.border,
                    width: 2,
                  ),
                ),
                child: Icon(
                  LucideIcons.check,
                  size: FFDesign.iconMd,
                  color: taken ? FFColors.onAccent : Colors.transparent,
                ),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            const Icon(LucideIcons.pill, size: FFDesign.iconMd, color: FFColors.accent),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_s(med['name'])} · ${_fmtMealTime(time)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${_s(med['dose'])}${_s(med['when']).isEmpty ? '' : ' · ${_s(med['when'])}'}'
                    '${byTrainer ? ' · By your trainer' : ' · Private'}'
                    '${taken ? ' · Taken' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _dim(FFDesign.textCaption),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showWaterSheet({
    required int waterMl,
    required int targetMl,
    required bool isToday,
  }) {
    final pct = (waterMl / math.max(1, targetMl) * 100).clamp(0, 100);
    final glassCount = math.min(12, math.max(4, (targetMl / 250).round()));
    final glassesDone = (pct / 100 * glassCount).round();
    showFFSheet(
      context,
      title: isToday ? 'Water tracker' : 'Water · ${_fmtDateY(_date)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: (waterMl / 1000).toStringAsFixed(1),
                  style: const TextStyle(
                    fontSize: FFDesign.textSection,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(
                  text:
                      ' / ${(targetMl / 1000).toStringAsFixed(1)} L'
                      '${waterMl >= targetMl ? ' · target reached' : ' · ${pct.round()}%'}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
          ),
          _gap(FFDesign.spaceMd),
          Row(
            children: List.generate(
              glassCount,
              (i) => Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  LucideIcons.droplets,
                  size: FFDesign.iconMd,
                  color: i < glassesDone ? FFColors.accent : FFColors.border,
                ),
              ),
            ),
          ),
          _gap(FFDesign.spaceMd),
          Row(
            children: [250, 500, 750]
                .map(
                  (ml) => Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: ml == 750 ? 0 : 8),
                      child: OutlinedButton(
                        style: _ghostStyle(),
                        onPressed: () {
                          _addWater(store, _date, ml);
                          Navigator.pop(context);
                          toast(
                            context,
                            isToday
                                ? '$ml ml water added.'
                                : '$ml ml water added for ${_fmtDateY(_date)}.',
                          );
                        },
                        child: Text('+ $ml ml', maxLines: 1, softWrap: false),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          _gap(FFDesign.spaceSm),
          Wrap(
            spacing: FFDesign.spaceLg,
            children: [
              if (_hasWaterEntry(store, _date))
                TextButton(
                  onPressed: () {
                    _removeLastWater(store, _date);
                    Navigator.pop(context);
                  },
                  child: const Text(
                    'Remove last entry',
                    style: TextStyle(color: FFColors.muted),
                  ),
                ),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  _showProfileSheet(context, store);
                },
                child: const Text('Change target'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = store.phone ?? '';
    final today = todayKey();
    final isToday = _date == today;
    final plan = _currentDietPlan(store);
    final planMeals = mapList(plan?['meals']);
    final logs = _dayMealLogs(store, _date);
    double sum(String k) => logs.fold(0.0, (a, l) => a + asDouble(l[k]));
    final kcal = sum('kcal');
    final targets = _targets(store);
    final under = (targets.kcal - kcal).round();
    final kcalPct = (kcal / math.max(1, targets.kcal) * 100)
        .clamp(0, 100)
        .toDouble();
    final ticked = planMeals
        .where((m) => _logConsumed(_mealLogFor(store, _date, m)))
        .length;
    final plannedKcal = planMeals.fold(
      0.0,
      (a, m) => a + _mealMacro(m, 'kcal'),
    );
    final waterMl = store.waterFor(phone, _date);
    final waterPct = (waterMl / math.max(1, targets.waterMl) * 100)
        .clamp(0, 100)
        .toDouble();
    final waterLeft = math.max(0, targets.waterMl - waterMl);
    final marked = <String>{};
    for (final k in store.mapOf('mealLogs').keys) {
      final parts = k.split('|');
      if (parts.length >= 3 && parts[0] == phone) marked.add(parts[1]);
    }
    final cards = <(String, String, IconData)>[
      for (var i = 0; i < (planMeals.isEmpty ? 3 : planMeals.length); i++)
        (
          planMeals.isEmpty
              ? 'Meal ${i + 1}'
              : (_s(planMeals[i]['title']).isNotEmpty
                    ? _s(planMeals[i]['title'])
                    : _mealSlot(planMeals[i])),
          'Tap to plan this meal',
          LucideIcons.salad,
        ),
    ];
    final doses = _dosesForDate(plan);
    const defaultMealMins = [8 * 60, 13 * 60, 17 * 60, 20 * 60];
    int cardMins(int i) {
      final meal = i < planMeals.length ? planMeals[i] : null;
      if (meal != null && _s(meal['time']).isNotEmpty) {
        return _timeMins(meal['time']);
      }
      return i < defaultMealMins.length
          ? defaultMealMins[i]
          : 20 * 60 + (i - 3) * 60;
    }

    return FFPage(
      children: [
        _tabHeader(
          context,
          store,
          'My Diet',
          '',
          onChat: widget.onChat,
          onAccount: widget.onAccount,
        ),
        _gap(FFDesign.spaceMd),
        DateStrip(
          compact: true,
          label: 'Diet date',
          selected: _date,
          marked: marked,
          onSelect: (d) => setState(() => _date = d),
        ),
        _gap(FFDesign.spaceMd),

        // Calorie tracker — exact prototype card: Nutri Score +
        // score, Consumed / Macros / Remaining, bar, macro footer,
        // compact water row.
        Builder(
          builder: (context) {
            final protein = sum('protein');
            final carbs = sum('carbs');
            final fat = sum('fat');
            final fibre = sum('fibre');
            double? score;
            if (kcal > 0) {
              final actual = [protein * 4, carbs * 4, fat * 9];
              final target = [
                targets.protein * 4.0,
                targets.carbs * 4.0,
                targets.fat * 9.0,
              ];
              final aT = actual.fold(0.0, (a, v) => a + v);
              final tT = target.fold(0.0, (a, v) => a + v);
              var mixGap = 0.0;
              for (var i = 0; i < 3; i++) {
                mixGap +=
                    ((aT == 0 ? 0 : actual[i] / aT) -
                            (tT == 0 ? 0 : target[i] / tT))
                        .abs();
              }
              mixGap /= 2;
              final mix = math.max(0.0, 1 - mixGap);
              final fibreScore = math.min(
                1.0,
                fibre / math.max(1.0, kcal / 1000 * 14),
              );
              final calScore = kcal <= targets.kcal
                  ? 1.0
                  : math.max(
                      0.0,
                      1 - (kcal - targets.kcal) / math.max(1, targets.kcal),
                    );
              score =
                  ((mix * 0.55 + fibreScore * 0.25 + calScore * 0.2) * 100)
                      .round() /
                  10;
            }
            final scoreLabel = score == null
                ? 'Log a meal'
                : score >= 8
                ? 'Excellent'
                : score >= 6.5
                ? 'Good'
                : score >= 5
                ? 'Fair'
                : 'Needs work';
            final scoreColor = score == null
                ? FFColors.muted
                : score >= 6.5
                ? FFColors.accent2
                : score >= 5
                ? FFColors.warningSoft
                : FFColors.danger;
            Widget macro(String label, double v, int t) => Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w600,
                  color: FFColors.muted,
                ),
                children: [
                  TextSpan(text: '$label: '),
                  TextSpan(
                    text: '${v.round()}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: FFColors.text,
                    ),
                  ),
                  TextSpan(text: '/${t}g'),
                ],
              ),
              maxLines: 1,
              softWrap: false,
            );
            return FFCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    'Nutri Score',
                                    style: TextStyle(
                                      fontSize: FFDesign.textSection,
                                      fontWeight: FontWeight.w700,
                                      height: 1.25,
                                      letterSpacing: -0.27,
                                    ),
                                  ),
                                  const SizedBox(width: FFDesign.spaceXs),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => showFFSheet(
                                      context,
                                      title: 'Nutri Score',
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Your score out of 10 for ${isToday ? 'today' : fmtDate(_date)}, from the food you have logged as consumed: how balanced the protein, carbs and fats mix is against your macro targets, the fibre in what you ate, and staying within your calorie target.',
                                            style: _dim(FFDesign.textBody),
                                          ),
                                          const SizedBox(height: FFDesign.spaceMd),
                                          Text(
                                            'It updates as you log meals. The detailed calorie and macro tracker is on Home.',
                                            style: _dim(FFDesign.textBody),
                                          ),
                                          const SizedBox(height: FFDesign.spaceMd),
                                          Text(
                                            'Fibre ${isToday ? 'today' : 'that day'}: ${fibre.toStringAsFixed(1)} g',
                                            style: _dim(FFDesign.textBody),
                                          ),
                                          const SizedBox(height: FFDesign.spaceMd),
                                          Text(
                                            'All nutrition values are estimates — actual values vary by recipe, brand and cooking oil.',
                                            style: _dim(FFDesign.textCaption),
                                          ),
                                        ],
                                      ),
                                    ),
                                    child: const SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: Icon(
                                        LucideIcons.info,
                                        size: FFDesign.iconMd,
                                        color: FFColors.muted,
                                        semanticLabel:
                                            'How the Nutri Score works',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                isToday ? 'For the day' : fmtDate(_date),
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w500,
                                  color: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              score == null ? '—' : score.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: FFDesign.textTitle,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: scoreColor,
                              ),
                            ),
                            const SizedBox(height: FFDesign.spaceSm),
                            Text(
                              scoreLabel,
                              style: TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w600,
                                height: 1,
                                color: scoreColor,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: FFColors.border)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: _indian(kcal),
                                          style: const TextStyle(
                                            fontSize: FFDesign.textTitle,
                                            fontWeight: FontWeight.w800,
                                            height: 1,
                                            letterSpacing: -0.36,
                                          ),
                                        ),
                                        const TextSpan(
                                          text: ' Kcal',
                                          style: TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w600,
                                            color: FFColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                  const SizedBox(height: FFDesign.spaceSm),
                                  const Text(
                                    'Consumed',
                                    style: TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w500,
                                      height: 1,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            SizedBox(
                              height: 48,
                              child: OutlinedButton(
                                onPressed: () =>
                                    _showProfileSheet(context, store),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: FFColors.well,
                                  foregroundColor: FFColors.text,
                                  side: const BorderSide(
                                    color: FFColors.border,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: FFDesign.textBody,
                                    fontWeight: FontWeight.w700,
                                    height: 1,
                                  ),
                                ),
                                child: const Text(
                                  'Macros',
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: _indian(under.abs()),
                                          style: TextStyle(
                                            fontSize: FFDesign.textTitle,
                                            fontWeight: FontWeight.w800,
                                            height: 1,
                                            letterSpacing: -0.36,
                                            color: under < 0
                                                ? FFColors.warningSoft
                                                : FFColors.text,
                                          ),
                                        ),
                                        const TextSpan(
                                          text: ' Kcal',
                                          style: TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w600,
                                            color: FFColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    maxLines: 1,
                                    softWrap: false,
                                  ),
                                  const SizedBox(height: FFDesign.spaceSm),
                                  Text(
                                    under >= 0 ? 'Remaining' : 'Over',
                                    style: const TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w500,
                                      height: 1,
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: FFDesign.spaceMd),
                        FFBar(kcalPct),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: const BoxDecoration(
                      color: FFColors.well,
                      border: Border(top: BorderSide(color: FFColors.border)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final m in [
                          macro('Protein', protein, targets.protein),
                          macro('Carbs', carbs, targets.carbs),
                          macro('Fats', fat, targets.fat),
                        ])
                          Flexible(
                            child: FittedBox(fit: BoxFit.scaleDown, child: m),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: FFColors.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _showWaterSheet(
                              waterMl: waterMl,
                              targetMl: targets.waterMl,
                              isToday: isToday,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: const BoxDecoration(
                                    color: FFColors.accentSoft,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    LucideIcons.droplets,
                                    size: FFDesign.iconMd,
                                    color: FFColors.accent,
                                  ),
                                ),
                                const SizedBox(width: FFDesign.spaceMd),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Expanded(
                                            child: Text(
                                              'Water',
                                              style: TextStyle(
                                                fontSize: FFDesign.textBody,
                                                fontWeight: FontWeight.w700,
                                                height: 1,
                                              ),
                                            ),
                                          ),
                                          Text.rich(
                                            TextSpan(
                                              style: const TextStyle(
                                                fontSize: FFDesign.textCaption,
                                                fontWeight: FontWeight.w700,
                                                height: 1,
                                                color: FFColors.muted,
                                              ),
                                              children: [
                                                TextSpan(
                                                  text: (waterMl / 1000)
                                                      .toStringAsFixed(1),
                                                  style: const TextStyle(
                                                    color: FFColors.text,
                                                  ),
                                                ),
                                                TextSpan(
                                                  text:
                                                      ' / ${(targets.waterMl / 1000).toStringAsFixed(1)} L'
                                                      '${waterLeft <= 0 ? '' : ' · ${waterPct.round()}%'}',
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: FFDesign.spaceSm),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(
                                          FFDesign.radiusPill,
                                        ),
                                        child: Container(
                                          height: 6,
                                          color: FFColors.barTrack,
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: waterPct / 100,
                                            child: Container(
                                              color: const Color(0xFF7DD3FC),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: FFDesign.spaceMd),
                                const Icon(
                                  LucideIcons.chevronRight,
                                  size: FFDesign.iconSm,
                                  color: FFColors.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        SizedBox(
                          height: 40,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: FFColors.accentSoft,
                              foregroundColor: FFColors.accent2,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              textStyle: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            onPressed: () {
                              _addWater(store, _date, 250);
                              toast(
                                context,
                                isToday
                                    ? '250 ml water added.'
                                    : '250 ml water added for ${_fmtDateY(_date)}.',
                              );
                            },
                            child: const Text(
                              '+ 250 ml',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        _gap(FFDesign.spaceMd),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            style: _ghostStyle(minHeight: 40),
            onPressed: _showSetMacros,
            icon: const Icon(LucideIcons.target, size: FFDesign.iconSm),
            label: const Text(
              'Set Macros',
              maxLines: 1,
              softWrap: false,
              semanticsLabel:
                  'Set Macros — calorie, protein, carbs and fats targets',
            ),
          ),
        ),
        _gap(FFDesign.spaceMd),

        // Trainer-assigned plan status.
        if (plan != null)
          FFCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                            _s(plan['title']).isEmpty
                                ? 'Your diet plan'
                                : _s(plan['title']),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${plannedKcal.round()} kcal/day · v${asInt(plan['version'], 1)} · by ${_s(plan['assignedBy']).isEmpty ? Catalogue.trainerName : _s(plan['assignedBy'])}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _dim(FFDesign.textCaption),
                          ),
                        ],
                      ),
                    ),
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
                        '$ticked/${planMeals.length} ticked',
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w800,
                          color: FFColors.accent2,
                        ),
                      ),
                    ),
                  ],
                ),
                _dietPeriodLine(plan),
                if (_s(plan['startDate']).isNotEmpty &&
                    (_date.compareTo(_s(plan['startDate'])) < 0 ||
                        _date.compareTo(_s(plan['endDate'])) > 0))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _date.compareTo(_s(plan['startDate'])) < 0
                          ? 'Starts ${fmtDate(_s(plan['startDate']))} · selected day is before the plan.'
                          : 'Ended ${fmtDate(_s(plan['endDate']))} · ask your trainer for a new period.',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w600,
                        color: _amberText,
                      ),
                    ),
                  ),
                _gap(FFDesign.spaceMd),
                FFBar(planMeals.isEmpty ? 0 : ticked / planMeals.length * 100),
              ],
            ),
          )
        else
          FFCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'No meal plan yet',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                _gap(FFDesign.spaceXs),
                Text(
                  _activeEnrollment(store) != null
                      ? 'Your trainer will assign your meals here.'
                      : 'Create your own, or get one from a trainer.',
                  style: _dim(FFDesign.textCaption),
                ),
                _gap(FFDesign.spaceMd),
                if (_activeEnrollment(store) != null)
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: _btnStyle(minHeight: 40).copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 12),
                            ),
                          ),
                          onPressed: widget.onChat,
                          icon: const Icon(LucideIcons.messageCircle, size: FFDesign.iconSm),
                          label: const Text(
                            'Chat',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _ghostStyle(minHeight: 40).copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 12),
                            ),
                          ),
                          onPressed: () => _callDialog(context, 'Voice'),
                          icon: const Icon(LucideIcons.phone, size: FFDesign.iconSm),
                          label: const Text(
                            'Call',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _ghostStyle(minHeight: 40).copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 12),
                            ),
                          ),
                          onPressed: () => _callDialog(context, 'Video'),
                          icon: const Icon(LucideIcons.video, size: FFDesign.iconSm),
                          label: const Text(
                            'Video',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  _fullBtn(
                    FilledButton(
                      style: _btnStyle(),
                      onPressed: widget.goCoach,
                      child: const Text('Hire a trainer'),
                    ),
                  ),
              ],
            ),
          ),
        _gap(FFDesign.spaceMd),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                isToday ? "Today's meals" : 'Meals · ${_fmtDateY(_date)}',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                ),
              ),
            ),
            GestureDetector(
              onTap: _help,
              child: const Icon(
                LucideIcons.circleHelp,
                size: FFDesign.iconMd,
                color: FFColors.muted,
                semanticLabel: 'How diet tracking works',
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            if (plan != null)
              Text(
                '$ticked/${planMeals.length} meals'
                '${doses.isEmpty ? '' : ' · ${doses.where((d) => p2DoseTaken(store, _s(d.$1['id']), _date, d.$2)).length}/${doses.length} doses'}',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
          ],
        ),
        _gap(FFDesign.spaceMd),
        ...cards.asMap().entries.map((cardEntry) {
          final card = cardEntry.value;
          final cardIndex = cardEntry.key;
          // Medication doses inserted between meals by time.
          final dosesBefore = doses
              .where(
                (d) =>
                    _timeMins(d.$2) <= cardMins(cardIndex) &&
                    (cardIndex == 0 ||
                        _timeMins(d.$2) > cardMins(cardIndex - 1)),
              )
              .toList();
          final planned = planMeals
              .asMap()
              .entries
              .where((en) => en.key == cardIndex)
              .toList();
          final eaten = logs
              .where(
                (l) =>
                    asInt(l['planMealIndex'], -1) == cardIndex ||
                    _s(l['slot']) == card.$1 ||
                    _s(l['title']) == card.$1,
              )
              .toList();
          final cardKcal = eaten.fold(0.0, (a, l) => a + asDouble(l['kcal']));
          final cardProtein = eaten.fold(
            0.0,
            (a, l) => a + asDouble(l['protein']),
          );
          final plannedKcalCard = planned.fold(
            0.0,
            (a, en) => a + _mealMacro(en.value, 'kcal'),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...dosesBefore.map(_doseRow),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: FFCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: FFColors.accentSoft,
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                            ),
                            child: Icon(
                              card.$3,
                              size: FFDesign.iconMd,
                              color: FFColors.accent,
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  card.$1,
                                  style: const TextStyle(
                                    fontSize: FFDesign.textSection,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  eaten.isNotEmpty
                                      ? 'Eaten: ${cardKcal.round()} kcal · P:${_fmt1(cardProtein)}g'
                                      : planned.isNotEmpty
                                      ? 'Tick the planned meal after eating'
                                      : card.$2,
                                  style: _dim(FFDesign.textCaption),
                                ),
                              ],
                            ),
                          ),
                          if (eaten.isNotEmpty || planned.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: FFColors.well,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              ),
                              child: Text(
                                '${(eaten.isNotEmpty ? cardKcal : plannedKcalCard).round()} kcal',
                                style: const TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w800,
                                  color: FFColors.muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                      ...planned.map((en) => _plannedMealRow(en.value, en.key)),
                      if (eaten.isNotEmpty) ...[
                        _gap(FFDesign.spaceMd),
                        const Text(
                          'WHAT YOU ATE',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: FFColors.muted,
                          ),
                        ),
                        _gap(FFDesign.spaceSm),
                        ...eaten.map(_eatenRow),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        }),
        // Doses after the last meal.
        ...doses
            .where((d) => _timeMins(d.$2) > cardMins(cards.length - 1))
            .map(_doseRow),
        _gap(FFDesign.spaceXs),
        Phase2OwnPlanCard(store: store, kind: 'diet'),
        _gap(FFDesign.spaceMd),
        // Medication schedules (manage list; doses above by time).
        Phase2MedicationCard(store: store),
        _gap(FFDesign.spaceMd),
        // Diet comments last (prototype): client/trainer, date-wise.
        FinalDietComments(
          key: ValueKey(_date),
          store: store,
          clientPhone: phone,
          date: _date,
        ),
      ],
    );
  }

  Widget _dietMacroTile(String label, double value, int target) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      ),
      child: Column(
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
          const SizedBox(height: FFDesign.spaceXs),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _fmt1(value),
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(
                  text: ' / $target g',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          FFBar(target == 0 ? 0 : value / target * 100),
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            '${math.max(0, (target - value).round())} g left',
            style: const TextStyle(
              fontSize: FFDesign.textCaption,
              fontWeight: FontWeight.w600,
              color: FFColors.muted,
            ),
          ),
        ],
      ),
    ),
  );

  // ---------- Tracked meal items (prototype MealItemRow/menu) ----------
  bool _logConsumed(Map<String, dynamic>? log) {
    if (log == null) return false;
    final items = mapList(log['items']);
    if (log['trackedItems'] == true && items.isNotEmpty) {
      return items.any((it) => it['consumed'] == true);
    }
    return true;
  }

  List<Map<String, dynamic>> _trackedOf(
    Map<String, dynamic>? entry,
    Map<String, dynamic> meal,
  ) {
    if (entry != null) {
      final items = mapList(entry['items']).isNotEmpty
          ? mapList(entry['items'])
          : mapList(entry['aiItems']);
      if (items.isNotEmpty) {
        return [
          for (final it in items)
            {
              ...it,
              'consumed': entry['trackedItems'] == true
                  ? it['consumed'] == true
                  : true,
            },
        ];
      }
      return [
        {
          'name': _s(entry['name']).isEmpty
              ? _s(entry['detail'])
              : _s(entry['name']),
          'qty': asDouble(entry['qty'], 1),
          'unit': _s(entry['unit']).isEmpty ? 'serving' : _s(entry['unit']),
          'kcal': asDouble(entry['kcal']),
          'protein': asDouble(entry['protein']),
          'carbs': asDouble(entry['carbs']),
          'fat': asDouble(entry['fat']),
          'fibre': asDouble(entry['fibre']),
          'micros': entry['micros'],
          'consumed': true,
        },
      ];
    }
    final planItems = _mealItems(meal);
    if (planItems.isNotEmpty) {
      return [
        for (final it in planItems) {...it, 'consumed': false},
      ];
    }
    return [
      {
        'name': _mealName(meal),
        'qty': asDouble(meal['qty'], 1),
        'unit': _s(meal['unit']).isEmpty ? 'serving' : _s(meal['unit']),
        'kcal': _mealMacro(meal, 'kcal'),
        'protein': _mealMacro(meal, 'protein'),
        'carbs': _mealMacro(meal, 'carbs'),
        'fat': _mealMacro(meal, 'fat'),
        'fibre': _mealMacro(meal, 'fibre'),
        'consumed': false,
      },
    ];
  }

  void _persistTracked(
    Map<String, dynamic> meal,
    int index,
    List<Map<String, dynamic>> items, {
    Map<String, dynamic>? entry,
    String? source,
  }) {
    final consumed = items.where((it) => it['consumed'] == true).toList();
    double sum(String k) => consumed.fold(0.0, (a, it) => a + asDouble(it[k]));
    final log = <String, dynamic>{
      ...?entry,
      'date': _date,
      'slot': _mealSlot(meal),
      'title': _s(meal['title']).isNotEmpty
          ? _s(meal['title'])
          : _mealSlot(meal),
      'done': consumed.isNotEmpty,
      'fromPlan': true,
      'planMealIndex': index,
      'plannedName': _mealName(meal),
      'plannedKcal': _mealMacro(meal, 'kcal').round(),
      'plannedTime': _s(meal['time']),
      'name': (consumed.isEmpty ? items : consumed)
          .map((it) => _s(it['name']))
          .join(', '),
      'detail': (consumed.isEmpty ? items : consumed)
          .map((it) => _s(it['name']))
          .join(', '),
      'items': items,
      'trackedItems': true,
      'kcal': sum('kcal').round(),
      'protein': sum('protein'),
      'carbs': sum('carbs'),
      'fat': sum('fat'),
      'fibre': sum('fibre'),
      'micros': _sumMicros(consumed),
      'source':
          source ??
          (_s(entry?['source']).isEmpty ? 'plan' : _s(entry?['source'])),
      'kind':
          source ??
          (_s(entry?['source']).isEmpty ? 'plan' : _s(entry?['source'])),
      'eatenAt': _s(entry?['eatenAt']).isEmpty
          ? DateTime.now().toIso8601String()
          : _s(entry?['eatenAt']),
      'loggedAt': DateTime.now().toIso8601String(),
    };
    _saveMealLog(store, _date, meal, log);
    setState(() {});
  }

  Widget _vegMark(Map<String, dynamic> it) {
    final veg = it['veg'] != false && it['isVeg'] != false;
    final color = veg ? const Color(0xFF22C55E) : const Color(0xFFEF4444);
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
      ),
      child: Center(
        child: Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }

  Widget _trackedItemRow(
    Map<String, dynamic> meal,
    int mealIndex,
    Map<String, dynamic> item,
    int itemIndex,
    List<Map<String, dynamic>> items,
    Map<String, dynamic>? entry,
  ) {
    final consumed = item['consumed'] == true;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: FFColors.surface2,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(
          color: consumed
              ? FFColors.accent.withValues(alpha: 0.5)
              : FFColors.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () {
              final next = [
                for (final it in items) {...it},
              ];
              next[itemIndex]['consumed'] = !consumed;
              _persistTracked(meal, mealIndex, next, entry: entry);
            },
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: consumed ? FFColors.accent : Colors.transparent,
                border: Border.all(
                  color: consumed ? FFColors.accent : FFColors.border,
                  width: 2,
                ),
              ),
              child: Icon(
                LucideIcons.check,
                size: FFDesign.iconSm,
                color: consumed ? FFColors.onAccent : FFColors.muted,
              ),
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _vegMark(item),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        _s(item['name']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: consumed ? FFColors.text : FFColors.muted,
                        ),
                      ),
                    ),
                    if (consumed)
                      const Icon(
                        LucideIcons.circleCheck,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Wrap(
                  spacing: FFDesign.spaceSm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: () => _editItemQty(
                        meal,
                        mealIndex,
                        item,
                        itemIndex,
                        items,
                        entry,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.well,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _fmt1(asDouble(item['qty'], 1)),
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: FFDesign.spaceXs),
                            const Icon(
                              LucideIcons.pencil,
                              size: FFDesign.iconSm,
                              color: FFColors.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.well,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        _s(item['unit']).isEmpty ? 'serving' : _s(item['unit']),
                        style: const TextStyle(
                          fontSize: FFDesign.textCaption,
                          fontWeight: FontWeight.w700,
                          color: FFColors.muted,
                        ),
                      ),
                    ),
                    Text(
                      '${asDouble(item['kcal']).round()} kcal',
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                Text(
                  'P:${_fmt1(asDouble(item['protein']))} g · C:${_fmt1(asDouble(item['carbs']))} g · F:${_fmt1(asDouble(item['fat']))} g',
                  style: _dim(FFDesign.textCaption),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Options for ${_s(item['name'])}',
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: const Icon(
              LucideIcons.ellipsis,
              size: FFDesign.iconMd,
              color: FFColors.muted,
            ),
            onPressed: () =>
                _itemMenu(meal, mealIndex, item, itemIndex, items, entry),
          ),
        ],
      ),
    );
  }

  Future<void> _editItemQty(
    Map<String, dynamic> meal,
    int mealIndex,
    Map<String, dynamic> item,
    int itemIndex,
    List<Map<String, dynamic>> items,
    Map<String, dynamic>? entry,
  ) async {
    final ctrl = TextEditingController(text: _fmt1(asDouble(item['qty'], 1)));
    var error = '';
    await showFFSheet(
      context,
      title: _s(item['name']),
      child: StatefulBuilder(
        builder: (c, setLocal) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Quantity',
                      suffixText: _s(item['unit']).isEmpty
                          ? 'serving'
                          : _s(item['unit']),
                    ),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                FilledButton(
                  style: _btnStyle(),
                  onPressed: () {
                    final n = double.tryParse(ctrl.text.trim());
                    if (n == null || n <= 0) {
                      setLocal(
                        () => error =
                            'Enter a quantity above 0, e.g. 100 or 1.5.',
                      );
                      return;
                    }
                    final old = asDouble(item['qty'], 1) == 0
                        ? 1.0
                        : asDouble(item['qty'], 1);
                    final next = [
                      for (final it in items) {...it},
                    ];
                    for (final k in [
                      'kcal',
                      'protein',
                      'carbs',
                      'fat',
                      'fibre',
                    ]) {
                      next[itemIndex][k] =
                          asDouble(next[itemIndex][k]) * n / old;
                    }
                    final micros = next[itemIndex]['micros'];
                    if (micros is Map) {
                      next[itemIndex]['micros'] = {
                        for (final e in micros.entries)
                          e.key: asDouble(e.value) * n / old,
                      };
                    }
                    next[itemIndex]['qty'] = n;
                    Navigator.pop(c);
                    _persistTracked(meal, mealIndex, next, entry: entry);
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                error,
                style: const TextStyle(
                  color: FFColors.danger,
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    ctrl.dispose();
  }

  void _itemMenu(
    Map<String, dynamic> meal,
    int mealIndex,
    Map<String, dynamic> item,
    int itemIndex,
    List<Map<String, dynamic>> items,
    Map<String, dynamic>? entry,
  ) {
    final mealName = _s(meal['title']).isNotEmpty
        ? _s(meal['title'])
        : _mealSlot(meal);
    showFFSheet(
      context,
      title: _s(item['name']),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _vegMark(item),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: Text(
                  '$mealName · ${_fmt1(asDouble(item['qty'], 1))} ${_s(item['unit']).isEmpty ? 'serving' : _s(item['unit'])} · ${asDouble(item['kcal']).round()} Kcal · P ${_fmt1(asDouble(item['protein']))}g · C ${_fmt1(asDouble(item['carbs']))}g · F ${_fmt1(asDouble(item['fat']))}g',
                  style: _dim(FFDesign.textCaption),
                ),
              ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (final (icon, label, action) in [
            (LucideIcons.refreshCw, 'Replace item', 'replace'),
            (LucideIcons.copy, 'Copy to', 'copy'),
            (LucideIcons.star, 'Add to favourites', 'fav'),
            (
              LucideIcons.check,
              item['consumed'] == true
                  ? 'Mark as not consumed'
                  : 'Mark as consumed',
              'toggle',
            ),
            (LucideIcons.trash2, 'Delete', 'delete'),
          ])
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  icon,
                  size: FFDesign.iconMd,
                  color: action == 'delete'
                      ? FFColors.danger
                      : FFColors.accent,
                ),
                title: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: action == 'delete' ? FFColors.danger : null,
                  ),
                ),
                onTap: () {
                  Navigator.pop(context);
                  switch (action) {
                    case 'toggle':
                      final next = [
                        for (final it in items) {...it},
                      ];
                      next[itemIndex]['consumed'] = !(item['consumed'] == true);
                      _persistTracked(meal, mealIndex, next, entry: entry);
                    case 'delete':
                      final next = [
                        for (final it in items) {...it},
                      ]..removeAt(itemIndex);
                      _persistTracked(meal, mealIndex, next, entry: entry);
                      toast(context, '${_s(item['name'])} deleted.');
                    case 'fav':
                      store.addTo(
                        'favourites',
                        {
                          ...item,
                          'id': 'fav${DateTime.now().microsecondsSinceEpoch}',
                          'phone': store.phone ?? '',
                        }..remove('consumed'),
                      );
                      store.save();
                      toast(
                        context,
                        '${_s(item['name'])} added to favourites.',
                      );
                    case 'copy':
                      _copyItemTo(item);
                    case 'replace':
                      _replaceItem(
                        meal,
                        mealIndex,
                        item,
                        itemIndex,
                        items,
                        entry,
                      );
                  }
                },
              ),
            ),
        ],
      ),
    );
  }

  void _copyItemTo(Map<String, dynamic> item) {
    final plan = _currentDietPlan(store);
    final meals = mapList(plan?['meals']);
    showFFSheet(
      context,
      title: 'Copy ${_s(item['name'])} to',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(LucideIcons.arrowLeft, size: FFDesign.iconSm),
            label: const Text('Back'),
          ),
          Text(
            '${_s(item['name'])} · ${_fmt1(asDouble(item['qty'], 1))} ${_s(item['unit']).isEmpty ? 'serving' : _s(item['unit'])} · ${asDouble(item['kcal']).round()} Kcal — copied as not consumed, tap its circle there after eating.',
            style: _dim(FFDesign.textCaption),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (var i = 0; i < meals.length; i++)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _s(meals[i]['title']).isNotEmpty
                      ? _s(meals[i]['title'])
                      : _mealSlot(meals[i]),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(_fmtMealTime(meals[i]['time']), style: _dim(FFDesign.textCaption)),
                trailing: const Icon(LucideIcons.chevronRight, size: FFDesign.iconMd),
                onTap: () {
                  final target = meals[i];
                  final targetEntry = _mealLogFor(store, _date, target);
                  final next = _trackedOf(targetEntry, target)
                    ..add({...item, 'consumed': false});
                  Navigator.pop(context);
                  _persistTracked(target, i, next, entry: targetEntry);
                  toast(
                    context,
                    '${_s(item['name'])} copied to ${_s(target['title']).isNotEmpty ? _s(target['title']) : _mealSlot(target)}.',
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  void _replaceItem(
    Map<String, dynamic> meal,
    int mealIndex,
    Map<String, dynamic> item,
    int itemIndex,
    List<Map<String, dynamic>> items,
    Map<String, dynamic>? entry,
  ) {
    final ctrl = TextEditingController();
    showFFSheet(
      context,
      title: 'Replace ${_s(item['name'])}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'What did you have instead?',
              hintText: 'e.g. 2 roti, dal',
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          _fullBtn(
            FilledButton(
              style: _btnStyle(),
              onPressed: () {
                final est = _estimateMealText(ctrl.text);
                if (est.items.isEmpty) {
                  toast(context, 'Type the replacement food first.');
                  return;
                }
                final next = [
                  for (final it in items) {...it},
                ];
                next.replaceRange(itemIndex, itemIndex + 1, [
                  for (final it in est.items)
                    {...it, 'consumed': item['consumed'] == true},
                ]);
                Navigator.pop(context);
                _persistTracked(meal, mealIndex, next, entry: entry);
              },
              child: const Text('Replace item'),
            ),
          ),
        ],
      ),
    );
  }

  void _showSetMacros() {
    final me = store.me ?? <String, dynamic>{};
    final targets = _targets(store);
    final kcalC = TextEditingController(text: '${targets.kcal}');
    final proteinC = TextEditingController(text: '${targets.protein}');
    final carbsC = TextEditingController(text: '${targets.carbs}');
    final fatC = TextEditingController(text: '${targets.fat}');
    var error = '';
    showFFSheet(
      context,
      title: 'Set Macros',
      child: StatefulBuilder(
        builder: (c, setLocal) {
          final p = double.tryParse(proteinC.text) ?? 0;
          final cb = double.tryParse(carbsC.text) ?? 0;
          final f = double.tryParse(fatC.text) ?? 0;
          final macroKcal = (p * 4 + cb * 4 + f * 9).round();
          Widget field(String label, TextEditingController ctrl) => TextField(
            controller: ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setLocal(() {}),
            decoration: InputDecoration(labelText: label),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field('Calories (kcal / day)', kcalC),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(child: field('Protein (g)', proteinC)),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(child: field('Carbs (g)', carbsC)),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(child: field('Fats (g)', fatC)),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Text('These macros add up to $macroKcal kcal.', style: _dim(FFDesign.textCaption)),
              if (error.isNotEmpty) ...[
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  error,
                  style: const TextStyle(
                    color: FFColors.danger,
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: FFDesign.spaceMd),
              _fullBtn(
                FilledButton(
                  style: _btnStyle(),
                  onPressed: () {
                    final kcal = double.tryParse(kcalC.text);
                    final protein = double.tryParse(proteinC.text);
                    final carbs = double.tryParse(carbsC.text);
                    final fat = double.tryParse(fatC.text);
                    String? problem;
                    if (kcal == null || kcal < 800 || kcal > 6000) {
                      problem = 'Enter a daily calorie target between 800 and 6,000 kcal.';
                    } else if (protein == null ||
                        protein < 10 ||
                        protein > 500) {
                      problem =
                          'Enter a protein target between 10 g and 500 g.';
                    } else if (carbs == null || carbs < 0 || carbs > 1000) {
                      problem = 'Enter a carbs target between 0 g and 1,000 g.';
                    } else if (fat == null || fat < 0 || fat > 300) {
                      problem = 'Enter a fats target between 0 g and 300 g.';
                    }
                    if (problem != null) {
                      setLocal(() => error = problem!);
                      return;
                    }
                    me['calorieTarget'] = kcal!.round();
                    me['proteinTarget'] = protein!.round();
                    me['carbsTarget'] = carbs!.round();
                    me['fatTarget'] = fat!.round();
                    store.save();
                    Navigator.pop(c);
                    setState(() {});
                    toast(
                      context,
                      'Macros set · ${kcal.round()} kcal · Protein ${protein.round()}g · Carbs ${carbs.round()}g · Fats ${fat.round()}g.',
                    );
                  },
                  child: const Text('Save macros'),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _fullBtn(
                OutlinedButton(
                  style: _ghostStyle(),
                  onPressed: () {
                    Navigator.pop(c);
                    _showProfileSheet(context, store);
                  },
                  child: const Text('Use my assessment'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _plannedMealRow(Map<String, dynamic> meal, int index) {
    final entry = _mealLogFor(store, _date, meal);
    final done = _logConsumed(entry);
    final items = _mealItems(meal);
    final tracked = _trackedOf(entry, meal);
    final ownPlan = p2IsOwn(_currentDietPlan(store) ?? const {});
    final itemsText = _s(meal['items']);
    final mealPhoto = entry == null ? null : _mealPhoto(entry);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(FFDesign.cardPadding),
      decoration: BoxDecoration(
        color: done ? const Color(0xFF0E1A08) : FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(
          color: done
              ? FFColors.accent.withValues(alpha: 0.5)
              : FFColors.border,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _openMealCheck(meal, index),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: done ? FFColors.accent : FFColors.surface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: done ? FFColors.accent : FFColors.border,
                  width: 2,
                ),
              ),
              child: Icon(
                LucideIcons.check,
                size: FFDesign.iconLg,
                color: done ? FFColors.onAccent : FFColors.muted,
              ),
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ownPlan ? 'PLANNED BY YOU' : 'PLANNED BY YOUR TRAINER',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Wrap(
                  spacing: FFDesign.spaceSm,
                  runSpacing: FFDesign.spaceSm,
                  children: [
                    if (_s(meal['time']).isNotEmpty)
                      _mealTimePill(
                        LucideIcons.clock,
                        '${ownPlan ? 'Meal time' : 'Trainer time'} · ${_fmtMealTime(meal['time'])}',
                      ),
                    if (done && _loggedTimeLabel(entry!).isNotEmpty)
                      _mealTimePill(
                        LucideIcons.check,
                        'Eaten · logged ${_loggedTimeLabel(entry!)}',
                        done: true,
                      ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  _mealName(meal),
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (itemsText.isNotEmpty && items.isEmpty)
                  Text(itemsText, style: _dim(FFDesign.textCaption)),
                for (var ti = 0; ti < tracked.length; ti++)
                  _trackedItemRow(meal, index, tracked[ti], ti, tracked, entry),
                Text(
                  '${tracked.length > 1 ? 'Total ' : '${_fmt1(asDouble(meal['qty'], 1))} ${_s(meal['unit']).isEmpty ? 'serving' : _s(meal['unit'])} · '}'
                  '${_mealMacro(meal, 'kcal').round()} kcal · P ${_fmt1(_mealMacro(meal, 'protein'))}g · '
                  'C ${_fmt1(_mealMacro(meal, 'carbs'))}g · F ${_fmt1(_mealMacro(meal, 'fat'))}g (estimate)',
                  style: _dim(FFDesign.textCaption),
                ),
                if (_s(meal['alternative']).isNotEmpty)
                  Text(
                    'Alternative: ${_s(meal['alternative'])}',
                    style: _dim(FFDesign.textCaption),
                  ),
                _gap(FFDesign.spaceSm),
                if (done)
                  Wrap(
                    spacing: FFDesign.spaceSm,
                    runSpacing: FFDesign.spaceXs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _sourceBadge(
                        _s(entry!['source']).isEmpty
                            ? _s(entry!['kind'])
                            : _s(entry!['source']),
                      ),
                      if (mealPhoto != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                          child: SizedBox(
                            width: 40,
                            height: 40,
                            child: mealPhoto,
                          ),
                        ),
                      Text.rich(
                        TextSpan(
                          style: const TextStyle(fontSize: FFDesign.textCaption),
                          children: [
                            const TextSpan(text: 'You ate: '),
                            TextSpan(
                              text: _s(entry!['name']).isEmpty
                                  ? _s(entry!['detail'])
                                  : _s(entry!['name']),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' · ${asDouble(entry!['kcal']).round()} kcal',
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _openMealCheck(meal, index),
                        child: const Text(
                          'Change',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: FFColors.accent,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  GestureDetector(
                    onTap: () => _openMealCheck(meal, index),
                    child: const Text(
                      'Tap the tick: ate as per plan / something different (AI log) / AI photo',
                      style: TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontWeight: FontWeight.w800,
                        color: FFColors.accent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget? _mealPhoto(Map<String, dynamic> log) {
    final b64 = _s(log['photoBase64']);
    final path = _s(log['photoPath']);
    if (b64.isNotEmpty) {
      try {
        return Image.memory(
          base64Decode(b64),
          cacheWidth: 120,
          fit: BoxFit.cover,
        );
      } catch (_) {
        return null;
      }
    }
    if (path.isNotEmpty && File(path).existsSync()) {
      return Image.file(File(path), cacheWidth: 120, fit: BoxFit.cover);
    }
    return null;
  }

  Widget _eatenRow(Map<String, dynamic> log) {
    final subItems = mapList(log['aiItems']).isNotEmpty
        ? mapList(log['aiItems'])
        : mapList(log['items']);
    final photoPath = _s(log['photoPath']);
    final photoB64 = _s(log['photoBase64']);
    Widget? photo;
    if (photoB64.isNotEmpty) {
      try {
        photo = Image.memory(
          base64Decode(photoB64),
          width: 64,
          height: 64,
          cacheWidth: 192,
          fit: BoxFit.cover,
        );
      } catch (_) {
        photo = null;
      }
    } else if (photoPath.isNotEmpty && File(photoPath).existsSync()) {
      photo = Image.file(
        File(photoPath),
        width: 64,
        height: 64,
        cacheWidth: 192,
        fit: BoxFit.cover,
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(color: FFColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    child: photo,
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _s(log['name']).isEmpty
                            ? _s(log['detail'])
                            : _s(log['name']),
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${_s(log['slot'])} · ${_fmt1(asDouble(log['qty'], 1))} ${_s(log['unit']).isEmpty ? 'serving' : _s(log['unit'])} · ${asDouble(log['kcal']).round()} kcal',
                        style: _dim(FFDesign.textCaption),
                      ),
                      const SizedBox(height: FFDesign.spaceSm),
                      Wrap(
                        spacing: FFDesign.spaceSm,
                        runSpacing: FFDesign.spaceSm,
                        children: [
                          if (_s(log['plannedTime']).isNotEmpty)
                            _mealTimePill(
                              LucideIcons.clock,
                              'Trainer time · ${_fmtMealTime(log['plannedTime'])}',
                            ),
                          if (_loggedTimeLabel(log).isNotEmpty)
                            _mealTimePill(
                              LucideIcons.check,
                              'Eaten · logged ${_loggedTimeLabel(log)}',
                              done: true,
                            ),
                        ],
                      ),
                      if (subItems.length > 1)
                        ...subItems.map(
                          (it) => Text(
                            '${it['consumed'] == false ? '○' : '✓'} ${_fmt1(asDouble(it['qty'], 1))} ${_s(it['unit']).isEmpty ? 'serving' : _s(it['unit'])} ${_s(it['name'])} · ${asDouble(it['kcal']).round()} kcal${it['consumed'] == false ? ' · not consumed' : ''}',
                            style: _dim(FFDesign.textCaption),
                          ),
                        ),
                    ],
                  ),
                ),
                _sourceBadge(
                  _s(log['source']).isEmpty
                      ? _s(log['kind'])
                      : _s(log['source']),
                ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            color: FFColors.surface2.withValues(alpha: 0.7),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'P:${_fmt1(asDouble(log['protein']))} g · C:${_fmt1(asDouble(log['carbs']))} g · F:${_fmt1(asDouble(log['fat']))} g',
                    style: const TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w600,
                      color: FFColors.muted,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => _showMicrosSheet(
                    context,
                    'Micronutrients',
                    '${_s(log['slot'])} · ${_s(log['name']).isEmpty ? _s(log['detail']) : _s(log['name'])}',
                    [log],
                  ),
                  child: const Text(
                    'Micronutrients',
                    style: TextStyle(
                      fontSize: FFDesign.textCaption,
                      fontWeight: FontWeight.w800,
                      color: FFColors.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openMealCheck(Map<String, dynamic> meal, int index) {
    showFFSheet(
      context,
      title: '${_mealSlot(meal)} — did you eat?',
      child: _MealCheckContent(
        store: store,
        meal: meal,
        index: index,
        date: _date,
      ),
    );
  }
}

/// Calorie ring: accent, amber when over target (prototype stroke).
void _showMicrosSheet(
  BuildContext context,
  String title,
  String subtitle,
  List<Map<String, dynamic>> entries,
) {
  final micros = _sumMicros(entries);
  double sum(String k) => entries.fold(0.0, (a, e) => a + asDouble(e[k]));
  final hasMicros = micros.values.any((v) => v > 0);
  showFFSheet(
    context,
    title: title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(subtitle, style: _dim(FFDesign.textBody)),
        _gap(FFDesign.spaceMd),
        Row(
          children: [
            for (final (label, key) in const [
              ('Protein', 'protein'),
              ('Carbs', 'carbs'),
              ('Fats', 'fat'),
            ]) ...[
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Text(
                    '$label: ${_fmt1(sum(key))} g',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (key != 'fat') const SizedBox(width: FFDesign.spaceSm),
            ],
          ],
        ),
        _gap(FFDesign.spaceMd),
        if (entries.isEmpty)
          Text(
            'Nothing here yet — build a meal with the advanced builder and its micronutrients will appear here.',
            style: _dim(),
          )
        else if (!hasMicros && sum('fibre') == 0)
          Text(
            "Micronutrients aren't tracked for this entry (catalogue/plan estimate). Build with free text or camera AI to get vitamins and minerals per item.",
            style: _dim(),
          )
        else
          ..._microSections.map(
            (section) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: FFColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Container(
                      color: FFColors.surface2,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              section.$1,
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (section.$1 == 'Carbs')
                            Text(
                              '${_fmt1(sum('carbs'))} g',
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          if (section.$1 == 'Fat')
                            Text(
                              '${_fmt1(sum('fat'))} g',
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                        ],
                      ),
                    ),
                    ...section.$2.map((row) {
                      final value = row.$2 == 'fibre'
                          ? sum('fibre')
                          : (micros[row.$2] ?? 0);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: const BoxDecoration(
                          color: FFColors.surface,
                          border: Border(
                            top: BorderSide(color: FFColors.border),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(child: Text(row.$1, style: _dim())),
                            Text(
                              '${_fmt1(value)} ${row.$3}',
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: FFColors.surface2,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Protein',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${_fmt1(sum('protein'))} g',
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        _gap(FFDesign.spaceMd),
        Text(
          'Micronutrient values are AI estimates for the planned quantity — actual values vary by recipe, brand and cooking method.',
          style: _dim(FFDesign.textCaption),
        ),
      ],
    ),
  );
}

// ---------------- meal check sheet ----------------

class _MealCheckContent extends StatefulWidget {
  const _MealCheckContent({
    required this.store,
    required this.meal,
    required this.index,
    required this.date,
  });
  final FFStore store;
  final Map<String, dynamic> meal;
  final int index;
  final String date;
  @override
  State<_MealCheckContent> createState() => _MealCheckContentState();
}

class _MealCheckContentState extends State<_MealCheckContent> {
  String _step = 'choose'; // choose | different | photo

  Map<String, dynamic> get meal => widget.meal;
  String get slot => _mealSlot(meal);

  void _save(Map<String, dynamic> payload, String message) {
    final rawItems = mapList(payload['items']).isNotEmpty
        ? mapList(payload['items'])
        : mapList(payload['aiItems']);
    if (rawItems.isNotEmpty) {
      payload = {
        ...payload,
        'items': [
          for (final it in rawItems) {...it, 'consumed': true},
        ],
        'trackedItems': true,
      };
    }
    final log = <String, dynamic>{
      'date': widget.date,
      'slot': slot,
      'done': true,
      'fromPlan': true,
      'planMealIndex': widget.index,
      'plannedName': _mealName(meal),
      'plannedKcal': _mealMacro(meal, 'kcal').round(),
      'kind': payload['source'],
      'detail': payload['name'],
      ...payload,
      // Timestamps (bug 7): trainer-set time + when it was eaten/logged.
      'plannedTime': _s(meal['time']),
      'eatenAt': DateTime.now().toIso8601String(),
      'loggedAt': DateTime.now().toIso8601String(),
      'ts': DateTime.now().toIso8601String(),
    };
    _saveMealLog(widget.store, widget.date, meal, log);
    Navigator.pop(context);
    toast(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final entry = _mealLogFor(widget.store, widget.date, meal);
    final items = _mealItems(meal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FFCard(
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p2IsOwn(_currentDietPlan(widget.store) ?? const {})
                    ? 'PLANNED BY YOU'
                    : 'PLANNED BY ${_s(meal['byName']).isEmpty ? 'YOUR TRAINER' : _s(meal['byName']).toUpperCase()}',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: FFColors.accent,
                ),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Wrap(
                spacing: FFDesign.spaceSm,
                runSpacing: FFDesign.spaceSm,
                children: [
                  if (_s(meal['time']).isNotEmpty)
                    _mealTimePill(
                      LucideIcons.clock,
                      '${p2IsOwn(_currentDietPlan(widget.store) ?? const {}) ? 'Meal time' : 'Trainer time'} · ${_fmtMealTime(meal['time'])}',
                    ),
                  if (entry != null && _loggedTimeLabel(entry).isNotEmpty)
                    _mealTimePill(
                      LucideIcons.check,
                      'Eaten · logged ${_loggedTimeLabel(entry)}',
                      done: true,
                    ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                _mealName(meal),
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_s(meal['items']).isNotEmpty && items.isEmpty)
                Text(_s(meal['items']), style: _dim(FFDesign.textCaption)),
              if (items.length > 1)
                ...items.map(
                  (it) => Text(
                    '• ${_fmt1(asDouble(it['qty'], 1))} ${_s(it['unit']).isEmpty ? 'serving' : _s(it['unit'])} ${_s(it['name'])} · ${asDouble(it['kcal']).round()} kcal',
                    style: _dim(FFDesign.textCaption),
                  ),
                ),
              Text(
                '${items.length > 1 ? 'Total ' : '${_fmt1(asDouble(meal['qty'], 1))} ${_s(meal['unit']).isEmpty ? 'serving' : _s(meal['unit'])} · '}'
                '${_mealMacro(meal, 'kcal').round()} kcal · P ${_fmt1(_mealMacro(meal, 'protein'))}g · '
                'C ${_fmt1(_mealMacro(meal, 'carbs'))}g · F ${_fmt1(_mealMacro(meal, 'fat'))}g (estimate)',
                style: _dim(FFDesign.textCaption),
              ),
            ],
          ),
        ),
        _gap(FFDesign.spaceMd),
        if (_step == 'choose') ...[
          if (entry != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: FFColors.accentSoft,
                borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.check,
                    size: FFDesign.iconSm,
                    color: FFColors.accent,
                  ),
                  const SizedBox(width: FFDesign.spaceSm),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        style: const TextStyle(fontSize: FFDesign.textBody),
                        children: [
                          const TextSpan(text: 'Ticked: '),
                          TextSpan(
                            text: _s(entry['name']).isEmpty
                                ? _s(entry['detail'])
                                : _s(entry['name']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: ' · ${asDouble(entry['kcal']).round()} kcal',
                          ),
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      _deleteMealLog(widget.store, widget.date, meal);
                      Navigator.pop(context);
                      toast(context, '$slot tick removed.');
                    },
                    child: const Text(
                      'Undo tick',
                      style: TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w800,
                        color: FFColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _gap(FFDesign.spaceMd),
          ],
          _option(
            icon: LucideIcons.check,
            iconBg: FFColors.accent,
            iconFg: FFColors.onAccent,
            title: 'I ate as per plan',
            sub:
                '${_mealName(meal)} · ${_mealMacro(meal, 'kcal').round()} kcal counts towards today',
            onTap: () => _save(<String, dynamic>{
              'name': _mealName(meal),
              'qty': asDouble(meal['qty'], 1),
              'unit': _s(meal['unit']).isEmpty ? 'serving' : _s(meal['unit']),
              'kcal': _mealMacro(meal, 'kcal').round(),
              'protein': _mealMacro(meal, 'protein'),
              'carbs': _mealMacro(meal, 'carbs'),
              'fat': _mealMacro(meal, 'fat'),
              'fibre': _mealMacro(meal, 'fibre'),
              'micros': meal['micros'] is Map
                  ? (meal['micros'] as Map).cast<String, dynamic>()
                  : <String, dynamic>{},
              'items': [
                for (final it in items) {...it, 'consumed': true},
              ],
              'trackedItems': true,
              'source': 'plan',
              'photoPath': '',
              'photoBase64': '',
            }, '$slot ticked — ate as per plan.'),
          ),
          _option(
            icon: LucideIcons.refreshCw,
            iconBg: const Color(0xFF33240A),
            iconFg: _amberText,
            title: 'I ate something different',
            sub: 'AI log: type what you actually ate — AI calculates calories & macros. Catalogue also available',
            onTap: () => setState(() => _step = 'different'),
          ),
          _option(
            icon: LucideIcons.camera,
            iconBg: const Color(0xFF2A2A12),
            iconFg: const Color(0xFFFEF08A),
            title: 'Capture / upload meal photo — AI calories',
            sub: 'Take a photo or upload from gallery — AI reads your plate and calculates calories, protein, carbs & fat',
            onTap: () => setState(() => _step = 'photo'),
          ),
        ] else if (_step == 'different')
          _DifferentFoodStep(
            store: widget.store,
            meal: meal,
            onBack: () => setState(() => _step = 'choose'),
            onSave: _save,
          )
        else
          _AiPhotoStep(
            meal: meal,
            onBack: () => setState(() => _step = 'choose'),
            onSave: _save,
          ),
      ],
    );
  }

  Widget _option({
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required String title,
    required String sub,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FFCard(
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
              child: Icon(icon, size: FFDesign.iconLg, color: iconFg),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(sub, style: _dim(FFDesign.textBody)),
                ],
              ),
            ),
            const Icon(
              LucideIcons.chevronRight,
              size: FFDesign.iconMd,
              color: FFColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

Widget _backRow(VoidCallback onBack) => GestureDetector(
  onTap: onBack,
  child: const Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(LucideIcons.arrowLeft, size: FFDesign.iconSm, color: FFColors.accent),
      SizedBox(width: FFDesign.spaceSm),
      Text(
        'Back to options',
        style: TextStyle(
          fontSize: FFDesign.textBody,
          fontWeight: FontWeight.w800,
          color: FFColors.accent,
        ),
      ),
    ],
  ),
);

/// AI item list (prototype): name, kcal, qty/macros, note, remove.
class _AiItemsEditor extends StatefulWidget {
  const _AiItemsEditor({required this.items, required this.onChanged});
  final List<Map<String, dynamic>> items;
  final VoidCallback onChanged;
  @override
  State<_AiItemsEditor> createState() => _AiItemsEditorState();
}

class _AiItemsEditorState extends State<_AiItemsEditor> {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: widget.items.asMap().entries.map((en) {
        final i = en.key;
        final item = en.value;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FFCard(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _s(item['name']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: FFDesign.textBody,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '${asDouble(item['kcal']).round()} kcal',
                      style: const TextStyle(
                        fontSize: FFDesign.textBody,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove ${_s(item['name'])} from AI log',
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        widget.items.removeAt(i);
                        setState(() {});
                        widget.onChanged();
                      },
                      icon: const Icon(
                        LucideIcons.trash2,
                        size: FFDesign.iconSm,
                        color: FFColors.muted,
                      ),
                    ),
                  ],
                ),
                Text(
                  '${_fmt1(asDouble(item['qty'], 1))} ${_s(item['unit']).isEmpty ? 'serving' : _s(item['unit'])} · '
                  'P ${_fmt1(asDouble(item['protein']))}g · C ${_fmt1(asDouble(item['carbs']))}g · '
                  'F ${_fmt1(asDouble(item['fat']))}g · fibre ${_fmt1(asDouble(item['fibre']))}g',
                  style: _dim(FFDesign.textCaption),
                ),
                if (_s(item['equivalentNote']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _s(item['equivalentNote']),
                      style: const TextStyle(
                        fontSize: FFDesign.textCaption,
                        fontStyle: FontStyle.italic,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

({int kcal, double protein, double carbs, double fat, double fibre}) _aiTotals(
  List<Map<String, dynamic>> items,
) {
  double sum(String k) => items.fold(0.0, (a, i) => a + asDouble(i[k]));
  return (
    kcal: sum('kcal').round(),
    protein: _round1(sum('protein')),
    carbs: _round1(sum('carbs')),
    fat: _round1(sum('fat')),
    fibre: _round1(sum('fibre')),
  );
}

/// Ate something different: AI log first, catalogue + custom fallbacks.
class _DifferentFoodStep extends StatefulWidget {
  const _DifferentFoodStep({
    required this.store,
    required this.meal,
    required this.onBack,
    required this.onSave,
  });
  final FFStore store;
  final Map<String, dynamic> meal;
  final VoidCallback onBack;
  final void Function(Map<String, dynamic>, String) onSave;
  @override
  State<_DifferentFoodStep> createState() => _DifferentFoodStepState();
}

class _DifferentFoodStepState extends State<_DifferentFoodStep> {
  String _mode = 'ai'; // ai | catalogue | favourites | recipes
  final _text = TextEditingController();
  final _query = TextEditingController();
  bool _busy = false;
  String _error = '';
  List<Map<String, dynamic>>? _aiItems;
  String _confidence = '';
  String _note = '';
  _Food? _selected;
  double _qty = 1;
  String get slot => _mealSlot(widget.meal);

  @override
  void dispose() {
    _text.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _analyze() async {
    if (_text.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = '';
      _aiItems = null;
    });
    // On-device estimator; brief pause keeps the analysing state honest.
    await Future<void>.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    final result = _estimateMealText(_text.text.trim());
    setState(() {
      _busy = false;
      if (result.items.isEmpty) {
        _error = "Couldn't find food items in that text. Try like: 4 egg whites, 100g oats — or use Catalogue.";
      } else {
        _aiItems = result.items;
        _confidence = result.confidence;
        _note = [result.note, ...result.questions].join('\n');
      }
    });
  }

  void _saveAi() {
    final items = _aiItems;
    if (items == null || items.isEmpty) return;
    final totals = _aiTotals(items);
    final name = items.length == 1
        ? _s(items.first['name'])
        : '${_s(items.first['name'])} + ${items.length - 1} more';
    widget.onSave(
      <String, dynamic>{
        'name': name,
        'serving': items
            .map(
              (i) =>
                  '${_fmt1(asDouble(i['qty'], 1))} ${_s(i['unit'])} ${_s(i['name'])}',
            )
            .join(', '),
        'qty': 1,
        'unit': 'serving',
        'veg': items.every((i) => i['veg'] != false),
        'kcal': totals.kcal,
        'protein': totals.protein,
        'carbs': totals.carbs,
        'fat': totals.fat,
        'fibre': totals.fibre,
        'micros': _sumMicros(items),
        'items': items,
        'aiItems': items,
        'aiText': _text.text.trim(),
        'aiConfidence': _confidence,
        'source': 'ai_text',
        'photoPath': '',
        'photoBase64': '',
      },
      '$slot ticked — AI log saved: ${items.length} item${items.length == 1 ? '' : 's'} · ${totals.kcal} kcal instead of plan.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = _foods
        .where(
          (f) =>
              f.name.toLowerCase().contains(_query.text.trim().toLowerCase()),
        )
        .toList();
    final totals = _aiItems == null ? null : _aiTotals(_aiItems!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _backRow(widget.onBack),
        _gap(FFDesign.spaceMd),
        Text(
          'What did you eat for ${slot.toLowerCase()} instead of ${_mealName(widget.meal)}?',
          style: _dim(),
        ),
        _gap(FFDesign.spaceMd),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              for (final (id, label, icon) in const [
                ('ai', 'AI log', LucideIcons.sparkles),
                ('catalogue', 'Catalogue', LucideIcons.search),
                ('favourites', 'Favourites', LucideIcons.star),
                ('recipes', 'Recipes', LucideIcons.salad),
              ])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _mode = id;
                      _error = '';
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _mode == id
                            ? FFColors.accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: FFDesign.iconSm,
                            color: _mode == id
                                ? FFColors.onAccent
                                : FFColors.muted,
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                          Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                              color: _mode == id
                                  ? FFColors.onAccent
                                  : FFColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_error.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.dangerBg,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.dangerBorder),
            ),
            child: Text(
              _error,
              style: const TextStyle(fontSize: FFDesign.textBody, color: FFColors.dangerSoft),
            ),
          ),
        ],
        _gap(FFDesign.spaceMd),
        if (_mode == 'ai') ...[
          Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    controller: _text,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    scrollPadding: const EdgeInsets.only(bottom: 140),
                    maxLength: 200,
                    style: const TextStyle(fontSize: FFDesign.textBody, height: 1.5),
                    decoration: const InputDecoration(
                      hintText: 'Eg:\n2 idli, 1 bowl sambar\n100g chicken\n1 bowl/katori rice\n2 slices bread',
                      counterStyle: TextStyle(
                        color: FFColors.muted,
                        fontSize: FFDesign.textCaption,
                      ),
                    ),
                    onChanged: (_) => setState(() => _aiItems = null),
                  ),
                  _gap(FFDesign.spaceSm),
                  Text(
                    'Use comma or press ‘return’ to add multiple items. AI calculates quantity, calories, protein, carbs, fat and micronutrients.',
                    style: _dim(),
                  ),
                  _gap(FFDesign.spaceMd),
                  _fullBtn(
                    FilledButton.icon(
                      style: _btnStyle(),
                      onPressed: _text.text.trim().isEmpty || _busy
                          ? null
                          : _analyze,
                      icon: const Icon(LucideIcons.sparkles, size: FFDesign.iconMd),
                      label: Text(
                        _busy
                            ? 'AI is logging…'
                            : _aiItems != null
                            ? 'Re-analyse with AI'
                            : 'Log with AI',
                      ),
                    ),
                  ),
                ],
              ),
              if (_busy)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    ),
                    alignment: Alignment.center,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.sparkles,
                          size: FFDesign.iconMd,
                          color: FFColors.accent,
                        ),
                        SizedBox(width: FFDesign.spaceMd),
                        Text(
                          'AI is logging your meal..',
                          style: TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (_aiItems != null && !_busy) ...[
            _gap(FFDesign.spaceMd),
            Row(
              children: [
                _sourceBadge('ai_text'),
                const SizedBox(width: FFDesign.spaceSm),
                Text(
                  '${_aiItems!.length} item${_aiItems!.length == 1 ? '' : 's'} · ${totals!.kcal} kcal',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Text(
                  'AI confidence: $_confidence',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
              ],
            ),
            if (_note.isNotEmpty) ...[_gap(FFDesign.spaceXs), Text(_note, style: _dim(FFDesign.textCaption))],
            _gap(FFDesign.spaceMd),
            _AiItemsEditor(items: _aiItems!, onChanged: () => setState(() {})),
            if (_aiItems!.isEmpty)
              Text(
                'All items removed — edit the text above and log with AI again.',
                style: _dim(),
              )
            else ...[
              _gap(FFDesign.spaceSm),
              Text.rich(
                TextSpan(
                  style: _dim(),
                  children: [
                    const TextSpan(text: 'Total '),
                    TextSpan(
                      text: '${totals!.kcal} kcal',
                      style: const TextStyle(
                        color: FFColors.text,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    TextSpan(
                      text:
                          ' · P ${_fmt1(totals!.protein)}g · C ${_fmt1(totals.carbs)}g · F ${_fmt1(totals.fat)}g · fibre ${_fmt1(totals.fibre)}g (AI estimate)',
                    ),
                  ],
                ),
              ),
              _gap(FFDesign.spaceMd),
              _fullBtn(
                OutlinedButton.icon(
                  style: _ghostStyle(),
                  onPressed: () {
                    final nameCtrl = TextEditingController(text: slot);
                    showFFSheet(
                      context,
                      title: 'Save ${slot.toLowerCase()} as recipe',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Recipe name',
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          _fullBtn(
                            FilledButton(
                              style: _btnStyle(),
                              onPressed: () {
                                widget.store.addTo('recipes', {
                                  'id':
                                      'rec${DateTime.now().microsecondsSinceEpoch}',
                                  'phone': widget.store.phone ?? '',
                                  'name': nameCtrl.text.trim(),
                                  'items': [
                                    for (final it in _aiItems!)
                                      Map<String, dynamic>.from(it),
                                  ],
                                  'kcal': totals!.kcal,
                                });
                                widget.store.save();
                                Navigator.pop(context);
                                toast(
                                  context,
                                  'Recipe "${nameCtrl.text.trim()}" saved.',
                                );
                              },
                              child: const Text('Save recipe'),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                  icon: const Icon(LucideIcons.salad, size: FFDesign.iconSm),
                  label: const Text('Save as recipe'),
                ),
              ),
              _gap(FFDesign.spaceMd),
              _fullBtn(
                FilledButton.icon(
                  style: _btnStyle(),
                  onPressed: _saveAi,
                  icon: const Icon(LucideIcons.check, size: FFDesign.iconSm),
                  label: Text(
                    'Save AI log · ${totals!.kcal} kcal',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ],
        ] else if (_mode == 'catalogue') ...[
          TextField(
            textAlign: TextAlign.left,
            textAlignVertical: TextAlignVertical.center,
            controller: _query,
            textInputAction: TextInputAction.search,
            scrollPadding: const EdgeInsets.only(bottom: 140),
            onSubmitted: (_) => FocusScope.of(context).unfocus(),
            style: const TextStyle(fontSize: FFDesign.textBody),
            decoration: const InputDecoration(
              hintText: 'Search idli, paneer, chicken…',
              prefixIcon: Icon(
                LucideIcons.search,
                size: FFDesign.iconMd,
                color: FFColors.muted,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          _gap(FFDesign.spaceMd),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView.builder(
              shrinkWrap: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: catalogue.length + (catalogue.isEmpty ? 1 : 0),
              itemBuilder: (context, i) {
                if (catalogue.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No foods match — use AI log above.',
                      textAlign: TextAlign.center,
                      style: _dim(),
                    ),
                  );
                }
                final food = catalogue[i];
                return (() {
                  final selected = _selected?.name == food.name;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: GestureDetector(
                      onTap: () => setState(() => _selected = food),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(FFDesign.cardPadding),
                        decoration: BoxDecoration(
                          color: selected
                              ? FFColors.accentSoft
                              : FFColors.surface,
                          borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                          border: Border.all(
                            color: selected ? FFColors.accent : FFColors.border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              food.name,
                              style: const TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${food.serving} · ${food.kcal} kcal · P ${food.protein}g · C ${food.carbs}g · F ${food.fat}g (estimate)',
                              style: _dim(FFDesign.textCaption),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                })();
              },
            ),
          ),
          if (_selected != null) ...[
            _gap(FFDesign.spaceMd),
            Row(
              children: [
                Text(
                  'Quantity',
                  style: const TextStyle(
                    fontSize: FFDesign.textCaption,
                    fontWeight: FontWeight.w700,
                    color: FFColors.muted,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                ...[0.5, 1.0, 1.5, 2.0].map(
                  (q) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: GestureDetector(
                      onTap: () => setState(() => _qty = q),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _qty == q
                              ? FFColors.accent
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          border: _qty == q
                              ? null
                              : Border.all(color: FFColors.border),
                        ),
                        child: Text(
                          '${_fmt1(q)}×',
                          style: TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w800,
                            color: _qty == q
                                ? FFColors.onAccent
                                : FFColors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  '${(_selected!.kcal * _qty).round()} kcal',
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            _gap(FFDesign.spaceMd),
            _fullBtn(
              FilledButton(
                style: _btnStyle(),
                onPressed: () {
                  final f = _selected!;
                  widget.onSave(<String, dynamic>{
                    'name': f.name,
                    'serving': f.serving,
                    'qty': _qty,
                    'unit': 'serving',
                    'veg': _foodVeg(f),
                    'equivalentNote': '1 serving = ${f.serving}',
                    'kcal': (f.kcal * _qty).round(),
                    'protein': (f.protein * _qty).round(),
                    'carbs': (f.carbs * _qty).round(),
                    'fat': (f.fat * _qty).round(),
                    'items': [
                      {
                        'name': f.name,
                        'qty': _qty,
                        'unit': 'serving',
                        'kcal': (f.kcal * _qty).round(),
                        'protein': f.protein * _qty,
                        'carbs': f.carbs * _qty,
                        'fat': f.fat * _qty,
                        'veg': _foodVeg(f),
                        'consumed': true,
                      },
                    ],
                    'source': 'catalogue',
                    'photoPath': '',
                    'photoBase64': '',
                  }, '$slot ticked — ${f.name} logged instead of plan.');
                },
                child: Text(
                  'Tick $slot with ${_selected!.name}',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ] else if (_mode == 'favourites') ...[
          const Text(
            'My favourites',
            style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
          ),
          _gap(FFDesign.spaceSm),
          Builder(
            builder: (context) {
              final favs = widget.store
                  .list('favourites')
                  .where((f) => f['phone'] == widget.store.phone)
                  .toList();
              if (favs.isEmpty) {
                return Text(
                  'No favourites yet — add one from a meal item menu.',
                  style: _dim(),
                );
              }
              return Column(
                children: [
                  for (final f in favs)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _s(f['name']),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${_fmt1(asDouble(f['qty'], 1))} ${_s(f['unit']).isEmpty ? 'serving' : _s(f['unit'])} · ${asDouble(f['kcal']).round()} kcal · P ${_fmt1(asDouble(f['protein']))}g',
                          style: _dim(FFDesign.textCaption),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Delete favourite',
                              icon: const Icon(
                                LucideIcons.trash2,
                                size: FFDesign.iconSm,
                                color: FFColors.muted,
                              ),
                              onPressed: () {
                                (widget.store.db['favourites'] as List).remove(
                                  f,
                                );
                                widget.store.save();
                                setState(() {});
                              },
                            ),
                            const Icon(LucideIcons.plus, size: FFDesign.iconMd),
                          ],
                        ),
                        onTap: () => widget.onSave(<String, dynamic>{
                          'name': _s(f['name']),
                          'qty': asDouble(f['qty'], 1),
                          'unit': _s(f['unit']).isEmpty
                              ? 'serving'
                              : _s(f['unit']),
                          'kcal': asDouble(f['kcal']).round(),
                          'protein': asDouble(f['protein']),
                          'carbs': asDouble(f['carbs']),
                          'fat': asDouble(f['fat']),
                          'fibre': asDouble(f['fibre']),
                          'micros': f['micros'],
                          'items': [
                            {...f, 'consumed': true},
                          ],
                          'source': 'favourite',
                          'photoPath': '',
                          'photoBase64': '',
                        }, '$slot ticked — ${_s(f['name'])} from favourites.'),
                      ),
                    ),
                ],
              );
            },
          ),
        ] else ...[
          const Text(
            'My recipes',
            style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
          ),
          _gap(FFDesign.spaceSm),
          Builder(
            builder: (context) {
              final recipes = widget.store
                  .list('recipes')
                  .where((r) => r['phone'] == widget.store.phone)
                  .toList();
              if (recipes.isEmpty) {
                return Text(
                  'No recipes yet — save a meal as a recipe first.',
                  style: _dim(),
                );
              }
              return Column(
                children: [
                  for (final r in recipes)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _s(r['name']),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${mapList(r['items']).length} items · ${asDouble(r['kcal']).round()} kcal',
                          style: _dim(FFDesign.textCaption),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Delete recipe',
                              icon: const Icon(
                                LucideIcons.trash2,
                                size: FFDesign.iconSm,
                                color: FFColors.muted,
                              ),
                              onPressed: () {
                                (widget.store.db['recipes'] as List).remove(r);
                                widget.store.save();
                                setState(() {});
                              },
                            ),
                            const Icon(LucideIcons.plus, size: FFDesign.iconMd),
                          ],
                        ),
                        onTap: () {
                          final items = mapList(r['items']);
                          final totals = _aiTotals(items);
                          widget.onSave(<String, dynamic>{
                            'name': _s(r['name']),
                            'qty': 1,
                            'unit': 'serving',
                            'kcal': totals.kcal,
                            'protein': totals.protein,
                            'carbs': totals.carbs,
                            'fat': totals.fat,
                            'fibre': totals.fibre,
                            'micros': _sumMicros(items),
                            'items': [
                              for (final it in items) {...it, 'consumed': true},
                            ],
                            'source': 'recipe',
                            'photoPath': '',
                            'photoBase64': '',
                          }, '$slot ticked — recipe ${_s(r['name'])} logged.');
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

/// Meal photo: camera / gallery, preview, on-device AI estimate from
/// the confirmed dish (editable), photo saved with the log.
class _AiPhotoStep extends StatefulWidget {
  const _AiPhotoStep({
    required this.meal,
    required this.onBack,
    required this.onSave,
  });
  final Map<String, dynamic> meal;
  final VoidCallback onBack;
  final void Function(Map<String, dynamic>, String) onSave;
  @override
  State<_AiPhotoStep> createState() => _AiPhotoStepState();
}

class _AiPhotoStepState extends State<_AiPhotoStep> {
  XFile? _photo;
  String _fileName = '';
  bool _busy = false;
  String _error = '';
  List<Map<String, dynamic>>? _items;
  String _confidence = '';
  String _visionNote = '';
  bool _trueVision = false;
  final _dish = TextEditingController();
  final _fields = <String, TextEditingController>{
    'kcal': TextEditingController(),
    'protein': TextEditingController(),
    'carbs': TextEditingController(),
    'fat': TextEditingController(),
    'fibre': TextEditingController(),
  };

  String get slot => _mealSlot(widget.meal);

  @override
  void initState() {
    super.initState();
    _dish.text = _mealName(widget.meal);
  }

  @override
  void dispose() {
    _dish.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    setState(() {
      _error = '';
      _items = null;
    });
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (picked == null || !mounted) return;
      setState(() {
        _photo = picked;
        _fileName = picked.name;
        _busy = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted) return;
      await _estimate();
      if (mounted) setState(() => _busy = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "AI couldn't analyse that photo. Try a clearer photo of the plate.";
        });
      }
    }
  }

  Future<void> _estimate({bool useDishHint = false}) async {
    // True vision runs server-side when FF_AI_VISION_URL is configured;
    // otherwise the local fallback estimates from the confirmed dish
    // text and is labelled as such (it does not read the image).
    // First estimate sends NO hint: _dish starts as the planned meal
    // name, and sending it biased/labelling the result with the plan
    // (appam plate labelled "Roti + Dal + Sabzi", 2027-01-01). Only a
    // user-edited re-estimate passes the edited text as a hint.
    List<int> bytes = const [];
    try {
      if (_photo != null) bytes = await _photo!.readAsBytes();
    } catch (_) {}
    final service = ai_nutrition.mealVisionService();
    final result = await service.analyze(
      imageBytes: bytes,
      // Local fallback cannot read the image, so it still needs the
      // confirmed dish text; true vision gets no planned-meal hint.
      dishHint:
          (useDishHint || service is ai_nutrition.LocalFallbackVisionService)
          ? _dish.text.trim()
          : '',
      mealSlot: slot,
    );
    if (!mounted) return;
    _items = result.items;
    // Dish name comes from detected items, never the planned meal.
    if (result.isTrueVision && result.dishName.isNotEmpty) {
      _dish.text = result.dishName;
    }
    _confidence = result.confidence;
    _trueVision = result.isTrueVision;
    _visionNote = [result.note, ...result.questions].join('\n');
    final totals = _aiTotals(result.items);
    _fields['kcal']!.text = '${totals.kcal}';
    _fields['protein']!.text = _fmt1(totals.protein);
    _fields['carbs']!.text = _fmt1(totals.carbs);
    _fields['fat']!.text = _fmt1(totals.fat);
    _fields['fibre']!.text = _fmt1(totals.fibre);
  }

  Future<void> _confirm() async {
    final name = _dish.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Add the dish name before saving.');
      return;
    }
    String photoBase64 = '';
    if (_photo != null) {
      try {
        final bytes = await _photo!.readAsBytes();
        // Keep the local DB small: embed only small photos, else path.
        if (bytes.length <= 350000) photoBase64 = base64Encode(bytes);
      } catch (_) {
        photoBase64 = '';
      }
    }
    if (!mounted) return;
    final kcal = asInt(_fields['kcal']!.text);
    widget.onSave(<String, dynamic>{
      'name': name,
      'qty': 1,
      'unit': 'serving',
      'kcal': kcal,
      'protein': asDouble(_fields['protein']!.text),
      'carbs': asDouble(_fields['carbs']!.text),
      'fat': asDouble(_fields['fat']!.text),
      'fibre': asDouble(_fields['fibre']!.text),
      'micros': _items == null ? <String, double>{} : _sumMicros(_items!),
      'source': 'ai_photo',
      'photoPath': _photo?.path ?? '',
      'photoBase64': photoBase64,
      'aiItems': _items ?? [],
      'aiConfidence': _confidence,
    }, '$slot ticked — $kcal kcal logged from your photo.');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _backRow(widget.onBack),
        _gap(FFDesign.spaceMd),
        Text(
          'Capture a photo of your ${slot.toLowerCase()} plate with the camera, or upload one from your gallery. '
          'The photo shows here right away, then AI estimates calories, protein, carbs, fat and fibre — '
          'you can correct the numbers before saving.',
          style: _dim(),
        ),
        _gap(FFDesign.spaceMd),
        if (_photo != null)
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Image.file(
                  File(_photo!.path),
                  height: 240,
                  width: double.infinity,
                  cacheHeight: 720,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    height: 160,
                    child: Center(
                      child: Icon(
                        LucideIcons.image,
                        size: 40,
                        color: FFColors.accent,
                      ),
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  color: FFColors.surface,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        LucideIcons.circleCheck,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          'Photo selected${_fileName.isNotEmpty ? ': $_fileName' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textCaption,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: Column(
              children: [
                const Icon(
                  LucideIcons.camera,
                  size: 34,
                  color: FFColors.accent,
                ),
                _gap(FFDesign.spaceSm),
                const Text(
                  'No photo yet',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                ),
                _gap(FFDesign.spaceXs),
                Text(
                  'Full plate in frame, good light — best AI estimate. Your photo will show here.',
                  textAlign: TextAlign.center,
                  style: _dim(),
                ),
              ],
            ),
          ),
        _gap(FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: _btnStyle(),
                onPressed: _busy ? null : () => _pick(ImageSource.camera),
                icon: const Icon(LucideIcons.camera, size: FFDesign.iconMd),
                label: Text(_photo != null ? 'Retake photo' : 'Take photo'),
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: OutlinedButton.icon(
                style: _ghostStyle(),
                onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                icon: const Icon(LucideIcons.image, size: FFDesign.iconMd),
                label: Text(_photo != null ? 'Change photo' : 'Upload photo'),
              ),
            ),
          ],
        ),
        if (_busy) ...[
          _gap(FFDesign.spaceMd),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.accentSoft,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
            child: const Row(
              children: [
                Icon(LucideIcons.sparkles, size: FFDesign.iconMd, color: FFColors.accent),
                SizedBox(width: FFDesign.spaceSm),
                Text(
                  'Analysing your plate — calculating calories & macros…',
                  style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
        if (_error.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.dangerBg,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.dangerBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _error,
                  style: const TextStyle(
                    fontSize: FFDesign.textBody,
                    color: FFColors.dangerSoft,
                  ),
                ),
                const Text(
                  'Tap Take photo or Upload photo above to try another photo.',
                  style: TextStyle(
                    fontSize: FFDesign.textBody,
                    fontWeight: FontWeight.w700,
                    color: FFColors.text,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_photo != null && !_busy) ...[
          _gap(FFDesign.spaceMd),
          Row(
            children: [
              _sourceBadge('ai_photo'),
              const SizedBox(width: FFDesign.spaceSm),
              Text(
                'AI confidence: $_confidence',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
            ],
          ),
          if (_visionNote.isNotEmpty) ...[
            _gap(FFDesign.spaceSm),
            Text(_visionNote, style: _dim(FFDesign.textCaption)),
          ],
          _gap(FFDesign.spaceMd),
          FFField(
            controller: _dish,
            label: _trueVision
                ? 'Dish (AI detected — edit if needed)'
                : 'Dish on your plate — confirm for accurate calories',
          ),
          _gap(FFDesign.spaceSm),
          _fullBtn(
            OutlinedButton.icon(
              style: _ghostStyle(),
              onPressed: () async {
                await _estimate(useDishHint: true);
                if (mounted) setState(() {});
              },
              icon: const Icon(LucideIcons.sparkles, size: FFDesign.iconSm),
              label: const Text('Re-estimate with AI'),
            ),
          ),
          if (_items != null && _items!.isNotEmpty) ...[
            _gap(FFDesign.spaceMd),
            FFCard(
              padding: const EdgeInsets.all(FFDesign.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'On your plate',
                    style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
                  ),
                  _gap(FFDesign.spaceSm),
                  ..._items!.map(
                    (it) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                style: const TextStyle(fontSize: FFDesign.textBody),
                                children: [
                                  TextSpan(text: _s(it['name'])),
                                  TextSpan(
                                    text:
                                        ' · ${_fmt1(asDouble(it['qty'], 1))} ${_s(it['unit'])}',
                                    style: const TextStyle(
                                      color: FFColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Text(
                            '${asDouble(it['kcal']).round()} kcal',
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          _gap(FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: FFField(
                  controller: _fields['kcal']!,
                  label: 'Calories (kcal)',
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: FFField(
                  controller: _fields['protein']!,
                  label: 'Protein (g)',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
            ],
          ),
          _gap(FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: FFField(
                  controller: _fields['carbs']!,
                  label: 'Carbs (g)',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: FFField(
                  controller: _fields['fat']!,
                  label: 'Fat (g)',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              ),
            ],
          ),
          _gap(FFDesign.spaceMd),
          FFField(
            controller: _fields['fibre']!,
            label: 'Fibre (g)',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          _gap(FFDesign.spaceMd),
          Text(
            'Standard portion for the dish named above. AI values are estimates from the photo, not exact measurements.',
            style: _dim(FFDesign.textCaption),
          ),
          _gap(FFDesign.spaceMd),
          _fullBtn(
            FilledButton(
              style: _btnStyle(),
              onPressed: _confirm,
              child: Text(
                'Confirm · ${asInt(_fields['kcal']!.text)} kcal',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------- progress tab ----------------

Widget _progressStat(String value, String suffix, String label) => Expanded(
  child: Column(
    children: [
      Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: value,
              style: const TextStyle(
                fontSize: FFDesign.textSection,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
            if (suffix.isNotEmpty)
              TextSpan(
                text: suffix,
                style: const TextStyle(
                  fontSize: FFDesign.textBody,
                  fontWeight: FontWeight.w700,
                  color: FFColors.muted,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: FFDesign.spaceSm),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 26),
        child: Text(
          label.toUpperCase(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            height: 1.25,
            letterSpacing: 0.88,
            color: FFColors.muted,
          ),
        ),
      ),
    ],
  ),
);

class ProgressTab extends StatefulWidget {
  const ProgressTab({
    super.key,
    required this.store,
    required this.onChat,
    this.onAccount,
    this.goCoach,
    this.healthKey,
  });
  final FFStore store;
  final VoidCallback onChat;
  final VoidCallback? onAccount;
  final VoidCallback? goCoach;

  /// Lets the shell's floating Add Document button open the health
  /// add-report sheet.
  final GlobalKey<Phase2HealthSectionState>? healthKey;
  @override
  State<ProgressTab> createState() => _ProgressTabState();
}

class _ProgressTabState extends State<ProgressTab> {
  String _range = 'month'; // week | month | all
  bool _showAllMeasurements = false;
  bool _showAllWorkouts = false;

  FFStore get store => widget.store;

  String _signedKg(double v) =>
      '${v > 0
          ? '+'
          : v < 0
          ? '−'
          : ''}${v.abs().toStringAsFixed(1)} kg';

  Future<void> _addProgressPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1080,
        maxHeight: 1080,
        imageQuality: 80,
      );
      if (picked == null || !context.mounted) return;
      final cropped = await showFFPhotoCrop(
        context,
        path: picked.path,
        aspect: 1,
        title: 'Crop progress photo',
      );
      if (cropped == null) return;
      var b64 = '';
      try {
        final bytes = await File(cropped).readAsBytes();
        if (bytes.length <= 350000) b64 = base64Encode(bytes);
      } catch (_) {
        b64 = '';
      }
      store.addTo('progressPhotos', <String, dynamic>{
        'phone': store.phone,
        'date': todayKey(),
        'path': picked.path,
        'base64': b64,
        'private': true,
      });
      store.save();
      if (mounted) toast(context, 'Progress photo saved privately.');
    } catch (_) {
      if (mounted) toast(context, "Couldn't upload that photo.");
    }
  }

  void _photoSourceSheet() {
    showFFSheet(
      context,
      title: 'Add progress photo',
      child: Column(
        children: [
          _fullBtn(
            FilledButton.icon(
              style: _btnStyle(),
              onPressed: () {
                Navigator.pop(context);
                _addProgressPhoto(ImageSource.camera);
              },
              icon: const Icon(LucideIcons.camera, size: FFDesign.iconMd),
              label: const Text('Take photo'),
            ),
          ),
          _gap(FFDesign.spaceMd),
          _fullBtn(
            OutlinedButton.icon(
              style: _ghostStyle(),
              onPressed: () {
                Navigator.pop(context);
                _addProgressPhoto(ImageSource.gallery);
              },
              icon: const Icon(LucideIcons.image, size: FFDesign.iconMd),
              label: const Text('Upload from gallery'),
            ),
          ),
        ],
      ),
    );
  }

  void _openHealthSharing() {
    final enrollment = _activeEnrollment(store);
    final coach = enrollment == null
        ? ''
        : _s(enrollment['trainerName']).isNotEmpty
        ? _s(enrollment['trainerName'])
        : Catalogue.trainerName;
    final reports = store
        .list('medicalReports')
        .where((r) => r['phone'] == store.phone)
        .length;
    var confirmingRevoke = false;
    var justRevoked = false;
    showFFSheet(
      context,
      title: 'Share Health Data',
      child: StatefulBuilder(
        builder: (c, setLocal) {
          final shared = store.me?['healthSharing'] == true;
          void setShared(bool v) {
            final me = store.me;
            if (me != null) me['healthSharing'] = v;
            store.save();
            setState(() {});
            setLocal(() {
              confirmingRevoke = false;
              justRevoked = !v;
            });
            toast(
              context,
              v ? 'Health data shared with $coach' : 'Health sharing cancelled',
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: const BoxDecoration(
                    color: FFColors.accentSoft2,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.heartPulse,
                    size: 32,
                    color: FFColors.accent,
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceLg),
              if (enrollment != null) ...[
                Text(
                  'Share with $coach',
                  style: const TextStyle(
                    fontSize: FFDesign.textSection,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'Your health data is private by default. Turn this on only if you want your trainer to view it — nobody else can see it.',
                  style: _dim(),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                FFCard(
                  padding: const EdgeInsets.all(FFDesign.cardPadding),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Share full health data',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Summary, Body, vital categories, reports and timeline — view only, inside the app',
                              style: TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textCaption,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (shared)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: FFColors.accentSoft,
                            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                          ),
                          child: const Text(
                            'Shared',
                            style: TextStyle(
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w800,
                              color: FFColors.accent2,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (shared && !confirmingRevoke) ...[
                  Text(
                    'Sharing is on — $coach can view your health data in the app.',
                    style: _dim(FFDesign.textCaption),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  _fullBtn(
                    OutlinedButton(
                      style: _dangerStyle(),
                      onPressed: () => setLocal(() => confirmingRevoke = true),
                      child: const Text('Cancel sharing'),
                    ),
                  ),
                ] else if (shared && confirmingRevoke) ...[
                  const Text(
                    'Cancel sharing? Your trainer will no longer see your health data.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: _ghostStyle(),
                          onPressed: () =>
                              setLocal(() => confirmingRevoke = false),
                          child: const Text('Keep sharing'),
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: FilledButton(
                          style: _dangerStyle(),
                          onPressed: () => setShared(false),
                          child: const Text('Yes, cancel sharing'),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  if (justRevoked)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Sharing cancelled — your health data is private again.',
                        style: _dim(FFDesign.textCaption),
                      ),
                    ),
                  _fullBtn(
                    FilledButton(
                      style: _btnStyle(),
                      onPressed: () => setShared(true),
                      child: Text('Share data with $coach'),
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      const Icon(
                        LucideIcons.lock,
                        size: FFDesign.iconSm,
                        color: FFColors.muted,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          'Sharing is off — your trainer cannot see your reports or health summary.',
                          style: _dim(FFDesign.textCaption),
                        ),
                      ),
                    ],
                  ),
                ],
              ] else ...[
                const Text(
                  "You're not enrolled with a coach",
                  style: TextStyle(fontSize: FFDesign.textSection, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'Get a coach to receive personalized guidance based on your health reports.',
                  style: _dim(),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _fullBtn(
                  FilledButton(
                    style: _btnStyle(),
                    onPressed: () {
                      Navigator.pop(c);
                      widget.goCoach?.call();
                    },
                    child: const Text('Find a coach'),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceLg),
                const Text(
                  'What you are missing',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                for (final (icon, title, sub) in [
                  (
                    LucideIcons.sparkles,
                    'Personalized Advice',
                    'Guidance based on your reports and goals',
                  ),
                  (
                    LucideIcons.refreshCw,
                    'Real-Time Adjustments',
                    'Your plan adjusted as your health changes',
                  ),
                ])
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: FFColors.accentSoft2,
                        child: Icon(icon, size: FFDesign.iconMd, color: FFColors.accent),
                      ),
                      title: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(sub, style: _dim(FFDesign.textCaption)),
                    ),
                  ),
              ],
              const SizedBox(height: FFDesign.spaceLg),
              const Divider(height: 1),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  const Icon(LucideIcons.lock, size: FFDesign.iconSm, color: FFColors.muted),
                  const SizedBox(width: FFDesign.spaceSm),
                  Expanded(
                    child: Text(
                      'Your statistics stay inside FitFreaker. They can be shared only with your assigned trainer in the app — there is no option to share them outside the app.',
                      style: _dim(FFDesign.textCaption),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                '${shared && enrollment != null ? 'Shared with $coach only' : 'Private · only you'} · $reports reports saved',
                style: const TextStyle(
                  fontSize: FFDesign.textCaption,
                  fontWeight: FontWeight.w800,
                  color: FFColors.muted,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = store.phone ?? '';
    final today = todayKey();
    final weights =
        store.list('weights').where((w) => w['phone'] == phone).toList()
          ..sort((a, b) => _s(a['date']).compareTo(_s(b['date'])));
    final sessions = _mySessions(store);
    final tracker = _trackerEntries(store);
    final allWorkouts = [...sessions, ...tracker]
      ..sort((a, b) => _s(b['date']).compareTo(_s(a['date'])));
    final cutoff = _range == 'week'
        ? _addDays(today, -7)
        : _range == 'month'
        ? _addDays(today, -30)
        : '0000-01-01';
    final shown = weights
        .where((w) => _s(w['date']).compareTo(cutoff) >= 0)
        .toList();
    final latest = weights.isEmpty ? null : weights.last;
    final first = weights.isEmpty ? null : weights.first;
    final change = latest != null && first != null && weights.length > 1
        ? asDouble(latest['kg']) - asDouble(first['kg'])
        : null;
    final rangeChange = shown.length > 1
        ? asDouble(shown.last['kg']) - asDouble(shown.first['kg'])
        : null;
    final rangeLabel = _range == 'week'
        ? 'last 7 days'
        : _range == 'month'
        ? 'last 30 days'
        : 'all time';
    final targetKg = asDouble(store.me?['targetWeightKg']);
    double? targetPct;
    double? toTarget;
    if (targetKg > 0 &&
        first != null &&
        latest != null &&
        asDouble(first['kg']) != targetKg) {
      targetPct =
          ((asDouble(first['kg']) - asDouble(latest['kg'])) /
                  (asDouble(first['kg']) - targetKg) *
                  100)
              .clamp(0, 100)
              .toDouble();
      toTarget = (asDouble(latest['kg']) - targetKg).abs();
    }
    final weekCutoff = _addDays(today, -6);
    final weekWorkouts = allWorkouts
        .where(
          (s) =>
              _s(s['date']).compareTo(weekCutoff) >= 0 &&
              _s(s['date']).compareTo(today) <= 0,
        )
        .length;
    final weekGoal = math.max(
      1,
      asInt(store.me?['workoutTarget'] ?? store.me?['workoutsPerWeek'], 5),
    );
    const measureFields = <(String, String, String)>[
      ('bodyFat', 'Body fat', '%'),
      ('waist', 'Waist', 'cm'),
      ('chest', 'Chest', 'cm'),
      ('arms', 'Arm', 'cm'),
      ('hip', 'Hip', 'cm'),
    ];
    final latestMeasures = <(String, String, String, String)>[];
    for (final f in measureFields) {
      for (final w in weights.reversed) {
        if (w[f.$1] != null && _s(w[f.$1]).isNotEmpty) {
          latestMeasures.add((
            f.$2,
            _fmt1(asDouble(w[f.$1])),
            f.$3,
            _s(w['date']),
          ));
          break;
        }
      }
    }
    final measurementRows = weights.reversed.toList();
    final visibleMeasurements = _showAllMeasurements
        ? measurementRows
        : measurementRows.take(5).toList();
    final visibleWorkouts = _showAllWorkouts
        ? allWorkouts
        : allWorkouts.take(5).toList();
    final photos = store
        .list('progressPhotos')
        .where((p) => p['phone'] == phone)
        .toList()
        .reversed
        .toList();

    return FFPage(
      children: [
        // Prototype ProgressTab header: centred My Health 22/800,
        // share button (Users 18 + lime Share2 11 badge) at right.
        SizedBox(
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 48),
                child: Text(
                  'My Health',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: FFDesign.textTitle,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: -0.33,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                child: GestureDetector(
                  onTap: _openHealthSharing,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: FFColors.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: FFColors.border),
                        ),
                        child: const Icon(
                          LucideIcons.users,
                          size: FFDesign.iconMd,
                          semanticLabel: 'Share health data with my trainer',
                        ),
                      ),
                      Positioned(
                        right: -4,
                        bottom: -4,
                        child: Container(
                          width: 18,
                          height: 18,
                          decoration: const BoxDecoration(
                            color: FFColors.accent,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            LucideIcons.share2,
                            size: FFDesign.iconSm,
                            color: FFColors.onAccent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        _gap(FFDesign.spaceXl),
        Phase2HealthSection(
          key: widget.healthKey,
          store: store,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle('Body'),
              // Summary.
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (latest != null) ...[
                      Row(
                        children: [
                          const Expanded(child: Eyebrow('Current weight')),
                          FilledButton.icon(
                            // !px-3.5 !py-2 !text-[13px] = 36 high
                            style: _btnStyle(minHeight: 36, fontSize: FFDesign.textBody)
                                .copyWith(
                                  padding: const WidgetStatePropertyAll(
                                    EdgeInsets.symmetric(horizontal: 16),
                                  ),
                                ),
                            onPressed: () => _showWeightSheet(context, store),
                            icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
                            label: const Text(
                              'Log weight',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ],
                      ),
                      _gap(FFDesign.spaceSm),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: FFDesign.spaceLg,
                        runSpacing: FFDesign.spaceSm,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: _fmt1(asDouble(latest['kg'])),
                                      style: const TextStyle(
                                        fontSize: 40,
                                        fontWeight: FontWeight.w800,
                                        height: 1,
                                        letterSpacing: -0.8,
                                      ),
                                    ),
                                    const TextSpan(
                                      text: ' kg',
                                      style: TextStyle(
                                        fontSize: FFDesign.textSection,
                                        fontWeight: FontWeight.w800,
                                        color: FFColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _gap(FFDesign.spaceSm),
                              Text(
                                'Logged ${_fmtDateY(_s(latest['date']))}',
                                style: _dim(FFDesign.textCaption),
                              ),
                            ],
                          ),
                          if (change != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: FFColors.accentSoft,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (change != 0) ...[
                                    Icon(
                                      change < 0
                                          ? LucideIcons.trendingDown
                                          : LucideIcons.trendingUp,
                                      size: FFDesign.iconSm,
                                      color: FFColors.accent2,
                                    ),
                                    const SizedBox(width: FFDesign.spaceXs),
                                  ],
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: change == 0
                                              ? '= ${_signedKg(change)}'
                                              : _signedKg(change),
                                          style: const TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w800,
                                            color: FFColors.accent2,
                                          ),
                                        ),
                                        TextSpan(
                                          text:
                                              ' since ${_fmtDateY(_s(first!['date']))}',
                                          style: const TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w600,
                                            color: FFColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (targetPct != null && toTarget != null) ...[
                        _gap(FFDesign.spaceLg),
                        FFBar(targetPct),
                        _gap(FFDesign.spaceSm),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Start ${_fmt1(asDouble(first!['kg']))} kg',
                                style: _dim(FFDesign.textCaption),
                              ),
                            ),
                            Text(
                              toTarget < 0.05
                                  ? 'Target reached'
                                  : '${toTarget.toStringAsFixed(1)} kg to go',
                              style: const TextStyle(
                                fontSize: FFDesign.textCaption,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                'Target ${_fmt1(targetKg)} kg',
                                textAlign: TextAlign.right,
                                style: _dim(FFDesign.textCaption),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ] else ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            Text(
                              'Start tracking your progress',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: FFDesign.textBody,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: FFDesign.spaceSm),
                            Text(
                              'Log your weight once, then again every few days — your trend, change and target progress will appear here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textBody,
                                height: 1.55,
                              ),
                            ),
                            SizedBox(height: FFDesign.spaceXl),
                          ],
                        ),
                      ),
                      Center(
                        child: FilledButton.icon(
                          style: _btnStyle(),
                          onPressed: () => _showWeightSheet(context, store),
                          icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
                          label: const Text('Log your first weight'),
                        ),
                      ),
                    ],
                    _gap(FFDesign.spaceLg),
                    const Divider(height: 1),
                    _gap(FFDesign.spaceLg),
                    Row(
                      children: [
                        _progressStat(
                          '$weekWorkouts',
                          ' / $weekGoal',
                          'Workouts · 7 days',
                        ),
                        _progressStat(
                          '${allWorkouts.length}',
                          '',
                          'Total workouts',
                        ),
                        _progressStat('${weights.length}', '', 'Weight logs'),
                      ],
                    ),
                  ],
                ),
              ),
              _gap(FFDesign.spaceLg),

              // Weight trend.
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHead2(
                      'Weight trend',
                      rangeChange != null
                          ? '${_signedKg(rangeChange)} in the $rangeLabel'
                          : 'Your logged weight, $rangeLabel',
                    ),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: FFColors.well,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        border: Border.all(color: FFColors.border),
                      ),
                      child: Row(
                        children: [
                          for (final o in const [
                            ('week', '7 days'),
                            ('month', '30 days'),
                            ('all', 'All time'),
                          ])
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() => _range = o.$1),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _range == o.$1
                                        ? FFColors.accent
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                  ),
                                  child: Text(
                                    o.$2,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: FFDesign.textBody,
                                      fontWeight: FontWeight.w800,
                                      color: _range == o.$1
                                          ? FFColors.onAccent
                                          : FFColors.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    _gap(FFDesign.spaceMd),
                    if (shown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          children: [
                            const Text(
                              'No weight entries in this period.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textBody,
                              ),
                            ),
                            _gap(FFDesign.spaceMd),
                            _fullBtn(
                              OutlinedButton.icon(
                                style: _ghostStyle(),
                                onPressed: () =>
                                    _showWeightSheet(context, store),
                                icon: const Icon(LucideIcons.plus, size: FFDesign.iconSm),
                                label: const Text('Log weight'),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      _WeightChart(entries: shown),
                  ],
                ),
              ),
              _gap(FFDesign.spaceLg),

              // Measurements.
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHead2(
                      'Measurements',
                      'Latest body measurements and your log history',
                    ),
                    if (weights.isEmpty)
                      Text(
                        'Nothing logged yet. When you log weight, you can also add waist, chest, arm, hip and body-fat.',
                        style: _dim(),
                      )
                    else ...[
                      if (latestMeasures.isNotEmpty) ...[
                        Wrap(
                          spacing: FFDesign.spaceSm,
                          runSpacing: FFDesign.spaceSm,
                          children: latestMeasures
                              .map(
                                (m) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: FFColors.well,
                                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        m.$1.toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: FFDesign.textCaption,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.88,
                                          color: FFColors.muted,
                                        ),
                                      ),
                                      Text(
                                        '${m.$2} ${m.$3}',
                                        style: const TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(_fmtDateY(m.$4), style: _dim(FFDesign.textCaption)),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                        _gap(FFDesign.spaceMd),
                      ],
                      ...visibleMeasurements.map((w) {
                        final details = measureFields
                            .where(
                              (f) => w[f.$1] != null && _s(w[f.$1]).isNotEmpty,
                            )
                            .map(
                              (f) =>
                                  '${f.$2.toLowerCase()} ${_fmt1(asDouble(w[f.$1]))} ${f.$3}',
                            )
                            .toList();
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: FFColors.border),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _fmtDateY(_s(w['date'])),
                                      style: const TextStyle(
                                        fontSize: FFDesign.textBody,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      details.isEmpty
                                          ? 'Weight only'
                                          : details.join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _dim(FFDesign.textCaption),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceMd),
                              Text(
                                '${_fmt1(asDouble(w['kg']))} kg',
                                style: const TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Delete measurement ${_s(w['date'])}',
                                onPressed: () {
                                  final list = store.db['weights'];
                                  if (list is List) list.remove(w);
                                  store.save();
                                },
                                icon: const Icon(
                                  LucideIcons.trash2,
                                  size: FFDesign.iconSm,
                                  color: FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      if (measurementRows.length > 5)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: OutlinedButton(
                            style: _ghostStyle().copyWith(
                              foregroundColor: const WidgetStatePropertyAll(
                                FFColors.accent,
                              ),
                            ),
                            onPressed: () => setState(
                              () =>
                                  _showAllMeasurements = !_showAllMeasurements,
                            ),
                            child: Text(
                              _showAllMeasurements
                                  ? 'Show less'
                                  : 'Show all ${measurementRows.length} entries',
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              _gap(FFDesign.spaceLg),

              // Progress photos.
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _sectionHead2(
                            'Progress photos',
                            'Private — only you can see these',
                          ),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: FFColors.accentSoft,
                            foregroundColor: FFColors.accent2,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            textStyle: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onPressed: _photoSourceSheet,
                          icon: const Icon(LucideIcons.imagePlus, size: FFDesign.iconSm),
                          label: const Text(
                            'Add photo',
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ],
                    ),
                    if (photos.isEmpty)
                      GestureDetector(
                        onTap: _photoSourceSheet,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            color: FFColors.well,
                            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                            border: Border.all(color: FFColors.border),
                          ),
                          child: Column(
                            children: [
                              const Icon(
                                LucideIcons.camera,
                                size: FFDesign.iconLg,
                                color: FFColors.accent,
                              ),
                              _gap(FFDesign.spaceSm),
                              const Text(
                                'Add your first progress photo',
                                style: TextStyle(
                                  fontSize: FFDesign.textBody,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Same pose, same light — compare week to week.',
                                style: _dim(FFDesign.textCaption),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                              childAspectRatio: 3 / 4,
                            ),
                        itemCount: photos.length,
                        itemBuilder: (context, i) {
                          final p = photos[i];
                          Widget img;
                          final b64 = _s(p['base64']);
                          final path = _s(p['path']);
                          if (b64.isNotEmpty) {
                            try {
                              img = Image.memory(
                                base64Decode(b64),
                                cacheWidth: 360,
                                fit: BoxFit.cover,
                              );
                            } catch (_) {
                              img = const Icon(
                                LucideIcons.image,
                                color: FFColors.muted,
                              );
                            }
                          } else if (path.isNotEmpty &&
                              File(path).existsSync()) {
                            img = Image.file(
                              File(path),
                              cacheWidth: 360,
                              fit: BoxFit.cover,
                            );
                          } else {
                            img = const Icon(
                              LucideIcons.image,
                              color: FFColors.muted,
                            );
                          }
                          return Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              border: Border.all(color: FFColors.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                img,
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    color: Colors.black.withValues(alpha: 0.7),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _fmtDateY(_s(p['date'])),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: FFDesign.textCaption,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip:
                                              'Delete progress photo ${_s(p['date'])}',
                                          constraints: const BoxConstraints(
                                            minWidth: 36,
                                            minHeight: 36,
                                          ),
                                          padding: EdgeInsets.zero,
                                          onPressed: () {
                                            final list =
                                                store.db['progressPhotos'];
                                            if (list is List) list.remove(p);
                                            store.save();
                                          },
                                          icon: const Icon(
                                            LucideIcons.trash2,
                                            size: FFDesign.iconSm,
                                            color: FFColors.text,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              _gap(FFDesign.spaceLg),

              // Workouts.
              FFCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHead2(
                      'Workouts',
                      allWorkouts.isNotEmpty
                          ? '$weekWorkouts in the last 7 days · goal $weekGoal a week'
                          : 'Your recorded workouts will appear here',
                    ),
                    Row(
                      children: List.generate(7, (i) {
                        final iso = _addDays(today, i - 6);
                        final d = parseKey(iso);
                        final done = allWorkouts.any(
                          (s) => _s(s['date']) == iso,
                        );
                        final isToday = iso == today;
                        return Expanded(
                          child: Column(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: done
                                      ? FFColors.accent
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                  border: done
                                      ? null
                                      : Border.all(
                                          color: isToday
                                              ? FFColors.accent
                                              : FFColors.border,
                                          width: isToday ? 2 : 1,
                                        ),
                                ),
                                child: done
                                    ? const Icon(
                                        LucideIcons.check,
                                        size: FFDesign.iconSm,
                                        color: FFColors.onAccent,
                                      )
                                    : Text(
                                        daysShort[d.weekday - 1][0],
                                        style: TextStyle(
                                          fontSize: FFDesign.textBody,
                                          fontWeight: FontWeight.w800,
                                          color: isToday
                                              ? FFColors.accent
                                              : FFColors.muted,
                                        ),
                                      ),
                              ),
                              const SizedBox(height: FFDesign.spaceSm),
                              Text(
                                isToday ? 'Today' : daysShort[d.weekday - 1][0],
                                style: TextStyle(
                                  fontSize: FFDesign.textCaption,
                                  fontWeight: FontWeight.w700,
                                  color: isToday
                                      ? FFColors.accent2
                                      : FFColors.muted,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                    _gap(FFDesign.spaceXs),
                    if (allWorkouts.isEmpty)
                      Text(
                        "No workouts recorded yet. Finish today's workout and it will show up here.",
                        style: _dim(),
                      )
                    else ...[
                      ...visibleWorkouts.map((s) {
                        final isTracker =
                            s['tracker'] == true ||
                            _s(s['source']) == 'tracker' ||
                            tracker.contains(s);
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: FFColors.border),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: FFColors.accentSoft,
                                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                                ),
                                child: const Icon(
                                  LucideIcons.dumbbell,
                                  size: FFDesign.iconMd,
                                  color: FFColors.accent2,
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceMd),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            _s(s['title']).isEmpty
                                                ? _s(s['name'])
                                                : _s(s['title']),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: FFDesign.textBody,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (isTracker) ...[
                                          const SizedBox(width: FFDesign.spaceSm),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(FFDesign.radiusPill),
                                              border: Border.all(
                                                color: FFColors.border,
                                              ),
                                            ),
                                            child: const Text(
                                              'TRACKER',
                                              style: TextStyle(
                                                fontSize: FFDesign.textCaption,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.4,
                                                color: FFColors.muted,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    Text(
                                      '${_fmtDateY(_s(s['date']))}'
                                      '${_recordedSummary(s).isNotEmpty ? ' · ${_recordedSummary(s)}' : ''}'
                                      '${_editedLabel(s).isNotEmpty ? ' · ${_editedLabel(s)}' : ''}',
                                      style: _dim(FFDesign.textCaption),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isTracker && _s(s['date']) == today)
                                OutlinedButton.icon(
                                  style: _ghostStyle(minHeight: 36).copyWith(
                                    padding: const WidgetStatePropertyAll(
                                      EdgeInsets.symmetric(horizontal: 16),
                                    ),
                                  ),
                                  onPressed: () {
                                    final day = _onePlanPerDay(store);
                                    _openRecordWorkout(
                                      context,
                                      store,
                                      day.todayPlan ??
                                          <String, dynamic>{
                                            'title': _s(s['title']),
                                            'exercises': s['exercises'] ?? [],
                                          },
                                      s,
                                    );
                                  },
                                  icon: const Icon(
                                    LucideIcons.pencil,
                                    size: FFDesign.iconSm,
                                  ),
                                  label: const Text('Modify'),
                                ),
                            ],
                          ),
                        );
                      }),
                      if (allWorkouts.length > 5)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: _fullBtn(
                            OutlinedButton(
                              style: _ghostStyle().copyWith(
                                foregroundColor: const WidgetStatePropertyAll(
                                  FFColors.accent,
                                ),
                              ),
                              onPressed: () => setState(
                                () => _showAllWorkouts = !_showAllWorkouts,
                              ),
                              child: Text(
                                _showAllWorkouts
                                    ? 'Show less'
                                    : 'Show all ${allWorkouts.length} workouts',
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WeightChart extends StatelessWidget {
  const _WeightChart({required this.entries});
  final List<Map<String, dynamic>> entries;

  @override
  Widget build(BuildContext context) {
    final kgs = entries.map((w) => asDouble(w['kg'])).toList();
    final maxKg = kgs.reduce(math.max);
    final minKg = kgs.reduce(math.min);
    String shortDate(String iso) {
      final d = parseKey(iso);
      return '${d.day} ${monthsShort[d.month - 1]}';
    }

    return Column(
      children: [
        SizedBox(
          height: 150,
          width: double.infinity,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _WeightChartPainter(kgs)),
              ),
              Positioned(
                left: 14,
                bottom: 6,
                child: Text(
                  shortDate(_s(entries.first['date'])),
                  style: _dim(FFDesign.textCaption),
                ),
              ),
              Positioned(
                right: 14,
                bottom: 6,
                child: Text(
                  shortDate(_s(entries.last['date'])),
                  style: _dim(FFDesign.textCaption),
                ),
              ),
            ],
          ),
        ),
        _gap(FFDesign.spaceXs),
        Text(
          entries.length == 1
              ? 'One entry so far — log again in a few days to see your trend.'
              : 'Lowest ${_fmt1(minKg)} kg · Highest ${_fmt1(maxKg)} kg · ${entries.length} entries',
          textAlign: TextAlign.center,
          style: _dim(FFDesign.textCaption),
        ),
      ],
    );
  }
}

class _WeightChartPainter extends CustomPainter {
  _WeightChartPainter(this.kgs);
  final List<double> kgs;

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 14.0;
    const padTop = 18.0;
    const padBottom = 26.0;
    final maxKg = kgs.reduce(math.max);
    final minKg = kgs.reduce(math.min);
    final span = (maxKg - minKg) == 0 ? 1.0 : maxKg - minKg;
    Offset point(int i) {
      final x = kgs.length == 1
          ? size.width / 2
          : padX + i / (kgs.length - 1) * (size.width - padX * 2);
      final y =
          padTop +
          (1 - (kgs[i] - minKg) / span) * (size.height - padTop - padBottom);
      return Offset(x, y);
    }

    final pts = List.generate(kgs.length, point);
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final area = Path.from(line)
      ..lineTo(pts.last.dx, size.height - padBottom)
      ..lineTo(pts.first.dx, size.height - padBottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()..color = FFColors.accent.withValues(alpha: 0.12),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = FFColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (pts.length <= 24) {
      for (var i = 0; i < pts.length; i++) {
        final last = i == pts.length - 1;
        canvas.drawCircle(
          pts[i],
          last ? 4.5 : 3,
          Paint()..color = last ? FFColors.accent2 : FFColors.bg,
        );
        canvas.drawCircle(
          pts[i],
          last ? 4.5 : 3,
          Paint()
            ..color = FFColors.accent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
    final tp = TextPainter(
      text: TextSpan(
        text: '${_fmt1(kgs.last)} kg',
        style: const TextStyle(
          fontSize: FFDesign.textCaption,
          fontWeight: FontWeight.w800,
          color: FFColors.text,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(
        (pts.last.dx - tp.width / 2).clamp(0, size.width - tp.width).toDouble(),
        math.max(0, pts.last.dy - 22),
      ),
    );
  }

  @override
  bool shouldRepaint(_WeightChartPainter old) => old.kgs != kgs;
}

void _showWeightSheet(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: 'Log weight & measurements',
    child: _WeightForm(store: store),
  );
}

class _WeightForm extends StatefulWidget {
  const _WeightForm({required this.store});
  final FFStore store;
  @override
  State<_WeightForm> createState() => _WeightFormState();
}

class _WeightFormState extends State<_WeightForm> {
  final _fields = <String, TextEditingController>{
    'date': TextEditingController(text: todayKey()),
    'kg': TextEditingController(),
    'bodyFat': TextEditingController(),
    'waist': TextEditingController(),
    'chest': TextEditingController(),
    'arms': TextEditingController(),
    'hip': TextEditingController(),
  };
  String _error = '';

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final kg = double.tryParse(_fields['kg']!.text.trim());
    if (kg == null || kg <= 0 || kg > 500) {
      setState(() => _error = 'Enter your weight in kg — for example 72.5.');
      return;
    }
    final date = _fields['date']!.text.trim();
    if (date.isEmpty) {
      setState(() => _error = 'Pick the date you measured.');
      return;
    }
    double? n(String k) {
      final v = _fields[k]!.text.trim();
      return v.isEmpty ? null : double.tryParse(v);
    }

    widget.store.addTo('weights', <String, dynamic>{
      'phone': widget.store.phone,
      'date': date,
      'kg': kg,
      'bodyFat': n('bodyFat'),
      'waist': n('waist'),
      'chest': n('chest'),
      'arms': n('arms'),
      'hip': n('hip'),
    });
    final me = widget.store.me;
    if (me != null && date == todayKey()) me['weightKg'] = kg;
    widget.store.save();
    Navigator.pop(context);
    toast(context, 'Progress saved.');
  }

  @override
  Widget build(BuildContext context) {
    const num = TextInputType.numberWithOptions(decimal: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Only weight is required. Add measurements when you take them — leave the rest blank.',
          style: _dim(),
        ),
        _gap(FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: _DateField(controller: _fields['date']!, label: 'Date'),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: FFField(
                controller: _fields['kg']!,
                label: 'Weight (kg)',
                hint: 'e.g. 72.5',
                keyboardType: num,
              ),
            ),
          ],
        ),
        _gap(FFDesign.spaceLg),
        const Text(
          'MEASUREMENTS (OPTIONAL)',
          style: TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.88,
            color: FFColors.muted,
          ),
        ),
        _gap(FFDesign.spaceSm),
        Row(
          children: [
            Expanded(
              child: FFField(
                controller: _fields['bodyFat']!,
                label: 'Body fat %',
                hint: 'e.g. 18',
                keyboardType: num,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: FFField(
                controller: _fields['waist']!,
                label: 'Waist (cm)',
                hint: 'e.g. 82',
                keyboardType: num,
              ),
            ),
          ],
        ),
        _gap(FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: FFField(
                controller: _fields['chest']!,
                label: 'Chest (cm)',
                hint: 'e.g. 98',
                keyboardType: num,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: FFField(
                controller: _fields['arms']!,
                label: 'Arm (cm)',
                hint: 'e.g. 34',
                keyboardType: num,
              ),
            ),
          ],
        ),
        _gap(FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: FFField(
                controller: _fields['hip']!,
                label: 'Hip (cm)',
                hint: 'e.g. 94',
                keyboardType: num,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            const Expanded(child: SizedBox.shrink()),
          ],
        ),
        if (_error.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: FFColors.dangerBg,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
            child: Text(
              _error,
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w600,
                color: FFColors.dangerSoft,
              ),
            ),
          ),
        ],
        _gap(FFDesign.spaceLg),
        _fullBtn(
          FilledButton(
            style: _btnStyle(),
            onPressed: _save,
            child: const Text('Save progress'),
          ),
        ),
      ],
    );
  }
}

// ---------------- account ----------------

class AccountPage extends StatelessWidget {
  const AccountPage({super.key, required this.store, required this.onChat});
  final FFStore store;
  final VoidCallback onChat;

  Future<void> _pickPhoto(BuildContext context, String kind) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: kind == 'cover' ? 1280 : 720,
        maxHeight: kind == 'cover' ? 720 : 720,
        imageQuality: 82,
      );
      if (picked == null) return;
      final cropped = await showFFPhotoCrop(
        context,
        path: picked.path,
        aspect: kind == 'cover' ? 3 : 1,
        title: kind == 'cover' ? 'Crop cover photo' : 'Crop profile photo',
      );
      if (cropped == null) return;
      var b64 = '';
      try {
        final bytes = await File(cropped).readAsBytes();
        if (bytes.length <= 350000) b64 = base64Encode(bytes);
      } catch (_) {
        b64 = '';
      }
      final me = store.me;
      if (me == null) return;
      if (kind == 'cover') {
        me['coverPath'] = cropped;
        me['coverBase64'] = b64;
      } else {
        me['photoPath'] = cropped;
        me['photoBase64'] = b64;
      }
      store.save();
      if (context.mounted) {
        toast(
          context,
          kind == 'cover'
              ? 'Cover photo updated — your trainer sees it on your client profile.'
              : 'Profile picture updated — your trainer sees it in Clients and chat.',
        );
      }
    } catch (_) {
      if (context.mounted) toast(context, "Couldn't upload that photo.");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FFColors.bg,
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: store,
            builder: (context, _) {
              final me = store.me;
              final enrollment = _activeEnrollment(store);
              final enrollments = store.enrollmentsForClient(store.phone ?? '');
              return FFPage(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                children: [
                  SizedBox(
                    height: FFDesign.headerActionSize,
                    child: Row(
                      children: [
                        _headerBtn(
                          LucideIcons.arrowLeft,
                          'Back',
                          () => Navigator.pop(context),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        const Expanded(
                          child: Text(
                            'Profile',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: FFDesign.textSection,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        _topActions(context, store, onChat: onChat),
                      ],
                    ),
                  ),
                  _gap(FFDesign.spaceXl),
                  Container(
                    decoration: BoxDecoration(
                      color: FFColors.surface,
                      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                      border: Border.all(color: FFColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        _coverPhoto(store),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Transform.translate(
                                    offset: const Offset(0, -36),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: FFColors.surface,
                                          width: 4,
                                        ),
                                      ),
                                      child: _ProfileAvatar(
                                        store: store,
                                        size: 72,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: FFDesign.spaceMd),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            store.myName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: FFDesign.textSection,
                                              fontWeight: FontWeight.w800,
                                              height: 1.25,
                                              letterSpacing: -0.27,
                                            ),
                                          ),
                                          Text(
                                            '${_s(me?['goal']).isEmpty ? 'Goal not set' : _s(me?['goal'])}'
                                            '${_s(me?['email']).isNotEmpty ? ' · ${_s(me?['email'])}' : ''}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: _dim(FFDesign.textBody),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                'Your trainer sees these in Clients and chat. '
                                'You can change each photo anytime.',
                                style: _dim(FFDesign.textCaption),
                              ),
                              _gap(FFDesign.spaceMd),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: _ghostStyle(),
                                      onPressed: () =>
                                          _pickPhoto(context, 'profile'),
                                      icon: const Icon(
                                        LucideIcons.camera,
                                        size: FFDesign.iconSm,
                                      ),
                                      label: const Text('Profile picture'),
                                    ),
                                  ),
                                  const SizedBox(width: FFDesign.spaceSm),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: _ghostStyle(),
                                      onPressed: () =>
                                          _pickPhoto(context, 'cover'),
                                      icon: const Icon(
                                        LucideIcons.image,
                                        size: FFDesign.iconSm,
                                      ),
                                      label: const Text('Cover photo'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _gap(FFDesign.spaceXl),
                  // Profile settings — one grouped menu list.
                  FFCard(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      children: [
                        _accountRow(
                          LucideIcons.pencil,
                          'Profile & assessment',
                          () => _showProfileSheet(context, store),
                        ),
                        _accountRow(
                          LucideIcons.mapPin,
                          _gymName(store).isNotEmpty
                              ? 'My gym: ${_gymName(store)}'
                              : 'Select my gym',
                          () => _showGymSheet(context, store),
                          trailing: _gymName(store).isNotEmpty
                              ? 'Change'
                              : null,
                        ),
                        _accountRow(
                          LucideIcons.lifeBuoy,
                          'Contact support',
                          () => _showSupportSheet(context, store),
                        ),
                        _accountRow(
                          LucideIcons.circleHelp,
                          'Help & FAQ',
                          () => _showHelpSheet(context, store),
                        ),
                        _accountRow(
                          LucideIcons.sparkles,
                          'First-time setup guide',
                          () => _showSetupGuide(context, store),
                          last: true,
                        ),
                      ],
                    ),
                  ),
                  _gap(FFDesign.spaceXl),
                  const Text(
                    'Payments & receipts',
                    style: TextStyle(
                      fontSize: FFDesign.textBody,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.25,
                    ),
                  ),
                  _gap(FFDesign.spaceMd),
                  if (enrollments.isEmpty)
                    const EmptyState(
                      icon: LucideIcons.sparkles,
                      title: 'No transactions',
                      body: 'Booking, subscription and consultation payments will appear here with receipts.',
                    )
                  else
                    ...enrollments.reversed
                        .take(10)
                        .map(
                          (e) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: FFCard(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.wallet,
                                    size: FFDesign.iconMd,
                                    color: FFColors.accent,
                                  ),
                                  const SizedBox(width: FFDesign.spaceMd),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          inr(asDouble(e['price'])),
                                          style: const TextStyle(
                                            fontSize: FFDesign.textBody,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          '${_s(e['package'])} · ${_s(e['mode'])} · ${fmtDate(_s(e['date']))}'
                                          ' · test payment (no real money charged)',
                                          style: _dim(FFDesign.textCaption),
                                        ),
                                      ],
                                    ),
                                  ),
                                  StatusPill(
                                    _s(e['status']).isEmpty
                                        ? 'active'
                                        : _s(e['status']),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                  if (enrollment != null) ...[
                    _gap(FFDesign.spaceXs),
                    Text(
                      '1 active subscription — ${_s(enrollment['planTitle'])} till ${fmtDate(_s(enrollment['expiry']))}. Manage in Get a Coach.',
                      style: _dim(FFDesign.textBody),
                    ),
                  ],
                  _gap(FFDesign.spaceXl),
                  FFCard(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      children: [
                        _accountRow(LucideIcons.logOut, 'Log out', () {
                          store.signOut();
                          Navigator.popUntil(context, (r) => r.isFirst);
                        }),
                        _accountRow(
                          LucideIcons.trash2,
                          'Request account deletion',
                          () => _confirmDeletion(context),
                          danger: true,
                          last: true,
                        ),
                      ],
                    ),
                  ),
                  _gap(FFDesign.spaceMd),
                  Text(
                    'Client · +91 ${store.phone ?? ''} · This is the FitFreaker User app only.',
                    textAlign: TextAlign.center,
                    style: _dim(FFDesign.textCaption),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _confirmDeletion(BuildContext context) {
    showFFSheet(
      context,
      title: 'Request account deletion?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Support will process closure of your FitFreaker User account (+91 ${store.phone ?? ''}). Your workout, diet and health data will be removed as part of closure.',
            style: _dim(),
          ),
          _gap(FFDesign.spaceLg),
          _fullBtn(
            FilledButton(
              style: _dangerStyle(),
              onPressed: () {
                store.addTo('supportTickets', <String, dynamic>{
                  'phone': store.phone,
                  'subject': 'Account deletion request',
                  'category': 'Account',
                  'body':
                      'Deletion requested from FitFreaker User app (+91 ${store.phone ?? ''})',
                  'who': store.myName,
                  'status': 'open',
                  'priority': 'normal',
                  'assignee': 'Support',
                  'replies': <dynamic>[],
                  'at': DateTime.now().toIso8601String(),
                  'deletionRequest': true,
                });
                store.save();
                Navigator.pop(context);
                toast(
                  context,
                  'Account deletion requested. Support will process the closure.',
                );
              },
              child: const Text('Request deletion'),
            ),
          ),
          _gap(FFDesign.spaceSm),
          _fullBtn(
            OutlinedButton(
              style: _ghostStyle(),
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep my account'),
            ),
          ),
        ],
      ),
    );
  }

  /// Grouped menu row (prototype menuRow): icon tile, label, chevron,
  /// hairline divider between rows — one grouped list, no stacked
  /// buttons.
  Widget _accountRow(
    IconData icon,
    String label,
    VoidCallback onTap, {
    String? trailing,
    bool danger = false,
    bool last = false,
  }) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: FFColors.border)),
            ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: danger ? FFColors.dangerBg : FFColors.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: FFDesign.iconSm,
              color: danger ? FFColors.danger : FFColors.accent,
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w600,
                color: danger ? FFColors.danger : FFColors.text,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing,
              style: const TextStyle(
                fontSize: FFDesign.textBody,
                fontWeight: FontWeight.w700,
                color: FFColors.accent2,
              ),
            )
          else
            const Icon(
              LucideIcons.chevronRight,
              size: FFDesign.iconMd,
              color: FFColors.muted,
            ),
        ],
      ),
    ),
  );

  Widget _coverPhoto(FFStore store) {
    final me = store.me;
    final b64 = _s(me?['coverBase64']);
    final path = _s(me?['coverPath']);
    if (b64.isNotEmpty) {
      try {
        return Image.memory(
          base64Decode(b64),
          height: 96,
          width: double.infinity,
          cacheHeight: 288,
          fit: BoxFit.cover,
        );
      } catch (_) {
        // fall through to the gym cover
      }
    }
    if (path.isNotEmpty && File(path).existsSync()) {
      return Image.file(
        File(path),
        height: 96,
        width: double.infinity,
        cacheHeight: 288,
        fit: BoxFit.cover,
      );
    }
    return const CoverPhoto(height: 96);
  }
}

void _showSetupGuide(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: 'First-time setup guide',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _guideStep(
          '1',
          'Set your goal & targets',
          'Profile & assessment sets your calorie, protein and water targets.',
        ),
        _guideStep(
          '2',
          'Select your gym',
          'Matches offline trainers who visit your gym.',
        ),
        _guideStep(
          '3',
          'Add profile picture & cover',
          'So your trainer recognises you in Clients & chat.',
        ),
        _guideStep(
          '4',
          'Get a Coach',
          'Chat first, then enroll — workout and diet plans unlock after.',
        ),
        _gap(FFDesign.spaceSm),
        _fullBtn(
          FilledButton(
            style: _btnStyle(),
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ),
      ],
    ),
  );
}

Widget _guideStep(String n, String title, String sub) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: FFColors.accentSoft2,
          shape: BoxShape.circle,
        ),
        child: Text(
          n,
          style: const TextStyle(
            fontSize: FFDesign.textBody,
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
              title,
              style: const TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
            ),
            Text(sub, style: _dim(FFDesign.textBody)),
          ],
        ),
      ),
    ],
  ),
);

// ---------------- gym / profile / support sheets ----------------

void _showGymSheet(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: _gymName(store).isEmpty ? 'Select my gym' : 'My gym',
    child: _GymForm(store: store),
  );
}

class _GymForm extends StatefulWidget {
  const _GymForm({required this.store});
  final FFStore store;
  @override
  State<_GymForm> createState() => _GymFormState();
}

class _GymFormState extends State<_GymForm> {
  late final _name = TextEditingController(text: _gymName(widget.store));
  late final _address = TextEditingController(text: _gymAddress(widget.store));
  late final _area = TextEditingController(
    text: _s(widget.store.me?['gymArea']),
  );
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _area.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your gym matches offline trainers who visit your gym. Change it anytime — '
          'your trainer sees the updated gym for offline sessions.',
          style: _dim(),
        ),
        _gap(FFDesign.spaceMd),
        FFField(controller: _name, label: 'Gym name', hint: 'e.g. FitZone Gym'),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _address,
          label: 'Gym address',
          hint: 'Street, landmark',
          maxLines: 2,
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _area,
          label: 'Area / city',
          hint: 'e.g. HSR Layout, Bengaluru',
        ),
        if (_error.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Text(
            _error,
            style: const TextStyle(color: FFColors.danger, fontSize: FFDesign.textBody),
          ),
        ],
        _gap(FFDesign.spaceLg),
        _fullBtn(
          FilledButton(
            style: _btnStyle(),
            onPressed: () {
              if (_name.text.trim().isEmpty) {
                setState(() => _error = 'Enter your gym name.');
                return;
              }
              final me = widget.store.me;
              if (me != null) {
                me['gymName'] = _name.text.trim();
                me['gymAddress'] = _address.text.trim();
                me['gymArea'] = _area.text.trim();
                me['gym'] = <String, dynamic>{
                  'name': _name.text.trim(),
                  'address': _address.text.trim(),
                  'area': _area.text.trim(),
                };
              }
              widget.store.save();
              Navigator.pop(context);
              toast(
                context,
                'Gym saved — offline trainers can now match your gym.',
              );
            },
            child: const Text('Save gym'),
          ),
        ),
        if (_gymName(widget.store).isNotEmpty) ...[
          _gap(FFDesign.spaceSm),
          _fullBtn(
            OutlinedButton(
              style: _ghostStyle(),
              onPressed: () {
                final me = widget.store.me;
                if (me != null) {
                  me['gymName'] = '';
                  me['gymAddress'] = '';
                  me['gymArea'] = '';
                  me['gym'] = null;
                }
                widget.store.save();
                Navigator.pop(context);
                toast(context, 'Gym removed.');
              },
              child: const Text('Remove gym'),
            ),
          ),
        ],
      ],
    );
  }
}

void _showProfileSheet(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: 'Profile & fitness assessment',
    child: _ProfileForm(store: store),
  );
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({required this.store});
  final FFStore store;
  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  late final Map<String, TextEditingController> _f;
  late String _goal;
  late String _gender;
  late String _activity;
  late String _food;
  late String _level;
  late String _equipment;
  late String _workoutPreference;
  String _error = '';

  static const _goals = [
    'Weight loss',
    'Fat loss',
    'Muscle gain',
    'Weight gain',
    'Strength',
    'General fitness',
    'Body recomposition',
  ];

  @override
  void initState() {
    super.initState();
    final me = widget.store.me;
    String v(String key) {
      final value = me?[key];
      if (value == null) return '';
      if (value is num) return value == 0 ? '' : _fmt1(value);
      return '$value';
    }

    _f = {
      'name': TextEditingController(text: _s(me?['name'])),
      'email': TextEditingController(text: _s(me?['email'])),
      'frequency': TextEditingController(
        text: v('frequency').isNotEmpty
            ? v('frequency')
            : v('workoutsPerWeek').isNotEmpty
            ? v('workoutsPerWeek')
            : '4',
      ),
      'restrictions': TextEditingController(text: _s(me?['restrictions'])),
      'allergies': TextEditingController(text: _s(me?['allergies'])),
      'limitations': TextEditingController(text: _s(me?['limitations'])),
      'age': TextEditingController(text: v('age')),
      'heightCm': TextEditingController(text: v('heightCm')),
      'weightKg': TextEditingController(text: v('weightKg')),
      'targetWeightKg': TextEditingController(text: v('targetWeightKg')),
      'calorieTarget': TextEditingController(text: v('calorieTarget')),
      'proteinTarget': TextEditingController(text: v('proteinTarget')),
      'carbsTarget': TextEditingController(text: v('carbsTarget')),
      'fatTarget': TextEditingController(text: v('fatTarget')),
      'waterTargetMl': TextEditingController(
        text: v('waterTargetMl').isEmpty ? '2500' : v('waterTargetMl'),
      ),
    };
    _goal = _goals.contains(_s(me?['goal'])) ? _s(me?['goal']) : 'Muscle gain';
    _gender = ['Male', 'Female', 'Other'].contains(_s(me?['gender']))
        ? _s(me?['gender'])
        : 'Male';
    _activity =
        [
          'Sedentary',
          'Light',
          'Moderate',
          'Active',
          'Athlete',
        ].contains(_s(me?['activity']))
        ? _s(me?['activity'])
        : 'Moderate';
    _food = _s(me?['foodPreference']).isEmpty
        ? 'Non-vegetarian'
        : _s(me?['foodPreference']);
    _level = ['Beginner', 'Intermediate', 'Advanced'].contains(_s(me?['level']))
        ? _s(me?['level'])
        : 'Intermediate';
    _equipment =
        [
          'Full gym',
          'Dumbbells only',
          'Home / bodyweight',
        ].contains(_s(me?['equipment']))
        ? _s(me?['equipment'])
        : 'Full gym';
    _workoutPreference = ['Gym', 'Home'].contains(_s(me?['workoutPreference']))
        ? _s(me?['workoutPreference'])
        : 'Gym';
  }

  @override
  void dispose() {
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (_f['name']!.text.trim().isEmpty) {
      setState(
        () => _error =
            "Enter your name so your trainer knows who they're coaching.",
      );
      return;
    }
    final email = _f['email']!.text.trim();
    if (email.isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email, or leave it blank.');
      return;
    }
    if (asDouble(_f['age']!.text) <= 0 ||
        asDouble(_f['heightCm']!.text) <= 0 ||
        asDouble(_f['weightKg']!.text) <= 0) {
      setState(
        () => _error = 'Add your age, height and current weight so targets can be estimated.',
      );
      return;
    }
    final me = widget.store.me;
    if (me == null) return;
    me['name'] = _f['name']!.text.trim();
    me['email'] = email;
    me['goal'] = _goal;
    me['gender'] = _gender;
    me['activity'] = _activity;
    me['foodPreference'] = _food;
    me['level'] = _level;
    me['equipment'] = _equipment;
    me['workoutPreference'] = _workoutPreference;
    me['restrictions'] = _f['restrictions']!.text.trim();
    me['allergies'] = _f['allergies']!.text.trim();
    me['limitations'] = _f['limitations']!.text.trim();
    for (final k in [
      'age',
      'heightCm',
      'weightKg',
      'targetWeightKg',
      'waterTargetMl',
    ]) {
      me[k] = asDouble(_f[k]!.text);
    }
    me['frequency'] = asInt(_f['frequency']!.text, 4);
    me['workoutsPerWeek'] = me['frequency'];
    final est = _estimateTargets(me);
    me['calorieTarget'] = est.kcal;
    me['proteinTarget'] = est.protein;
    me['carbsTarget'] = est.carbs;
    me['fatTarget'] = est.fat;
    me['bmr'] = est.bmr;
    me['tdee'] = est.tdee;
    me['assessedAt'] = todayKey();
    widget.store.save();
    Navigator.pop(context);
    toast(
      context,
      'Assessment saved. Estimated target ${est.kcal} kcal · protein ${est.protein}g.',
    );
  }

  Widget _chips(
    List<String> options,
    String value,
    ValueChanged<String> onPick,
  ) {
    return Wrap(
      spacing: FFDesign.spaceSm,
      runSpacing: FFDesign.spaceSm,
      children: options
          .map(
            (o) => ChoiceChip(
              label: Text(o),
              selected: value == o,
              selectedColor: FFColors.accent,
              backgroundColor: FFColors.surface2,
              labelStyle: TextStyle(
                color: value == o ? FFColors.onAccent : FFColors.text,
                fontWeight: FontWeight.w800,
              ),
              onSelected: (_) => setState(() => onPick(o)),
            ),
          )
          .toList(),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: FFDesign.textCaption,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.88,
        color: FFColors.muted,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const num = TextInputType.numberWithOptions(decimal: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FFField(
          controller: _f['name']!,
          label: 'Full name',
          hint: 'e.g. Mahesh',
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _f['email']!,
          label: 'Email (optional)',
          hint: 'you@example.com',
          keyboardType: TextInputType.emailAddress,
        ),
        _gap(FFDesign.spaceLg),
        _label('Fitness goal'),
        _chips(_goals, _goal, (v) => _goal = v),
        _gap(FFDesign.spaceLg),
        Row(
          children: [
            Expanded(
              child: FFField(
                controller: _f['age']!,
                label: 'Age',
                keyboardType: num,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: FFField(
                controller: _f['heightCm']!,
                label: 'Height (cm)',
                keyboardType: num,
              ),
            ),
          ],
        ),
        _gap(FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: FFField(
                controller: _f['weightKg']!,
                label: 'Current weight (kg)',
                keyboardType: num,
              ),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: FFField(
                controller: _f['targetWeightKg']!,
                label: 'Target weight (kg, optional)',
                keyboardType: num,
              ),
            ),
          ],
        ),
        _gap(FFDesign.spaceLg),
        _label('Gender (for BMR estimate)'),
        _chips(['Male', 'Female', 'Other'], _gender, (v) => _gender = v),
        _gap(FFDesign.spaceLg),
        _label('Activity level'),
        _chips(
          ['Sedentary', 'Light', 'Moderate', 'Active', 'Athlete'],
          _activity,
          (v) => _activity = v,
        ),
        _gap(FFDesign.spaceLg),
        _label('Food preference'),
        _chips(
          ['Vegetarian', 'Non-vegetarian', 'Vegan', 'Eggetarian'],
          _food,
          (v) => _food = v,
        ),
        _gap(FFDesign.spaceLg),
        _label('Experience'),
        _chips(
          ['Beginner', 'Intermediate', 'Advanced'],
          _level,
          (v) => _level = v,
        ),
        _gap(FFDesign.spaceLg),
        FFField(
          controller: _f['frequency']!,
          label: 'Workouts per week',
          hint: 'e.g. 4',
          keyboardType: num,
        ),
        _gap(FFDesign.spaceLg),
        _label('Equipment'),
        _chips(
          ['Full gym', 'Dumbbells only', 'Home / bodyweight'],
          _equipment,
          (v) => _equipment = v,
        ),
        _gap(FFDesign.spaceLg),
        _label('Workout preference'),
        _chips(
          ['Gym', 'Home'],
          _workoutPreference,
          (v) => _workoutPreference = v,
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _f['waterTargetMl']!,
          label: 'Daily water target (ml)',
          hint: 'e.g. 2500',
          keyboardType: num,
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _f['restrictions']!,
          label: 'Dietary restrictions',
          hint: 'e.g. No onion/garlic, lactose-free',
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _f['allergies']!,
          label: 'Allergies',
          hint: 'e.g. Peanuts',
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _f['limitations']!,
          label: 'Relevant limitations',
          hint: 'e.g. Knee pain — no deep squats',
        ),
        _gap(FFDesign.spaceMd),
        Text(
          'Calorie and macro targets are estimates (Mifflin–St Jeor BMR × activity), not medical prescriptions. Your gym for offline trainer discovery can be changed anytime from Home, Get a Coach or Account.',
          style: _dim(FFDesign.textCaption),
        ),
        if (_error.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Text(
            _error,
            style: const TextStyle(color: FFColors.danger, fontSize: FFDesign.textBody),
          ),
        ],
        _gap(FFDesign.spaceLg),
        _fullBtn(
          FilledButton(
            style: _btnStyle(),
            onPressed: _save,
            child: const Text('Save & set targets'),
          ),
        ),
      ],
    );
  }
}

void _showHelpSheet(BuildContext context, FFStore store) {
  const faqs = <(String, String)>[
    (
      'How do I tick a meal?',
      'Open Diet and tick Meal 1, Meal 2 and each meal after eating. Choose ate as planned, ate something different (AI log), or add a meal photo for AI macros — the tick updates your calories for the day.',
    ),
    (
      "My own plan or my trainer's plan?",
      "You can create and follow your own workout and diet plans anytime. When you hire a trainer and they assign personalised plans, the trainer's plans automatically replace yours. Your own plans stay saved and unlock again if the trainer's plan ends.",
    ),
    (
      'How do chat, call and video unlock?',
      'Chat is open before enrolling — ask your doubts in Enquiries. Call and video unlock after you enroll in a package, and the chat moves to your enrolled trainer thread.',
    ),
    (
      'Who can see my health reports?',
      'Only you by default. You can opt in to share your full health data, including Body, only inside the app with your assigned trainer — and cancel sharing anytime. It is never shared outside the app.',
    ),
    (
      'How do I cancel a package?',
      'Open Coach → My coaching → Cancel package. Call and video lock again and chat returns to Enquiries. Cancelling asks for confirmation first and cannot be undone.',
    ),
  ];
  showFFSheet(
    context,
    title: 'Help',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Help & how it works',
          style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: FFDesign.spaceSm),
        for (final (q, a) in faqs)
          Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              title: Text(
                q,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: FFDesign.textBody,
                ),
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(a, style: _dim(FFDesign.textBody)),
                ),
              ],
            ),
          ),
        const SizedBox(height: FFDesign.spaceMd),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _showSupportSheet(context, store);
            },
            child: const Text('Contact support', maxLines: 1, softWrap: false),
          ),
        ),
      ],
    ),
  );
}

void _showSupportSheet(BuildContext context, FFStore store) {
  showFFSheet(
    context,
    title: 'Contact support',
    child: _SupportForm(store: store),
  );
}

class _SupportForm extends StatefulWidget {
  const _SupportForm({required this.store});
  final FFStore store;
  @override
  State<_SupportForm> createState() => _SupportFormState();
}

class _SupportFormState extends State<_SupportForm> {
  final _subject = TextEditingController();
  final _body = TextEditingController();
  String _category = 'Booking';
  String _error = '';

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tickets = widget.store
        .list('supportTickets')
        .where((t) => t['phone'] == widget.store.phone)
        .toList()
        .reversed
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _gap(FFDesign.spaceXs),
        const Text(
          'CATEGORY',
          style: TextStyle(
            fontSize: FFDesign.textCaption,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.88,
            color: FFColors.muted,
          ),
        ),
        _gap(FFDesign.spaceSm),
        Wrap(
          spacing: FFDesign.spaceSm,
          runSpacing: FFDesign.spaceSm,
          children:
              [
                    'Booking',
                    'Payment',
                    'Account',
                    'Professional',
                    'Safety',
                    'Other',
                  ]
                  .map(
                    (c) => ChoiceChip(
                      label: Text(c),
                      selected: _category == c,
                      selectedColor: FFColors.accent,
                      backgroundColor: FFColors.surface2,
                      labelStyle: TextStyle(
                        color: _category == c
                            ? FFColors.onAccent
                            : FFColors.text,
                        fontWeight: FontWeight.w800,
                      ),
                      onSelected: (_) => setState(() => _category = c),
                    ),
                  )
                  .toList(),
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _subject,
          label: 'Subject',
          hint: 'e.g. Payment deducted, package not active',
        ),
        _gap(FFDesign.spaceMd),
        FFField(
          controller: _body,
          label: 'Details',
          hint: 'Describe the issue, booking reference if any…',
          maxLines: 4,
        ),
        if (_error.isNotEmpty) ...[
          _gap(FFDesign.spaceMd),
          Text(
            _error,
            style: const TextStyle(color: FFColors.danger, fontSize: FFDesign.textBody),
          ),
        ],
        _gap(FFDesign.spaceLg),
        _fullBtn(
          FilledButton(
            style: _btnStyle(),
            onPressed: () {
              if (_subject.text.trim().isEmpty || _body.text.trim().isEmpty) {
                setState(
                  () => _error = 'Add a subject and describe the issue.',
                );
                return;
              }
              widget.store.addTo('supportTickets', <String, dynamic>{
                'phone': widget.store.phone,
                'subject': _subject.text.trim(),
                'category': _category,
                'body': _body.text.trim(),
                'who': widget.store.myName,
                'status': 'open',
                'priority': 'normal',
                'assignee': 'Support',
                'replies': <dynamic>[],
                'at': DateTime.now().toIso8601String(),
              });
              widget.store.save();
              Navigator.pop(context);
              toast(
                context,
                'Support ticket created. Our team will reply here.',
              );
            },
            child: const Text('Create ticket'),
          ),
        ),
        if (tickets.isNotEmpty) ...[
          _gap(FFDesign.spaceXl),
          const Text(
            'My tickets',
            style: TextStyle(fontSize: FFDesign.textBody, fontWeight: FontWeight.w800),
          ),
          _gap(FFDesign.spaceSm),
          ...tickets.map(
            (t) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FFCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _s(t['subject']),
                            style: const TextStyle(
                              fontSize: FFDesign.textBody,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${_s(t['category'])} · ${_s(t['body'])}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _dim(FFDesign.textCaption),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(
                      _s(t['status']).isEmpty ? 'open' : _s(t['status']),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Help & FAQ as a page (same sheet Account opens) for deep links/harness.
class HelpFaqPage extends StatelessWidget {
  const HelpFaqPage({super.key, required this.store});
  final FFStore store;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: FFColors.bg,
    body: FFBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          children: [
            const Text(
              'Help & FAQ',
              style: TextStyle(fontSize: FFDesign.textTitle, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            _fullBtn(
              FilledButton(
                onPressed: () => _showHelpSheet(context, store),
                child: const Text(
                  'Open Help & FAQ',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Meal-photo AI as a page (same step Diet tick opens) for deep links/harness.
class MealPhotoAiPage extends StatelessWidget {
  const MealPhotoAiPage({super.key, required this.store});
  final FFStore store;
  @override
  Widget build(BuildContext context) {
    final meal = <String, dynamic>{
      'slot': 'Meal 1',
      'time': '08:00',
      'name': 'Idli + Sambar',
      'kcal': 330,
      'protein': 11,
      'carbs': 58,
      'fat': 5,
    };
    return Scaffold(
      backgroundColor: FFColors.bg,
      body: FFBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            children: [
              const Text(
                'Meal photo · AI macros',
                style: TextStyle(fontSize: FFDesign.textTitle, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _AiPhotoStep(
                meal: meal,
                onBack: () => Navigator.maybePop(context),
                onSave: (payload, message) {
                  _saveMealLog(store, todayKey(), meal, <String, dynamic>{
                    'date': todayKey(),
                    'slot': 'Meal 1',
                    'done': true,
                    'fromPlan': true,
                    'plannedName': 'Idli + Sambar',
                    'kind': payload['source'],
                    'detail': payload['name'],
                    'ts': DateTime.now().toIso8601String(),
                    ...payload,
                  });
                  toast(context, message);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
