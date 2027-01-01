import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/trainer_app.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/data/store.dart';

// Trainer gaps 2027-01-01: approval gate, unified schedule sheet,
// KYC/bank (no Admin actions), templates, client overview,
// share poster, global states, Directions.
FFStore trainerStore({String approval = 'approved'}) {
  final s = FFStore();
  final me = s.ensureAccount('9999910001', 'trainer');
  me['name'] = 'TEST Trainer 1';
  me['onboarded'] = true;
  me['approvalStatus'] = approval;
  me['appliedAt'] = DateTime.now().toIso8601String();
  me['specialty'] = 'Fat loss';
  me['experienceYears'] = 6;
  me['modes'] = ['Online Training', 'Offline Training'];
  me['area'] = 'Electronic City';
  me['city'] = 'Bangalore';
  me['sessionPrice'] = 1400;
  s.db['session'] = {'phone': '9999910001', 'role': 'trainer'};
  final client = s.ensureAccount('9999900001', 'user');
  client['name'] = 'TEST User';
  client['onboarded'] = true;
  s.addTo('enrollments', {
    'id': 'test-enroll',
    'clientPhone': '9999900001',
    'trainerPhone': '9999910001',
    'trainerName': 'TEST Trainer 1',
    'packageId': 'pkg-1-month',
    'packageTitle': '1 Month',
    'dummySeed': true,
  });
  return s;
}

Future<void> pump(WidgetTester t, Widget w, {double height = 844}) async {
  t.view.physicalSize = Size(390, height);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() async => t.pumpWidget(const SizedBox.shrink()));
  await t.pumpWidget(MaterialApp(theme: ffTheme(), home: w));
  await t.pump(const Duration(milliseconds: 400));
}

