import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../core/theme.dart';
import '../../app/ux_copy.dart';
import '../../data/store.dart';

/// ALL notifications are push notifications (Mahesh): workout/diet
/// assigned or updated, messages, enquiries, calls, bookings, payments,
/// reminders, package expiry and plan changes — User and Trainer.
///
/// Delivery layers:
/// 1. Scheduled LOCAL device notifications for everything predictable
///    from on-device data (meal + 1h follow-up, supplement/medication
///    doses, sessions, package expiry, workout days). These fire on
///    the lock screen with the app backgrounded/killed, no FCM needed.
/// 2. Immediate LOCAL device notifications for events generated while
///    the app is alive (chat, call, enroll, plan, payment…). In-app
///    banner is only a fallback when permission is denied.
/// 3. FCM/APNs remote push for the OTHER user's events while this app
///    is killed — needs Firebase config + APNs key + backend sender
///    (docs/PUSH_NOTIFICATIONS.md); wired here, no-ops without config.
///
/// No notification settings/info UI (Mahesh rule): permission is
/// requested once, automatically, at the first signed-in moment.
const ffPushCategories = <String>[
  'plans',
  'messages',
  'enquiries',
  'calls',
  'bookings',
  'payments',
  'reminders',
  'expiry',
  'motivation',
  'progress',
  'summary',
  'general',
];

const ffPushCategoryLabel = <String, String>{
  'plans': 'Workout & diet plans',
  'messages': 'Messages',
  'enquiries': 'Enquiries',
  'calls': 'Calls',
  'bookings': 'Bookings & sessions',
  'payments': 'Payments',
  'reminders': 'Reminders',
  'expiry': 'Package expiry',
  'motivation': 'Morning motivation',
  'progress': 'Progress & milestones',
  'summary': 'Daily & weekly summaries',
  'general': 'General updates',
};

String ffPushCategory(String kind, String title) {
  final t = title.toLowerCase();
  if (ffPushCategories.contains(kind)) return kind;
  if (kind == 'chat') return t.contains('enquiry') ? 'enquiries' : 'messages';
  if (t.contains('call')) return 'calls';
  if (t.contains('enquiry')) return 'enquiries';
  if (t.contains('message')) return 'messages';
  if (t.contains('payment') || t.contains('enrolled') || t.contains('refund')) {
    return 'payments';
  }
  if (t.contains('expir') || t.contains('renew')) return 'expiry';
  if (t.contains('reminder') || t.contains('check-in')) return 'reminders';
  if (t.contains('plan') || t.contains('diet') || t.contains('workout')) {
    return 'plans';
  }
  if (t.contains('booking') || t.contains('session')) return 'bookings';
  return 'general';
}

String ffPushRoute(String category, {required bool trainer}) =>
    switch (category) {
      'plans' => trainer ? 'trainer-plans' : 'workout',
      'messages' || 'enquiries' || 'calls' => 'chat',
      'bookings' || 'reminders' => trainer ? 'trainer-bookings' : 'coach',
      'payments' || 'expiry' => trainer ? 'trainer-home' : 'coach',
      'motivation' => trainer ? 'trainer-home' : 'home',
      'progress' || 'summary' => trainer ? 'trainer-home' : 'progress',
      _ => trainer ? 'trainer-home' : 'home',
    };

/// Push payloads are attacker-influenceable (anyone who can send to
/// the topic/token, a compromised backend, a stashed tap payload).
/// Only known in-app tabs may be routed to; anything else falls back
/// to the category home. No URLs/deep links are ever honoured here.
const ffAllowedPushRoutes = <String>{
  'home',
  'coach',
  'workout',
  'diet',
  'progress',
  'health',
  'chat',
  'notifications',
  'trainer-home',
  'trainer-bookings',
  'trainer-clients',
  'trainer-plans',
  'trainer-profile',
};

String ffSafePushRoute(
  String route,
  String category, {
  required bool trainer,
}) => ffAllowedPushRoutes.contains(route)
    ? route
    : ffPushRoute(category, trainer: trainer);

String _capText(String v, int n) => v.length > n ? v.substring(0, n) : v;

IconData ffPushIcon(String category) => switch (category) {
  'plans' => LucideIcons.dumbbell,
  'messages' => LucideIcons.messageCircle,
  'enquiries' => LucideIcons.messageCircle,
  'calls' => LucideIcons.phone,
  'bookings' => LucideIcons.calendarCheck,
  'payments' => LucideIcons.wallet,
  'reminders' => LucideIcons.alarmClock,
  'expiry' => LucideIcons.calendarDays,
  'motivation' => LucideIcons.sunrise,
  'progress' => LucideIcons.trophy,
  'summary' => LucideIcons.chartColumn,
  _ => LucideIcons.bell,
};

const _vibrateMs = <String, List<int>>{
  'calls': [180, 90, 180, 90, 340],
  'messages': [60],
  'enquiries': [70, 60, 150],
  'plans': [80, 50, 80],
  'bookings': [90, 60, 90],
  'payments': [50, 40, 120],
  'reminders': [60, 80, 60, 80, 60],
  'expiry': [140, 70, 140],
  'motivation': [60, 60, 60],
  'progress': [70, 50, 70, 50, 140],
  'summary': [60, 80, 60],
  'general': [50],
};

// =====================================================================
// Pure scheduling planner (test/push_notifications_test.dart)
// =====================================================================

class FFScheduledNotification {
  const FFScheduledNotification({
    required this.key,
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.category,
    required this.route,
    required this.dedupeKey,
  });

  /// Stable identity, e.g. `user:9999|meal|2026-12-31|Meal 1`.
  final String key;

  /// Stable 31-bit plugin id from [key]: resync replaces, never dupes.
  final int id;
  final DateTime at;
  final String title;
  final String body;
  final String category;
  final String route;

  /// Bell-history dedupe key (phase2 keys for meal/supp/med).
  final String dedupeKey;

  String get payload => jsonEncode(<String, dynamic>{
    'ff': 1,
    'key': key,
    'kind': category,
    'route': route,
    'title': title,
    'body': body,
    'at': at.toIso8601String(),
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'key': key,
    'id': id,
    'at': at.toIso8601String(),
    'title': title,
    'body': body,
    'category': category,
    'route': route,
    'dedupeKey': dedupeKey,
  };

  static FFScheduledNotification? fromJson(dynamic v) {
    if (v is! Map) return null;
    final at = DateTime.tryParse('${v['at'] ?? ''}');
    if (at == null) return null;
    return FFScheduledNotification(
      key: '${v['key'] ?? ''}',
      id: (v['id'] as num?)?.toInt() ?? ffNotificationId('${v['key']}'),
      at: at,
      title: '${v['title'] ?? ''}',
      body: '${v['body'] ?? ''}',
      category: '${v['category'] ?? 'general'}',
      route: '${v['route'] ?? ''}',
      dedupeKey: '${v['dedupeKey'] ?? v['key'] ?? ''}',
    );
  }
}

/// FNV-1a -> positive 31-bit id. Same key, same id, every launch.
int ffNotificationId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}

/// Parse `08:00`, `8:00`, `06:00 AM`, `6:30 pm` -> (hour, minute).
(int, int)? ffParseClock(String raw) {
  final m = RegExp(r'^\s*(\d{1,2}):(\d{2})\s*([AaPp][Mm])?\s*$')
      .firstMatch(raw);
  if (m == null) return null;
  var hour = int.parse(m.group(1)!);
  final minute = int.parse(m.group(2)!);
  final suffix = m.group(3)?.toLowerCase();
  if (minute > 59) return null;
  if (suffix != null) {
    if (hour < 1 || hour > 12) return null;
    if (suffix == 'pm' && hour != 12) hour += 12;
    if (suffix == 'am' && hour == 12) hour = 0;
  } else if (hour > 23) {
    return null;
  }
  return (hour, minute);
}

