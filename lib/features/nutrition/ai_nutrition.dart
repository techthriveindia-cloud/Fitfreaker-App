import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// FitFreaker AI nutrition engine.
///
/// Accuracy model (honest, no fake claims):
/// * Text log: deterministic parser over an Indian-food table. It splits
///   combos ("2 roti and 1 bowl dal"), reads Hindi/Indian quantity words
///   and units (katori, mutthi, chammach, glass, plate), fractions,
///   ranges, small/medium/large, and cooking modifiers (less oil,
///   extra ghee, fried, grilled, without sugar). Every item carries a
///   0-1 confidence, the reason for it, and a clarification question
///   when the portion was assumed or the food is unknown.
/// * Calories are macro-consistent: kcal = 4*protein + 4*carbs + 9*fat
///   (Atwater), so totals never contradict the macros shown.
/// * Photo: [MealVisionService] is pluggable. True vision runs
///   server-side (no API key in the client) via
///   [HttpMealVisionService] when FF_AI_VISION_URL is configured;
///   until then [LocalFallbackVisionService] estimates from the
///   user-confirmed dish text and is labelled as a fallback, never
///   as image recognition.
class AiFood {
  const AiFood(
    this.name,
    this.aliases,
    this.unit,
    this.grams,
    this.protein,
    this.carbs,
    this.fat,
    this.fibre, {
    this.veg = true,
    this.micros = const {},
  });
  final String name;
  final List<String> aliases;
  final String unit; // default portion unit
  final double grams; // grams (or ml) in one default portion
  final double protein, carbs, fat, fibre; // per default portion
  final bool veg;
  final Map<String, double> micros; // per default portion
  double get kcal => protein * 4 + carbs * 4 + fat * 9;
}

