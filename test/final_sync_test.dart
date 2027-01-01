import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/app/final_sync.dart';

void main() {
  test('final templates counts', () {
    expect(finalWorkoutTemplateNames.length, 49);
    expect(finalDietTemplateNames.length, 12);
  });
  test('muscle body widget constructs', () {
    const w = FinalMuscleBody(muscles: ['Chest', 'Legs']);
    expect(w.muscles, contains('Chest'));
  });
}
