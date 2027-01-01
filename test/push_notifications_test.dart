import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/features/notifications/push_service.dart';

Map<String, dynamic> _db() => <String, dynamic>{
  'dietPlans': [
    {
      'clientPhone': '9999900001',
      'active': true,
      'startDate': '2026-12-28',
      'endDate': '2027-01-26',
      'meals': [
        {'slot': 'Lunch', 'time': '13:00', 'name': 'Roti + Dal'},
        {'slot': 'Breakfast', 'time': '08:00', 'name': 'Idli'},
      ],
      'supplements': [
        {
          'id': 'zinc',
          'name': 'Zinc',
          'dose': '1 tablet',
          'when': 'After food',
          'times': ['21:00'],
          'active': true,
          'days': ['Wed', 'Thu'],
          'startDate': '2026-12-30',
          'endDate': '2026-12-31',
        },
      ],
    },
  ],
  'medications': [
    {
      'id': 'med1',
      'phone': '9999900001',
      'name': 'Vitamin D',
      'dose': '1',
      'when': 'With food',
      'times': ['09:30'],
      'days': ['Thu'],
      'active': true,
      'startDate': '2026-12-01',
      'endDate': '2027-01-31',
    },
  ],
  'mealLogs': <String, dynamic>{},
  'medicationLogs': <dynamic>[],
  'workoutPlans': [
    {
      'clientPhone': '9999900001',
      'date': '2026-12-31',
      'title': 'Push Day',
      'active': true,
    },
  ],
  'workoutSessions': <dynamic>[],
  'bookings': [
    {
      'id': 'b1',
      'clientPhone': '9999900001',
      'userName': 'Mahesh',
      'trainerName': 'Yedhu Murali',
      'date': '2027-01-02',
      'slot': '06:00 AM',
      'status': 'confirmed',
      'gymName': 'TEST Gym',
    },
    {
      'id': 'b2',
      'clientPhone': '9999900001',
      'date': '2027-01-03',
      'slot': '07:00 AM',
      'status': 'cancelled',
    },
  ],
  'enrollments': [
    {
      'id': 'e1',
      'clientPhone': '9999900001',
      'trainerName': 'Yedhu Murali',
      'expiry': '2027-01-05',
      'status': 'active',
    },
  ],
  'scheduledReminders': <dynamic>[],
};

// Wed 2026-12-30 07:00 — before Meal 1.
final _now = DateTime(2026, 12, 30, 7);

List<FFScheduledNotification> _plan(
  Map<String, dynamic> db, {
  String role = 'user',
  String? phone = '9999900001',
  String myName = 'Mahesh',
  Set<String> disabled = const {},
}) => ffBuildNotificationPlan(
  db,
  role: role,
  phone: phone,
  myName: myName,
  now: _now,
  disabledCategories: disabled,
);