/// Indian food table. Values are standard reference estimates per stated
/// portion (cooked weight unless the name says raw/dry). Portion weight
/// is the single biggest error source, so grams are explicit per food.
const aiFoodDb = <AiFood>[
  // --- eggs / dairy / protein ---
  AiFood(
    'Boiled Egg',
    ['boiled egg', 'anda', 'egg'],
    'piece',
    50,
    6.3,
    0.6,
    5.3,
    0,
    veg: false,
    micros: {
      'vitaminD_mcg': 1.1,
      'vitaminB12_mcg': 0.6,
      'calcium_mg': 28,
      'iron_mg': 0.9,
      'sodium_mg': 62,
      'saturatedFat': 1.6,
    },
  ),
  AiFood(
    'Egg White',
    ['egg white', 'egg whites', 'ande ka safed'],
    'piece',
    33,
    3.6,
    0.2,
    0.1,
    0,
    veg: false,
    micros: {'sodium_mg': 55, 'potassium_mg': 54},
  ),
  AiFood(
    'Egg Omelette',
    ['omelette', 'omlette', 'omelet'],
    'piece',
    60,
    7,
    1,
    8.5,
    0,
    veg: false,
    micros: {'sodium_mg': 160, 'saturatedFat': 2.6},
  ),
  AiFood(
    'Egg Bhurji',
    ['egg bhurji', 'anda bhurji', 'scrambled egg'],
    'bowl',
    120,
    13,
    4,
    14,
    1,
    veg: false,
    micros: {'sodium_mg': 420},
  ),
  AiFood(
    'Egg Curry',
    ['egg curry', 'anda curry'],
    'bowl',
    200,
    13,
    9,
    15,
    2,
    veg: false,
    micros: {'iron_mg': 1.8, 'sodium_mg': 520},
  ),
  AiFood(
    'Milk',
    ['milk', 'doodh'],
    'glass',
    200,
    6.4,
    9.6,
    6.6,
    0,
    micros: {
      'calcium_mg': 226,
      'vitaminB12_mcg': 0.9,
      'potassium_mg': 300,
      'totalSugar': 9.6,
      'saturatedFat': 4.2,
    },
  ),
  AiFood(
    'Toned Milk',
    ['toned milk', 'low fat milk', 'skim milk'],
    'glass',
    200,
    6.6,
    9.8,
    3,
    0,
    micros: {'calcium_mg': 240, 'totalSugar': 9.8},
  ),
  AiFood(
    'Curd / Dahi',
    ['curd', 'dahi', 'yogurt', 'yoghurt'],
    'bowl',
    150,
    5.3,
    7,
    4.9,
    0,
    micros: {'calcium_mg': 165, 'potassium_mg': 234, 'totalSugar': 7},
  ),
  AiFood(
    'Greek Yogurt',
    ['greek yogurt', 'hung curd'],
    'cup',
    170,
    17,
    6,
    0.7,
    0,
    micros: {'calcium_mg': 190, 'sodium_mg': 60},
  ),
  AiFood(
    'Buttermilk / Chaas',
    ['buttermilk', 'chaas', 'chhaas'],
    'glass',
    200,
    3.3,
    5.4,
    2.2,
    0,
    micros: {'calcium_mg': 116, 'sodium_mg': 210},
  ),
  AiFood(
    'Lassi',
    ['lassi', 'sweet lassi'],
    'glass',
    250,
    8,
    38,
    8,
    0,
    micros: {'calcium_mg': 280, 'totalSugar': 34, 'addedSugar': 22},
  ),
  AiFood(
    'Paneer',
    ['paneer'],
    'serving',
    100,
    18,
    3.6,
    20.8,
    0,
    micros: {'calcium_mg': 480, 'saturatedFat': 13},
  ),
  AiFood(
    'Paneer Bhurji',
    ['paneer bhurji'],
    'bowl',
    150,
    24,
    8,
    28,
    2,
    micros: {'calcium_mg': 560, 'sodium_mg': 480},
  ),
  AiFood(
    'Palak Paneer',
    ['palak paneer'],
    'bowl',
    200,
    16,
    10,
    20,
    4,
    micros: {'calcium_mg': 520, 'iron_mg': 3.4, 'vitaminA_mcg': 420},
  ),
  AiFood(
    'Paneer Butter Masala',
    ['paneer butter masala', 'paneer makhani'],
    'bowl',
    200,
    15,
    14,
    30,
    3,
    micros: {'calcium_mg': 460, 'saturatedFat': 14, 'sodium_mg': 620},
  ),
  AiFood(
    'Tofu',
    ['tofu', 'soya paneer'],
    'serving',
    100,
    8,
    1.7,
    4.8,
    0.3,
    micros: {'calcium_mg': 350, 'iron_mg': 2.7},
  ),
  AiFood(
    'Soya Chunks (dry)',
    ['soya chunks', 'soya nuggets', 'meal maker'],
    'serving',
    50,
    26,
    16.5,
    0.5,
    6.5,
    micros: {'iron_mg': 10, 'calcium_mg': 175},
  ),
  AiFood(
    'Whey Protein',
    ['whey', 'protein shake', 'protein powder', 'whey protein'],
    'scoop',
    30,
    24,
    3,
    1.5,
    0.5,
    micros: {'calcium_mg': 130, 'sodium_mg': 110},
  ),
  AiFood(
    'Protein Bar',
    ['protein bar'],
    'piece',
    60,
    20,
    22,
    7,
    5,
    micros: {'sodium_mg': 210},
  ),
  AiFood(
    'Grilled Chicken',
    ['grilled chicken', 'chicken breast', 'chicken tikka', 'tandoori chicken'],
    'serving',
    150,
    46,
    2,
    6,
    0,
    veg: false,
    micros: {'potassium_mg': 500, 'sodium_mg': 380},
  ),
  AiFood(
    'Raw Chicken',
    ['raw chicken'],
    'serving',
    100,
    22.5,
    0,
    2.6,
    0,
    veg: false,
  ),
  AiFood(
    'Chicken Curry',
    ['chicken curry', 'murgh curry'],
    'bowl',
    200,
    30,
    8,
    18,
    1.5,
    veg: false,
    micros: {'iron_mg': 1.8, 'sodium_mg': 520},
  ),
  AiFood(
    'Butter Chicken',
    ['butter chicken', 'murgh makhani'],
    'bowl',
    220,
    28,
    12,
    30,
    2,
    veg: false,
    micros: {'saturatedFat': 13, 'sodium_mg': 680},
  ),
  AiFood(
    'Chicken Biryani',
    ['chicken biryani'],
    'plate',
    380,
    32,
    72,
    20,
    4,
    veg: false,
    micros: {'sodium_mg': 1050, 'iron_mg': 3},
  ),
  AiFood(
    'Mutton Curry',
    ['mutton curry', 'mutton', 'lamb curry', 'gosht'],
    'bowl',
    200,
    26,
    7,
    26,
    1.5,
    veg: false,
    micros: {'iron_mg': 3.2, 'sodium_mg': 560, 'saturatedFat': 11},
  ),
  // Gravy served in a katori (mostly sauce, some pieces) is lighter
  // than a bowl of curry with meat — keep the names distinct so the
  // log says what was actually on the plate (appam plate, 2027-01-01:
  // 1 katori mutton gravy ≈ 240 kcal).
  AiFood(
    'Mutton Gravy',
    ['mutton gravy', 'mutton curry gravy'],
    'katori',
    150,
    17,
    6,
    16,
    1,
    veg: false,
    micros: {'iron_mg': 2.4, 'sodium_mg': 480, 'saturatedFat': 6.5},
  ),
  AiFood(
    'Chicken Gravy',
    ['chicken gravy', 'chicken curry gravy'],
    'katori',
    150,
    18,
    6,
    13,
    1,
    veg: false,
    micros: {'iron_mg': 1.4, 'sodium_mg': 460},
  ),
  AiFood(
    'Gravy',
    ['gravy', 'curry gravy'],
    'katori',
    150,
    6,
    8,
    14,
    1.5,
    micros: {'sodium_mg': 480},
  ),
  AiFood(
    'Fish Curry',
    ['fish curry', 'machli curry'],
    'bowl',
    200,
    26,
    7,
    13,
    1.5,
    veg: false,
    micros: {'vitaminD_mcg': 5, 'vitaminB12_mcg': 2.6, 'sodium_mg': 520},
  ),
  AiFood(
    'Grilled Fish',
    ['grilled fish', 'fish fry', 'fried fish', 'fish'],
    'piece',
    150,
    32,
    2,
    9,
    0,
    veg: false,
    micros: {'vitaminD_mcg': 6, 'vitaminB12_mcg': 3},
  ),
  AiFood(
    'Prawns',
    ['prawns', 'prawn', 'shrimp', 'jhinga'],
    'serving',
    150,
    30,
    2,
    2,
    0,
    veg: false,
    micros: {'vitaminB12_mcg': 1.8, 'sodium_mg': 320},
  ),
  AiFood(
    'Chicken Kebab',
    ['kebab', 'seekh kebab', 'chicken kebab'],
    'piece',
    60,
    11,
    2,
    6,
    0.5,
    veg: false,
    micros: {'sodium_mg': 320},
  ),
  // --- breads / rice / grains ---
  AiFood(
    'Roti / Chapati',
    ['roti', 'chapati', 'phulka', 'fulka'],
    'piece',
    30,
    3,
    18,
    2.5,
    2.2,
    micros: {'iron_mg': 1.1, 'sodium_mg': 120},
  ),
  AiFood(
    'Paratha',
    ['paratha', 'parantha'],
    'piece',
    60,
    4,
    28,
    9,
    2.8,
    micros: {'sodium_mg': 260, 'saturatedFat': 3.4},
  ),
  AiFood(
    'Aloo Paratha',
    ['aloo paratha'],
    'piece',
    90,
    5,
    42,
    11,
    4,
    micros: {'sodium_mg': 420, 'potassium_mg': 380},
  ),
  AiFood(
    'Naan',
    ['naan', 'butter naan'],
    'piece',
    90,
    8,
    48,
    7,
    2,
    micros: {'sodium_mg': 480},
  ),
  AiFood(
    'Puri',
    ['puri', 'poori'],
    'piece',
    25,
    1.5,
    11,
    6,
    1,
    micros: {'sodium_mg': 140},
  ),
  AiFood(
    'Bhatura',
    ['bhatura', 'bhature'],
    'piece',
    70,
    6,
    34,
    12,
    2,
    micros: {'sodium_mg': 420},
  ),
  AiFood('Thepla', ['thepla', 'methi thepla'], 'piece', 40, 3, 18, 6, 2.5),
  AiFood(
    'Bread Slice',
    ['bread', 'toast', 'bread slice'],
    'slice',
    25,
    2.2,
    12,
    0.9,
    0.7,
    micros: {'sodium_mg': 120},
  ),
  AiFood(
    'Brown Bread',
    ['brown bread', 'whole wheat bread', 'multigrain bread'],
    'slice',
    28,
    3,
    13,
    1.1,
    2,
    micros: {'sodium_mg': 130},
  ),
  AiFood(
    'Pav',
    ['pav', 'bun'],
    'piece',
    50,
    4.5,
    26,
    2.5,
    1.2,
    micros: {'sodium_mg': 280},
  ),
  AiFood(
    'Cooked Rice',
    ['rice', 'chawal', 'steamed rice', 'white rice'],
    'bowl',
    150,
    4,
    42,
    0.5,
    0.6,
    micros: {'potassium_mg': 53, 'sodium_mg': 5},
  ),
  AiFood(
    'Brown Rice',
    ['brown rice'],
    'bowl',
    150,
    3.5,
    35,
    1.4,
    2.7,
    micros: {'magnesium_mg': 64},
  ),
  AiFood(
    'Jeera Rice',
    ['jeera rice'],
    'bowl',
    180,
    4.5,
    50,
    6,
    1.5,
    micros: {'sodium_mg': 320},
  ),
  AiFood(
    'Veg Pulao',
    ['pulao', 'veg pulao', 'vegetable pulao'],
    'plate',
    300,
    7,
    62,
    10,
    5,
    micros: {'sodium_mg': 640},
  ),
  AiFood(
    'Veg Biryani',
    ['veg biryani', 'vegetable biryani', 'biryani'],
    'plate',
    350,
    10,
    78,
    18,
    5,
    micros: {'sodium_mg': 920},
  ),
  AiFood(
    'Fried Rice',
    ['fried rice'],
    'plate',
    300,
    8,
    64,
    12,
    4,
    micros: {'sodium_mg': 780},
  ),
  AiFood(
    'Lemon Rice',
    ['lemon rice'],
    'bowl',
    200,
    5,
    52,
    9,
    2.5,
    micros: {'sodium_mg': 520},
  ),
  AiFood(
    'Curd Rice',
    ['curd rice', 'thayir sadam'],
    'bowl',
    250,
    10,
    60,
    10,
    1.6,
    micros: {'calcium_mg': 180, 'sodium_mg': 540},
  ),
  AiFood(
    'Khichdi',
    ['khichdi', 'khichri'],
    'bowl',
    250,
    10,
    52,
    8,
    5,
    micros: {'iron_mg': 2.2, 'sodium_mg': 520},
  ),
  AiFood(
    'Quinoa (cooked)',
    ['quinoa'],
    'cup',
    185,
    8,
    39,
    3.6,
    5.2,
    micros: {'magnesium_mg': 118, 'iron_mg': 2.8},
  ),
  AiFood(
    'Raw Oats',
    ['oats', 'oatmeal'],
    'serving',
    40,
    5.3,
    26.5,
    2.8,
    4.2,
    micros: {'iron_mg': 1.9, 'magnesium_mg': 71},
  ),
  AiFood(
    'Oats with Milk',
    ['oats with milk', 'oats porridge', 'porridge'],
    'bowl',
    280,
    12,
    42,
    8,
    4.5,
    micros: {'calcium_mg': 240},
  ),
  AiFood(
    'Muesli / Granola',
    ['muesli', 'granola'],
    'serving',
    50,
    5,
    32,
    7,
    4,
    micros: {'iron_mg': 2},
  ),
  AiFood(
    'Cornflakes with Milk',
    ['cornflakes', 'cereal'],
    'bowl',
    220,
    7,
    48,
    4,
    2,
    micros: {'calcium_mg': 220, 'totalSugar': 16},
  ),
  AiFood(
    'Pasta',
    ['pasta', 'penne', 'spaghetti'],
    'plate',
    300,
    12,
    62,
    12,
    5,
    micros: {'sodium_mg': 640},
  ),
  AiFood(
    'Noodles / Maggi',
    ['noodles', 'maggi', 'hakka noodles', 'chowmein'],
    'plate',
    280,
    9,
    56,
    13,
    4,
    micros: {'sodium_mg': 1100},
  ),
  AiFood(
    'Momos',
    ['momos', 'momo', 'dumplings'],
    'piece',
    35,
    2.5,
    7,
    2,
    0.8,
    micros: {'sodium_mg': 180},
  ),
  // --- south indian / breakfast ---
  AiFood(
    'Idli',
    ['idli'],
    'piece',
    40,
    2,
    12,
    0.4,
    0.8,
    micros: {'sodium_mg': 90},
  ),
  AiFood(
    'Dosa',
    ['plain dosa', 'dosa'],
    'piece',
    90,
    4.5,
    32,
    6,
    2,
    micros: {'sodium_mg': 380},
  ),
  AiFood(
    'Masala Dosa',
    ['masala dosa'],
    'piece',
    150,
    7,
    48,
    11,
    3.5,
    micros: {'sodium_mg': 560, 'potassium_mg': 420},
  ),
  AiFood(
    'Uttapam',
    ['uttapam', 'uthappam'],
    'piece',
    120,
    5,
    36,
    7,
    3,
    micros: {'sodium_mg': 460},
  ),
  AiFood(
    'Rice Appam',
    ['rice appam', 'appam', 'palappam', 'vellayappam'],
    'piece',
    60,
    2.5,
    20,
    1.5,
    1,
    micros: {'sodium_mg': 120},
  ),
  AiFood(
    'Idiyappam',
    ['idiyappam', 'string hoppers', 'nool puttu'],
    'piece',
    50,
    1.8,
    18,
    0.8,
    0.8,
    micros: {'sodium_mg': 110},
  ),
  AiFood(
    'Neer Dosa',
    ['neer dosa'],
    'piece',
    60,
    2,
    16,
    2.5,
    0.8,
    micros: {'sodium_mg': 180},
  ),
  AiFood(
    'Ragi Mudde',
    ['ragi mudde', 'ragi ball'],
    'piece',
    120,
    3,
    34,
    1,
    4,
    micros: {'calcium_mg': 130, 'iron_mg': 1.6},
  ),
  AiFood(
    'Kadala Curry',
    ['kadala curry', 'kala chana curry'],
    'bowl',
    200,
    11,
    34,
    9,
    9,
    micros: {'iron_mg': 3, 'folate_mcg': 160, 'sodium_mg': 460},
  ),
  AiFood(
    'Avial',
    ['avial'],
    'bowl',
    150,
    4,
    14,
    10,
    4,
    micros: {'potassium_mg': 480, 'sodium_mg': 380},
  ),
  AiFood(
    'Bisi Bele Bath',
    ['bisi bele bath', 'bisibelebath'],
    'plate',
    300,
    11,
    58,
    11,
    6,
    micros: {'iron_mg': 2.8, 'sodium_mg': 680},
  ),
  AiFood(
    'Raw Onion',
    ['raw onion', 'onion slice', 'sliced onion'],
    'slice',
    20,
    0.2,
    1.9,
    0,
    0.3,
    micros: {'vitaminC_mg': 1.4},
  ),
  AiFood(
    'Puttu',
    ['puttu', 'pittu'],
    'piece',
    100,
    3,
    38,
    2,
    2,
    micros: {'sodium_mg': 150},
  ),
  AiFood(
    'Medu Vada',
    ['medu vada', 'vada', 'wada'],
    'piece',
    50,
    3,
    14,
    8,
    2,
    micros: {'sodium_mg': 260},
  ),
  AiFood(
    'Sambar',
    ['sambar', 'sambhar'],
    'bowl',
    200,
    6,
    18,
    3.6,
    4,
    micros: {'iron_mg': 1.6, 'potassium_mg': 380, 'sodium_mg': 480},
  ),
  AiFood(
    'Rasam',
    ['rasam'],
    'bowl',
    200,
    3,
    12,
    3,
    2.5,
    micros: {'vitaminC_mg': 18, 'sodium_mg': 620},
  ),
  AiFood(
    'Coconut Chutney',
    ['coconut chutney', 'chutney'],
    'tbsp',
    30,
    0.8,
    3,
    7,
    1.5,
    micros: {'sodium_mg': 180, 'saturatedFat': 5.5},
  ),
  AiFood(
    'Poha',
    ['poha', 'kanda poha'],
    'plate',
    150,
    7,
    52,
    7,
    3.4,
    micros: {'iron_mg': 2.4, 'sodium_mg': 520},
  ),
  AiFood(
    'Upma',
    ['upma'],
    'bowl',
    180,
    8,
    50,
    9,
    4,
    micros: {'sodium_mg': 560},
  ),
  AiFood(
    'Pongal',
    ['pongal', 'ven pongal'],
    'bowl',
    220,
    8,
    46,
    10,
    3.5,
    micros: {'sodium_mg': 540},
  ),
  AiFood(
    'Dhokla',
    ['dhokla', 'khaman'],
    'piece',
    40,
    2.5,
    9,
    2,
    1,
    micros: {'sodium_mg': 240},
  ),
  AiFood('Handvo', ['handvo'], 'piece', 80, 4, 20, 6, 2.5),
  AiFood(
    'Sabudana Khichdi',
    ['sabudana khichdi', 'sabudana'],
    'plate',
    200,
    3,
    62,
    11,
    3,
    micros: {'sodium_mg': 480},
  ),
  // --- dals / legumes / sabzi ---
  AiFood(
    'Dal',
    [
      'dal',
      'daal',
      'lentil dal',
      'arhar dal',
      'toor dal',
      'moong dal',
      'masoor dal',
    ],
    'bowl',
    200,
    11,
    24,
    4.5,
    6,
    micros: {
      'iron_mg': 3.2,
      'folate_mcg': 140,
      'potassium_mg': 560,
      'sodium_mg': 380,
    },
  ),
  AiFood(
    'Dal Makhani',
    ['dal makhani', 'kali dal'],
    'bowl',
    200,
    11,
    26,
    12,
    7,
    micros: {'iron_mg': 3.4, 'saturatedFat': 5, 'sodium_mg': 520},
  ),
  AiFood(
    'Rajma',
    ['rajma', 'kidney beans'],
    'bowl',
    200,
    13,
    36,
    4,
    10,
    micros: {'iron_mg': 3.6, 'folate_mcg': 180, 'potassium_mg': 720},
  ),
  AiFood(
    'Chole',
    ['chole', 'chana masala', 'chickpea curry', 'chhole'],
    'bowl',
    200,
    12,
    38,
    8,
    9,
    micros: {'iron_mg': 3.4, 'folate_mcg': 200, 'potassium_mg': 620},
  ),
  AiFood(
    'Chole Bhature',
    ['chole bhature'],
    'plate',
    350,
    16,
    78,
    24,
    11,
    micros: {'sodium_mg': 980},
  ),
  AiFood(
    'Pav Bhaji',
    ['pav bhaji'],
    'plate',
    320,
    9,
    58,
    16,
    7,
    micros: {'sodium_mg': 860, 'potassium_mg': 720},
  ),
  AiFood(
    'Sabzi / Veg Curry',
    ['sabzi', 'sabji', 'vegetable curry', 'veg curry', 'mix veg', 'mixed veg'],
    'bowl',
    150,
    3.5,
    14,
    7.5,
    4.5,
    micros: {
      'vitaminC_mg': 28,
      'vitaminA_mcg': 180,
      'potassium_mg': 460,
      'sodium_mg': 420,
    },
  ),
  AiFood(
    'Aloo Sabzi',
    ['aloo sabzi', 'aloo ki sabzi', 'jeera aloo'],
    'bowl',
    150,
    3,
    28,
    8,
    4,
    micros: {'potassium_mg': 560, 'sodium_mg': 460},
  ),
  AiFood(
    'Bhindi Masala',
    ['bhindi', 'okra', 'bhindi masala'],
    'bowl',
    150,
    3.5,
    13,
    8,
    5,
    micros: {'vitaminC_mg': 24, 'folate_mcg': 90},
  ),
  AiFood(
    'Palak / Saag',
    ['palak', 'spinach', 'saag', 'methi'],
    'bowl',
    150,
    5,
    10,
    6,
    5,
    micros: {'vitaminA_mcg': 420, 'iron_mg': 2.8, 'calcium_mg': 180},
  ),
  AiFood(
    'Baingan Bharta',
    ['baingan', 'baingan bharta', 'brinjal'],
    'bowl',
    150,
    3,
    13,
    8,
    5,
    micros: {'potassium_mg': 420},
  ),
  AiFood(
    'Lauki / Tinda Sabzi',
    ['lauki', 'tinda', 'ghiya', 'bottle gourd'],
    'bowl',
    150,
    2.5,
    10,
    5,
    3.5,
    micros: {'potassium_mg': 380},
  ),
  AiFood(
    'Gobi Sabzi',
    ['gobi', 'aloo gobi', 'cauliflower'],
    'bowl',
    150,
    3.5,
    15,
    7,
    4.5,
    micros: {'vitaminC_mg': 42},
  ),
  AiFood(
    'Beans / Peas Sabzi',
    ['beans sabzi', 'matar', 'peas', 'french beans'],
    'bowl',
    150,
    5,
    18,
    6,
    6,
    micros: {'vitaminC_mg': 30, 'folate_mcg': 80},
  ),
  AiFood(
    'Mushroom Masala',
    ['mushroom'],
    'bowl',
    150,
    5,
    9,
    7,
    3,
    micros: {'potassium_mg': 480},
  ),
  AiFood(
    'Sprouts Salad',
    ['sprouts', 'sprout salad', 'moong sprouts', 'ankurit'],
    'bowl',
    150,
    13,
    30,
    4,
    7,
    micros: {'vitaminC_mg': 22, 'folate_mcg': 120, 'iron_mg': 2.8},
  ),
  AiFood(
    'Salad',
    ['salad', 'kachumber', 'cucumber', 'kheera'],
    'bowl',
    150,
    1.8,
    8,
    0.5,
    2.8,
    micros: {'vitaminC_mg': 24, 'vitaminA_mcg': 240, 'potassium_mg': 420},
  ),
  AiFood(
    'Raita',
    ['raita'],
    'bowl',
    120,
    4.5,
    7,
    4,
    1,
    micros: {'calcium_mg': 150, 'sodium_mg': 280},
  ),
  AiFood(
    'Soup',
    ['soup', 'tomato soup', 'veg soup'],
    'bowl',
    250,
    4,
    20,
    4,
    3,
    micros: {'sodium_mg': 620, 'vitaminC_mg': 20},
  ),
  AiFood(
    'Thali',
    ['thali', 'full thali', 'meal thali'],
    'plate',
    650,
    22,
    105,
    24,
    10,
    micros: {'sodium_mg': 1400, 'iron_mg': 5},
  ),
  // --- snacks / sweets / drinks ---
  AiFood(
    'Roasted Chana',
    ['roasted chana', 'bhuna chana'],
    'serving',
    50,
    9.5,
    29,
    2.9,
    8.5,
    micros: {'iron_mg': 2.4, 'folate_mcg': 140},
  ),
  AiFood(
    'Peanuts',
    ['peanuts', 'groundnut', 'moongphali'],
    'mutthi',
    30,
    7.8,
    4.8,
    14.7,
    2.6,
    micros: {'magnesium_mg': 50, 'folate_mcg': 73},
  ),
  AiFood(
    'Almonds',
    ['almonds', 'badam'],
    'piece',
    1.2,
    0.26,
    0.26,
    0.6,
    0.15,
    micros: {'calcium_mg': 3.2, 'magnesium_mg': 3.2},
  ),
  AiFood('Walnuts', ['walnuts', 'akhrot'], 'piece', 5, 0.8, 0.7, 3.3, 0.35),
  AiFood('Cashews', ['cashews', 'kaju'], 'piece', 1.6, 0.3, 0.5, 0.7, 0.05),
  AiFood(
    'Mixed Nuts',
    ['mixed nuts', 'dry fruits', 'nuts'],
    'mutthi',
    30,
    5.5,
    7,
    16,
    2.5,
    micros: {'magnesium_mg': 60},
  ),
  AiFood(
    'Peanut Butter',
    ['peanut butter'],
    'tbsp',
    16,
    4,
    3.5,
    8,
    1,
    micros: {'magnesium_mg': 26},
  ),
  AiFood(
    'Chia Seeds',
    ['chia seeds', 'chia'],
    'tbsp',
    12,
    2,
    5,
    3.7,
    4.1,
    micros: {'calcium_mg': 76},
  ),
  AiFood('Flax Seeds', ['flax seeds', 'alsi'], 'tbsp', 10, 1.8, 2.9, 4.2, 2.7),
  AiFood(
    'Samosa',
    ['samosa'],
    'piece',
    80,
    4,
    26,
    13,
    3,
    micros: {'sodium_mg': 420},
  ),
  AiFood(
    'Pakora / Bhaji',
    ['pakora', 'pakoda', 'bhaji', 'fritters'],
    'piece',
    30,
    1.8,
    6,
    5,
    1.2,
    micros: {'sodium_mg': 200},
  ),
  AiFood(
    'Bhel Puri',
    ['bhel puri', 'bhel'],
    'plate',
    180,
    6,
    48,
    8,
    5,
    micros: {'sodium_mg': 720},
  ),
  AiFood(
    'Sev Puri / Pani Puri',
    ['sev puri', 'pani puri', 'golgappa', 'puchka'],
    'piece',
    25,
    0.8,
    6,
    2,
    0.7,
    micros: {'sodium_mg': 160},
  ),
  AiFood(
    'Dahi Vada',
    ['dahi vada'],
    'piece',
    90,
    4,
    16,
    7,
    2,
    micros: {'calcium_mg': 110, 'sodium_mg': 340},
  ),
  AiFood(
    'Namkeen / Mixture',
    ['namkeen', 'mixture', 'bhujia', 'sev'],
    'mutthi',
    30,
    3,
    14,
    11,
    2,
    micros: {'sodium_mg': 380},
  ),
  AiFood(
    'Chips',
    ['chips', 'potato chips', 'wafers'],
    'serving',
    30,
    2,
    16,
    10,
    1.4,
    micros: {'sodium_mg': 180},
  ),
  AiFood('Popcorn', ['popcorn'], 'bowl', 25, 3, 19, 1.2, 3.6),
  AiFood(
    'Biscuits',
    ['biscuit', 'biscuits', 'cookies', 'cookie'],
    'piece',
    12,
    0.7,
    8,
    2.6,
    0.4,
    micros: {'sodium_mg': 60, 'totalSugar': 3.5},
  ),
  AiFood(
    'Gulab Jamun',
    ['gulab jamun'],
    'piece',
    50,
    2,
    28,
    7,
    0.5,
    micros: {'totalSugar': 24, 'addedSugar': 22},
  ),
  AiFood(
    'Rasgulla',
    ['rasgulla'],
    'piece',
    50,
    2.5,
    24,
    0.5,
    0,
    micros: {'totalSugar': 22, 'addedSugar': 20},
  ),
  AiFood(
    'Jalebi',
    ['jalebi'],
    'piece',
    30,
    0.5,
    20,
    6,
    0.3,
    micros: {'totalSugar': 15, 'addedSugar': 15},
  ),
  AiFood(
    'Laddu',
    ['laddu', 'laddoo', 'motichoor laddu', 'besan laddu'],
    'piece',
    45,
    3,
    26,
    10,
    1.5,
    micros: {'totalSugar': 18, 'addedSugar': 16},
  ),
  AiFood(
    'Kheer',
    ['kheer', 'payasam'],
    'bowl',
    180,
    6,
    36,
    7,
    1,
    micros: {'calcium_mg': 220, 'totalSugar': 26},
  ),
  AiFood(
    'Halwa',
    ['halwa', 'suji halwa', 'gajar halwa'],
    'bowl',
    150,
    4,
    42,
    12,
    3,
    micros: {'totalSugar': 28, 'addedSugar': 24},
  ),
  AiFood(
    'Ice Cream',
    ['ice cream', 'icecream'],
    'scoop',
    100,
    3.5,
    24,
    11,
    0.5,
    micros: {'calcium_mg': 130, 'totalSugar': 21},
  ),
  AiFood(
    'Chocolate',
    ['chocolate'],
    'serving',
    40,
    2.5,
    24,
    12,
    2,
    micros: {'totalSugar': 20},
  ),
  AiFood(
    'Sugar',
    ['sugar', 'cheeni'],
    'tsp',
    4,
    0,
    4,
    0,
    0,
    micros: {'totalSugar': 4, 'addedSugar': 4},
  ),
  AiFood(
    'Honey',
    ['honey', 'shahad'],
    'tsp',
    7,
    0,
    5.7,
    0,
    0,
    micros: {'totalSugar': 5.7},
  ),
  AiFood(
    'Jaggery',
    ['jaggery', 'gur'],
    'serving',
    20,
    0.1,
    19,
    0.1,
    0,
    micros: {'iron_mg': 0.6, 'totalSugar': 18},
  ),
  AiFood(
    'Ghee',
    ['ghee'],
    'tsp',
    5,
    0,
    0,
    5,
    0,
    micros: {'saturatedFat': 3.1, 'vitaminA_mcg': 42},
  ),
  AiFood('Oil', ['oil', 'tel'], 'tsp', 5, 0, 0, 5, 0),
  AiFood(
    'Butter',
    ['butter', 'makkhan'],
    'tsp',
    5,
    0,
    0,
    4,
    0,
    micros: {'saturatedFat': 2.6},
  ),
  AiFood(
    'Tea with Milk',
    ['tea', 'chai', 'masala chai'],
    'cup',
    150,
    2,
    8,
    2.2,
    0,
    micros: {'calcium_mg': 70, 'totalSugar': 6, 'addedSugar': 6},
  ),
  AiFood(
    'Black Tea / Coffee',
    ['black tea', 'black coffee', 'green tea'],
    'cup',
    200,
    0.5,
    1,
    0,
    0,
  ),
  AiFood(
    'Coffee with Milk',
    ['coffee', 'filter coffee', 'cappuccino', 'latte'],
    'cup',
    180,
    4,
    12,
    4,
    0,
    micros: {'calcium_mg': 150, 'totalSugar': 9},
  ),
  AiFood(
    'Cold Coffee',
    ['cold coffee'],
    'glass',
    300,
    7,
    42,
    9,
    1,
    micros: {'totalSugar': 34},
  ),
  AiFood(
    'Fruit Juice',
    ['juice', 'orange juice', 'apple juice'],
    'glass',
    200,
    1.4,
    21,
    0.4,
    0.4,
    micros: {'vitaminC_mg': 50, 'totalSugar': 18},
  ),
  AiFood(
    'Coconut Water',
    ['coconut water', 'nariyal pani'],
    'glass',
    250,
    1.8,
    9,
    0.5,
    2.8,
    micros: {'potassium_mg': 600},
  ),
  AiFood(
    'Smoothie',
    ['smoothie', 'banana shake', 'milkshake', 'shake'],
    'glass',
    300,
    10,
    48,
    8,
    4,
    micros: {'calcium_mg': 300, 'totalSugar': 36},
  ),
  AiFood(
    'Soft Drink',
    ['coke', 'cola', 'soda', 'soft drink', 'cold drink', 'sprite', 'fanta'],
    'glass',
    250,
    0,
    27,
    0,
    0,
    micros: {'totalSugar': 27, 'addedSugar': 27},
  ),
  // --- fruits / veg ---
  AiFood(
    'Banana',
    ['banana', 'kela'],
    'piece',
    118,
    1.3,
    27,
    0.4,
    3.1,
    micros: {'potassium_mg': 422, 'totalSugar': 14.4},
  ),
  AiFood(
    'Apple',
    ['apple', 'seb'],
    'piece',
    182,
    0.5,
    25,
    0.3,
    4.4,
    micros: {'vitaminC_mg': 8.4, 'totalSugar': 19},
  ),
  AiFood(
    'Mango',
    ['mango', 'aam'],
    'piece',
    200,
    1.6,
    50,
    0.8,
    3.2,
    micros: {'vitaminC_mg': 72, 'vitaminA_mcg': 108, 'totalSugar': 46},
  ),
  AiFood(
    'Papaya',
    ['papaya', 'papita'],
    'bowl',
    150,
    0.9,
    16,
    0.4,
    2.7,
    micros: {'vitaminC_mg': 91, 'vitaminA_mcg': 71},
  ),
  AiFood(
    'Orange',
    ['orange', 'santra'],
    'piece',
    130,
    1.2,
    15,
    0.2,
    3.1,
    micros: {'vitaminC_mg': 70},
  ),
  AiFood(
    'Guava',
    ['guava', 'amrud'],
    'piece',
    100,
    2.6,
    14,
    1,
    5.4,
    micros: {'vitaminC_mg': 228},
  ),
  AiFood(
    'Watermelon',
    ['watermelon', 'tarbooz'],
    'bowl',
    250,
    1.5,
    19,
    0.4,
    1,
    micros: {'vitaminC_mg': 20, 'potassium_mg': 280},
  ),
  AiFood(
    'Grapes',
    ['grapes', 'angoor'],
    'bowl',
    150,
    1.1,
    27,
    0.2,
    1.4,
    micros: {'totalSugar': 23},
  ),
  AiFood(
    'Pomegranate',
    ['pomegranate', 'anar'],
    'bowl',
    150,
    2.5,
    28,
    1.8,
    6,
    micros: {'vitaminC_mg': 16, 'potassium_mg': 355},
  ),
  AiFood(
    'Dates',
    ['dates', 'khajoor', 'khajur'],
    'piece',
    8,
    0.2,
    6,
    0,
    0.7,
    micros: {'potassium_mg': 55, 'totalSugar': 5.3},
  ),
  AiFood(
    'Raisins',
    ['raisins', 'kishmish'],
    'tbsp',
    15,
    0.5,
    12,
    0.1,
    0.6,
    micros: {'totalSugar': 9},
  ),
  AiFood(
    'Avocado',
    ['avocado'],
    'piece',
    150,
    3,
    13,
    22,
    10,
    micros: {'potassium_mg': 730, 'folate_mcg': 121},
  ),
  AiFood(
    'Sweet Potato',
    ['sweet potato', 'shakarkandi'],
    'piece',
    130,
    2,
    26,
    0.1,
    3.9,
    micros: {'vitaminA_mcg': 961, 'potassium_mg': 438},
  ),
  AiFood(
    'Potato',
    ['potato', 'aloo'],
    'piece',
    150,
    3,
    26,
    0.2,
    3.3,
    micros: {'vitaminC_mg': 19.7, 'potassium_mg': 620},
  ),
  AiFood(
    'Corn',
    ['corn', 'bhutta', 'sweet corn'],
    'piece',
    120,
    4,
    25,
    1.8,
    3,
    micros: {'potassium_mg': 330},
  ),
  AiFood(
    'Burger',
    ['burger'],
    'piece',
    220,
    22,
    42,
    24,
    4,
    veg: false,
    micros: {'sodium_mg': 780},
  ),
  AiFood(
    'Pizza',
    ['pizza'],
    'slice',
    110,
    12,
    36,
    11,
    2.5,
    micros: {'sodium_mg': 640, 'calcium_mg': 220},
  ),
  AiFood(
    'Sandwich',
    ['sandwich'],
    'piece',
    160,
    10,
    34,
    10,
    4,
    micros: {'sodium_mg': 560},
  ),
];