String _s(dynamic v) => v == null ? '' : '$v'.trim();

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

List<Map<String, dynamic>> _maps(dynamic v) => v is List
    ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
    : const <Map<String, dynamic>>[];

/// Full set of future scheduled device notifications for this login,
/// derived purely from store [db]. User: meal + 1h follow-up (a tick
/// removes both on resync), supplement/medication doses
/// (days/start/end/taken), workout days, sessions (eve 6pm + 1h
/// before), package expiry (3d/1d/day-of 9am), legacy reminders.
/// Trainer: own sessions, client package expiry, legacy reminders.
/// Soonest-first, capped (iOS keeps 64 pending; foreground resync
/// refills the window).
List<FFScheduledNotification> ffBuildNotificationPlan(
  Map<String, dynamic> db, {
  required String? role,
  required String? phone,
  String myName = '',
  required DateTime now,
  int horizonDays = 14,
  int maxCount = 58,
  Set<String> disabledCategories = const {},
}) {
  if (role == null || phone == null || phone.isEmpty) {
    return const <FFScheduledNotification>[];
  }
  final trainer = role == 'trainer';
  final who = '$role:$phone';
  final out = <String, FFScheduledNotification>{};

  void add(
    String key,
    DateTime at,
    String title,
    String body,
    String category,
    String route,
    String dedupeKey,
  ) {
    if (disabledCategories.contains(category)) return;
    if (!at.isAfter(now)) return;
    final fullKey = '$who|$key';
    out[fullKey] = FFScheduledNotification(
      key: fullKey,
      id: ffNotificationId(fullKey),
      at: at,
      title: title,
      body: body,
      category: category,
      route: route,
      dedupeKey: dedupeKey,
    );
  }

  bool trainerOwns(Map<String, dynamic> r) {
    if (r['dummySeed'] == true) return true; // labelled TEST seed only
    final tp = _s(r['trainerPhone']);
    if (tp.isNotEmpty) return tp == phone;
    final tn = _s(r['trainerName']).isNotEmpty
        ? _s(r['trainerName'])
        : _s(r['assignedBy']);
    if (tn.isNotEmpty) return tn == myName;
    return myName == Catalogue.trainerName;
  }

  bool doseTaken(String id, String date, String time) =>
      _maps(db['medicationLogs']).any(
        (l) =>
            '${l['medId']}' == id &&
            l['date'] == date &&
            '${l['time']}' == time &&
            l['taken'] == true,
      );

  bool onDay(Map<String, dynamic> m, DateTime day, String date) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final days = m['days'];
    if (days is List &&
        days.isNotEmpty &&
        !days.map((e) => '$e').contains(names[day.weekday - 1])) {
      return false;
    }
    final start = _s(m['startDate']), end = _s(m['endDate']);
    if (start.isNotEmpty && start.compareTo(date) > 0) return false;
    if (end.isNotEmpty && end.compareTo(date) < 0) return false;
    return true;
  }

  DateTime atClock(DateTime day, String clock) {
    final parsed = ffParseClock(clock);
    if (parsed == null) return DateTime(day.year, day.month, day.day, 9);
    return DateTime(day.year, day.month, day.day, parsed.$1, parsed.$2);
  }

  if (!trainer) {
    final mealLogs = db['mealLogs'] is Map
        ? (db['mealLogs'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    bool mealTicked(String date, String slot, String name) {
      for (final k in mealLogs.keys) {
        if (!k.startsWith('$phone|$date|')) continue;
        final rest = k.substring('$phone|$date|'.length);
        if (rest == slot || (name.isNotEmpty && rest == name)) return true;
        if (name.isNotEmpty && k.contains(name)) return true;
      }
      return false;
    }

    for (var offset = 0; offset < horizonDays; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      final date = _dateKey(day);

      Map<String, dynamic>? plan;
      for (final p in _maps(db['dietPlans'])) {
        if (p['clientPhone'] != phone) continue;
        if (p['active'] == false || p['replaced'] == true) continue;
        final start = _s(p['startDate']), end = _s(p['endDate']);
        if (start.isNotEmpty && start.compareTo(date) > 0) continue;
        if (end.isNotEmpty && end.compareTo(date) < 0) continue;
        plan = p;
      }
      if (plan != null) {
        final meals = _maps(plan['meals']).map((m) => {...m}).toList()
          ..sort((a, b) => _s(a['time']).compareTo(_s(b['time'])));
        for (var i = 0; i < meals.length; i++) {
          final meal = meals[i];
          final slot = 'Meal ${i + 1}';
          final time = _s(meal['time']).isEmpty
              ? '${(8 + i * 3).toString().padLeft(2, '0')}:00'
              : _s(meal['time']);
          if (ffParseClock(time) == null) continue;
          if (mealTicked(date, slot, _s(meal['name']))) continue;
          final at = atClock(day, time);
          final mealCopy = ffNotifyCopy(
            FFNotifyKind.mealReminder,
            day: day,
            name: myName,
            mealTitle: _s(meal['title']).isNotEmpty ? _s(meal['title']) : slot,
          );
          add(
            'meal|$date|$slot',
            at,
            mealCopy.title,
            _s(meal['name']).isEmpty
                ? mealCopy.body
                : '${_s(meal['name'])} — ${mealCopy.body}',
            'reminders',
            'diet',
            'meal|$date|$slot',
          );
          final missedCopy = ffNotifyCopy(
            FFNotifyKind.mealMissed,
            day: day,
            name: myName,
            mealTitle: slot,
          );
          add(
            'meal1h|$date|$slot',
            at.add(const Duration(hours: 1)),
            missedCopy.title,
            missedCopy.body,
            'reminders',
            'diet',
            'meal1h|$date|$slot',
          );
        }
        for (final supp in _maps(plan['supplements'])) {
          if (supp['active'] == false || !onDay(supp, day, date)) continue;
          for (final t in (supp['times'] as List? ?? const [])) {
            if (ffParseClock('$t') == null) continue;
            if (doseTaken(_s(supp['id']), date, '$t')) continue;
            add(
              'supp|$date|${supp['id']}|$t',
              atClock(day, '$t'),
              'Time for ${supp['name']}',
              '${supp['dose']}, ${supp['when']}. Tap after taking it.',
              'reminders',
              'diet',
              'supp|$date|${supp['id']}|$t',
            );
          }
        }
      }

      for (final med in _maps(db['medications'])) {
        if (med['phone'] != phone || med['active'] == false) continue;
        if (!onDay(med, day, date)) continue;
        for (final t in (med['times'] as List? ?? const [])) {
          if (ffParseClock('$t') == null) continue;
          if (doseTaken(_s(med['id']), date, '$t')) continue;
          add(
            'med|$date|${med['id']}|$t',
            atClock(day, '$t'),
            'Time for ${med['name']}',
            '${med['dose']}, ${med['when']}. Tap after taking it.',
            'reminders',
            'diet',
            'med|$date|${med['id']}|$t',
          );
        }
      }

      Map<String, dynamic>? workout;
      for (final p in _maps(db['workoutPlans'])) {
        if (p['clientPhone'] != phone || p['date'] != date) continue;
        if (p['active'] == false || p['replaced'] == true) continue;
        workout = p;
      }
      final recorded = _maps(db['workoutSessions'])
          .any((s) => s['clientPhone'] == phone && s['date'] == date);
      if (workout != null && !recorded) {
        final workoutCopy = ffNotifyCopy(
          FFNotifyKind.workoutReminder,
          day: day,
          name: myName,
          workoutTitle: _s(workout['title']),
        );
        add(
          'workout|$date',
          DateTime(day.year, day.month, day.day, 7),
          workoutCopy.title,
          workoutCopy.body,
          'reminders',
          'workout',
          'workout|$date',
        );
      }
    }
  }

  const deadBooking = {'cancelled', 'rejected', 'completed', 'no_show'};
  for (final b in _maps(db['bookings'])) {
    final mine = trainer ? trainerOwns(b) : b['clientPhone'] == phone;
    if (!mine || deadBooking.contains(_s(b['status']))) continue;
    final dateRaw = _s(b['date']).isNotEmpty
        ? _s(b['date'])
        : _s(b['slotDate']);
    final date = DateTime.tryParse(dateRaw);
    if (date == null) continue;
    final slot = _s(b['slot']).isNotEmpty ? _s(b['slot']) : _s(b['time']);
    final start = ffParseClock(slot) == null
        ? DateTime(date.year, date.month, date.day, 9)
        : atClock(date, slot);
    final idPart = _s(b['id']).isNotEmpty
        ? _s(b['id'])
        : (_s(b['ref']).isNotEmpty
              ? _s(b['ref'])
              : '${b['clientPhone']}|$dateRaw|$slot');
    final peer = trainer
        ? ffFirstName(_s(b['userName']))
        : ffFirstName(_s(b['trainerName']));
    final whoText = peer.isEmpty
        ? (trainer ? 'Session with your client' : 'Your session')
        : 'Session with $peer';
    final where = _s(b['gymName']).isNotEmpty ? ' at ${_s(b['gymName'])}' : '';
    final whenText =
        '${date.day}/${date.month}${slot.isEmpty ? '' : ' · $slot'}$where';
    final eveBody = trainer
        ? '$whoText tomorrow ($whenText). Plan the session tonight.'
        : '$whoText tomorrow ($whenText). Gym bag ready?';
    add(
      'session-eve|$idPart',
      DateTime(
        date.year,
        date.month,
        date.day,
        18,
      ).subtract(const Duration(days: 1)),
      peer.isEmpty ? 'Session tomorrow' : 'Tomorrow with $peer',
      eveBody,
      'bookings',
      trainer ? 'trainer-bookings' : 'coach',
      'session-eve|$idPart',
    );
    add(
      'session-1h|$idPart',
      start.subtract(const Duration(hours: 1)),
      peer.isEmpty ? 'Session in 1 hour' : 'In 1 hour: $peer',
      '$whoText starts ${slot.isEmpty ? 'soon' : 'at $slot'}$where. ${trainer ? 'Be ready to coach.' : 'Leave in time to warm up.'}',
      'bookings',
      trainer ? 'trainer-bookings' : 'coach',
      'session-1h|$idPart',
    );
  }

  for (final e in _maps(db['enrollments'])) {
    final mine = trainer ? trainerOwns(e) : e['clientPhone'] == phone;
    if (!mine) continue;
    final status = _s(e['status']);
    if (status == 'cancelled' || status == 'refunded') continue;
    final endRaw = _s(e['endDate']).isNotEmpty
        ? _s(e['endDate'])
        : (_s(e['expiresAt']).isNotEmpty
              ? _s(e['expiresAt'])
              : _s(e['expiry']));
    final end = DateTime.tryParse(endRaw);
    if (end == null) continue;
    final idPart = _s(e['id']).isNotEmpty
        ? _s(e['id'])
        : '${e['clientPhone']}|$endRaw';
    for (final days in const [3, 1, 0]) {
      final at = DateTime(
        end.year,
        end.month,
        end.day,
        9,
      ).subtract(Duration(days: days));
      final expiryCopy = ffNotifyCopy(
        FFNotifyKind.subscriptionExpiry,
        day: at,
        name: myName,
        daysLeft: days,
        trainer: trainer,
      );
      add(
        'expiry|$idPart|$days',
        at,
        trainer
            ? expiryCopy.title.replaceFirst('Package', 'Client package')
            : expiryCopy.title,
        expiryCopy.body,
        'expiry',
        trainer ? 'trainer-home' : 'coach',
        'expiry|$idPart|$days',
      );
    }
  }

  // ---- Personalised motivation / summaries / smart reminders ----
  // Anti-overload: morning is capped to the next 7 days (resync
  // refills), EOD is today only so its numbers are actual logged
  // activity at last resync — never invented for future days.
  final me = _maps(db['accounts'])
      .where((a) => a['phone'] == phone && a['role'] == role);
  final myAccount = me.isEmpty ? const <String, dynamic>{} : me.first;
  final myGoal = _s(myAccount['goal']);
  for (var offset = 0; offset < 7; offset++) {
    final day = DateTime(now.year, now.month, now.day + offset);
    final copy = ffNotifyCopy(
      FFNotifyKind.morning,
      day: day,
      name: myName,
      goal: myGoal,
      trainer: trainer,
    );
    add(
      'morning|${_dateKey(day)}',
      DateTime(day.year, day.month, day.day, 7, 30),
      copy.title,
      copy.body,
      'motivation',
      copy.route,
      'morning|${_dateKey(day)}',
    );
    // New Year greeting replaces nothing; it is one extra that day.
    if (day.month == 1 && day.day == 1) {
      final ny = ffNotifyCopy(
        FFNotifyKind.newYear,
        day: day,
        name: myName,
        trainer: trainer,
      );
      add(
        'newyear|${day.year}',
        DateTime(day.year, 1, 1, 9),
        ny.title,
        ny.body,
        'motivation',
        ny.route,
        'newyear|${day.year}',
      );
    }
  }
  // Birthday (only when a real DOB is on the account) + membership
  // anniversary (from account createdAt, whole years only).
  final dob = DateTime.tryParse(
    _s(myAccount['dob']).isNotEmpty
        ? _s(myAccount['dob'])
        : _s(myAccount['dateOfBirth']),
  );
  if (dob != null) {
    for (final year in [now.year, now.year + 1]) {
      final at = DateTime(year, dob.month, dob.day, 9);
      if (!at.isAfter(now) || at.difference(now).inDays > 14) continue;
      final copy = ffNotifyCopy(
        FFNotifyKind.birthday,
        day: at,
        name: myName,
        trainer: trainer,
      );
      add(
        'birthday|$year',
        at,
        copy.title,
        copy.body,
        'motivation',
        copy.route,
        'birthday|$year',
      );
    }
  }
  final joined = DateTime.tryParse(_s(myAccount['createdAt']));
  if (joined != null) {
    for (final year in [now.year, now.year + 1]) {
      final years = year - joined.year;
      if (years < 1) continue;
      final at = DateTime(year, joined.month, joined.day, 9);
      if (!at.isAfter(now) || at.difference(now).inDays > 14) continue;
      final copy = ffNotifyCopy(
        FFNotifyKind.anniversary,
        day: at,
        name: myName,
        count: years,
        trainer: trainer,
      );
      add(
        'anniversary|$year',
        at,
        copy.title,
        copy.body,
        'progress',
        copy.route,
        'anniversary|$year',
      );
    }
  }
  if (!trainer) {
    final today = DateTime(now.year, now.month, now.day);
    final todayKey = _dateKey(today);
    // Water: two gentle nudges, only for users with a diet plan or
    // water logging, and not once today's target is already met.
    final waterMap = db['water'] is Map
        ? (db['water'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    final waterToday = (waterMap['$phone|$todayKey'] as num?)?.toInt() ?? 0;
    final waterTarget = (myAccount['waterTargetMl'] as num?)?.toInt() ?? 3000;
    final tracksWater =
        waterMap.keys.any((k) => k.startsWith('$phone|')) ||
        _maps(db['dietPlans']).any((p) => p['clientPhone'] == phone);
    if (tracksWater && waterToday < waterTarget) {
      for (final hour in const [11, 16]) {
        final copy = ffNotifyCopy(FFNotifyKind.water, day: today, name: myName);
        add(
          'water|$todayKey|$hour',
          DateTime(today.year, today.month, today.day, hour),
          copy.title,
          copy.body,
          'reminders',
          copy.route,
          'water|$todayKey|$hour',
        );
      }
    }
    // End-of-day summary, today 21:00, actual logged data only.
    final session = _maps(db['workoutSessions'])
        .where((e) => e['clientPhone'] == phone && e['date'] == todayKey)
        .toList();
    final plannedToday = _maps(db['workoutPlans']).any(
      (e) =>
          e['clientPhone'] == phone &&
          e['date'] == todayKey &&
          e['active'] != false &&
          e['replaced'] != true,
    );
    final mealLogs = db['mealLogs'] is Map
        ? (db['mealLogs'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    var mealsDone = 0;
    var kcal = 0;
    mealLogs.forEach((k, v) {
      if (!k.startsWith('$phone|$todayKey|') || v is! Map) return;
      mealsDone++;
      kcal += (v['kcal'] as num?)?.round() ?? 0;
    });
    int? mealsPlanned;
    for (final plan in _maps(db['dietPlans'])) {
      if (plan['clientPhone'] != phone) continue;
      if (plan['active'] == false || plan['replaced'] == true) continue;
      final meals = plan['meals'];
      if (meals is List && meals.isNotEmpty) mealsPlanned = meals.length;
    }
    final eod = ffEodSummary(
      day: today,
      name: myName,
      workoutDone: session.isNotEmpty ? true : (plannedToday ? false : null),
      workoutTitle: session.isEmpty ? '' : _s(session.last['title']),
      exercisesDone: session.isEmpty
          ? null
          : (session.last['exercisesDone'] as num?)?.toInt(),
      workoutMinutes: session.isEmpty
          ? null
          : (session.last['minutes'] as num?)?.toInt(),
      mealsDone: mealsPlanned == null ? null : mealsDone,
      mealsPlanned: mealsPlanned,
      kcal: kcal > 0 ? kcal : null,
      waterMl: waterToday > 0 ? waterToday : null,
    );
    add(
      'eod|$todayKey',
      DateTime(today.year, today.month, today.day, 21),
      eod.title,
      eod.body,
      'summary',
      eod.route,
      'eod|$todayKey',
    );
    // Weekly (Sunday 10:00, generic body so it never goes stale) and
    // monthly (1st 10:00) summaries within the horizon.
    for (var offset = 0; offset < horizonDays; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      if (day.weekday == DateTime.sunday) {
        final copy = ffNotifyCopy(
          FFNotifyKind.weeklySummary,
          day: day,
          name: myName,
        );
        add(
          'weekly|${_dateKey(day)}',
          DateTime(day.year, day.month, day.day, 10),
          copy.title,
          copy.body,
          'summary',
          copy.route,
          'weekly|${_dateKey(day)}',
        );
      }
      if (day.day == 1) {
        final copy = ffNotifyCopy(
          FFNotifyKind.monthlySummary,
          day: day,
          name: myName,
        );
        add(
          'monthly|${_dateKey(day)}',
          DateTime(day.year, day.month, day.day, 10),
          copy.title,
          copy.body,
          'summary',
          copy.route,
          'monthly|${_dateKey(day)}',
        );
      }
    }
    // Inactivity: last recorded workout 3+ days ago (or none in the
    // last 14 days with an account older than that) -> one gentle
    // restart nudge tomorrow 18:00. Keyed by last session so it
    // fires once per inactive stretch, not daily.
    final sessionDates =
        _maps(db['workoutSessions'])
            .where((e) => e['clientPhone'] == phone)
            .map((e) => DateTime.tryParse(_s(e['date'])))
            .whereType<DateTime>()
            .toList()
          ..sort();
    final lastSession = sessionDates.isEmpty ? null : sessionDates.last;
    final inactiveSince = lastSession ?? joined;
    if (inactiveSince != null &&
        today
                .difference(
                  DateTime(
                    inactiveSince.year,
                    inactiveSince.month,
                    inactiveSince.day,
                  ),
                )
                .inDays >=
            3) {
      final copy = ffNotifyCopy(
        FFNotifyKind.inactivity,
        day: today,
        name: myName,
      );
      final key = 'inactivity|${_dateKey(inactiveSince)}';
      add(
        key,
        DateTime(today.year, today.month, today.day + 1, 18),
        copy.title,
        copy.body,
        'motivation',
        copy.route,
        key,
      );
    }
  }

  for (final r in _maps(db['scheduledReminders'])) {
    final rRole = _s(r['role']), rPhone = _s(r['phone']);
    if (rRole.isNotEmpty && rRole != role) continue;
    if (rPhone.isNotEmpty && rPhone != phone) continue;
    final at = DateTime.tryParse(_s(r['at']));
    if (at == null) continue;
    final category = ffPushCategory(_s(r['kind']), _s(r['title']));
    add(
      'custom|${r['id']}',
      at,
      _s(r['title']),
      _s(r['body']),
      category,
      ffPushRoute(category, trainer: trainer),
      'custom|${r['id']}',
    );
  }

  final sorted = out.values.toList()
    ..sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
  final usedIds = <int>{};
  final result = <FFScheduledNotification>[];
  for (final item in sorted.take(maxCount)) {
    var id = item.id;
    while (usedIds.contains(id)) {
      id = id >= 0x7fffffff ? 1 : id + 1;
    }
    usedIds.add(id);
    result.add(
      id == item.id
          ? item
          : FFScheduledNotification(
              key: item.key,
              id: id,
              at: item.at,
              title: item.title,
              body: item.body,
              category: item.category,
              route: item.route,
              dedupeKey: item.dedupeKey,
            ),
    );
  }
  return result;
}

/// Diff desired [plan] vs plugin pending (id -> payload): cancel ours
/// that are no longer desired (ticked/taken/signed-out), (re)schedule
/// new/changed (same id replaces on iOS + Android).
({List<int> cancelIds, List<FFScheduledNotification> schedule}) ffDiffScheduled(
  Map<int, String?> pending,
  List<FFScheduledNotification> plan,
) {
  final desiredIds = plan.map((e) => e.id).toSet();
  final cancel = <int>[];
  pending.forEach((id, payload) {
    if (desiredIds.contains(id)) return;
    if (payload != null && payload.contains('"ff":1')) cancel.add(id);
  });
  final schedule = plan.where((e) => pending[e.id] != e.payload).toList();
  return (cancelIds: cancel, schedule: schedule);
}

({String route, Map<String, dynamic> data})? ffDecodePushPayload(
  String? payload,
) {
  if (payload == null || payload.isEmpty || payload.length > 8192) {
    return null;
  }
  try {
    final decoded = jsonDecode(payload);
    if (decoded is! Map) return null;
    final data = decoded.cast<String, dynamic>();
    return (route: '${data['route'] ?? ''}', data: data);
  } catch (_) {
    return null;
  }
}

// =====================================================================
// Device notification presentation (channels / Darwin)
// =====================================================================

String ffChannelId(String category) => 'fitfreaker_$category';

NotificationDetails _detailsFor(
  String category,
  String body, {
  bool sound = true,
  bool vibrate = true,
}) {
  final pattern = _vibrateMs[category] ?? const [50];
  return NotificationDetails(
    android: AndroidNotificationDetails(
      ffChannelId(category),
      'FitFreaker ${ffPushCategoryLabel[category] ?? 'General'}',
      channelDescription:
          'FitFreaker ${ffPushCategoryLabel[category] ?? 'general'} notifications',
      importance: category == 'calls' ? Importance.max : Importance.high,
      priority: category == 'calls' ? Priority.max : Priority.high,
      playSound: sound,
      enableVibration: vibrate,
      vibrationPattern: Int64List.fromList([0, ...pattern]),
      category: switch (category) {
        'calls' => AndroidNotificationCategory.call,
        'messages' || 'enquiries' => AndroidNotificationCategory.message,
        'reminders' || 'expiry' => AndroidNotificationCategory.reminder,
        'bookings' => AndroidNotificationCategory.event,
        _ => null,
      },
      // Private: meal/medication/health bodies must not show on a
      // locked screen by default.
      visibility: NotificationVisibility.private,
      styleInformation: body.isEmpty ? null : BigTextStyleInformation(body),
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: sound,
      threadIdentifier: 'fitfreaker_$category',
      interruptionLevel: InterruptionLevel.active,
    ),
  );
}

Future<void> _initLocalPlugin(
  FlutterLocalNotificationsPlugin plugin, {
  void Function(NotificationResponse)? onResponse,
}) async {
  await plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
    onDidReceiveNotificationResponse: onResponse,
    onDidReceiveBackgroundNotificationResponse: ffPushBackgroundTapHandler,
  );
  final android = plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  if (android != null) {
    for (final category in ffPushCategories) {
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          ffChannelId(category),
          'FitFreaker ${ffPushCategoryLabel[category]}',
          description:
              'FitFreaker ${ffPushCategoryLabel[category]} notifications',
          importance: category == 'calls' ? Importance.max : Importance.high,
          playSound: true,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([
            0,
            ...(_vibrateMs[category] ?? const [50]),
          ]),
        ),
      );
    }
  }
}

/// Tap delivered while app backgrounded (action responses): stash the
/// payload; next foreground/init routes it. Top-level for the plugin.
@pragma('vm:entry-point')
void ffPushBackgroundTapHandler(NotificationResponse response) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (response.payload != null) {
      await prefs.setString('ff_push_tap', response.payload!);
    }
  } catch (_) {}
}

