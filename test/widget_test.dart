import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fitfreaker/app/app.dart';
import 'package:fitfreaker/core/config.dart';
import 'package:fitfreaker/features/notifications/push_service.dart';

void main() {
  testWidgets('app boots straight to login', (t) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await t.pumpWidget(const FitFreakerApp(flavor: AppFlavor.user));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    expect(find.textContaining('fitness'), findsWidgets);
    PushService.instance.cancelAllTimers();
    await t.pumpWidget(const SizedBox.shrink());
  });
}