/// Generic portion weights (g/ml) when the user names a unit that is not
/// the food's default portion. Food default portion wins for its own unit.
const _unitGrams = <String, double>{
  'plate': 300,
  'bowl': 200,
  'katori': 150,
  'cup': 240,
  'glass': 250,
  'tbsp': 15,
  'tsp': 5,
  'scoop': 30,
  'slice': 28,
  'piece': 60,
  'mutthi': 30,
  'handful': 30,
  'serving': 150,
};

const _wordQty = <String, double>{
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6,
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
  'half': 0.5, 'quarter': 0.25, 'a': 1, 'an': 1,
  // Hindi / Hinglish
  'ek': 1, 'do': 2, 'teen': 3, 'char': 4, 'chaar': 4, 'paanch': 5,
  'panch': 5, 'chhe': 6, 'saat': 7, 'aath': 8, 'nau': 9, 'das': 10,
  'aadha': 0.5, 'adha': 0.5, 'paav': 0.25, 'sava': 1.25, 'dedh': 1.5,
  'dhai': 2.5,
};

String _norm(String s) => s
    .toLowerCase()
    .replaceAll('½', ' 1/2 ')
    .replaceAll('¼', ' 1/4 ')
    .replaceAll('¾', ' 3/4 ')
    .replaceAll(RegExp(r'[^a-z0-9./\s-]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

double _r1(double v) => (v * 10).round() / 10;

class AiMealResult {
  const AiMealResult(this.items, this.confidence, this.note, this.questions);
  final List<Map<String, dynamic>> items;
  final String confidence; // high | medium | low
  final String note;
  final List<String> questions; // clarifications worth asking before save
}

/// Parse free text into estimated items. Handles combos in one segment
/// ("2 roti 1 bowl dal sabzi"), Hindi quantities, units, fractions,
/// ranges, sizes and cooking modifiers.
AiMealResult estimateMealText(String text, {String source = 'ai_text'}) {
  final segments = text
      .split(
        RegExp(
          r'[,\n;]+|\s+(?:and|aur|with|plus)\s+|\s*\+\s*',
          caseSensitive: false,
        ),
      )
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .take(16)
      .toList();
  final items = <Map<String, dynamic>>[];
  final questions = <String>[];

  for (final raw in segments) {
    final seg = _norm(raw);
    // Find all non-overlapping food matches, longest alias first.
    final matches = <({AiFood food, int start, int end})>[];
    final candidates = <({AiFood food, String alias})>[];
    for (final f in aiFoodDb) {
      for (final a in f.aliases) {
        candidates.add((food: f, alias: a));
      }
    }
    candidates.sort((x, y) => y.alias.length.compareTo(x.alias.length));
    final taken = List<bool>.filled(seg.length, false);
    // Modifier phrases name ingredients (oil/sugar/ghee) but are not
    // separate foods: "sabzi less oil", "chai without sugar".
    for (final m in RegExp(
      r'\b(no oil|without oil|oil free|bina tel|less oil|kam tel|light oil|extra oil|more oil|without sugar|no sugar|sugar free|bina cheeni|extra sugar|more sugar|extra ghee|more ghee|ghee wala|extra butter|butter wala)\b',
    ).allMatches(seg)) {
      for (var i = m.start; i < m.end; i++) {
        taken[i] = true;
      }
    }
    // Negated foods are not eaten: "2 roti without dal", "no rice,
    // only grilled chicken", "instead of rice, roti". Mask the first
    // food named after a negation (within a few words). Modifier
    // ingredients (no oil / no sugar) are already masked above and
    // must not swallow the real food that follows them.
    for (final neg in RegExp(
      r'\b(without|no|bina|skip|skipped|avoid|instead of)\b',
    ).allMatches(seg)) {
      if (taken[neg.start]) continue;
      final rest = seg.substring(neg.end);
      if (RegExp(r'^\s+(added\s+)?(oil|sugar|ghee|butter|tel|cheeni|salt)\b')
          .hasMatch(rest)) {
        continue;
      }
      ({int start, int end})? best;
      for (final c in candidates) {
        final m = RegExp('\\b${RegExp.escape(c.alias)}s?\\b').firstMatch(rest);
        if (m == null) continue;
        // Only the food named right after the negation (<=3 words in).
        if (rest.substring(0, m.start).trim().split(' ').length > 3) {
          continue;
        }
        if (best == null ||
            m.start < best.start ||
            (m.start == best.start && m.end > best.end)) {
          best = (start: m.start, end: m.end);
        }
      }
      final b = best;
      if (b != null) {
        for (var i = neg.end + b.start; i < neg.end + b.end; i++) {
          taken[i] = true;
        }
      }
    }
    for (final c in candidates) {
      final re = RegExp('\\b${RegExp.escape(c.alias)}s?\\b');
      for (final m in re.allMatches(seg)) {
        var free = true;
        for (var i = m.start; i < m.end; i++) {
          if (taken[i]) free = false;
        }
        if (!free) continue;
        for (var i = m.start; i < m.end; i++) {
          taken[i] = true;
        }
        matches.add((food: c.food, start: m.start, end: m.end));
      }
    }
    matches.sort((x, y) => x.start.compareTo(y.start));

    if (matches.isEmpty) {
      // A segment that only names an excluded food ("without dal")
      // adds nothing — never invent a generic item for it.
      if (RegExp(r'\b(without|no|bina|skip|skipped|avoid|instead of)\b')
          .hasMatch(seg)) {
        continue;
      }
      final name = raw.trim();
      items.add({
        'name': name.isEmpty
            ? 'Food item'
            : '${name[0].toUpperCase()}${name.substring(1)}',
        'qty': 1,
        'unit': 'serving',
        'kcal': 220,
        'kcalLow': 120,
        'kcalHigh': 380,
        'protein': 8.0,
        'carbs': 30.0,
        'fat': 7.0,
        'fibre': 3.0,
        'micros': <String, double>{'fibre': 3.0},
        'veg': true,
        'confidence': 0.25,
        'confidenceLabel': 'low',
        'assumedQty': true,
        'equivalentNote': 'Not in the Indian food table — rough generic serving. Please edit quantity/macros.',
        'source': source,
      });
      questions.add(
        '"$name" is not in the food table — check its quantity and calories before saving.',
      );
      continue;
    }

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      // Quantity text is what precedes this food since the previous food.
      final from = i == 0 ? 0 : matches[i - 1].end;
      final before = seg.substring(from, m.start);
      final after = seg.substring(
        m.end,
        i + 1 < matches.length ? matches[i + 1].start : seg.length,
      );
      final q = _parseQty(before, after, m.food);
      items.add(_itemFor(m.food, q, seg, source, questions));
    }
  }

  final merged = mergeDuplicateMealItems(items);
  items
    ..clear()
    ..addAll(merged);
  final confs = items
      .map((e) => (e['confidence'] as num?)?.toDouble() ?? 0.5)
      .toList();
  final avg = confs.isEmpty
      ? 0.0
      : confs.reduce((a, b) => a + b) / confs.length;
  final confidence = avg >= 0.8
      ? 'high'
      : avg >= 0.55
      ? 'medium'
      : 'low';
  return AiMealResult(
    items,
    confidence,
    'Estimate from standard Indian food values (cooked weight unless stated). '
    'Portion size is the biggest factor — edit any item before saving.',
    questions,
  );
}

/// Merge rows for the same food+unit ("2 roti, 1 roti" from text, or
/// a vision model splitting one item into two rows). Totals are the
/// sum either way; one row is what the user can sanity-check and edit.
/// Confidence keeps the lower value — merging must not inflate it.
List<Map<String, dynamic>> mergeDuplicateMealItems(
  List<Map<String, dynamic>> items,
) {
  final out = <Map<String, dynamic>>[];
  final byKey = <String, Map<String, dynamic>>{};
  double d(Map<String, dynamic> m, String k) => (m[k] as num?)?.toDouble() ?? 0;
  for (final raw in items) {
    final it = Map<String, dynamic>.from(raw);
    final key =
        '${'${it['name'] ?? ''}'.trim().toLowerCase()}|${it['unit'] ?? ''}';
    final prev = byKey[key];
    if (prev == null) {
      byKey[key] = it;
      out.add(it);
      continue;
    }
    for (final k in [
      'qty',
      'grams',
      'kcal',
      'kcalLow',
      'kcalHigh',
      'protein',
      'carbs',
      'fat',
      'fibre',
    ]) {
      if (prev.containsKey(k) || it.containsKey(k)) {
        prev[k] = k == 'kcal' || k == 'kcalLow' || k == 'kcalHigh'
            ? (d(prev, k) + d(it, k)).round()
            : _r1(d(prev, k) + d(it, k));
      }
    }
    final micros = <String, double>{};
    for (final m in [prev['micros'], it['micros']]) {
      if (m is Map) {
        m.forEach((k, v) {
          if (v is num)
            micros['$k'] = _r1((micros['$k'] ?? 0.0) + v.toDouble());
        });
      }
    }
    if (micros.isNotEmpty) prev['micros'] = micros;
    final double conf = math.min(
      d(prev, 'confidence') == 0 ? 1.0 : d(prev, 'confidence'),
      d(it, 'confidence') == 0 ? 1.0 : d(it, 'confidence'),
    );
    prev['confidence'] = _r1(conf * 100) / 100;
    prev['confidenceLabel'] = conf >= 0.8
        ? 'high'
        : conf >= 0.55
        ? 'medium'
        : 'low';
    prev['assumedQty'] = prev['assumedQty'] == true || it['assumedQty'] == true;
    if (it['veg'] == false) prev['veg'] = false;
  }
  return out;
}

({double qty, String unit, bool assumed, bool range, double sizeScale})
_parseQty(String before, String after, AiFood food) {
  final ctx = '$before $after';
  var sizeScale = 1.0;
  if (RegExp(r'\b(small|chota|chhota|mini)\b').hasMatch(ctx)) sizeScale = 0.75;
  if (RegExp(r'\b(large|big|bada|badi|jumbo)\b').hasMatch(ctx))
    sizeScale = 1.35;
  if (RegExp(r'\b(medium|regular|normal)\b').hasMatch(ctx)) sizeScale = 1.0;

  // Range "2-3 roti" / "2 to 3"
  final range = RegExp(r'(\d+(?:\.\d+)?)\s*(?:-|to)\s*(\d+(?:\.\d+)?)')
      .firstMatch(before);
  // Fraction "1/2 plate", mixed "1 1/2"
  final frac = RegExp(r'(?:(\d+)\s+)?(\d+)\s*/\s*(\d+)').firstMatch(before);
  // Number + optional unit, nearest to the food (last match in `before`)
  final numRe = RegExp(
    r'(\d+(?:\.\d+)?)\s*(kg|g|gm|grams?|ml|l|litres?|liters?|bowls?|katoris?|cups?|plates?|pieces?|pcs?|slices?|scoops?|tbsp|tablespoons?|badi chammach|tsp|teaspoons?|choti chammach|chammach|glass(?:es)?|mutthis?|handfuls?|servings?)?\b',
  );
  final nums = numRe.allMatches(before).toList();
  // Unit-only after food: "roti 2", "rice 1 plate" handled by after-number.
  final afterNum = RegExp(
    r'^\s*(\d+(?:\.\d+)?)\s*(kg|g|gm|grams?|ml|l|bowls?|katoris?|cups?|plates?|pieces?|slices?|scoops?|tbsp|tsp|glass(?:es)?|servings?)?\b',
  ).firstMatch(after);

  double? qty;
  var unit = '';
  var isRange = false;
  if (range != null) {
    qty = (double.parse(range.group(1)!) + double.parse(range.group(2)!)) / 2;
    isRange = true;
  } else if (frac != null) {
    qty =
        (frac.group(1) != null ? double.parse(frac.group(1)!) : 0) +
        double.parse(frac.group(2)!) / double.parse(frac.group(3)!);
  } else if (nums.isNotEmpty) {
    final last = nums.last;
    qty = double.parse(last.group(1)!);
    unit = last.group(2) ?? '';
  } else if (afterNum != null) {
    qty = double.parse(afterNum.group(1)!);
    unit = afterNum.group(2) ?? '';
  } else {
    // Word quantity nearest the food.
    final words = before.split(' ').where((w) => w.isNotEmpty).toList();
    for (final w in words.reversed) {
      if (_wordQty.containsKey(w)) {
        qty = _wordQty[w];
        break;
      }
    }
    // Unit word without number: "bowl of dal", "plate rice", "glass milk"
    final unitOnly = RegExp(
      r'\b(bowls?|katoris?|cups?|plates?|glass(?:es)?|mutthis?|handfuls?|scoops?|slices?|pieces?)\b',
    ).firstMatch(before);
    if (unitOnly != null) unit = unitOnly.group(1)!;
  }
  if (unit.isEmpty) {
    final unitOnly = RegExp(
      r'\b(bowls?|katoris?|cups?|plates?|glass(?:es)?|mutthis?|handfuls?|scoops?|slices?|pieces?|tbsp|tsp)\b',
    ).firstMatch(before);
    if (unitOnly != null) unit = unitOnly.group(1)!;
  }
  unit = unit
      .replaceAll(RegExp(r's$'), '')
      .replaceAll('glasse', 'glass')
      .replaceAll('tablespoon', 'tbsp')
      .replaceAll('teaspoon', 'tsp')
      .replaceAll('badi chammach', 'tbsp')
      .replaceAll('choti chammach', 'tsp')
      .replaceAll('chammach', 'tsp')
      .replaceAll('gram', 'g')
      .replaceAll('gm', 'g')
      .replaceAll('litre', 'l')
      .replaceAll('liter', 'l');
  if (unit == 'katori') unit = 'katori';
  return (
    qty: qty ?? 1,
    unit: unit,
    assumed: qty == null,
    range: isRange,
    sizeScale: sizeScale,
  );
}

Map<String, dynamic> _itemFor(
  AiFood food,
  ({double qty, String unit, bool assumed, bool range, double sizeScale}) q,
  String seg,
  String source,
  List<String> questions,
) {
  // Convert the stated quantity to a scale of the default portion.
  double scale;
  String outUnit;
  double outQty = q.qty;
  if (q.unit == 'g') {
    scale = q.qty / food.grams;
    outUnit = 'g';
  } else if (q.unit == 'kg') {
    scale = q.qty * 1000 / food.grams;
    outQty = q.qty * 1000;
    outUnit = 'g';
  } else if (q.unit == 'ml') {
    scale = q.qty / food.grams;
    outUnit = 'ml';
  } else if (q.unit == 'l') {
    scale = q.qty * 1000 / food.grams;
    outQty = q.qty * 1000;
    outUnit = 'ml';
  } else if (q.unit.isEmpty || q.unit == food.unit) {
    scale = q.qty;
    outUnit = food.unit;
  } else if (_unitGrams.containsKey(q.unit)) {
    // e.g. "1 plate rice" (plate=300g vs bowl=150g), "2 tbsp peanut butter"
    scale = q.qty * _unitGrams[q.unit]! / food.grams;
    outUnit = q.unit;
  } else {
    scale = q.qty;
    outUnit = q.unit;
  }
  scale *= q.sizeScale;
  // Sanity clamp: protects against "100 roti" typos blowing up totals.
  scale = scale.clamp(0.05, 20).toDouble();

  var protein = food.protein * scale;
  var carbs = food.carbs * scale;
  var fat = food.fat * scale;
  final fibre = food.fibre * scale;
  final notes = <String>[];

  // Cooking modifiers — fat is where Indian home/restaurant variance lives.
  if (RegExp(r'\b(no oil|without oil|oil free|bina tel)\b').hasMatch(seg)) {
    fat *= 0.55;
    notes.add('no-oil adjustment');
  } else if (RegExp(r'\b(less oil|kam tel|light oil)\b').hasMatch(seg)) {
    fat *= 0.75;
    notes.add('less-oil adjustment');
  } else if (RegExp(r'\b(extra oil|more oil)\b').hasMatch(seg)) {
    fat += 5 * math.max(1, q.qty);
    notes.add('extra-oil adjustment');
  }
  if (RegExp(r'\b(extra ghee|more ghee|ghee wala|extra butter|butter wala)\b')
      .hasMatch(seg)) {
    fat += 5 * math.max(1, q.qty);
    notes.add('extra ghee/butter added');
  }
  if (RegExp(r'\b(deep fried|fried|tala hua)\b').hasMatch(seg) &&
      !food.name.toLowerCase().contains('fried')) {
    fat *= 1.35;
    notes.add('fried adjustment');
  }
  if (RegExp(r'\b(grilled|steamed|boiled|roasted|baked|air fried)\b')
      .hasMatch(seg)) {
    fat *= 0.85;
    notes.add('grilled/steamed adjustment');
  }
  if (RegExp(
    r'\b(without sugar|no sugar|sugar free|bina cheeni|pheeki|pheeka)\b',
  ).hasMatch(seg)) {
    carbs = math.max(0, carbs - 6 * scale);
    notes.add('no-sugar adjustment');
  }
  if (RegExp(r'\b(extra sugar|meethi|meetha|more sugar)\b').hasMatch(seg)) {
    carbs += 6 * scale;
    notes.add('extra-sugar adjustment');
  }

  // Macro-consistent calories (Atwater).
  final kcal = protein * 4 + carbs * 4 + fat * 9;

  var confidence = 0.92;
  if (q.assumed) confidence -= 0.28;
  if (q.range) confidence -= 0.12;
  if (q.sizeScale != 1) confidence -= 0.08;
  if (notes.isNotEmpty) confidence -= 0.05;
  confidence = confidence.clamp(0.3, 0.97).toDouble();
  if (q.assumed) {
    questions.add(
      '${food.name}: quantity not mentioned — assumed 1 ${food.unit} (${food.grams.round()} g). Edit if different.',
    );
  }

  final micros = <String, double>{
    for (final e in food.micros.entries) e.key: _r1(e.value * scale),
    'fibre': _r1(fibre),
    'unsaturatedFat': _r1(
      math.max(
        0,
        fat - (food.micros['saturatedFat'] ?? fat * 0.35 / scale) * scale,
      ),
    ),
  };

  return {
    'name': food.name,
    'qty': _r1(outQty),
    'unit': outUnit,
    'grams': _r1(food.grams * scale),
    'kcal': kcal.round(),
    'kcalLow': (kcal * (confidence >= 0.8 ? 0.88 : 0.72)).round(),
    'kcalHigh': (kcal * (confidence >= 0.8 ? 1.12 : 1.32)).round(),
    'protein': _r1(protein),
    'carbs': _r1(carbs),
    'fat': _r1(fat),
    'fibre': _r1(fibre),
    'micros': micros,
    'veg': food.veg,
    'confidence': _r1(confidence * 100) / 100,
    'confidenceLabel': confidence >= 0.8
        ? 'high'
        : confidence >= 0.55
        ? 'medium'
        : 'low',
    'assumedQty': q.assumed,
    'equivalentNote':
        '1 ${food.unit} ≈ ${food.grams.round()} g · ${food.kcal.round()} kcal'
        '${notes.isEmpty ? '' : ' · ${notes.join(', ')}'} (estimate)',
    'source': source,
  };
}

// ------------------------------------------------------------------ vision

/// Dish name built ONLY from detected items — never from the planned
/// meal or a user hint. Garnishes (<20 kcal, e.g. a raw-onion slice)
/// are dropped when real items exist; at most 4 names, de-duplicated,
/// in detected order. Regression: appam/mutton/egg plate was labelled
/// with the planned "Roti + Dal + Sabzi" (2027-01-01).
String dishNameFromItems(List<Map<String, dynamic>> items) {
  final seen = <String>{};
  final names = <String>[];
  for (final it in items) {
    final name = '${it['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    if (!seen.add(name.toLowerCase())) continue;
    names.add(name);
  }
  if (names.isEmpty) return '';
  final kcalOf = <String, double>{};
  for (final it in items) {
    final name = '${it['name'] ?? ''}'.trim();
    kcalOf[name.toLowerCase()] =
        (kcalOf[name.toLowerCase()] ?? 0) +
        ((it['kcal'] as num?)?.toDouble() ?? 0);
  }
  final mains = names
      .where((n) => (kcalOf[n.toLowerCase()] ?? 0) >= 20)
      .toList();
  return (mains.isEmpty ? names : mains).take(4).join(' + ');
}

class MealVisionResult {
  const MealVisionResult({
    required this.items,
    required this.confidence,
    required this.provider,
    required this.isTrueVision,
    required this.note,
    this.questions = const [],
    this.dishName = '',
  });
  final List<Map<String, dynamic>> items;
  final String dishName;
  final String confidence;
  final String provider; // e.g. 'server-vision' | 'local-fallback'
  final bool isTrueVision;
  final String note;
  final List<String> questions;
}

/// Pluggable meal-photo analysis. Implementations must return structured
/// items (name, qty, unit, grams, kcal, protein, carbs, fat, fibre,
/// confidence 0-1) that stay editable in the UI before saving.
abstract class MealVisionService {
  Future<MealVisionResult> analyze({
    required List<int> imageBytes,
    required String dishHint,
    String mealSlot = '',
  });
}

/// Fallback used until the vision backend is configured: estimates from
/// the user-confirmed dish text only. It does NOT read the image, and
/// the UI must label it that way.
class LocalFallbackVisionService implements MealVisionService {
  const LocalFallbackVisionService();
  @override
  Future<MealVisionResult> analyze({
    required List<int> imageBytes,
    required String dishHint,
    String mealSlot = '',
  }) async {
    final r = estimateMealText(dishHint, source: 'ai_photo');
    return MealVisionResult(
      items: r.items,
      confidence: r.confidence,
      provider: 'local-fallback',
      isTrueVision: false,
      note:
          'Photo saved. Calories estimated from the dish name below — '
          'confirm the dish and portion for best accuracy.',
      questions: r.questions,
      dishName: dishNameFromItems(r.items),
    );
  }
}

/// True vision via FitFreaker backend (Supabase Edge Function
/// `meal-vision`, Gemini server-side). The client sends the image to our
/// own server; the server holds the vision-model API key (never shipped
/// in the app), calls the model with a structured-output prompt, and
/// returns items + confidence. Configure with
/// --dart-define=FF_AI_VISION_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/meal-vision
/// --dart-define=FF_SUPABASE_ANON_KEY=<publishable anon key>
/// The anon key is publishable (RLS-protected); the Gemini key is not
/// in the client at all. Deploy steps: docs/AI_MEAL_VISION.md
/// Expected response JSON:
/// {"items":[{"name":"Roti","qty":2,"unit":"piece","grams":60,"kcal":210,
///   "protein":6,"carbs":36,"fat":5,"fibre":4.4,"confidence":0.86}],
///  "confidence":"high","questions":["Was ghee applied on the roti?"]}
class HttpMealVisionService implements MealVisionService {
  HttpMealVisionService(this.endpoint, {this.authToken});
  final Uri endpoint;
  final Future<String?> Function()? authToken;

  @override
  Future<MealVisionResult> analyze({
    required List<int> imageBytes,
    required String dishHint,
    String mealSlot = '',
  }) async {
    // Upload guard: https only (photo + token must never go plaintext
    // or to a dart-define typo'd host), 4 MB cap matching the Edge
    // Function, JPEG/PNG/WebP magic bytes (extension/MIME not trusted).
    if (endpoint.scheme != 'https') {
      throw StateError('AI vision endpoint must use https.');
    }
    if (imageBytes.isEmpty || imageBytes.length > 4 * 1024 * 1024) {
      throw ArgumentError('Photo is too large. Choose a smaller photo.');
    }
    if (!_isSupportedImage(imageBytes)) {
      throw ArgumentError('Only JPEG, PNG or WebP photos are supported.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(endpoint);
      req.headers.contentType = ContentType.json;
      final token = await authToken?.call();
      if (token != null && token.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        // Supabase Edge Functions also accept the publishable anon key
        // as apikey; a real user JWT replaces it once auth is wired.
        req.headers.set('apikey', token);
      }
      req.write(
        jsonEncode({
          'imageBase64': base64Encode(imageBytes),
          'mimeType': _imageMime(imageBytes),
          'dishHint': dishHint.length > 200
              ? dishHint.substring(0, 200)
              : dishHint,
          'mealSlot': mealSlot.length > 40
              ? mealSlot.substring(0, 40)
              : mealSlot,
          'locale': 'en-IN',
        }),
      );
      final resp = await req.close().timeout(const Duration(seconds: 45));
      // Bounded read: a compromised/misconfigured endpoint must not
      // stream an unbounded body into memory. Error is sanitized
      // (status only, no provider body echoed to UI/logs).
      final chunks = <int>[];
      await for (final chunk in resp.timeout(const Duration(seconds: 45))) {
        chunks.addAll(chunk);
        if (chunks.length > 1024 * 1024) {
          throw const HttpException('Vision service response too large');
        }
      }
      final body = utf8.decode(chunks);
      if (resp.statusCode != 200) {
        throw HttpException('Vision service ${resp.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const HttpException('Vision service bad response');
      }
      final data = decoded.cast<String, dynamic>();
      final items = normaliseVisionItems(
        ((data['items'] as List?) ?? const [])
            .whereType<Map>()
            .take(20)
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      );
      final questions = ((data['questions'] as List?) ?? const [])
          .take(3)
          .map((e) => '$e'.length > 160 ? '$e'.substring(0, 160) : '$e')
          .toList();
      // A low-confidence or portion-less item the model did not ask
      // about still needs the user's eye before saving.
      for (final it in items) {
        if (questions.length >= 3) break;
        final conf = (it['confidence'] as num?)?.toDouble() ?? 0;
        if (conf < 0.55 || (it['grams'] as num? ?? 0) == 0) {
          questions.add(
            'Check the ${it['name']} portion — AI was unsure about it.',
          );
        }
      }
      return MealVisionResult(
        items: items,
        // Never let the server label the plate "high" when an item
        // on it is uncertain.
        confidence: visionConfidenceLabel(
          items,
          '${data['confidence'] ?? 'medium'}',
        ),
        provider: 'server-vision',
        isTrueVision: true,
        note: 'AI read your plate. Check items and portions before saving.',
        questions: questions,
        // Derived from items on purpose: a server/hint dish name that
        // disagrees with the detected items must never label the log.
        dishName: dishNameFromItems(items),
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// Overall plate confidence, capped by the weakest main item: a
/// server "high" must not survive an item the model itself scored
/// low, and an empty plate is never better than low.
String visionConfidenceLabel(
  List<Map<String, dynamic>> items,
  String serverLabel,
) {
  if (items.isEmpty) return 'low';
  final confs = items
      .map((e) => (e['confidence'] as num?)?.toDouble() ?? 0.5)
      .toList();
  final minConf = confs.reduce(math.min);
  final avg = confs.reduce((a, b) => a + b) / confs.length;
  final derived = (minConf >= 0.8 && avg >= 0.85)
      ? 'high'
      : (minConf < 0.45 || avg < 0.55)
      ? 'low'
      : 'medium';
  const rank = {'low': 0, 'medium': 1, 'high': 2};
  final server = rank.containsKey(serverLabel) ? serverLabel : 'medium';
  return rank[derived]! <= rank[server]! ? derived : server;
}

/// Non-veg detection for vision items (egg is non-veg in India).
/// Server `veg` wins when present; name inference is the fallback so
/// a mutton/egg plate never shows a green veg dot.
bool visionItemIsVeg(Map<String, dynamic> e) {
  if (e['veg'] is bool) return e['veg'] as bool;
  final name = '${e['name'] ?? ''}'.toLowerCase();
  if (name.contains('eggplant') || name.contains('brinjal')) return true;
  return !RegExp(
    r'\b(egg|anda|chicken|mutton|lamb|gosht|fish|prawn|shrimp|meat|beef|pork|keema)\b',
  ).hasMatch(name);
}

/// Normalise raw vision items: allowlisted fields, macro-consistent
/// kcal, kcal range by confidence, veg flag, duplicate rows merged,
/// and a physical plausibility check — protein+carbs+fat cannot
/// outweigh the food itself, so impossible macros are scaled back
/// to the stated grams and confidence is lowered.
List<Map<String, dynamic>> normaliseVisionItems(
  List<Map<String, dynamic>> raw,
) {
  final items = raw.map((e) {
    double d(String k) => (e[k] as num?)?.toDouble() ?? 0;
    double bounded(double v, double max) =>
        v.isFinite ? v.clamp(0, max).toDouble() : 0;
    String cap(Object? v, int n, String fallback) {
      final s = '${v ?? fallback}';
      return s.length > n ? s.substring(0, n) : s;
    }

    var protein = bounded(d('protein'), 1000);
    var carbs = bounded(d('carbs'), 1000);
    var fat = bounded(d('fat'), 1000);
    var fibre = bounded(d('fibre'), 1000);
    final grams = bounded(d('grams'), 5000);
    var conf = d('confidence').clamp(0.0, 1.0).toDouble();
    if (conf == 0) conf = 0.6;
    final macroMass = protein + carbs + fat;
    if (grams >= 20 && macroMass > grams * 1.02) {
      final scale = grams / macroMass;
      protein *= scale;
      carbs *= scale;
      fat *= scale;
      fibre *= scale;
      conf = math.min(conf, 0.5);
    }
    if (fibre > carbs && carbs > 0) fibre = carbs;
    final macroKcal = protein * 4 + carbs * 4 + fat * 9;
    final kcal = bounded(macroKcal > 0 ? macroKcal : d('kcal'), 10000);
    // kcal with no macros behind it is a guess, not a reading.
    if (macroKcal == 0 && kcal > 0) conf = math.min(conf, 0.4);
    if (grams == 0 && kcal >= 20) conf = math.min(conf, 0.55);
    return <String, dynamic>{
      'name': cap(e['name'], 80, 'Food item'),
      'qty': bounded(d('qty') == 0 ? 1 : d('qty'), 100),
      'unit': cap(e['unit'], 30, 'serving'),
      'grams': grams.round(),
      'kcal': kcal.round(),
      'kcalLow': (kcal * (conf >= 0.8 ? 0.88 : 0.72)).round(),
      'kcalHigh': (kcal * (conf >= 0.8 ? 1.12 : 1.32)).round(),
      'protein': _r1(protein),
      'carbs': _r1(carbs),
      'fat': _r1(fat),
      'fibre': _r1(fibre),
      'veg': visionItemIsVeg(e),
      'confidence': _r1(conf * 100) / 100,
      'confidenceLabel': conf >= 0.8
          ? 'high'
          : conf >= 0.55
          ? 'medium'
          : 'low',
      'source': 'ai_photo',
      'equivalentNote': cap(
        e['equivalentNote'],
        160,
        'AI plate reading (estimate)',
      ),
    };
  }).toList();
  return mergeDuplicateMealItems(items);
}

bool _isSupportedImage(List<int> b) => _imageMime(b) != null;

String? _imageMime(List<int> b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return 'image/png';
  }
  if (b.length >= 12 &&
      b[0] == 0x52 && // R
      b[1] == 0x49 && // I
      b[2] == 0x46 && // F
      b[3] == 0x46 && // F
      b[8] == 0x57 && // W
      b[9] == 0x45 && // E
      b[10] == 0x42 && // B
      b[11] == 0x50) {
    // P
    return 'image/webp';
  }
  return null;
}

/// Vision service for this build: server vision when configured,
/// otherwise the honest local fallback. A non-https URL is ignored
/// (falls back locally) rather than sending photos/tokens plaintext.
/// NOTE: the anon key sent here is publishable and shared by every
/// install — it authenticates the app, not the user. Per-user JWT
/// required before launch (see audit doc).
MealVisionService mealVisionService() {
  const url = String.fromEnvironment('FF_AI_VISION_URL');
  const anonKey = String.fromEnvironment('FF_SUPABASE_ANON_KEY');
  final uri = Uri.tryParse(url);
  if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
    return HttpMealVisionService(
      uri,
      authToken: anonKey.isEmpty ? null : () async => anonKey,
    );
  }
  return const LocalFallbackVisionService();
}