/// Background/terminated FCM handler. Must be top-level. Notification
/// payloads are shown by the OS; data-only payloads are shown here as
/// a local device notification. Either way the payload is persisted
/// for bell history + tap routing on next launch.
@pragma('vm:entry-point')
Future<void> ffPushBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  } catch (_) {}
  final title = message.notification?.title ?? '${message.data['title'] ?? ''}';
  final body = message.notification?.body ?? '${message.data['body'] ?? ''}';
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('ff_push_inbox') ?? '[]';
    final decoded = jsonDecode(raw);
    final list = decoded is List ? decoded.cast<dynamic>() : <dynamic>[];
    list.add({
      'title': _capText(title, 200),
      'body': _capText(body, 1000),
      // Only routing fields are persisted, not arbitrary sender data.
      'data': <String, dynamic>{
        for (final k in const ['kind', 'route', 'id', 'messageId'])
          if (message.data[k] != null) k: _capText('${message.data[k]}', 200),
      },
      'at': DateTime.now().toIso8601String(),
    });
    // Bounded inbox: a push flood must not grow local storage forever.
    while (list.length > 50) {
      list.removeAt(0);
    }
    await prefs.setString('ff_push_inbox', jsonEncode(list));
  } catch (_) {}
  if (message.notification == null && title.isNotEmpty) {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      await _initLocalPlugin(plugin);
      final category = ffPushCategory('${message.data['kind'] ?? ''}', title);
      // Allowlisted fields only; sender data must not override
      // kind/route/title/body via spread order.
      final data = <String, dynamic>{
        'ff': 1,
        'kind': category,
        'route': ffSafePushRoute(
          '${message.data['route'] ?? ''}',
          category,
          trainer: false,
        ),
        'title': _capText(title, 200),
        'body': _capText(body, 1000),
        if (message.data['id'] != null)
          'id': _capText('${message.data['id']}', 200),
      };
      await plugin.show(
        id: ffNotificationId(
          'fcm|${message.messageId ?? '$title|${DateTime.now().millisecondsSinceEpoch}'}',
        ),
        title: title,
        body: body,
        notificationDetails: _detailsFor(category, body),
        payload: jsonEncode(data),
      );
    } catch (_) {}
  }
}

