// Workout animation regression (Mahesh 2027-01-01): the bundled
// exercise animation must play in preview/player/detail — never a
// placeholder video. Seed/custom exercises resolve by name/alias.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/app/final_sync.dart';

void main() {
  test('no Big Buck Bunny placeholder anywhere in lib', () {
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is File && f.path.endsWith('.dart')) {
        expect(
          f.readAsStringSync(),
          isNot(
            contains(
              'aqz-KE-'
              'bpKQ',
            ),
          ),
          reason: f.path,
        );
      }
    }
  });

  test('Barbell Squat resolves by name to its bundled animation', () {
    final a = finalBundledAnimationForExercise({'name': 'Barbell Squat'});
    expect(a, isNotNull);
    expect(a!.asset, 'assets/exercises/media/everkinetic-485/animation.webp');
    expect(a.animated, isTrue);
    expect(File(a.asset).existsSync(), isTrue);
  });

  test('seed exercises with empty demo fields resolve by name', () {
    for (final name in [
      'Barbell Bench Press',
      'Overhead Press',
      'Cable Fly',
      'Tricep Pushdown',
      'Shoulder Press',
      'Cable Lat Pulldown',
      'Barbell Bent Over Row',
      'Dumbbell Hammer Curl',
      'Hip Thrust',
    ]) {
      final a = finalBundledAnimationForExercise({
        'name': name,
        'demo': '',
        'demoType': '',
        'demoUrl': '',
      });
      expect(a, isNotNull, reason: name);
      expect(File(a!.asset).existsSync(), isTrue, reason: name);
    }
  });

  test('alias and DB-normalised names resolve', () {
    expect(finalBundledAnimationForName('One-Arm DB Row'), isNotNull);
    expect(finalBundledAnimationForName('push ups'), isNotNull);
  });

  test('hold exercise uses a still, closest is labelled', () {
    final plank = finalBundledAnimationForExercise({'name': 'Plank'});
    expect(plank, isNotNull);
    expect(plank!.animated, isFalse);
    expect(plank.asset, endsWith('still.webp'));
    final facePull = finalBundledAnimationForExercise({'name': 'Face Pull'});
    expect(facePull!.closest, isTrue);
  });

  test('prototype name wins over catalogue animationId', () {
    // Catalogue Lat Pulldown id differs from the prototype map choice.
    final a = finalBundledAnimationForExercise({
      'name': 'Lat Pulldown',
      'animationId': 'wger-158',
    });
    expect(a!.asset, contains('gw-neutral-pulldown-upright'));
  });

  test('unmatched custom and no-media exercises fall back', () {
    expect(
      finalBundledAnimationForExercise({'name': 'My Invented Move XYZ'}),
      isNull,
    );
    expect(
      finalBundledAnimationForExercise({
        'name': 'Hand Grip',
        'animationId': 'wger-279',
      }),
      isNull,
    );
    expect(
      finalBundledAnimationForExercise({
        'name': 'Side-laying interior rotation',
        'animationId': 'wger-1582',
      }),
      isNull,
    );
  });

  testWidgets('animation card plays bundled media with credit + pause', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FinalExerciseAnimationCard(
            exercise: {'name': 'Barbell Squat'},
            muscle: 'Quads',
            equipment: 'Barbell',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Minimize'), findsOneWidget);
    expect(find.textContaining('CC BY-SA 4.0'), findsOneWidget);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('hold card shows Hold position, no pause pill', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FinalExerciseAnimationCard(
            exercise: {'name': 'Plank'},
            muscle: 'Core',
            equipment: 'Bodyweight',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Hold position'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
  });
}
