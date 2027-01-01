// Integration batch E: bundled exercise media, diet-only monitor
// routing + diet history sheet, floating Add Document on Health.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/common.dart';
import 'package:fitfreaker/app/final_sync.dart';
import 'package:fitfreaker/app/phase2.dart';
import 'package:fitfreaker/app/trainer_app.dart';
import 'package:fitfreaker/app/user_app.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/data/store.dart';

String key(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

FFStore trainerStore({bool dietOnly = false}) {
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
    if (dietOnly) 'dietOnly': true,
    if (dietOnly) 'serviceType': 'nutrition',
  });
  s.addTo('dietPlans', {
    'clientPhone': '9999900001',
    'assignedName': 'TEST User',
    'title': 'High-protein plan',
    'version': 1,
    'active': true,
    'startDate': key(DateTime.now().subtract(const Duration(days: 7))),
    'endDate': key(DateTime.now().add(const Duration(days: 29))),
    'meals': [
      {
        'slot': 'Meal 1',
        'title': 'Breakfast',
        'time': '08:00',
        'name': 'Idli + Sambar',
        'itemsText': 'Idli + Sambar',
        'kcal': 330,
        'protein': 11,
        'carbs': 58,
        'fat': 5,
      },
    ],
    'supplements': <dynamic>[],
  });
  final yesterday = key(DateTime.now().subtract(const Duration(days: 1)));
  s.db['mealLogs'] = {
    '9999900001|$yesterday|Meal 1': {
      'name': 'Idli + Sambar',
      'kcal': 330,
      'protein': 11,
      'source': 'plan',
    },
  };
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test(
    'catalogue media: every referenced animation/still is bundled',
    () async {
      final catalogue = await loadFinalExerciseCatalogue();
      expect(catalogue.length, 625);
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      final media = assets
          .where((a) => a.startsWith('assets/exercises/media/'))
          .toList();
      expect(media.length, 492);
      expect(media.where((a) => a.endsWith('/animation.webp')).length, 458);
      expect(media.where((a) => a.endsWith('/still.webp')).length, 34);
      for (final e in catalogue.where((e) => e.hasAnimation)) {
        expect(assets, contains(e.animationAsset), reason: e.id);
      }
      // Sample binary loads and is a real WebP.
      final data = await rootBundle.load(
        'assets/exercises/media/wger-1801/animation.webp',
      );
      expect(data.lengthInBytes, greaterThan(10000));
      expect(finalExerciseCredit, contains('CC BY-SA 4.0'));
      // Every built-in template exercise resolves to a bundled asset.
      for (final t in finalWorkoutTemplates) {
        for (final e in t.exercises) {
          expect(assets, contains(e.toMap()['demoUrl']), reason: e.name);
        }
      }
    },
  );

  test('diet-only monitor tabs and initial tab', () {
    final diet = trainerStore(dietOnly: true);
    expect(p2MonitorTabs(diet, '9999900001'), ['overview', 'diet', 'health']);
    expect(p2MonitorInitialTab(diet, '9999900001'), 'diet');
    final full = trainerStore();
    expect(p2MonitorTabs(full, '9999900001'), [
      'overview',
      'diet',
      'workout',
      'health',
    ]);
    expect(p2MonitorInitialTab(full, '9999900001'), 'overview');
  });

  testWidgets('diet-only client opens on Diet, no Workout monitor', (t) async {
    final s = trainerStore(dietOnly: true);
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: {'phone': '9999900001', 'name': 'TEST User'},
      ),
    );
    expect(find.text('Workout'), findsNothing);
    expect(find.text('Diet'), findsWidgets);
    expect(find.text('History'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('diet history tap opens the day sheet', (t) async {
    final s = trainerStore(dietOnly: true);
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: {'phone': '9999900001', 'name': 'TEST User'},
      ),
    );
    final yesterday = fmtDate(
      key(DateTime.now().subtract(const Duration(days: 1))),
    );
    await t.scrollUntilVisible(
      find.text(yesterday).last,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text(yesterday).last);
    await t.pump(const Duration(milliseconds: 600));
    // Day sheet: adherence summary + medication monitor + comments.
    expect(find.textContaining('adherence'), findsWidgets);
    await t.scrollUntilVisible(
      find.text('MEDICATION & SUPPLEMENTS'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('MEDICATION & SUPPLEMENTS'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Add report floats above nav on Health tab only (prototype)', (
    t,
  ) async {
    final s = FFStore();
    final me = s.ensureAccount('9999900001', 'user');
    me['name'] = 'TEST User';
    me['onboarded'] = true;
    s.db['session'] = {'phone': '9999900001', 'role': 'user'};
    await pump(t, UserShell(store: s, initialTab: 4));
    expect(find.text('Add report'), findsOneWidget);
    // One share control only (duplicate switch removed).
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Icon && w.semanticLabel == 'Share health data with my trainer',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Add report'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Continue'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