// =====================================================================
// PushService
// =====================================================================

class PushService {
  PushService._();
  static final instance = PushService._();

  final navigatorKey = GlobalKey<NavigatorState>();
  final _plugin = FlutterLocalNotificationsPlugin();

  /// True when a device notification can actually be shown now
  /// (local plugin ready + permission granted, or FCM configured).
  bool configured = false;
  bool firebaseConfigured = false;
  bool localReady = false;
  bool permissionGranted = false;
  bool exactAlarmsGranted = false;
  String? token;
  String? apnsToken;
  String status = 'Device notifications starting…';

  FFStore? _store;
  bool _started = false;
  bool _resyncing = false;
  bool _resyncQueued = false;
  bool _resyncQueuedForce = false;
  // Perf: signature of the last reconciled plan. resync() is called
  // on every store change (debounced) and every minute; when the
  // plan is unchanged it must not re-write SharedPreferences or
  // re-query the OS pending list. Forced reconciles (foreground,
  // permission change) and a 5-minute staleness cap still run fully,
  // so external drift (permission revoked in Settings, OS clearing
  // pending notifications) is corrected promptly.
  String? _lastPlanSignature;
  DateTime? _lastReconcileAt;
  DateTime? _lastTokenFetchAt;
  String _identity = '';
  OverlayEntry? _banner;
  Timer? _bannerTimer;
  Timer? _debounce;
  List<FFScheduledNotification> _lastPlan = const [];

