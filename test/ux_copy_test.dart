import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/app/ux_copy.dart';
import 'package:fitfreaker/features/notifications/push_service.dart';

void main() {
  final day = DateTime(2027, 1, 1);

  test('first name + greeting personalised, TEST names fall back', () {
    expect(ffFirstName('Mahesh Maramreddy'), 'Mahesh');
    expect(ffFirstName('TEST Client 1'), '');
    expect(ffFirstName(''), '');
    expect(
      ffGreeting(DateTime(2027, 1, 1, 8), 'Mahesh'),
      contains('Good morning, Mahesh'),
    );
    expect(
      ffGreeting(DateTime(2027, 1, 1, 8), 'Mahesh', goal: 'Lose fat'),
      contains('Lose fat'),
    );
    expect(
      ffGreeting(DateTime(2027, 1, 1, 20), null),
      contains('Good evening'),
    );
  });

  test('every notification kind: no emoji, short title, route set', () {
    final emoji = RegExp(
      r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]',
      unicode: true,
    );
    for (final kind in FFNotifyKind.values) {
      for (var d = 0; d < 7; d++) {
        final c = ffNotifyCopy(
          kind,
          day: day.add(Duration(days: d)),
          name: 'Mahesh',
          trainerName: 'Yedhu',
          clientName: 'Asha',
          workoutTitle: 'Push Day',
          mealTitle: 'Meal 2',
          count: 5,
          daysLeft: 3,
          occasion: 'Diwali',
        );
        expect(c.title.length, lessThanOrEqualTo(48), reason: '$kind title');
        expect(c.body, isNotEmpty, reason: '$kind body');
        expect(
          emoji.hasMatch(c.title + c.body),
          isFalse,
          reason: '$kind emoji',
        );
        expect(ffAllowedPushRoutes, contains(c.route), reason: '$kind route');
        expect(
          c.body.toLowerCase(),
          isNot(contains('skipping again')),
          reason: '$kind guilt',
        );
      }
    }
  });

  test('variations rotate daily, stable within a day', () {
    final bodies = {
      for (var d = 0; d < 5; d++)
        ffNotifyCopy(
          FFNotifyKind.morning,
          day: day.add(Duration(days: d)),
          name: 'Mahesh',
        ).body,
    };
    expect(bodies.length, greaterThan(2));
    expect(
      ffNotifyCopy(FFNotifyKind.morning, day: day, name: 'Mahesh').body,
      ffNotifyCopy(FFNotifyKind.morning, day: day, name: 'Mahesh').body,
    );
  });

  test('fallbacks never leak placeholders', () {
    for (final kind in FFNotifyKind.values) {
      final c = ffNotifyCopy(kind, day: day);
      expect(c.title + c.body, isNot(contains('{name}')), reason: '$kind');
      expect(c.title + c.body, isNot(contains('null')), reason: '$kind');
    }
  });

  test('EOD summary uses actual data only', () {
    final full = ffEodSummary(
      day: day,
      name: 'Mahesh',
      workoutDone: true,
      workoutTitle: 'Push Day',
      exercisesDone: 6,
      workoutMinutes: 45,
      mealsDone: 4,
      mealsPlanned: 5,
      kcal: 1800,
      waterMl: 2000,
    );
    expect(full.body, contains('Push Day completed'));
    expect(full.body, contains('4 of 5 planned meals'));
    expect(full.body, contains('2 L logged'));
    final empty = ffEodSummary(day: day, name: 'Mahesh');
    expect(empty.body, contains('Nothing logged'));
    expect(empty.body, isNot(contains('kcal')));
    final pending = ffEodSummary(day: day, workoutDone: false);
    expect(pending.body, contains('fresh chance'));
  });

  test('planner: morning, water, EOD, weekly scheduled personalised', () {
    final plan = ffBuildNotificationPlan(
      {
        'accounts': [
          {
            'phone': '9999900001',
            'role': 'user',
            'name': 'Mahesh',
            'goal': 'Lose fat',
            'createdAt': '2026-06-01T09:00:00',
            'waterTargetMl': 3000,
          },
        ],
        'dietPlans': [
          {
            'clientPhone': '9999900001',
            'active': true,
            'meals': [
              {'slot': 'Breakfast', 'time': '08:00', 'name': 'Idli'},
            ],
          },
        ],
        'mealLogs': <String, dynamic>{},
        'water': {'9999900001|2027-01-01': 500},
        'workoutPlans': [
          {
            'clientPhone': '9999900001',
            'date': '2027-01-01',
            'title': 'Push Day',
            'active': true,
          },
        ],
        'workoutSessions': <dynamic>[],
        'bookings': <dynamic>[],
        'enrollments': <dynamic>[],
        'scheduledReminders': <dynamic>[],
      },
      role: 'user',
      phone: '9999900001',
      myName: 'Mahesh',
      now: DateTime(2027, 1, 1, 6),
    );
    final keys = plan.map((e) => e.key).toList();
    expect(keys.any((k) => k.contains('morning|2027-01-01')), isTrue);
    expect(keys.any((k) => k.contains('newyear|2027')), isTrue);
    expect(keys.any((k) => k.contains('water|2027-01-01|11')), isTrue);
    expect(keys.any((k) => k.contains('eod|2027-01-01')), isTrue);
    expect(keys.any((k) => k.contains('weekly|')), isTrue);
    final morning = plan.firstWhere(
      (e) => e.key.contains('morning|2027-01-01'),
    );
    expect(morning.title, contains('Mahesh'));
    expect(morning.route, 'home');
    final eod = plan.firstWhere((e) => e.key.contains('eod|'));
    expect(eod.body, contains('fresh chance')); // planned, not done
    expect(eod.body, contains('0 of 1 planned meals'));
    // No duplicate keys, cap respected.
    expect(keys.toSet().length, keys.length);
    expect(plan.length, lessThanOrEqualTo(58));
  });

  test('planner: disabled summary/motivation categories honoured', () {
    final plan = ffBuildNotificationPlan(
      {'accounts': <dynamic>[]},
      role: 'user',
      phone: '9999900001',
      myName: 'Mahesh',
      now: DateTime(2027, 1, 1, 6),
      disabledCategories: const {'motivation', 'summary'},
    );
    expect(plan.where((e) => e.category == 'motivation'), isEmpty);
    expect(plan.where((e) => e.category == 'summary'), isEmpty);
  });

  test('trainer morning copy is role-specific', () {
    final c = ffNotifyCopy(
      FFNotifyKind.morning,
      day: day,
      name: 'Yedhu',
      trainer: true,
    );
    expect(c.route, 'trainer-home');
    expect(c.body.toLowerCase(), contains('client'));
  });
}
