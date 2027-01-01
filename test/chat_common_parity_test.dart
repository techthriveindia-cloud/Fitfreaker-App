import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitfreaker/app/chat.dart';
import 'package:fitfreaker/app/common.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/data/store.dart';

FFStore storeAsUser() {
  final s = FFStore();
  final me = s.ensureAccount('9999900001', 'user');
  me['name'] = 'TEST User';
  me['onboarded'] = true;
  s.db['session'] = {'phone': '9999900001', 'role': 'user'};
  return s;
}

Future<void> pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() async {
    await t.pumpWidget(const SizedBox.shrink());
  });
  await t.pumpWidget(MaterialApp(theme: ffTheme(), home: w));
  await t.pump(const Duration(milliseconds: 400));
}

/// Pump in steps so entrance/exit animations actually progress:
/// a single pump(duration) renders one frame at +duration, on which
/// sheet/SnackBar animations are only just starting. Never
/// pumpAndSettle here: EmptyState's breathe animation repeats forever.
Future<void> settle(WidgetTester t, [int steps = 6]) async {
  for (var i = 0; i < steps; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Map<String, dynamic> threadWith(Map<String, dynamic> message) =>
    <String, dynamic>{
      'id': 'enrolled-9999900001',
      'kind': 'enrolled',
      'clientPhone': '9999900001',
      'trainerName': 'TEST Trainer',
      'messages': <dynamic>[message],
    };

Map<String, dynamic> failedMessage() => <String, dynamic>{
  'from': 'client',
  'fromRole': 'user',
  'fromName': 'TEST User',
  'text': 'Hello trainer',
  'ts': DateTime.now().toIso8601String(),
  'at': DateTime.now().toIso8601String(),
  'read': false,
  'clientId': 'test-failed-1',
  'pending': false,
  'failed': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('empty state uses prototype metrics', (t) async {
    await pump(
      t,
      const Scaffold(
        body: EmptyState(
          icon: LucideIcons.sparkles,
          title: 'No messages yet',
          body: 'Start the conversation below.',
        ),
      ),
    );
    final title = t.widget<Text>(find.text('No messages yet'));
    expect(title.style?.fontSize, FFDesign.textBody);
    expect(title.style?.fontWeight, FontWeight.w800);
    final body = t.widget<Text>(find.text('Start the conversation below.'));
    expect(body.style?.fontSize, FFDesign.textBody);
    expect(body.maxLines, 2);
    expect(t.getSize(find.byIcon(LucideIcons.sparkles)), const Size(20, 20));
  });

  testWidgets('sheet dirty-discard guard asks before closing', (t) async {
    final controller = TextEditingController();
    await pump(
      t,
      Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showFFSheet(
              context,
              title: 'Edit plan',
              child: FFField(controller: controller, label: 'Plan name'),
            ),
            child: const Text('Open sheet'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open sheet'));
    await settle(t);
    // Clean sheet: backdrop tap closes without asking.
    await t.tapAt(const Offset(195, 40));
    await settle(t);
    expect(find.text('Plan name'), findsNothing);

    await t.tap(find.text('Open sheet'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'Push day');
    await t.pump();
    t.testTextInput.hide();
    await settle(t, 3);
    // X asks first.
    await t.tap(find.byIcon(LucideIcons.x).first);
    await settle(t, 4);
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    expect(
      find.text('What you typed in this form has not been saved yet.'),
      findsOneWidget,
    );
    await t.tap(find.text('Keep editing'));
    await settle(t, 4);
    expect(find.text('Discard unsaved changes?'), findsNothing);
    // Backdrop tap asks too; Discard closes.
    await t.tapAt(const Offset(195, 40));
    await settle(t, 4);
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await t.tap(find.text('Discard'));
    await settle(t);
    expect(find.text('Plan name'), findsNothing);
  });

  testWidgets('search field does not mark sheet dirty', (t) async {
    final controller = TextEditingController();
    await pump(
      t,
      Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showFFSheet(
              context,
              title: 'Add exercise',
              child: TextField(
                controller: controller,
                decoration: const InputDecoration(hintText: 'Search exercises'),
              ),
            ),
            child: const Text('Open search'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open search'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'squat');
    await t.pump();
    t.testTextInput.hide();
    await settle(t, 3);
    await t.tapAt(const Offset(195, 40));
    await settle(t);
    expect(find.text('Discard unsaved changes?'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('toast kinds use prototype style and dismiss', (t) async {
    await pump(
      t,
      Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              FilledButton(
                onPressed: () => toast(context, 'Plan saved.'),
                child: const Text('Success toast'),
              ),
              FilledButton(
                onPressed: () => toast(
                  context,
                  "Couldn't save — check your connection and try again.",
                  kind: FFToastKind.error,
                ),
                child: const Text('Error toast'),
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('Success toast'));
    await settle(t, 5);
    expect(find.text('Plan saved.'), findsOneWidget);
    expect(find.byIcon(LucideIcons.circleCheck), findsOneWidget);
    await t.tap(find.byIcon(LucideIcons.x));
    await settle(t, 5);
    expect(find.text('Plan saved.'), findsNothing);

    await t.tap(find.text('Error toast'));
    await settle(t, 5);
    expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget);
    expect(
      find.text("Couldn't save — check your connection and try again."),
      findsOneWidget,
    );
  });

  testWidgets('notifications use prototype category labels', (t) async {
    final store = storeAsUser();
    final items = <Map<String, dynamic>>[
      {
        'title': 'Payment received',
        'body': 'Receipt ready',
        'category': 'payments',
        'at': DateTime.now().toIso8601String(),
        'read': false,
      },
      {
        'title': 'Payment received',
        'body': 'Receipt ready',
        'category': 'payments',
        'at': DateTime.now().toIso8601String(),
        'read': false,
      },
    ];
    await pump(
      t,
      Scaffold(
        body: AnimatedBuilder(
          animation: store,
          builder: (_, _) => FFNotificationsList(store: store, items: items),
        ),
      ),
    );
    // Duplicate same-day alerts show once.
    expect(find.text('Payment received'), findsOneWidget);
    expect(find.textContaining('Payment ·'), findsOneWidget);
    expect(find.text('1 unread'), findsOneWidget);
    await t.tap(find.text('Mark all read'));
    await t.pump();
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text('Mark all read'), findsNothing);
  });

  testWidgets('failed chat message retries and delivers', (t) async {
    final store = storeAsUser();
    final chat = threadWith(failedMessage());
    await pump(t, ChatThreadPage(store: store, chat: chat));
    expect(find.text("Couldn't send"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    await t.tap(find.text('Retry'));
    await t.pump();
    expect(find.text('Sending…'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text("Couldn't send"), findsNothing);
    expect(find.text('Hello trainer'), findsOneWidget);
  });

  testWidgets('failed chat message can be discarded', (t) async {
    final store = storeAsUser();
    final chat = threadWith(failedMessage());
    await pump(t, ChatThreadPage(store: store, chat: chat));
    await t.tap(find.text('Discard'));
    await t.pump();
    expect(find.text('Hello trainer'), findsNothing);
    expect(find.text('No messages yet'), findsOneWidget);
  });

  testWidgets('enquiry banner and composer copy match prototype', (t) async {
    final store = storeAsUser();
    final chat = <String, dynamic>{
      'id': 'enquiry-9999900001',
      'kind': 'enquiry',
      'clientPhone': '9999900001',
      'trainerName': 'TEST Trainer',
      'messages': <dynamic>[],
    };
    await pump(t, ChatThreadPage(store: store, chat: chat));
    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('Enroll'), findsOneWidget);
    expect(find.text('Start with your doubt'), findsOneWidget);
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, 'Ask your doubt…');
    final rich = t
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .join(' ');
    expect(rich, contains('Enquiry chat.'));
    expect(rich, contains('call & video unlock after enrolling'));
  });

  testWidgets('photo crop has rotate reset pinch and zoom controls', (t) async {
    // 1x1 transparent PNG.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
    );
    final file = File('${Directory.systemTemp.path}/ff-crop-test.png');
    // Real file IO inside testWidgets' fake-async zone never completes
    // when awaited directly (the test hangs); do it in runAsync.
    await t.runAsync(() => file.writeAsBytes(png, flush: true));
    await pump(
      t,
      Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => showFFPhotoCrop(
              context,
              path: file.path,
              aspect: 1,
              title: 'Crop profile photo',
            ),
            child: const Text('Open crop'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open crop'));
    await settle(t, 4);
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await settle(t, 4);
    expect(find.text('Crop profile picture'), findsOneWidget);
    expect(find.text('Rotate'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(find.text('Use this profile picture'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);

    await t.ensureVisible(find.bySemanticsLabel('Zoom in'));
    await settle(t, 2);
    await t.tap(find.bySemanticsLabel('Zoom in'));
    await settle(t, 2);
    expect(find.text('115%'), findsOneWidget);

    await t.tap(find.text('Rotate'));
    await t.pump();
    await t.tap(find.text('Reset'));
    await t.pump();
    expect(find.text('100%'), findsOneWidget);

    // Pinch out on the crop frame zooms in.
    final center = t.getCenter(find.byType(Slider));
    final frameCenter = Offset(center.dx, center.dy - 220);
    final g1 = await t.createGesture();
    final g2 = await t.createGesture();
    await g1.down(frameCenter - const Offset(20, 0));
    await g2.down(frameCenter + const Offset(20, 0));
    await g1.moveBy(const Offset(-40, 0));
    await g2.moveBy(const Offset(40, 0));
    await t.pump();
    await g1.up();
    await g2.up();
    await t.pump();
    expect(find.text('100%'), findsNothing);

    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(find.text('Use this profile picture'), findsNothing);
  });
}
