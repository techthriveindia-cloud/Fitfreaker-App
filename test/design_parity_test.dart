import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/core/theme.dart';
import 'package:fitfreaker/app/common.dart';
import 'package:fitfreaker/app/final_sync.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  test('prototype design tokens locked', () {
    expect(FFDesign.buttonHeight, 48);
    // One design system (2027-01-01): exactly four text sizes.
    expect(FFDesign.textTitle, 20);
    expect(FFDesign.textSection, 16);
    expect(FFDesign.textBody, 14);
    expect(FFDesign.textCaption, 12);
    expect(FFDesign.buttonFontSize, 15);
    expect(FFDesign.headerTitleSize, FFDesign.textTitle);
    expect(FFDesign.radiusPill, 999);
    expect(FFDesign.radiusInner, 12);
    expect(FFDesign.fieldHeight, 52);
    expect(FFDesign.cardRadius, 20);
    expect(FFDesign.pagePadding, 20);
    expect(FFDesign.cardPadding, 14);
    expect(FFDesign.sectionGap, 20);
    expect(FFDesign.sheetRadius, 28);
    expect(FFColors.surface, const Color(0xFF0F1511));
    expect(FFColors.muted, const Color(0xFFB4C3B7));
    expect(FFColors.border, const Color(0xFF1E2A22));
    expect(FFColors.bg, const Color(0xFF050807));
    expect(FFColors.accent, const Color(0xFF8FE000));
  });

  testWidgets('primary and secondary buttons use 48px compact standard', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ffTheme(),
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {},
                  child: const Text('Enroll · Choose Package', maxLines: 1),
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {},
                  child: const Text('View meals', maxLines: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FilledButton)).height, 48);
    expect(tester.getSize(find.byType(OutlinedButton)).height, 48);
  });

  testWidgets('bottom nav prototype geometry, no overflow at phone widths', (
    tester,
  ) async {
    for (final w in [320.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(w, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var tapped = -1;
      await tester.pumpWidget(
        MaterialApp(
          theme: ffTheme(),
          home: Scaffold(
            bottomNavigationBar: FFBottomNav(
              index: 0,
              onSelect: (i) => tapped = i,
              items: const [
                (icon: LucideIcons.home, label: 'Home'),
                (icon: LucideIcons.users, label: 'Coach'),
                (icon: LucideIcons.dumbbell, label: 'Workout'),
                (icon: LucideIcons.apple, label: 'Diet'),
                (icon: LucideIcons.heartPulse, label: 'Health'),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'width $w');
      // bar = 56 item + 6*2 padding; width capped at 520, page px-20
      final bar = tester.getSize(find.byType(BackdropFilter));
      expect(bar.height, 68);
      expect(bar.width, w - 40);
      await tester.tap(find.text('Diet'));
      expect(tapped, 3);
    }
  });

  testWidgets('TSeg 44px options on well; FFField 52px 16px semibold', (
    tester,
  ) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        theme: ffTheme(),
        home: Scaffold(
          body: Column(
            children: [
              TSeg(
                options: const [
                  (id: 'a', label: 'Online'),
                  (id: 'b', label: 'Offline'),
                ],
                value: 'a',
                onChange: (_) {},
              ),
              FFField(controller: c, label: 'Age (years)', hint: '28'),
            ],
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(TSeg)).height, 44 + 8 + 2);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style?.fontSize, 16);
    expect(field.style?.fontWeight, FontWeight.w600);
    expect(tester.getSize(find.byType(TextField)).height, 52);
    expect(find.text('Age (years)'), findsOneWidget);
  });

  testWidgets('muscle pair: two 1:2 figures, gap 4', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: FinalMuscleBody(muscles: ['Chest'], height: 88)),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FinalMuscleBody)), const Size(92, 88));
    expect(find.byType(Image), findsNWidgets(2));
  });
}