/// Pump in steps so route/sheet animations actually progress (a
/// single pump(duration) only starts them on that frame).
Future<void> settle(WidgetTester t, [int steps = 6]) async {
  for (var i = 0; i < steps; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> scrollTo(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('approval gate pending: checklist, locked, check status', (
    t,
  ) async {
    final s = trainerStore(approval: 'pending');
    await pump(t, TrainerShell(store: s), height: 9000);
    expect(t.takeException(), isNull);
    expect(find.textContaining('approval'), findsWidgets);
    for (final label in [
      'Coach profile',
      'Qualifications & certifications',
      'Certification document',
      'Profile & cover photos',
      'Coaching modes & area',
      'KYC & bank details (mandatory)',
      'Working days & daily slots',
      'Check status',
      'Edit application',
      'Contact support',
    ]) {
      expect(find.textContaining(label), findsWidgets, reason: label);
    }
    await t.drag(find.byType(Scrollable).first, const Offset(0, -4000));
    await settle(t, 3);
    expect(find.textContaining('Log out of Trainer App'), findsWidgets);
    // Locked features are listed, live tabs are not.
    expect(find.textContaining('Get a Coach'), findsWidgets);
    expect(find.text('Bookings'), findsNothing);
  });

  testWidgets('approval gate rejected: resubmit returns to pending', (t) async {
    final s = trainerStore(approval: 'rejected');
    s.me!['adminNote'] = 'Certificate photo is blurry.';
    await pump(t, TrainerShell(store: s), height: 3400);
    expect(find.textContaining('blurry'), findsWidgets);
    await scrollTo(t, find.text('Resubmit'));
    await t.tap(find.text('Resubmit'));
    await t.pump(const Duration(milliseconds: 500));
    expect(s.me!['approvalStatus'], 'pending');
    expect(s.me!['resubmittedAt'], isNotNull);
  });

  testWidgets('approval gate suspended copy', (t) async {
    final s = trainerStore(approval: 'suspended');
    await pump(t, TrainerShell(store: s), height: 3400);
    expect(find.textContaining('suspended'), findsWidgets);
    expect(find.text('Resubmit'), findsNothing);
  });

  testWidgets('loading, error and offline states', (t) async {
    final s = trainerStore();
    s.db['loading'] = true;
    await pump(t, TrainerShell(store: s));
    expect(t.takeException(), isNull);
    s.db['loading'] = false;
    s.db['loadError'] = true;
    await pump(t, TrainerShell(store: s));
    expect(find.textContaining('Retry'), findsWidgets);
    s.db['loadError'] = false;
    s.db['offline'] = true;
    await pump(t, TrainerShell(store: s));
    expect(find.textContaining('offline'), findsWidgets);
  });

  testWidgets('schedule sheet: picker, types, daily range, custom time', (
    t,
  ) async {
    final s = trainerStore();
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: const {'phone': '9999900001', 'name': 'TEST User'},
      ),
      height: 3400,
    );
    await scrollTo(t, find.text('+ Schedule'));
    await t.tap(find.text('+ Schedule'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Schedule session'), findsWidgets);
    expect(find.text('TEST User'), findsWidgets);
    expect(find.textContaining('Daily workout session'), findsWidgets);
    expect(find.textContaining('Purchased 1 session'), findsWidgets);
    expect(find.textContaining('Custom time'), findsWidgets);
    expect(find.textContaining('Note'), findsWidgets);
  });

  testWidgets('KYC: validation, draft, no Admin actions in Trainer', (t) async {
    final s = trainerStore();
    await pump(
      t,
      TrainerShell(store: s, initialTab: 4, initialProfileSeg: 'kyc'),
      height: 4200,
    );
    expect(t.takeException(), isNull);
    expect(find.text('Verify KYC'), findsNothing);
    expect(find.text('Reject KYC'), findsNothing);
    expect(find.textContaining('Settle pending'), findsNothing);
    expect(find.textContaining('PAN'), findsWidgets);
    expect(find.textContaining('IFSC'), findsWidgets);
    await scrollTo(t, find.textContaining('Save draft'));
    await t.tap(find.textContaining('Save draft').first);
    await t.pump(const Duration(milliseconds: 500));
    expect(s.me!['kycStatus'], 'incomplete');
  });

  testWidgets('templates: My templates filter and detail', (t) async {
    final s = trainerStore();
    s.addTo('myTemplates', {
      'id': 'tpl-w1',
      'kind': 'workout',
      'ownerPhone': '9999910001',
      'title': 'My Push Day',
      'focus': 'Chest',
      'minutes': 60,
      'exercises': [
        {'name': 'Bench Press', 'sets': 4, 'reps': '8'},
      ],
    });
    s.addTo('myTemplates', {
      'id': 'tpl-d1',
      'kind': 'diet',
      'ownerPhone': '9999910001',
      'title': 'My Veg Plan',
      'focus': 'Fat loss',
      'meals': [
        {
          'slot': 'Meal 1',
          'title': 'Breakfast',
          'time': '08:00',
          'name': 'Idli',
          'kcal': 330,
          'protein': 11,
        },
      ],
      'supplements': <dynamic>[],
    });
    await pump(
      t,
      TrainerShell(store: s, initialTab: 3, initialPlansSeg: 'workout'),
      height: 3400,
    );
    expect(find.textContaining('My Push Day'), findsWidgets);
    await t.tap(find.textContaining('My Push Day').first);
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Bench Press'), findsWidgets);
    expect(find.textContaining('Assign'), findsWidgets);
  });

  testWidgets('client overview: Progress and Plans sections', (t) async {
    final s = trainerStore();
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: const {'phone': '9999900001', 'name': 'TEST User'},
      ),
      height: 4200,
    );
    expect(t.takeException(), isNull);
    expect(find.text('Progress'), findsWidgets);
    expect(find.text('Plans'), findsWidgets);
    expect(find.textContaining('LAST 7 DAYS'), findsWidgets);
    expect(find.textContaining('Sessions'), findsWidgets);
  });

  testWidgets('diet monitor: change plan from template entry', (t) async {
    final s = trainerStore();
    await pump(
      t,
      ClientDetailPage(
        store: s,
        client: const {'phone': '9999900001', 'name': 'TEST User'},
        initialTab: 'diet',
      ),
      height: 3400,
    );
    expect(find.textContaining('diet plan', findRichText: true), findsWidgets);
  });

  testWidgets('offline booking shows Directions', (t) async {
    final s = trainerStore();
    s.addTo('bookings', {
      'id': 'bk-1',
      'clientPhone': '9999900001',
      'userName': 'TEST User',
      'trainerPhone': '9999910001',
      'date': DateTime.now()
          .add(const Duration(days: 1))
          .toIso8601String()
          .substring(0, 10),
      'slot': '07:00',
      'mode': 'offline',
      'gymName': 'Iron Paradise',
      'gymAddress': 'Electronic City',
      'status': 'confirmed',
    });
    await pump(t, TrainerShell(store: s, initialTab: 1), height: 3400);
    expect(find.textContaining('Directions'), findsWidgets);
  });

  testWidgets('share poster: Download, WhatsApp, Copy caption', (t) async {
    final s = trainerStore();
    await pump(
      t,
      TrainerShell(store: s, initialTab: 4, initialProfileSeg: 'profile'),
      height: 3400,
    );
    await scrollTo(t, find.text('Share profile'));
    await t.ensureVisible(find.text('Share profile'));
    await settle(t, 3);
    await t.tap(
      find.ancestor(
        of: find.text('Share profile'),
        matching: find.byType(FilledButton),
      ),
    );
    await settle(t);
    expect(find.text('Share profile'), findsWidgets);
    expect(find.text('Download'), findsWidgets);
    expect(find.text('WhatsApp'), findsWidgets);
    expect(find.text('Copy'), findsWidgets);
  });
}