void main() {
  test('clock parsing incl AM/PM slots', () {
    expect(ffParseClock('08:00'), (8, 0));
    expect(ffParseClock('06:00 AM'), (6, 0));
    expect(ffParseClock('06:30 PM'), (18, 30));
    expect(ffParseClock('12:00 AM'), (0, 0));
    expect(ffParseClock('12:00 PM'), (12, 0));
    expect(ffParseClock('25:00'), isNull);
    expect(ffParseClock(''), isNull);
  });

  test('meal time + 1h follow-up scheduled, renamed Meal 1/2', () {
    final plan = _plan(_db());
    final meal = plan.where((e) => e.key.endsWith('meal|2026-12-30|Meal 1'));
    expect(meal.length, 1);
    expect(meal.first.at, DateTime(2026, 12, 30, 8));
    expect(meal.first.title, 'Meal 1 time');
    expect(meal.first.body, contains('Idli'));
    expect(meal.first.route, 'diet');
    final follow = plan.where(
      (e) => e.key.endsWith('meal1h|2026-12-30|Meal 1'),
    );
    expect(follow.length, 1);
    expect(follow.first.at, DateTime(2026, 12, 30, 9));
    expect(plan.any((e) => e.key.endsWith('meal|2026-12-30|Meal 2')), isTrue);
    // Next days refill too (horizon), soonest first, capped for iOS.
    expect(plan.length, lessThanOrEqualTo(58));
    for (var i = 1; i < plan.length; i++) {
      expect(
        plan[i].at.isAfter(plan[i - 1].at) ||
            plan[i].at.isAtSameMomentAs(plan[i - 1].at),
        isTrue,
      );
    }
  });

  test('ticked meal cancels main + follow-up on resync plan', () {
    final db = _db();
    (db['mealLogs'] as Map)['9999900001|2026-12-30|Idli'] = {'kind': 'planned'};
    final plan = _plan(db);
    expect(plan.any((e) => e.key.contains('|2026-12-30|Meal 1')), isFalse);
    // Tomorrow's same meal still scheduled.
    expect(plan.any((e) => e.key.endsWith('meal|2026-12-31|Meal 1')), isTrue);
  });

  test('supplement/medication days, start-end and taken respected', () {
    final plan = _plan(_db());
    // Zinc Wed+Thu within 30-31 Dec only.
    expect(plan.where((e) => e.key.contains('supp|')).length, 2);
    // Vitamin D Thu only.
    final meds = plan.where((e) => e.key.contains('med|')).toList();
    expect(meds.every((e) => e.at.weekday == DateTime.thursday), isTrue);
    expect(meds.first.at, DateTime(2026, 12, 31, 9, 30));

    final db = _db();
    (db['medicationLogs'] as List).add({
      'medId': 'zinc',
      'date': '2026-12-30',
      'time': '21:00',
      'taken': true,
    });
    final after = _plan(db);
    expect(after.any((e) => e.key.contains('supp|2026-12-30')), isFalse);
    expect(after.any((e) => e.key.contains('supp|2026-12-31')), isTrue);
  });

  test('session eve + 1h reminders, cancelled booking skipped', () {
    final plan = _plan(_db());
    final eve = plan.where((e) => e.key.endsWith('session-eve|b1'));
    expect(eve.length, 1);
    expect(eve.first.at, DateTime(2027, 1, 1, 18));
    final hour = plan.where((e) => e.key.endsWith('session-1h|b1'));
    expect(hour.first.at, DateTime(2027, 1, 2, 5));
    expect(plan.any((e) => e.key.contains('b2')), isFalse);
  });

  test('package expiry 3d/1d/day-of at 9am; workout day 7am', () {
    final plan = _plan(_db());
    final expiry = plan.where((e) => e.key.contains('expiry|e1|')).toList();
    expect(expiry.map((e) => e.at), [
      DateTime(2027, 1, 2, 9),
      DateTime(2027, 1, 4, 9),
      DateTime(2027, 1, 5, 9),
    ]);
    final workout = plan.where((e) => e.key.endsWith('workout|2026-12-31'));
    expect(workout.first.at, DateTime(2026, 12, 31, 7));

    final db = _db();
    (db['workoutSessions'] as List).add({
      'clientPhone': '9999900001',
      'date': '2026-12-31',
    });
    expect(_plan(db).any((e) => e.key.contains('workout|')), isFalse);
  });

  test('trainer gets own session + client expiry, no meals', () {
    final plan = _plan(
      _db(),
      role: 'trainer',
      phone: '9999910001',
      myName: 'Yedhu Murali',
    );
    expect(plan.any((e) => e.key.contains('meal|')), isFalse);
    expect(plan.any((e) => e.key.endsWith('session-1h|b1')), isTrue);
    expect(
      plan.any(
        (e) =>
            e.key.contains('expiry|e1|') && e.title.contains('Client package'),
      ),
      isTrue,
    );
    // Another trainer sees none of the client data — only their own
    // personal morning motivation.
    final other = _plan(
      _db(),
      role: 'trainer',
      phone: '9999910002',
      myName: 'Someone Else',
    );
    expect(other.every((e) => e.category == 'motivation'), isTrue);
    expect(other.any((e) => e.key.contains('session')), isFalse);
    expect(other.any((e) => e.key.contains('expiry')), isFalse);
  });

  test('signed out / disabled category / legacy reminder', () {
    expect(_plan(_db(), phone: null), isEmpty);
    final noReminders = _plan(_db(), disabled: {'reminders'});
    expect(noReminders.any((e) => e.category == 'reminders'), isFalse);
    expect(noReminders.any((e) => e.category == 'bookings'), isTrue);

    final db = _db();
    (db['scheduledReminders'] as List).add({
      'id': 'r1',
      'at': '2026-12-30T10:00:00',
      'title': 'Check-in',
      'body': 'Send progress photo',
      'kind': 'reminders',
      'role': 'user',
      'phone': '9999900001',
    });
    expect(_plan(db).any((e) => e.key.endsWith('custom|r1')), isTrue);
  });

  test('stable ids, dedupe and diff cancel/schedule', () {
    final a = _plan(_db());
    final b = _plan(_db());
    expect(a.map((e) => e.id), b.map((e) => e.id));
    expect(a.map((e) => e.id).toSet().length, a.length);
    expect(ffNotificationId('x'), ffNotificationId('x'));
    expect(ffNotificationId('x'), greaterThan(0));

    // Everything already pending with same payload: no work.
    final pending = {for (final e in a) e.id: e.payload};
    var diff = ffDiffScheduled(pending, a);
    expect(diff.cancelIds, isEmpty);
    expect(diff.schedule, isEmpty);

    // Meal ticked: its two ids cancel, nothing else reschedules.
    final db = _db();
    (db['mealLogs'] as Map)['9999900001|2026-12-30|Meal 1'] = {'kind': 'x'};
    final afterTick = _plan(db);
    diff = ffDiffScheduled(pending, afterTick);
    final mealIds = a
        .where((e) => e.key.contains('|2026-12-30|Meal 1'))
        .map((e) => e.id)
        .toSet();
    expect(diff.cancelIds.toSet(), mealIds);
    // Only newly-in-window items (cap refill) may schedule, plus
    // today's EOD summary whose meal count legitimately changed.
    expect(
      diff.schedule.every(
        (e) => !pending.containsKey(e.id) || e.key.contains('eod|'),
      ),
      isTrue,
    );

    // Foreign pending notifications are never cancelled.
    diff = ffDiffScheduled({424242: 'other-app'}, const []);
    expect(diff.cancelIds, isEmpty);
    // Signed out: all of ours cancel.
    diff = ffDiffScheduled(pending, const []);
    expect(diff.cancelIds.toSet(), pending.keys.toSet());
  });

  test('payload round-trips route for tap handling', () {
    final item = _plan(_db()).first;
    final decoded = ffDecodePushPayload(item.payload);
    expect(decoded?.route, item.route);
    expect(decoded?.data['kind'], item.category);
    expect(ffDecodePushPayload('not json'), isNull);
    expect(ffDecodePushPayload(null), isNull);
  });
}