  /// Items that became due in the last minutes (kept across resyncs
  /// so in-app reminder generation racing a just-fired scheduled
  /// notification does not deliver a duplicate).
  List<FFScheduledNotification> _dueRecent = const [];
  final _recentImmediate = <String, DateTime>{};
  tz.Location? _location;

  void Function(String route, Map<String, dynamic> data)? onRoute;
  String? _pendingRoute;
  Map<String, dynamic> _pendingData = const {};

  bool categoryEnabled(String category) {
    if (category == 'calls') return true;
    final prefs = _store?.me?['notifPrefs'];
    if (prefs is Map && prefs[category] == false) return false;
    return true;
  }

  Set<String> get _disabledCategories => {
    for (final c in ffPushCategories)
      if (!categoryEnabled(c)) c,
  };

  bool get _soundOn {
    final ring = _store?.db['ringtonePrefs'];
    if (ring is Map && _store != null) {
      final key =
          '${_store!.isTrainer ? 'trainer' : 'user'}:${_store!.phone ?? 'device'}';
      final v = ring[key];
      if (v is Map && v['enabled'] == false) return false;
    }
    final sound = _store?.me?['soundPrefs'];
    if (sound is Map && sound['enabled'] == false) return false;
    return true;
  }

  bool get _vibrateOn {
    final sound = _store?.me?['soundPrefs'];
    return !(sound is Map && sound['vibrate'] == false);
  }

  void _updateStatus() {
    configured = permissionGranted && (localReady || firebaseConfigured);
    status = !localReady
        ? 'In-app push banners on'
        : permissionGranted
        ? (firebaseConfigured
              ? 'Device push notifications on'
              : 'Device notifications on · remote push connects with Firebase config')
        : 'Notifications off — enable FitFreaker in system Settings';
  }

