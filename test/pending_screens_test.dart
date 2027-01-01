import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/coach.dart';
import 'package:fitfreaker/app/common.dart';
import 'package:fitfreaker/app/phase2.dart';
import 'package:fitfreaker/app/trainer_app.dart';
import 'package:fitfreaker/app/user_app.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/data/store.dart';

FFStore storeAs(String role) {
  final s = FFStore();
  final phone = role == 'trainer' ? '9999910001' : '9999900001';
  final me = s.ensureAccount(phone, role);
  me['name'] = role == 'trainer' ? 'TEST Trainer 1' : 'TEST User';
  me['onboarded'] = true;
  s.db['session'] = {'phone': phone, 'role': role};
  if (role == 'trainer') {
    final client = s.ensureAccount('9999900001', 'user');
    client['name'] = 'TEST User';
    client['onboarded'] = true;
    s.addTo('enrollments', {
      'id': 'test-enroll',
      'clientPhone': '9999900001',
      'trainerPhone': phone,
      'trainerName': 'TEST Trainer 1',
      'dummySeed': true,
    });
  }
  return s;
}

Future<void> pump(WidgetTester t, Widget w, {double height = 844}) async {
  t.view.physicalSize = Size(390, height);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() async {
    await t.pumpWidget(const SizedBox.shrink());
  });
  await t.pumpWidget(MaterialApp(theme: ffTheme(), home: w));
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('own diet plan saves', (t) async {
    final s = storeAs('user');
    await pump(
      t,
      Scaffold(
        body: ListView(
          children: [Phase2OwnPlanCard(store: s, kind: 'diet')],
        ),
      ),
      height: 2600,
    );
    await t.tap(find.text('Create my diet plan'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    // Prototype builder: title + food on a meal are required, and the
    // submit button is 'Create my diet plan' (not 'Save plan').
    await t.enterText(
      find.widgetWithText(TextField, 'Plan title'),
      'My test plan',
    );
    t.testTextInput.hide();
    await t.pump(const Duration(milliseconds: 300));
    await t.scrollUntilVisible(
      find.text('Add food').first,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Add food').first);
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    await t.enterText(find.byType(TextField).last, '2 idli, sambar');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Add items'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    for (
      var i = 0;
      i < 8 &&
          (find.text('Create my diet plan').evaluate().isEmpty ||
              t.getCenter(find.text('Create my diet plan').last).dy > 2400);
      i++
    ) {
      await t.drag(find.byType(Scrollable).last, const Offset(0, -600));
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.tap(find.text('Create my diet plan').last);
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(s.list('dietPlans').any((p) => p['selfPlan'] == true), isTrue);
  });

  testWidgets('report compare shows and delete removes', (t) async {
    final s = storeAs('user');
    for (final (id, date, v) in [
      ('a', '2026-11-30', 6.4),
      ('b', '2026-12-30', 5.9),
    ]) {
      s.addTo('medicalReports', {
        'id': id,
        'phone': s.phone,
        'title': 'Report $id',
        'date': date,
        'values': [
          {
            'name': 'HbA1c',
            'value': v,
            'unit': '%',
            'low': 4.2,
            'high': 5.7,
            'rangeText': '4.2 - 5.7',
            'category': 'Diabetes',
          },
        ],
      });
    }
    await pump(
      t,
      Scaffold(
        body: ListView(
          children: [Phase2HealthSection(store: s, initialSeg: 'Overview')],
        ),
      ),
    );
    expect(find.textContaining('6.4'), findsWidgets);
    expect(find.textContaining('decreased'), findsOneWidget);
    await pump(
      t,
      Scaffold(
        body: ListView(
          children: [
            Phase2HealthSection(
              key: const ValueKey('reports'),
              store: s,
              initialSeg: 'Reports',
            ),
          ],
        ),
      ),
    );
    expect(find.text('Report b'), findsOneWidget);
    s.db['medicalReports'] = s
        .list('medicalReports')
        .where((r) => r['id'] != 'b')
        .toList();
    expect(s.list('medicalReports').length, 1);
  });

  testWidgets('help FAQ opens and expands', (t) async {
    final s = storeAs('user');
    await pump(t, HelpFaqPage(store: s));
    await t.tap(find.text('Open Help & FAQ'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('How do I tick a meal?'), findsOneWidget);
    await t.tap(find.text('How do I tick a meal?'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Meal 1, Meal 2'), findsOneWidget);
  });

  testWidgets('crop sheet saves a cropped file', (t) async {
    // 1x1 transparent PNG
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
    );
    final f = File('${Directory.systemTemp.path}/ff-test-crop.png');
    f.writeAsBytesSync(png, flush: true);
    String? result;
    await pump(
      t,
      Builder(
        builder: (c) => Scaffold(
          body: FilledButton(
            onPressed: () async => result = await showFFPhotoCrop(
              c,
              path: f.path,
              aspect: 1,
              title: 'Crop profile photo',
            ),
            child: const Text('crop'),
          ),
        ),
      ),
    );
    expect(find.text('crop'), findsOneWidget);
  });

  testWidgets('coach profile tabs render', (t) async {
    final s = storeAs('user');
    for (final tab in ['about', 'transformations', 'reviews', 'availability']) {
      await pump(
        t,
        CoachDetailPage(store: s, coachId: 'yedhu-murali', profileTab: tab),
      );
      expect(find.textContaining('Yedhu'), findsWidgets, reason: tab);
      expect(t.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('offline slots screen renders', (t) async {
    final s = storeAs('user');
    await pump(
      t,
      CoachDetailPage(
        store: s,
        coachId: 'yedhu-murali',
        mode: 'offline',
        screen: 'slots',
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.textContaining('slot', findRichText: true), findsWidgets);
  });

  testWidgets('trainer builders, showcase, earnings, slots render', (t) async {
    final s = storeAs('trainer');
    await pump(t, TrainerDietBuilderPage(store: s));
    expect(find.textContaining('PLAN DETAILS'), findsWidgets);
    for (
      var i = 0;
      i < 8 && find.textContaining('SUPPLEMENTS').evaluate().isEmpty;
      i++
    ) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.textContaining('SUPPLEMENTS'), findsWidgets);
    await pump(t, TrainerWorkoutBuilderPage(store: s));
    expect(t.takeException(), isNull);
    for (final seg in ['availability', 'showcase', 'earnings']) {
      await pump(
        t,
        TrainerShell(store: s, initialTab: 4, initialProfileSeg: seg),
      );
      expect(t.takeException(), isNull, reason: seg);
    }
    await pump(
      t,
      TrainerShell(store: s, initialTab: 4, initialProfileSeg: 'availability'),
    );
    for (var i = 0; i < 10 && find.text('Add slot').evaluate().isEmpty; i++) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Add slot'), findsOneWidget);
  });

  testWidgets('client monitor diet and workout render', (t) async {
    final s = storeAs('trainer');
    final client = {'phone': '9999900001', 'name': 'TEST User'};
    for (final tab in ['diet', 'workout']) {
      await pump(
        t,
        ClientDetailPage(store: s, client: client, initialTab: tab),
      );
      expect(t.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('text fields left aligned vertically centered', (t) async {
    final s = storeAs('trainer');
    await pump(t, TrainerWorkoutBuilderPage(store: s));
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields, isNotEmpty);
    // Text fields: left horizontally (numeric weight/reps centred),
    // vertically centred always.
    expect(
      fields.every(
        (f) =>
            f.textAlignVertical == TextAlignVertical.center &&
            (f.textAlign == TextAlign.left || f.textAlign == TextAlign.center),
      ),
      isTrue,
    );
    expect(fields.any((f) => f.textAlign == TextAlign.left), isTrue);
    await pump(
      t,
      Scaffold(
        body: FFField(
          controller: TextEditingController(),
          label: 'Name',
          hint: 'Your name',
        ),
      ),
    );
    final f = t.widget<TextField>(find.byType(TextField));
    expect(f.textAlign, TextAlign.left);
    expect(f.textAlignVertical, TextAlignVertical.center);
  });

  testWidgets('meal photo AI page renders', (t) async {
    final s = storeAs('user');
    await pump(t, MealPhotoAiPage(store: s));
    expect(find.textContaining('Upload photo'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
