import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/app/phase2.dart';
import 'package:fitfreaker/data/store.dart';

void main() {
  test('medical parser keeps direct values and lab ranges', () {
    final v = p2ParseReportText(
      'HbA1c 6.1 % 4.2 - 5.7\nTotal Cholesterol 148 mg/dl < 200\nHIV Negative',
    );
    expect(v.length, 3);
    expect(p2Status(v[0]), 'High');
    expect(p2Status(v[1]), 'Normal');
    expect(v[2]['textValue'], 'Negative');
  });
  test('meals renamed Meal 1 Meal 2 in time order', () {
    final m = p2Meals({
      'meals': [
        {'slot': 'Lunch', 'time': '13:00', 'name': 'Dal'},
        {'slot': 'Breakfast', 'time': '08:00', 'name': 'Idli'},
      ],
    });
    expect(m.map((e) => e['slot']), ['Meal 1', 'Meal 2']);
  });
  test('trainer plan replaces own plan', () {
    final s = FFStore();
    s.db['dietPlans'] = [
      {'clientPhone': '9', 'origin': 'self', 'active': true, 'title': 'Mine'},
    ];
    p2ReplaceOwn(s, 'diet', '9');
    expect(s.list('dietPlans').first['replaced'], true);
  });
  test('AI values direct read-only normalise', () {
    final v = p2NormaliseAiValues([
      {
        'name': 'HbA1c',
        'displayValue': '6.10',
        'value': 6.1,
        'unit': '%',
        'low': 4.2,
        'high': 5.7,
        'rangeText': '4.2 - 5.7',
        'category': 'Diabetes',
        'sourcePage': 'Page 20',
      },
    ]);
    expect(v.first['displayValue'], '6.10');
    expect(p2Status(v.first), 'High');
  });

  test('meal reminder at trainer time plus 1h followup, ticked suppressed', () {
    final s = FFStore();
    s.ensureAccount('9999900001', 'user');
    s.db['session'] = {'phone': '9999900001', 'role': 'user'};
    s.db['dietPlans'] = [
      {
        'clientPhone': '9999900001',
        'active': true,
        'meals': [
          {'slot': 'Breakfast', 'time': '08:00', 'name': 'Idli'},
        ],
        'supplements': [
          {
            'id': 'zinc',
            'name': 'Zinc',
            'dose': '15 mg',
            'when': 'After food',
            'times': ['09:00'],
            'days': ['Wed'],
          },
        ],
      },
    ];
    s.db['medications'] = [
      {
        'id': 'med1',
        'phone': '9999900001',
        'name': 'Vitamin D',
        'dose': '1',
        'when': 'With food',
        'times': ['09:30'],
        'days': ['Thu'],
        'active': true,
      },
    ];
    // Wed 2026-12-30 09:05: meal + followup + zinc due, med (Thu) not
    p2GenerateDueReminders(s, at: DateTime(2026, 12, 30, 9, 5));
    final keys = s.list('notifications').map((n) => n['dedupeKey']).toList();
    expect(keys, contains('meal|2026-12-30|Meal 1'));
    expect(keys, contains('meal1h|2026-12-30|Meal 1'));
    expect(keys, contains('supp|2026-12-30|zinc|09:00'));
    expect(keys.any((k) => '$k'.startsWith('med|')), isFalse);
    // dedupe
    p2GenerateDueReminders(s, at: DateTime(2026, 12, 30, 9, 10));
    expect(s.list('notifications').length, 3);
    // ticked meal on another day: no meal reminders
    final s2 = FFStore();
    s2.ensureAccount('9999900001', 'user');
    s2.db['session'] = {'phone': '9999900001', 'role': 'user'};
    s2.db['dietPlans'] = s.db['dietPlans'];
    s2.mapOf('mealLogs')['9999900001|2026-12-30|Idli'] = {'kind': 'planned'};
    p2GenerateDueReminders(s2, at: DateTime(2026, 12, 30, 9, 5));
    expect(
      s2
          .list('notifications')
          .any((n) => '${n['dedupeKey']}'.startsWith('meal')),
      isFalse,
    );
  });
}