  /// Call once after store load. Never throws. Permission is requested
  /// only when a session exists (signed-in moment), never on login UI.
  Future<void> init(FFStore store) async {
    _store = store;
    if (_started) {
      _flushPending();
      await resync();
      return;
    }
    _started = true;
    _identity = _currentIdentity();
    store.addListener(_onStoreChanged);
    await _initLocal();
    await _drainBackgroundInbox();
    await _drainTap();
    await _loadPersistedPlan();
    _recordDueScheduled();
    await resync();
    if (store.session != null) await _maybeRequestPermission();
    await _initFirebase();
    _flushPending();
  }

  String _currentIdentity() {
    final store = _store;
    if (store == null || store.session == null) return '';
    return '${store.role}:${store.phone ?? ''}';
  }

  void _onStoreChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () async {
      final identity = _currentIdentity();
      if (identity != _identity) {
        _identity = identity;
        if (identity.isNotEmpty) {
          await _maybeRequestPermission();
          _saveToken(token);
        }
      }
      await resync();
    });
  }

  /// App returned to foreground: refill schedule window, record due
  /// history, route any stashed tap, refresh APNs/FCM token.
  Future<void> onForeground() async {
    if (!_started) return;
    await _drainBackgroundInbox();
    await _drainTap();
    _recordDueScheduled();
    await resync(force: true);
    _flushPending();
    // onTokenRefresh already covers rotation; refetching the FCM
    // token on every foreground is a needless platform round-trip.
    final tokenStale =
        _lastTokenFetchAt == null ||
        DateTime.now().difference(_lastTokenFetchAt!) >
            const Duration(hours: 6);
    if (firebaseConfigured && tokenStale) {
      _lastTokenFetchAt = DateTime.now();
      try {
        token = await FirebaseMessaging.instance.getToken();
        _saveToken(token);
      } catch (_) {}
    }
  }

  Future<void> _initLocal() async {
    try {
      tz_data.initializeTimeZones();
      _location = _deviceLocation();
      tz.setLocalLocation(_location!);
    } catch (_) {}
    try {
      await _initLocalPlugin(
        _plugin,
        onResponse: (response) {
          final decoded = ffDecodePushPayload(response.payload);
          if (decoded != null) _route(decoded.data, decoded.route);
        },
      );
      localReady = true;
      await _refreshPermissionState();
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final decoded = ffDecodePushPayload(
          launch?.notificationResponse?.payload,
        );
        if (decoded != null) _route(decoded.data, decoded.route);
      }
    } catch (_) {
      localReady = false;
    }
    _updateStatus();
  }

  /// Best-effort IANA zone matching the device offset (no extra
  /// plugin). Asia/Kolkata preferred; resync on foreground corrects
  /// travel/DST drift.
  tz.Location _deviceLocation() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    try {
      final kolkata = tz.getLocation('Asia/Kolkata');
      if (kolkata.timeZone(now.millisecondsSinceEpoch).offset ==
          offset.inMilliseconds) {
        return kolkata;
      }
      for (final location in tz.timeZoneDatabase.locations.values) {
        if (location.timeZone(now.millisecondsSinceEpoch).offset ==
            offset.inMilliseconds) {
          return location;
        }
      }
    } catch (_) {}
    return tz.UTC;
  }

  Future<void> _refreshPermissionState() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        permissionGranted = await android.areNotificationsEnabled() ?? false;
        exactAlarmsGranted =
            await android.canScheduleExactNotifications() ?? false;
        return;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        final options = await ios.checkPermissions();
        permissionGranted = options?.isEnabled ?? false;
        exactAlarmsGranted = true; // iOS has no exact-alarm gate
      }
    } catch (_) {}
  }

  Future<void> _maybeRequestPermission() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('ff_push_perm_asked') == true) {
        await _refreshPermissionState();
        _updateStatus();
        return;
      }
      await prefs.setBool('ff_push_perm_asked', true);
    } catch (_) {}
    await requestPermission();
  }

  /// Request device permission (signed-in moment / test push).
  /// Denied is graceful: banner fallback + status line, no nagging.
  Future<bool> requestPermission() async {
    if (localReady) {
      try {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (android != null) {
          permissionGranted =
              await android.requestNotificationsPermission() ??
              permissionGranted;
          exactAlarmsGranted =
              await android.canScheduleExactNotifications() ?? false;
        } else {
          final ios = _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >();
          if (ios != null) {
            permissionGranted =
                await ios.requestPermissions(
                  alert: true,
                  badge: true,
                  sound: true,
                ) ??
                permissionGranted;
            exactAlarmsGranted = true;
          }
        }
      } catch (_) {}
    }
    if (firebaseConfigured) {
      try {
        final settings = await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
        permissionGranted =
            permissionGranted ||
            settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
        token = await FirebaseMessaging.instance.getToken();
        _saveToken(token);
      } catch (_) {}
    }
    _updateStatus();
    await resync(force: true);
    return permissionGranted;
  }

  Future<void> _initFirebase() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      firebaseConfigured = true;
    } catch (_) {
      // No GoogleService-Info.plist / google-services.json yet: local
      // device notifications above still work fully.
      firebaseConfigured = false;
      _updateStatus();
      return;
    }
    try {
      FirebaseMessaging.onBackgroundMessage(ffPushBackgroundHandler);
      final messaging = FirebaseMessaging.instance;
      // Foreground FCM is shown by us as a local device notification
      // (deliver), so the OS must not also present it.
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );
      if (_store?.session != null) {
        final settings = await messaging.getNotificationSettings();
        if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
          await requestPermission();
        } else {
          permissionGranted =
              permissionGranted ||
              settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;
        }
      }
      token = await messaging.getToken();
      _saveToken(token);
      messaging.onTokenRefresh.listen((t) {
        token = t;
        _saveToken(t);
      });
      FirebaseMessaging.onMessage.listen(_onForegroundMessage);
      FirebaseMessaging.onMessageOpenedApp.listen(_onOpenedMessage);
      final initial = await messaging.getInitialMessage();
      if (initial != null) _onOpenedMessage(initial);
    } catch (_) {
      firebaseConfigured = false;
    }
    _updateStatus();
  }

  void _saveToken(String? t) {
    final store = _store;
    if (store == null || t == null || t.isEmpty) return;
    final all = store.db['pushTokens'];
    final map = all is Map ? all.cast<String, dynamic>() : <String, dynamic>{};
    store.db['pushTokens'] = map;
    final key =
        '${store.isTrainer ? 'trainer' : 'user'}:${store.phone ?? 'device'}';
    final existing = map[key];
    if (existing is Map && existing['token'] == t) return;
    // Backend sender reads this row (role:phone -> token) for FCM v1.
    map[key] = {
      'token': t,
      'platform': defaultTargetPlatform.name,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    store.save();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      FirebaseMessaging.instance
          .getAPNSToken()
          .then((apns) {
            if (apns == null || apns.isEmpty) return;
            apnsToken = apns;
            final entry = map[key];
            if (entry is Map && entry['apnsToken'] != apns) {
              entry['apnsToken'] = apns;
              store.save();
            }
          })
          .catchError((_) {});
    }
  }

  void _onForegroundMessage(RemoteMessage m) {
    final data = m.data.cast<String, dynamic>();
    final title = m.notification?.title ?? '${data['title'] ?? 'FitFreaker'}';
    final body = m.notification?.body ?? '${data['body'] ?? ''}';
    _record(title, body, data);
    deliver(title: title, body: body, data: data);
  }

  void _onOpenedMessage(RemoteMessage m) {
    final data = m.data.cast<String, dynamic>();
    final title = m.notification?.title ?? '${data['title'] ?? ''}';
    _record(title, m.notification?.body ?? '${data['body'] ?? ''}', data);
    _route(data, '${data['route'] ?? ''}', title: title);
  }

  void _record(
    String title,
    String body,
    Map<String, dynamic> data, {
    String? dedupeKey,
    DateTime? at,
  }) {
    final store = _store;
    if (store == null || title.isEmpty || store.session == null) return;
    final remoteId = '${data['id'] ?? data['messageId'] ?? ''}';
    final exists = store
        .list('notifications')
        .any(
          (n) =>
              (dedupeKey != null && n['dedupeKey'] == dedupeKey) ||
              (remoteId.isNotEmpty &&
                  n['data'] is Map &&
                  '${(n['data'] as Map)['id'] ?? ''}' == remoteId),
        );
    if (exists) return;
    final category = ffPushCategory('${data['kind'] ?? ''}', title);
    store.addTo('notifications', <String, dynamic>{
      'toRole': store.isTrainer ? 'trainer' : 'user',
      'toClientPhone': store.phone,
      'title': _capText(title, 200),
      'body': _capText(body, 1000),
      'kind': category,
      'category': category,
      'route': ffSafePushRoute(
        '${data['route'] ?? ''}',
        category,
        trainer: store.isTrainer,
      ),
      'data': <String, dynamic>{
        for (final k in const ['kind', 'route', 'id', 'messageId', 'key'])
          if (data[k] != null) k: _capText('${data[k]}', 200),
      },
      if (dedupeKey != null) 'dedupeKey': dedupeKey,
      'push': true,
      'at': (at ?? DateTime.now()).toIso8601String(),
      'read': false,
    });
    store.save();
  }

  Future<void> _drainBackgroundInbox() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ff_push_inbox');
      if (raw == null || raw.isEmpty) return;
      await prefs.remove('ff_push_inbox');
      for (final e in (jsonDecode(raw) as List)) {
        if (e is Map) {
          _record(
            '${e['title'] ?? ''}',
            '${e['body'] ?? ''}',
            (e['data'] as Map? ?? const {}).cast<String, dynamic>(),
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _drainTap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = prefs.getString('ff_push_tap');
      if (payload == null) return;
      await prefs.remove('ff_push_tap');
      final decoded = ffDecodePushPayload(payload);
      if (decoded != null) _route(decoded.data, decoded.route);
    } catch (_) {}
  }

  void _route(Map<String, dynamic> data, String route, {String title = ''}) {
    final store = _store;
    final category = ffPushCategory('${data['kind'] ?? ''}', title);
    final target = ffSafePushRoute(
      route,
      category,
      trainer: store?.isTrainer ?? false,
    );
    if (onRoute == null || store?.session == null) {
      _pendingRoute = target;
      _pendingData = data;
      return;
    }
    onRoute!(target, data);
  }

  void _flushPending() {
    if (_pendingRoute != null && onRoute != null && _store?.session != null) {
      final r = _pendingRoute!;
      final d = _pendingData;
      _pendingRoute = null;
      onRoute!(r, d);
    }
  }

  /// Immediate device notification for an event generated while the
  /// app is alive. Falls back to the in-app banner + tone only when
  /// the device notification cannot be shown (permission denied /
  /// plugin unavailable), so Mahesh always sees it exactly once.
  void deliver({
    required String title,
    required String body,
    Map<String, dynamic> data = const {},
    bool force = false,
  }) {
    final category = ffPushCategory('${data['kind'] ?? ''}', title);
    if (!force && !categoryEnabled(category)) return;
    final now = DateTime.now();
    // A scheduled device notification for this same reminder is
    // firing now (phase2 in-app generation races it): don't double.
    final scheduledNow = [
      ..._lastPlan,
      ..._dueRecent,
    ].any((e) => e.title == title && e.at.difference(now).inMinutes.abs() <= 4);
    if (scheduledNow && localReady && permissionGranted && !force) return;
    final dedupe = '$category|$title|$body';
    final last = _recentImmediate[dedupe];
    if (last != null && now.difference(last).inSeconds < 5 && !force) {
      return;
    }
    _recentImmediate[dedupe] = now;

    if (localReady && permissionGranted) {
      final route = ffSafePushRoute(
        '${data['route'] ?? ''}',
        category,
        trainer: _store?.isTrainer ?? false,
      );
      final payload = jsonEncode(<String, dynamic>{
        'ff': 1,
        'kind': category,
        'route': route,
        'title': _capText(title, 200),
        'body': _capText(body, 1000),
        if (data['id'] != null) 'id': _capText('${data['id']}', 200),
        if (data['key'] != null) 'key': _capText('${data['key']}', 200),
      });
      _plugin
          .show(
            id: ffNotificationId(
              'now|$dedupe|${now.millisecondsSinceEpoch ~/ 5000}',
            ),
            title: title,
            body: body,
            notificationDetails: _detailsFor(
              category,
              body,
              sound: _soundOn || force,
              vibrate: _vibrateOn,
            ),
            payload: payload,
          )
          .catchError((_) {
            _bannerFallback(title, body, category, data, force: force);
          });
      return;
    }
    _bannerFallback(title, body, category, data, force: force);
  }

  void _bannerFallback(
    String title,
    String body,
    String category,
    Map<String, dynamic> data, {
    bool force = false,
  }) {
    if (_vibrateOn) {
      final pattern = _vibrateMs[category] ?? const [50];
      var delay = 0;
      for (var i = 0; i < pattern.length; i += 2) {
        final at = delay;
        Timer(Duration(milliseconds: at), () => HapticFeedback.vibrate());
        delay += pattern[i] + (i + 1 < pattern.length ? pattern[i + 1] : 0);
      }
    }
    if (_soundOn || force) SystemSound.play(SystemSoundType.alert);
    _showBanner(title, body, category, data);
  }

  void _showBanner(
    String title,
    String body,
    String category,
    Map<String, dynamic> data,
  ) {
    // deliver() can be reached during build (reminder generation,
    // store notify): inserting an OverlayEntry then throws
    // "setState() called during build" and red-screens the app.
    // Always insert after the current frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _insertBanner(title, body, category, data);
    });
  }

  void _insertBanner(
    String title,
    String body,
    String category,
    Map<String, dynamic> data,
  ) {
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) return;
    _bannerTimer?.cancel();
    _banner?.remove();
    _banner = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.of(context).padding.top + 8,
        left: 12,
        right: 12,
        child: Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: () {
              _dismissBanner();
              _route(data, '${data['route'] ?? ''}', title: title);
            },
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: FFColors.surface,
                borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                border: Border.all(color: FFColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: FFColors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      ffPushIcon(category),
                      size: 19,
                      color: FFColors.onAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: FFDesign.textBody,
                            fontWeight: FontWeight.w800,
                            height: 20 / 15,
                          ),
                        ),
                        if (body.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              body,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: FFColors.muted,
                                fontSize: FFDesign.textBody,
                                height: 19 / 14,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${ffPushCategoryLabel[category]} · Push · tap to open',
                            style: const TextStyle(
                              color: FFColors.accent2,
                              fontSize: FFDesign.textCaption,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: _dismissBanner,
                    child: const Icon(
                      LucideIcons.x,
                      size: 18,
                      color: FFColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_banner!);
    _bannerTimer = Timer(const Duration(seconds: 6), _dismissBanner);
  }

  void _dismissBanner() {
    _bannerTimer?.cancel();
    final banner = _banner;
    _banner = null;
    if (banner == null) return;
    // Removing an OverlayEntry during build throws the same way
    // inserting one does — defer to after the frame.
    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => banner.remove());
    } else {
      banner.remove();
    }
  }

  // ---- scheduled local notifications: resync from store state ----

  /// Rebuild the schedule from current store state and reconcile with
  /// the OS: ticked meals / taken doses / cancelled bookings / sign-
  /// out cancel their pending notifications; new/changed ones are
  /// (re)scheduled with stable ids. Safe to call often (diffed).
  Future<void> resync({bool force = false}) async {
    final store = _store;
    if (store == null || !localReady) return;
    if (_resyncing) {
      _resyncQueued = true;
      _resyncQueuedForce = _resyncQueuedForce || force;
      return;
    }
    _resyncing = true;
    try {
      _recordDueScheduled();
      final plan = ffBuildNotificationPlan(
        store.db,
        role: store.session == null ? null : store.role,
        phone: store.phone,
        myName: store.myName,
        now: DateTime.now(),
        disabledCategories: _disabledCategories,
      );
      // Everything that changes what the OS should hold: the items
      // themselves (payload carries title/body/route/time) plus the
      // sound/vibrate presentation flags.
      final signature = [
        _soundOn,
        _vibrateOn,
        for (final item in plan)
          '${item.id}:${item.payload.length}:${item.payload}',
      ].join('\n');
      final reconciledRecently =
          _lastReconcileAt != null &&
          DateTime.now().difference(_lastReconcileAt!) <
              const Duration(minutes: 5);
      if (!force && signature == _lastPlanSignature && reconciledRecently) {
        return;
      }
      final planChanged = signature != _lastPlanSignature;
      await _refreshPermissionState();
      final cutoff = DateTime.now().subtract(const Duration(minutes: 10));
      _dueRecent = [
        for (final e in [..._dueRecent, ..._lastPlan])
          if (e.at.isAfter(cutoff) && !e.at.isAfter(DateTime.now())) e,
      ];
      _lastPlan = plan;
      if (planChanged) await _persistPlan(plan);
      final pending = await _plugin.pendingNotificationRequests();
      final diff = ffDiffScheduled({
        for (final p in pending) p.id: p.payload,
      }, plan);
      for (final id in diff.cancelIds) {
        try {
          await _plugin.cancel(id: id);
        } catch (_) {}
      }
      // Exact when Android allows it; inexact fallback otherwise
      // (SCHEDULE_EXACT_ALARM not granted — never nag with settings).
      final mode = exactAlarmsGranted
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      for (final item in diff.schedule) {
        try {
          await _plugin.zonedSchedule(
            id: item.id,
            title: item.title,
            body: item.body,
            scheduledDate: tz.TZDateTime.from(item.at, _location ?? tz.local),
            notificationDetails: _detailsFor(
              item.category,
              item.body,
              sound: _soundOn,
              vibrate: _vibrateOn,
            ),
            androidScheduleMode: mode,
            payload: item.payload,
          );
        } catch (_) {
          // Exact-alarm revoked between check and schedule: retry
          // inexact so the reminder still lands (approx. time).
          try {
            await _plugin.zonedSchedule(
              id: item.id,
              title: item.title,
              body: item.body,
              scheduledDate: tz.TZDateTime.from(item.at, _location ?? tz.local),
              notificationDetails: _detailsFor(
                item.category,
                item.body,
                sound: _soundOn,
                vibrate: _vibrateOn,
              ),
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: item.payload,
            );
          } catch (e) {
            if (kDebugMode) {
              debugPrint(
                'FF_PUSH schedule failed id=${item.id} '
                'at=${item.at} error=$e',
              );
            }
          }
        }
      }
      _lastPlanSignature = signature;
      _lastReconcileAt = DateTime.now();
      _updateStatus();
      _flushPending();
      if (kDebugMode) {
        // Simulator verification: OS pending count after reconcile.
        final after = await _plugin.pendingNotificationRequests();
        debugPrint(
          'FF_PUSH pending=${after.length} planned=${plan.length} '
          'granted=$permissionGranted localReady=$localReady '
          'firebase=$firebaseConfigured '
          'fcmToken=${token != null && token!.isNotEmpty} '
          'apnsToken=${apnsToken != null && apnsToken!.isNotEmpty}',
        );
      }
    } catch (_) {
      // Scheduling must never crash the app.
    } finally {
      _resyncing = false;
      if (_resyncQueued) {
        _resyncQueued = false;
        final queuedForce = _resyncQueuedForce;
        _resyncQueuedForce = false;
        await resync(force: queuedForce);
      }
    }
  }

  Future<void> _persistPlan(List<FFScheduledNotification> plan) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'ff_push_plan_v1',
        jsonEncode(plan.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _loadPersistedPlan() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('ff_push_plan_v1');
      if (raw == null || raw.isEmpty) return;
      _lastPlan = (jsonDecode(raw) as List)
          .map(FFScheduledNotification.fromJson)
          .whereType<FFScheduledNotification>()
          .toList();
    } catch (_) {}
  }

  /// Scheduled notifications that fired (lock screen / background)
  /// still belong in the bell history: record due ones from the last
  /// plan, deduped against phase2's in-app generation.
  void _recordDueScheduled() {
    final store = _store;
    if (store == null || store.session == null) return;
    final now = DateTime.now();
    final who = '${store.role}:${store.phone ?? ''}|';
    for (final item in [..._lastPlan, ..._dueRecent]) {
      if (!item.key.startsWith(who)) continue;
      if (item.at.isAfter(now)) continue;
      if (now.difference(item.at).inHours > 24) continue;
      _record(
        item.title,
        item.body,
        {'kind': item.category, 'route': item.route, 'key': item.key},
        dedupeKey: item.dedupeKey,
        at: item.at,
      );
    }
  }

  /// Legacy custom reminder API: persisted in store, picked up by the
  /// planner as a real scheduled device notification.
  void scheduleReminder({
    required String id,
    required DateTime at,
    required String title,
    required String body,
    String kind = 'reminders',
  }) {
    final store = _store;
    if (store == null) return;
    final all = store.db['scheduledReminders'];
    final list = all is List ? all : <dynamic>[];
    store.db['scheduledReminders'] = list;
    list.removeWhere((e) => e is Map && e['id'] == id);
    list.add({
      'id': id,
      'at': at.toIso8601String(),
      'title': title,
      'body': body,
      'kind': kind,
      'role': store.isTrainer ? 'trainer' : 'user',
      'phone': store.phone,
    });
    store.save();
    resync();
  }

  void cancelReminder(String id) {
    final list = _store?.db['scheduledReminders'];
    if (list is List) {
      list.removeWhere((e) => e is Map && e['id'] == id);
      _store?.save();
    }
    resync();
  }

  void cancelAllTimers() {
    _bannerTimer?.cancel();
    _debounce?.cancel();
  }

  /// Test push (existing settings card): permission + a real device
  /// notification now. On Android this explicit action also offers
  /// the exact-alarm grant screen if exact timing is not yet allowed.
  Future<void> sendTestPush() async {
    await requestPermission();
    if (localReady && !exactAlarmsGranted) {
      try {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        final granted = await android?.requestExactAlarmsPermission();
        if (granted == true) {
          exactAlarmsGranted = true;
          await resync();
        }
      } catch (_) {}
    }
    const title = 'Test push — FitFreaker';
    const body =
        'All notifications are push: plans, messages, calls, bookings, payments, reminders and expiry.';
    const data = <String, dynamic>{'kind': 'general'};
    _record(title, body, data);
    deliver(title: title, body: body, data: data, force: true);
  }
}
