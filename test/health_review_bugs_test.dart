// Health bug 6 (prototype parity): insights order/fallback, category
// order, compare verdicts, background Continue auto-adding the report
// (no review step) with automatic body-data capture.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/phase2.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/data/store.dart';

FFStore storeAs() {
  final s = FFStore();
  final me = s.ensureAccount('9999900001', 'user');
  me['name'] = 'TEST User';
  me['onboarded'] = true;
  s.db['session'] = {'phone': '9999900001', 'role': 'user'};
  return s;
}

Future<void> pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(390, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() async => t.pumpWidget(const SizedBox.shrink()));
  await t.pumpWidget(MaterialApp(theme: ffTheme(), home: w));
  await t.pump(const Duration(milliseconds: 400));
}

Map<String, dynamic> val(
  String name,
  double v,
  String unit,
  double lo,
  double hi,
  String cat,
) => {
  'name': name,
  'value': v,
  'displayValue': '$v',
  'unit': unit,
  'low': lo,
  'high': hi,
  'rangeText': '$lo - $hi',
  'category': cat,
  'source': 'Page 1',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('insights fallback keeps exact section order, no diagnosis', () {
    final ins = p2BuildInsights(
      values: [
        val('HbA1c', 7.2, '%', 4.2, 5.7, 'Diabetes'),
        val('Haemoglobin', 14.0, 'g/dl', 13, 17, 'Blood Profile'),
      ],
    );
    expect(ins.keys.toList(), [
      'summary',
      'sincePrevious',
      'attention',
      'doctorQuestions',
      'precautions',
      'foodsInclude',
      'foodsLimit',
      'exercise',
      'hydration',
      'sleep',
      'doctorReview',
    ]);
    expect('${ins['summary']}', contains('need attention'));
    expect('${ins['summary']}'.toLowerCase(), isNot(contains('you have')));
    expect((ins['attention'] as List).single, contains('HbA1c'));
    expect((ins['foodsLimit'] as List).join(' '), contains('Sugary'));
    expect('${ins['doctorReview']}', contains('doctor'));
    // AI fields win when present; missing ones fall back.
    final ai = p2BuildInsights(
      values: [val('HbA1c', 7.2, '%', 4.2, 5.7, 'Diabetes')],
      ai: {'summary': 'AI summary', 'exercise': 'AI exercise'},
    );
    expect(ai['summary'], 'AI summary');
    expect(ai['exercise'], 'AI exercise');
    expect((ai['precautions'] as List), isNotEmpty);
  });

  test('category order is the fixed prototype order', () {
    final values = [
      val('TSH', 6.0, 'mIU/L', 0.4, 4.5, 'Thyroid'),
      val('HbA1c', 6.1, '%', 4.2, 5.7, 'Diabetes'),
      val('Haemoglobin', 12.0, 'g/dl', 13, 17, 'Blood Profile'),
      val('Vitamin D', 18, 'ng/ml', 30, 100, 'Vitamins & Minerals'),
    ];
    expect(p2CategoryOrder(values), [
      'Blood Profile',
      'Diabetes',
      'Thyroid',
      'Vitamins & Minerals',
    ]);
  });

  test('compare verdicts improved/worsened/stable + significant', () {
    final earlier = [
      val('HbA1c', 7.4, '%', 4.2, 5.7, 'Diabetes'),
      val('LDL Cholesterol', 110, 'mg/dl', 0, 130, 'Cholesterol & Lipid'),
      val('TSH', 2.0, 'mIU/L', 0.4, 4.5, 'Thyroid'),
    ];
    final later = [
      val('HbA1c', 5.5, '%', 4.2, 5.7, 'Diabetes'),
      val('LDL Cholesterol', 180, 'mg/dl', 0, 130, 'Cholesterol & Lipid'),
      val('TSH', 2.1, 'mIU/L', 0.4, 4.5, 'Thyroid'),
    ];
    final v = {
      for (final e in p2CompareVerdicts(earlier, later)) '${e['name']}': e,
    };
    expect(v['HbA1c']!['verdict'], 'improved');
    expect(v['HbA1c']!['significant'], isTrue);
    expect(v['LDL Cholesterol']!['verdict'], 'worsened');
    expect(v['TSH']!['verdict'], 'stable');
    expect(p2VerdictText(v['HbA1c']!), contains('decreased'));
  });

  test('stale >365 days and BMI', () {
    expect(p2IsStale('2025-01-01', now: DateTime(2026, 12, 30)), isTrue);
    expect(p2IsStale('2026-12-01', now: DateTime(2026, 12, 30)), isFalse);
    expect(p2Bmi(170, 72.25), closeTo(25, 0.01));
    expect(p2Bmi(0, 70), isNull);
  });

  testWidgets('overview order: summary, warning, categories, insights', (
    t,
  ) async {
    final s = storeAs();
    s.addTo('medicalReports', {
      'id': 'a',
      'phone': s.phone,
      'title': 'Full body checkup',
      'lab': 'TEST Lab',
      'date': '2026-12-20',
      'type': 'Checkups',
      'values': [
        val('HbA1c', 7.2, '%', 4.2, 5.7, 'Diabetes'),
        val('Haemoglobin', 14.0, 'g/dl', 13, 17, 'Blood Profile'),
      ],
    });
    await pump(
      t,
      Scaffold(
        body: ListView(children: [Phase2HealthSection(store: s)]),
      ),
    );
    double y(String text) => t.getTopLeft(find.text(text).first).dy;
    expect(find.text('Within Range'), findsOneWidget);
    expect(y('Within Range'), lessThan(y('Warning')));
    // Prototype category grid is titled Vital Health Overview.
    expect(y('Warning'), lessThan(y('Vital Health Overview')));
    expect(y('Vital Health Overview'), lessThan(y('Latest insights')));
    expect(find.text('AI INSIGHTS · EDUCATIONAL'), findsOneWidget);
    expect(find.text('What needs attention'), findsOneWidget);
    expect(find.text('Foods to include'), findsOneWidget);
    expect(find.text('Foods to limit'), findsOneWidget);
    expect(find.text('Doctor review'), findsOneWidget);
    // Private-by-default line removed from summary (prototype match).
    expect(find.textContaining('Private by default'), findsNothing);
  });

  testWidgets('empty overview shows upload steps', (t) async {
    final s = storeAs();
    await pump(
      t,
      Scaffold(
        body: ListView(children: [Phase2HealthSection(store: s)]),
      ),
    );
    expect(find.text('Understand your medical reports'), findsOneWidget);
    // Add Document is the floating button above the bottom nav in the
    // shell now — no inline button, and no duplicate share switch.
    expect(find.text('Add Document'), findsNothing);
    expect(find.textContaining('Tap Add Document'), findsOneWidget);
    expect(find.text('Share with my trainer'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('exactly as printed'), findsWidgets);
  });

  testWidgets('Continue analyses in background and auto-adds, no review', (
    t,
  ) async {
    final s = storeAs();
    final key = GlobalKey<Phase2HealthSectionState>();
    await pump(
      t,
      Scaffold(
        body: ListView(
          children: [Phase2HealthSection(key: key, store: s)],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => key.currentState?.addDocument(),
          label: const Text('Add Document'),
        ),
      ),
    );
    await t.tap(find.text('Add Document'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Continue'), findsOneWidget);
    expect(find.textContaining('analysed in the background'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextField, 'Or paste report values'),
      'HbA1c 6.1 % 4.2 - 5.7\n'
      'Total Cholesterol 148 mg/dl < 200\n'
      'Weight 72.5 kg\n'
      'Height 172 cm\n'
      'BMI 24.5',
    );
    await t.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Continue'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    // No check/review phase, no manual save: report auto-added with
    // insights, and body data captured automatically.
    expect(find.text('Check values before saving'), findsNothing);
    expect(find.text('Save report privately'), findsNothing);
    expect(s.list('medicalReports').length, 1);
    final report = s.list('medicalReports').single;
    expect(report['autoAdded'], isTrue);
    expect(report['insights'], isNotNull);
    expect((report['bodyCaptured'] as Map)['weightKg'], 72.5);
    expect(s.me?['weightKg'], 72.5);
    expect(s.me?['heightCm'], 172.0);
    expect(
      s
          .list('weights')
          .any((w) => w['kg'] == 72.5 && w['source'] == 'medicalReport'),
      isTrue,
    );
    expect(find.textContaining('Report added automatically'), findsWidgets);
  });

  test('report upload type is decided by magic bytes, not extension', () {
    expect(p2ReportFileMime([0x25, 0x50, 0x44, 0x46, 0x2D]), 'application/pdf');
    expect(p2ReportFileMime([0xFF, 0xD8, 0xFF, 0xE0]), 'image/jpeg');
    expect(p2ReportFileMime([0x89, 0x50, 0x4E, 0x47]), 'image/png');
    expect(
      p2ReportFileMime([
        0x52,
        0x49,
        0x46,
        0x46,
        0,
        0,
        0,
        0,
        0x57,
        0x45,
        0x42,
        0x50,
      ]),
      'image/webp',
    );
    // A renamed script/executable is rejected whatever it is called.
    expect(p2ReportFileMime([0x4D, 0x5A, 0x90, 0x00]), isNull);
    expect(p2ReportFileMime(const []), isNull);
    expect(p2ReportMaxTotalBytes, 18 * 1024 * 1024);
  });

  test('body capture honours units and ignores implausible values', () {
    final s = storeAs();
    final captured = p2CaptureBodyData(s, [
      val('Weight', 160, 'lb', 0, 0, 'Body & BMI'),
      val('Height', 1.72, 'm', 0, 0, 'Body & BMI'),
      val('Body Fat', 18.5, '%', 0, 0, 'Body & BMI'),
      val('BMI', 999, '', 0, 0, 'Body & BMI'),
    ], '2026-12-20');
    expect(captured['weightKg'], closeTo(72.6, 0.1));
    expect(captured['heightCm'], 172.0);
    expect(captured['bodyFat'], 18.5);
    expect(captured.containsKey('bmi'), isFalse);
  });
}
