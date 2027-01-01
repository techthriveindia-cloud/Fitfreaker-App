import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/features/nutrition/ai_nutrition.dart';

void main() {
  group('AI meal text log', () {
    test('combo split with quantities', () {
      final r = estimateMealText('2 roti and 1 bowl dal');
      expect(r.items.length, 2);
      expect(r.items[0]['name'], contains('Roti'));
      expect(r.items[0]['qty'], 2);
      expect(r.items[1]['name'], 'Dal');
      expect(r.confidence, 'high');
    });

    test('hindi quantity and katori', () {
      final r = estimateMealText('do roti, ek katori dal');
      expect(r.items.length, 2);
      expect(r.items[0]['qty'], 2);
      expect(r.items[1]['unit'], 'katori');
      // katori 150g < bowl 200g, so less than a full bowl of dal
      expect(r.items[1]['grams'], 150);
    });

    test('grams scaling and macro-consistent kcal', () {
      final r = estimateMealText('100g paneer');
      final it = r.items.single;
      expect(it['protein'], 18);
      final macroKcal =
          (it['protein'] as num) * 4 +
          (it['carbs'] as num) * 4 +
          (it['fat'] as num) * 9;
      expect((it['kcal'] as num).toDouble(), closeTo(macroKcal, 1));
    });

    test('plate of rice is bigger than bowl of rice', () {
      final plate = estimateMealText('1 plate rice').items.single;
      final bowl = estimateMealText('1 bowl rice').items.single;
      expect(plate['kcal'] as num, greaterThan(bowl['kcal'] as num));
    });

    test('assumed quantity lowers confidence and asks clarification', () {
      final r = estimateMealText('dal');
      expect(r.items.single['assumedQty'], true);
      expect(r.questions, isNotEmpty);
      expect(r.confidence, isNot('high'));
    });

    test('modifiers: less oil, without sugar', () {
      final plain = estimateMealText('1 bowl sabzi').items.single;
      final light = estimateMealText('1 bowl sabzi less oil').items.single;
      expect(light['fat'] as num, lessThan(plain['fat'] as num));
      final tea = estimateMealText('1 cup chai without sugar').items.single;
      final sweet = estimateMealText('1 cup chai').items.single;
      expect(tea['carbs'] as num, lessThan(sweet['carbs'] as num));
    });

    test('fraction and range', () {
      expect(estimateMealText('1/2 plate biryani').items.single['qty'], 0.5);
      final range = estimateMealText('2-3 idli');
      expect(range.items.single['qty'], 2.5);
      expect(range.items.single['confidence'] as num, lessThan(0.92));
    });

    test('unknown food is low confidence with a range, not invented exact', () {
      final r = estimateMealText('1 bowl unicorn stew');
      expect(r.items.single['confidenceLabel'], 'low');
      expect(r.items.single['kcalLow'], isNotNull);
      expect(r.questions, isNotEmpty);
    });

    test('egg white wins over egg; chicken biryani wins over chicken', () {
      expect(
        estimateMealText('4 egg whites').items.single['name'],
        'Egg White',
      );
      expect(
        estimateMealText('1 plate chicken biryani').items.single['name'],
        'Chicken Biryani',
      );
    });
  });

  group('meal vision', () {
    test('local fallback is honest: not true vision', () async {
      final r = await const LocalFallbackVisionService().analyze(
        imageBytes: const [1, 2, 3],
        dishHint: '2 idli, 1 bowl sambar',
      );
      expect(r.isTrueVision, false);
      expect(r.provider, 'local-fallback');
      expect(r.items.length, 2);
    });
  });

  group('dish name from detected items (2027-01-01 regression)', () {
    test('appam plate is not labelled with planned roti meal', () {
      final name = dishNameFromItems([
        {'name': 'Rice Appam', 'kcal': 194},
        {'name': 'Mutton Gravy', 'kcal': 240},
        {'name': 'Boiled Egg', 'kcal': 69},
        {'name': 'Raw Onion', 'kcal': 4},
      ]);
      expect(name, 'Rice Appam + Mutton Gravy + Boiled Egg');
      expect(name, isNot(contains('Roti')));
    });

    test('dedupe, cap 4, empty and garnish-only', () {
      expect(dishNameFromItems([]), '');
      expect(
        dishNameFromItems([
          {'name': 'Idli', 'kcal': 120},
          {'name': 'idli', 'kcal': 40},
          {'name': 'Sambar', 'kcal': 130},
        ]),
        'Idli + Sambar',
      );
      expect(
        dishNameFromItems([
          {'name': 'Raw Onion', 'kcal': 4},
        ]),
        'Raw Onion',
      );
    });

    test('fallback knows appam + mutton gravy + boiled egg', () async {
      final r = await const LocalFallbackVisionService().analyze(
        imageBytes: const [1, 2, 3],
        dishHint: '2 appam, 1 katori mutton gravy, 1 boiled egg',
      );
      expect(
        r.items.map((e) => e['name']),
        containsAll(['Rice Appam', 'Mutton Gravy', 'Boiled Egg']),
      );
      expect(r.dishName, 'Rice Appam + Mutton Gravy + Boiled Egg');
      expect(r.dishName, isNot(contains('Roti')));
    });

    test('indian meals: idli-sambar, masala dosa, biryani', () {
      expect(
        estimateMealText('3 idli and 1 bowl sambar').items
            .map((e) => e['name']),
        containsAll(['Idli', 'Sambar']),
      );
      expect(
        estimateMealText('1 masala dosa').items.single['name'],
        'Masala Dosa',
      );
      expect(
        estimateMealText('1 plate chicken biryani').items.single['name'],
        'Chicken Biryani',
      );
      expect(estimateMealText('2 puttu').items.single['name'], 'Puttu');
      expect(
        estimateMealText('3 idiyappam and 1 bowl kadala curry').items
            .map((e) => e['name']),
        containsAll(['Idiyappam', 'Kadala Curry']),
      );
      expect(estimateMealText('2 neer dosa').items.single['name'], 'Neer Dosa');
    });

    test('negated foods are not logged', () {
      final r = estimateMealText('2 roti without dal');
      expect(r.items.map((e) => e['name']), ['Roti / Chapati']);
      final r2 = estimateMealText('no rice, only grilled chicken');
      expect(r2.items.map((e) => e['name']), ['Grilled Chicken']);
      // "no oil" is a modifier, not a negation of the sabzi.
      final r3 = estimateMealText('1 bowl sabzi no oil');
      expect(r3.items.single['name'], 'Sabzi / Veg Curry');
      expect(estimateMealText('without dal').items, isEmpty);
    });

    test('duplicate rows merge, confidence does not inflate', () {
      final r = estimateMealText('2 roti, 1 roti');
      expect(r.items.length, 1);
      expect(r.items.single['qty'], 3);
    });
  });

  group('vision item normalisation', () {
    test('appam plate: veg flags, dish name, confidence cap', () {
      final items = normaliseVisionItems([
        {
          'name': 'Rice Appam',
          'qty': 2,
          'unit': 'piece',
          'grams': 120,
          'kcal': 194,
          'protein': 5,
          'carbs': 40,
          'fat': 3,
          'fibre': 2,
          'confidence': 0.92,
        },
        {
          'name': 'Mutton Gravy',
          'qty': 1,
          'unit': 'katori',
          'grams': 150,
          'kcal': 240,
          'protein': 17,
          'carbs': 6,
          'fat': 16,
          'fibre': 1,
          'confidence': 0.62,
        },
        {
          'name': 'Boiled Egg',
          'qty': 1,
          'unit': 'piece',
          'grams': 50,
          'kcal': 69,
          'protein': 6.3,
          'carbs': 0.6,
          'fat': 5.3,
          'fibre': 0,
          'confidence': 0.95,
        },
        {
          'name': 'Raw Onion',
          'qty': 1,
          'unit': 'slice',
          'grams': 20,
          'kcal': 4,
          'protein': 0.2,
          'carbs': 1.9,
          'fat': 0,
          'fibre': 0.3,
          'confidence': 0.8,
        },
      ]);
      expect(
        dishNameFromItems(items),
        'Rice Appam + Mutton Gravy + Boiled Egg',
      );
      expect(items[0]['veg'], true);
      expect(items[1]['veg'], false);
      expect(items[2]['veg'], false);
      // Server said high; weakest main item (gravy 0.62) caps it.
      expect(visionConfidenceLabel(items, 'high'), 'medium');
      expect(visionConfidenceLabel([], 'high'), 'low');
      for (final it in items) {
        expect(it['kcalLow'] as num, lessThanOrEqualTo(it['kcal'] as num));
        expect(it['kcalHigh'] as num, greaterThanOrEqualTo(it['kcal'] as num));
      }
    });

    test('impossible macros are scaled to grams, confidence lowered', () {
      final items = normaliseVisionItems([
        {
          'name': 'Paneer',
          'qty': 1,
          'unit': 'serving',
          'grams': 50,
          'protein': 60,
          'carbs': 60,
          'fat': 60,
          'fibre': 5,
          'confidence': 0.95,
        },
      ]);
      final it = items.single;
      final mass =
          (it['protein'] as num) + (it['carbs'] as num) + (it['fat'] as num);
      expect(mass, lessThanOrEqualTo(51));
      expect(it['confidence'] as num, lessThanOrEqualTo(0.5));
    });

    test('duplicate vision rows merge; kcal without macros is low trust', () {
      final items = normaliseVisionItems([
        {
          'name': 'Idli',
          'qty': 1,
          'unit': 'piece',
          'grams': 40,
          'protein': 2,
          'carbs': 12,
          'fat': 0.4,
          'confidence': 0.9,
        },
        {
          'name': 'Idli',
          'qty': 2,
          'unit': 'piece',
          'grams': 80,
          'protein': 4,
          'carbs': 24,
          'fat': 0.8,
          'confidence': 0.7,
        },
        {'name': 'Mystery', 'qty': 1, 'unit': 'bowl', 'kcal': 300},
      ]);
      expect(items.length, 2);
      expect(items[0]['qty'], 3);
      expect(items[0]['confidence'], 0.7);
      expect(items[1]['confidence'] as num, lessThanOrEqualTo(0.4));
    });
  });
}
