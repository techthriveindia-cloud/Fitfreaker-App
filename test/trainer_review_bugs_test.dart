import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/trainer_app.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/data/store.dart';

// Review bugs 13/16/17/18 (trainer side), 2026-12-30.
FFStore trainerStore() {
  final s = FFStore();
  final me = s.ensureAccount('9999910001', 'trainer');
  me['name'] = 'TEST Trainer 1';
  me['onboarded'] = true;
  s.db['session'] = {'phone': '9999910001', 'role': 'trainer'};
  final client = s.ensureAccount('9999900001', 'user');
  client['name'] = 'TEST User';
  client['onboarded'] = true;
  s.addTo('enrollments', {
    'id': 'test-enroll',
    'clientPhone': '9999900001',
    'trainerPhone': '9999910001',
    'trainerName': 'TEST Trainer 1',
    'dummySeed': true,
  });
  return s;
}

String key(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> dietPlan() => {
  'clientPhone': '9999900001',
  'assignedName': 'TEST User',
  'assignedBy': 'TEST Trainer 1',
  'dummySeed': true,
  'title': 'High-protein plan',
  'version': 1,
  'active': true,
  'startDate': key(DateTime.now()),
  'endDate': key(DateTime.now().add(const Duration(days: 29))),
  'meals': [
    {
      'slot': 'Breakfast', // legacy name must render as Meal 1
      'time': '08:00',
      'name': 'Idli + Sambar',
      'kcal': 330,
      'protein': 11,
      'carbs': 58,
      'fat': 5,
    },
    {
      'slot': 'Meal 2',
      'time': '13:00',
      'name': 'Roti + Dal',
      'kcal': 520,
      'protein': 19,
      'carbs': 78,
      'fat': 14,
    },
  ],
  'supplements': <dynamic>[],
};

Future<void> pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() async => t.pumpWidget(const SizedBox.shrink()));
  await t.pumpWidget(MaterialApp(theme: ffTheme(), home: w));
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('13: supplements have start/end dates and save them', (t) async {
    final s = trainerStore();
    await pump(t, TrainerDietBuilderPage(store: s));
    // Tall viewport (after pump, which sets 390x844): the whole
    // builder incl. supplement date fields builds in the lazy ListView.
    t.view.physicalSize = const Size(390, 3400);
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byType(TextField).first, 'Review plan');
    await t.scrollUntilVisible(
      find.textContaining('SUPPLEMENTS'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Add medication / supplement'), findsOneWidget);
    // Date fields are per-supplement: add one, then they must show.
    await t.scrollUntilVisible(
      find.text('Vitamin D'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Vitamin D'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Start date'), findsWidgets);
    expect(find.text('End date'), findsWidgets);
    await t.scrollUntilVisible(
      find.text('Save & assign diet plan'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Save & assign diet plan'));
    await t.pump(const Duration(milliseconds: 600));
    final plan = s.list('dietPlans').last;
    final supps = (plan['supplements'] as List).cast<Map>();
    expect(supps, isNotEmpty);
    for (final supp in supps) {
      expect(
        '${supp['startDate']}'.length,
        greaterThanOrEqualTo(10),
        reason: '${supp['name']} startDate',
      );
      expect(
        '${supp['endDate']}'.length,
        greaterThanOrEqualTo(10),
        reason: '${supp['name']} endDate',
      );
      expect(
        '${supp['endDate']}'.compareTo('${supp['startDate']}'),
        greaterThanOrEqualTo(0),
      );
    }
  });

  testWidgets('16: diet monitor Meal 1 + time, photo tap enlarges', (t) async {
    final s = trainerStore();
    s.addTo('dietPlans', dietPlan());
    const png =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=';
    s.db['mealLogs'] = {
      '9999900001|${key(DateTime.now())}|Breakfast': {
        'name': 'Idli + Sambar',
        'source': 'ai_photo',
        'photo': png,
        'kcal': 330,
        'protein': 11,
        'carbs': 58,
        'fat': 5,
      },
    };
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: const {'phone': '9999900001', 'name': 'TEST User'},
        initialTab: 'diet',
      ),
    );
    expect(find.text('Meal 1 · 8:00 AM'), findsOneWidget);
    expect(find.textContaining('Breakfast'), findsNothing);
    // Progressive disclosure: macros hidden until Nutrition detail opens.
    expect(find.textContaining('Last 7 days'), findsNothing);
    await t.ensureVisible(find.bySemanticsLabel('View meal photo'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.bySemanticsLabel('View meal photo'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Meal 1 · 8:00 AM'), findsWidgets);
    expect(find.text('Close'), findsWidgets);
    await t.tap(find.widgetWithText(FilledButton, 'Close'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.widgetWithText(FilledButton, 'Close'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('17: workout day clean exercise summary rows', (t) async {
    final s = trainerStore();
    s.addTo('workoutSessions', {
      'clientPhone': '9999900001',
      'date': key(DateTime.now()),
      'title': 'Push day',
      'exercises': [
        {
          'name': 'Bench Press',
          'rest': 60,
          'sets': [
            {'kg': 20, 'reps': '10', 'done': true},
            {'kg': 20, 'reps': '10', 'done': true},
            {'kg': 20, 'reps': '10', 'done': true},
          ],
        },
        {
          'name': 'Push-ups',
          'rest': '45s',
          'sets': [
            {'kg': 0, 'reps': '12', 'done': true},
            {'kg': 0, 'reps': '12', 'done': false},
          ],
        },
      ],
    });
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: const {'phone': '9999900001', 'name': 'TEST User'},
        initialTab: 'workout',
      ),
    );
    expect(
      find.textContaining('3 sets × 10 reps · 20 kg · rest 60s'),
      findsOneWidget,
    );
    expect(find.textContaining('1 of 2 sets done'), findsOneWidget);
    // Per-set chips stay collapsed behind Set details.
    expect(find.textContaining('Set 1 ·'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('18/14: diet plan card standard aligned buttons', (t) async {
    final s = trainerStore();
    s.addTo('dietPlans', dietPlan());
    await pump(
      t,
      TrainerShell(store: s, initialTab: 3, initialPlansSeg: 'diet'),
    );
    // Prototype diet plans: the assigned card shows the plan title
    // under the client name (tap = monitor diet), and the Active
    // diet plans card repeats the title with compact aligned
    // Update / Change plan / Deactivate actions.
    await t.scrollUntilVisible(
      find.text('TEST User').first,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('High-protein plan'), findsWidgets);
    await t.scrollUntilVisible(
      find.text('Deactivate'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Active diet plans'), findsOneWidget);
    expect(find.text('Deactivate'), findsOneWidget);
    expect(find.text('Change plan'), findsOneWidget);
    final update = t.getSize(find.widgetWithText(FilledButton, 'Update'));
    final change = t.getSize(
      find.widgetWithText(OutlinedButton, 'Change plan'),
    );
    final deactivate = t.getSize(
      find.widgetWithText(OutlinedButton, 'Deactivate'),
    );
    expect(update.height, 44);
    expect(change.height, update.height);
    expect(deactivate.height, update.height);
    expect(change.width, closeTo(update.width, 1));
    expect(deactivate.width, closeTo(update.width, 1));
    expect(t.takeException(), isNull);
  });
}
