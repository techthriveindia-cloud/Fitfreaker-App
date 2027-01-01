// Comprehensive prototype-to-app audit regression (Mahesh): every
// major screen pumps at phone size with no overflow/exception.
// Inventory: docs/PROTOTYPE_APP_AUDIT.md.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/chat.dart';
import 'package:fitfreaker/app/coach.dart';
import 'package:fitfreaker/app/final_sync.dart';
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

Future<void> pump(WidgetTester t, Widget w, String label) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    // ignore: avoid_print
    print(
      'SCREEN_AUDIT_FLUTTER_ERROR $label: ${details.exception} ${details.informationCollector?.call().map((n) => n.toStringDeep()).join(' ')}',
    );
    previousOnError?.call(details);
  };
  await t.pumpWidget(MaterialApp(theme: ffTheme(), home: w));
  await t.pump(const Duration(milliseconds: 400));
  FlutterError.onError = previousOnError;
  final exception = t.takeException();
  if (exception != null) {
    // ignore: avoid_print
    print('SCREEN_AUDIT_EXCEPTION $label: $exception');
    if (exception is FlutterError) {
      // ignore: avoid_print
      print(exception.toStringDeep());
    }
  }
  expect(exception, isNull, reason: label);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));
  tearDown(() async {});

  testWidgets('user screens: shell tabs, account, help, chat, library', (
    t,
  ) async {
    addTearDown(t.view.reset);
    addTearDown(() async => t.pumpWidget(const SizedBox.shrink()));
    final s = storeAs('user');
    for (var tab = 0; tab < 5; tab++) {
      await pump(t, UserShell(store: s, initialTab: tab), 'user tab $tab');
    }
    await pump(t, AccountPage(store: s, onChat: () {}), 'account');
    await pump(t, HelpFaqPage(store: s), 'help');
    await pump(t, ChatListPage(store: s), 'chat list');
    await pump(t, FinalExerciseLibraryPage(store: s), 'exercise library');
    await pump(t, MealPhotoAiPage(store: s), 'meal photo');
    for (final seg in ['Overview', 'Reports', 'Body']) {
      await pump(
        t,
        Scaffold(
          body: ListView(
            children: [Phase2HealthSection(store: s, initialSeg: seg)],
          ),
        ),
        'health $seg',
      );
    }
  });

  testWidgets('coach screens: profile tabs, offline slots, gym picker', (
    t,
  ) async {
    addTearDown(t.view.reset);
    addTearDown(() async => t.pumpWidget(const SizedBox.shrink()));
    final s = storeAs('user');
    for (final tab in ['about', 'transformations', 'reviews', 'availability']) {
      await pump(
        t,
        CoachDetailPage(store: s, coachId: 'yedhu-murali', profileTab: tab),
        'coach $tab',
      );
    }
    await pump(
      t,
      CoachDetailPage(
        store: s,
        coachId: 'yedhu-murali',
        mode: 'offline',
        screen: 'slots',
      ),
      'coach offline slots',
    );
    await pump(t, GymPickerPage(store: s), 'gym picker');
  });

  testWidgets('trainer screens: shell tabs, client monitor, builders', (
    t,
  ) async {
    addTearDown(t.view.reset);
    addTearDown(() async => t.pumpWidget(const SizedBox.shrink()));
    final s = storeAs('trainer');
    for (var tab = 0; tab < 5; tab++) {
      await pump(t, TrainerShell(store: s, initialTab: tab), 'trainer $tab');
    }
    for (final seg in ['availability', 'showcase', 'earnings']) {
      await pump(
        t,
        TrainerShell(store: s, initialTab: 4, initialProfileSeg: seg),
        'trainer profile $seg',
      );
    }
    final client = {'phone': '9999900001', 'name': 'TEST User'};
    for (final tab in ['overview', 'diet', 'workout', 'health']) {
      await pump(
        t,
        ClientDetailPage(store: s, client: client, initialTab: tab),
        'client $tab',
      );
    }
    await pump(t, TrainerWorkoutBuilderPage(store: s), 'workout builder');
    await pump(t, TrainerDietBuilderPage(store: s), 'diet builder');
    await pump(t, FinalTemplatesPage(store: s), 'templates');
    await pump(t, FinalKycBankPage(store: s), 'trainer kyc');
    await pump(t, FinalShareProfilePage(store: s), 'share profile');
    await pump(t, FinalScheduleSessionPage(store: s), 'schedule session');
  });
}
