import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import '../data/store.dart';
import 'chat.dart';
import 'common.dart';
import 'final_sync.dart' show FFPressDim, ffPressOverlay;

/// Get a Coach — exact prototype parity (fitfreaker-new-app App.tsx:
/// COACH_PLANS, PACKAGE_META, PackageCard, FindTab, CoachModeSelect,
/// CoachList, CoachCard, CoachQuickView, CoachProfile, CoachSlots,
/// CoachPlans, PaymentSheet). One real approved coach: Yedhu Murali.
/// Seeded dummy trainers (store.dummyTrainers) are shown alongside him
/// in this testing build, always labelled TEST — never as approved.
/// No emojis. Payment is one-tap test mode, labelled as such.

// ---------------------------------------------------------------- data

class _Plan {
  const _Plan({
    required this.key,
    required this.title,
    required this.tagline,
    required this.listTitle,
    required this.icon,
    required this.banner,
    required this.img,
    required this.pills,
    required this.bullets,
    required this.includes,
    required this.who,
  });
  final String key;
  final String title;
  final String tagline;
  final String listTitle;
  final IconData icon;
  final List<Color> banner;
  final bool img;
  final List<String> pills;
  final List<String> bullets;
  final List<String> includes;
  final String who;
}

/// COACH_PLANS, exact order and copy. Titles match Catalogue.categories.
const _plans = <_Plan>[
  _Plan(
    key: 'fitness-nutrition',
    title: 'Fitness & Nutrition',
    tagline: 'Train right. Eat right. Stay consistent.',
    listTitle: 'Fitness & Nutrition Coaches',
    icon: LucideIcons.dumbbell,
    banner: [FFColors.accentSoft2, FFColors.surfaceAlt, Colors.black],
    img: true,
    pills: ['Workout', 'Indian diet', 'Accountability'],
    bullets: [
      'Personalised workout + diet plan',
      'Weekly progress monitoring',
      'Chat support from your coach',
    ],
    includes: [
      'Personalised workout plan',
      'Customised Indian diet & nutrition guidance',
      'Weekly progress tracking',
      'Regular workout and diet adjustments',
      'Chat support with your coach',
    ],
    who: 'Anyone who wants one coach handling both training and food.',
  ),
  _Plan(
    key: 'personal-training',
    title: 'Personal Training',
    tagline: '1:1 coaching, online or at your gym.',
    listTitle: 'Personal Trainers',
    icon: LucideIcons.zap,
    banner: [Color(0xFF243B08), FFColors.sheet, Colors.black],
    img: true,
    pills: ['1:1 sessions', 'At your gym', 'Online'],
    bullets: [
      'Live 1:1 sessions, online or at gym',
      'Form and technique correction',
      'Plan adjusted as you get stronger',
    ],
    includes: [
      'One-on-one personal training sessions',
      'Customised workout plans',
      'Strength and functional training',
      'Exercise form and posture correction',
      'Nutrition and diet guidance',
      'Weekly progress tracking',
    ],
    who: 'People who train best with a coach beside them, in person or live online.',
  ),
  _Plan(
    key: 'weight-loss',
    title: 'Weight / Fat Loss',
    tagline: 'Cut the fat. Keep the strength.',
    listTitle: 'Weight Loss Coaches',
    icon: LucideIcons.flame,
    banner: [Color(0xFF2A3D0A), FFColors.surfaceAlt, Colors.black],
    img: false,
    pills: ['Fat loss', 'Sustainable', 'No crash diets'],
    bullets: [
      'Fat-loss plan for your lifestyle',
      'Built around your food and routine',
      'Lose fat, preserve muscle',
    ],
    includes: [
      'Fat-loss workout programming',
      'Calorie and macro targets from your assessment',
      'Indian meal plans you can actually follow',
      'Weekly weigh-in and measurement review',
      'Habit and accountability check-ins',
    ],
    who:
        'Anyone losing weight who wants it steady, measurable and sustainable.',
  ),
  _Plan(
    key: 'muscle-strength',
    title: 'Muscle & Strength',
    tagline: 'Build muscle. Get stronger every week.',
    listTitle: 'Muscle & Strength Coaches',
    icon: LucideIcons.dumbbell,
    banner: [Color(0xFF1A2B10), FFColors.sheet, Colors.black],
    img: true,
    pills: ['Hypertrophy', 'Progressive overload', 'Protein targets'],
    bullets: [
      'Progressive strength programming',
      'Protein targets for growth',
      'Technique coaching on big lifts',
    ],
    includes: [
      'Muscle-building workout split',
      'Progressive overload tracking',
      'High-protein Indian diet plan',
      'Weekly strength and measurement review',
      'Recovery and sleep guidance',
    ],
    who: 'Lifters who want visible muscle and numbers going up.',
  ),
  _Plan(
    key: 'hybrid',
    title: 'Hybrid Athlete Plan',
    tagline: 'Strength + conditioning, together.',
    listTitle: 'Hybrid Coaches',
    icon: LucideIcons.activity,
    banner: [Color(0xFF123524), FFColors.sheet, Colors.black],
    img: true,
    pills: ['Strength', 'Conditioning', 'Mobility'],
    bullets: [
      'Strength + conditioning in one plan',
      'Personalised diet programming',
      'Weekly performance monitoring',
    ],
    includes: [
      'Strength + conditioning weekly split',
      'Personalised diet plan',
      'Mobility and recovery work',
      'Weekly performance monitoring',
      'Coach chat support',
    ],
    who: 'Athletes who refuse to choose between strong and fit.',
  ),
  _Plan(
    key: 'nutrition',
    title: 'Nutrition Coaching',
    tagline: 'Indian food, planned for your goal.',
    listTitle: 'Nutrition Coaches',
    icon: LucideIcons.salad,
    banner: [FFColors.accentSoft2, FFColors.surfaceAlt, Colors.black],
    img: false,
    pills: ['Indian meals', 'Macros', 'Consultations'],
    bullets: [
      'Personalised Indian meal plans',
      'Weekly monitoring and adjustments',
      'Continuous coach support on chat',
    ],
    includes: [
      '1:1 nutrition consultation',
      'Personalised Indian diet plan',
      'Macro and calorie targets',
      'Weekly monitoring',
      'Chat support',
    ],
    who: 'Anyone whose training is fine but food needs structure.',
  ),
  _Plan(
    key: 'mindset',
    title: 'Mindset Coaching',
    tagline: 'Habits, focus and consistency.',
    listTitle: 'Mindset Coaches',
    icon: LucideIcons.brain,
    banner: [Color(0xFF233012), FFColors.surfaceAlt, Colors.black],
    img: false,
    pills: ['Habits', 'Consistency', 'Motivation'],
    bullets: [
      'Motivation and consistency support',
      'Habit systems for busy weeks',
      'Weekly accountability check-ins',
    ],
    includes: [
      'Goal and habit planning',
      'Weekly accountability check-ins',
      'Motivation and routine support',
      'Chat support with your coach',
    ],
    who:
        'People who know what to do but struggle to stay consistent. '
        'This is lifestyle coaching, not therapy or medical care.',
  ),
  _Plan(
    key: 'general-wellbeing',
    title: 'General Wellbeing',
    tagline: 'Energy, sleep, mobility, daily vitality.',
    listTitle: 'Wellbeing Coaches',
    icon: LucideIcons.leaf,
    banner: [Color(0xFF17351F), FFColors.sheet, Colors.black],
    img: false,
    pills: ['Energy', 'Sleep', 'Mobility'],
    bullets: [
      'Energy, sleep and mobility focus',
      'Lifestyle plan around your routine',
      'Move, eat and feel better daily',
    ],
    includes: [
      'Lifestyle and activity plan',
      'Mobility and recovery routines',
      'Sleep and energy habit coaching',
      'Weekly monitoring',
    ],
    who: 'Anyone who wants to feel better day to day, not just look different.',
  ),
  _Plan(
    key: 'womens-health',
    title: "Women's Health & Wellness",
    tagline: 'With you in every phase.',
    listTitle: "Women's Health Coaches",
    icon: LucideIcons.heartPulse,
    banner: [Color(0xFF2B3410), FFColors.surfaceAlt, Colors.black],
    img: false,
    pills: ['Strength', 'Balance', 'Energy'],
    bullets: [
      'Training that respects your cycle',
      'Strength, energy and confidence',
      'Support in every phase',
    ],
    includes: [
      'Personalised workout plan',
      'Nutrition guidance for hormonal health',
      'Weekly monitoring',
      'Coach chat support',
    ],
    who:
        'Women who want coaching that understands their body. '
        'Medical concerns should also be discussed with your doctor.',
  ),
  _Plan(
    key: 'metabolic',
    title: 'Diabetes & Metabolic Support',
    tagline: 'Lifestyle support, alongside your doctor.',
    listTitle: 'Metabolic Support Coaches',
    icon: LucideIcons.heartPulse,
    banner: [Color(0xFF123524), FFColors.surfaceAlt, Colors.black],
    img: false,
    pills: ['Lifestyle', 'Nutrition', 'Activity'],
    bullets: [
      'Nutrition coaching and training',
      'Weekly habit and activity monitoring',
      'Continuous coach support',
    ],
    includes: [
      'Nutrition coaching',
      'Activity and training plan',
      'Weekly monitoring',
      'Coach chat support',
    ],
    who:
        "People managing blood sugar who want lifestyle support alongside "
        "their doctor's care. FitFreaker coaching does not replace medical treatment.",
  ),
];

/// The one real approved coach (prototype seed): categories, tier, tags,
/// gender, working days and slots are his real catalogue fields.
const _coachCategoryKeys = <String>{
  'fitness-nutrition',
  'personal-training',
  'weight-loss',
  'muscle-strength',
  'hybrid',
};
const _coachTier = 'Advance';
const _coachGender = 'Male';
const _coachSpecialty = 'Transformation coaching';
const _coachBio =
    '6 years of coaching experience and 68 transformations done. '
    'Personalised workout and diet plans with daily follow-up.';
const _coachTags = <String>[
  'Transformation coaching',
  'Personalised plans',
  'Weekly progress tracking',
];
const _slots = <String>[
  '06:00 AM',
  '07:00 AM',
  '08:00 AM',
  '10:00 AM',
  '05:00 PM',
  '06:00 PM',
  '07:00 PM',
  '08:00 PM',
];
const _workingDays = 'Mon, Tue, Wed, Thu, Fri, Sat';
const _cancellationHours = 12;

/// PACKAGE_META, exact taglines/badges.
const _packageMeta = <({String tagline, String? badge, IconData icon})>[
  (
    tagline: 'Try your trainer before you commit',
    badge: 'START HERE',
    icon: LucideIcons.zap,
  ),
  (tagline: 'Kickstart your routine', badge: null, icon: LucideIcons.flame),
  (
    tagline: 'Enough time to see real change',
    badge: null,
    icon: LucideIcons.target,
  ),
  (
    tagline: 'Build habits that stick',
    badge: 'RECOMMENDED',
    icon: LucideIcons.trendingUp,
  ),
  (
    tagline: 'Your full transformation year',
    badge: 'BEST COMMITMENT',
    icon: LucideIcons.crown,
  ),
];

/// Prototype cycleDays per duration (1 Session is usable within 30 days).
const _cycleDays = <int>[30, 30, 90, 180, 365];

String _durationLabel(int i) => Catalogue.durations[i]['label'] as String;
int _durationMonths(int i) => Catalogue.durations[i]['months'] as int;
int _durationOff(int i) => Catalogue.durations[i]['off'] as int;
int _price(String mode, int i) => Catalogue.price(mode, Catalogue.durations[i]);
int _gross(String mode, int i) => Catalogue.gross(mode, Catalogue.durations[i]);

/// packageValueLine from the prototype.
String _valueLine(String mode, int i, {bool short = false}) {
  final months = _durationMonths(i);
  final total = _price(mode, i);
  if (months == 0)
    return short ? 'No commitment' : 'One full session · no commitment';
  final perDay = (total / (months * 30)).round();
  if (short) return '${inr(perDay)}/day';
  if (months == 1) return 'Just ${inr(perDay)}/day';
  return '${inr((total / months).round())}/month · ${inr(perDay)}/day';
}

String _entitlements(String mode, int i) {
  final offline = mode == 'offline';
  if (i == 0) {
    return offline
        ? '1 session at your gym · use within 30 days'
        : '1 online session · use within 30 days · no slot booking needed';
  }
  if (i == 1) {
    // The 1 Month base plan carries no entitlements line in the prototype.
    return offline
        ? 'Offline Training · at your gym'
        : 'Online Training · no slot booking';
  }
  return offline
      ? 'Trainer visits your gym · workout + diet plan, weekly monitoring'
      : 'Workout + diet plan, chat, weekly monitoring · no slot booking needed';
}

/// Package description sentences shown under "What's included"
/// (prototype pricing-plan descriptions, split on ". ").
List<String> _packageDescription(String mode) => mode == 'online'
    ? const [
        'Get everything you need to achieve your fitness goals, wherever you are',
        'Personalised workout plans, customised diet and nutrition guidance, '
            'fat loss and muscle-building programs, daily WhatsApp chat support, '
            'online video consultation whenever required (scheduled), exercise '
            'demonstration and video guidance, weekly progress tracking, regular '
            'workout and diet plan adjustments, motivation, accountability and '
            'personal guidance',
        '100% online coaching — no gym visits or physical sessions',
      ]
    : const [
        'Get personalised, one-on-one fitness coaching with hands-on guidance, '
            'proper workout techniques and continuous motivation',
        'One-on-one personal training, customised workout plans, fat loss and '
            'muscle-building programs, strength and functional training, exercise '
            'form and posture correction, nutrition and diet guidance, weekly '
            'progress tracking, personalised fitness goal monitoring, regular '
            'workout plan adjustments',
      ];

int _slotHour(String slot) {
  final m = RegExp(
    r'(\d+):(\d+)\s*(AM|PM)',
    caseSensitive: false,
  ).firstMatch(slot);
  if (m == null) return 12;
  var h = int.parse(m.group(1)!) % 12;
  if (m.group(3)!.toUpperCase() == 'PM') h += 12;
  return h;
}

String _slotPeriod(String slot) {
  final h = _slotHour(slot);
  return h < 12 ? 'Morning' : (h < 17 ? 'Afternoon' : 'Evening');
}

String _addDays(String key, int days) =>
    dateKey(parseKey(key).add(Duration(days: days)));

bool _isEnrolled(FFStore store, [_Coach coach = _realCoach]) =>
    _isEnrolledWith(store, coach);

String _gymName(FFStore store) =>
    (store.me?['gymName'] as String?)?.trim() ?? '';
String _gymAddress(FFStore store) =>
    (store.me?['gymAddress'] as String?)?.trim() ?? '';
double? _gymLat(FFStore store) {
  final v = asDouble(store.me?['gymLat'], double.nan);
  return v.isFinite && v != 0 ? v : null;
}

double? _gymLng(FFStore store) {
  final v = asDouble(store.me?['gymLng'], double.nan);
  return v.isFinite && v != 0 ? v : null;
}

Set<String> _takenSlots(FFStore store, String date, [_Coach? coach]) {
  const active = {
    'pending',
    'accepted',
    'payment_pending',
    'confirmed',
    'in_progress',
  };
  final taken = <String>{};
  for (final b in store.list('bookings')) {
    if (coach != null && !_recordIsCoach(b, coach)) continue;
    if (b['date'] == date && active.contains('${b['status'] ?? 'confirmed'}')) {
      final slot = (b['slot'] ?? b['time']) as String?;
      if (slot != null && slot.isNotEmpty) taken.add(slot);
    }
  }
  return taken;
}

bool _isRestDayFor(_Coach coach, String date) =>
    coach.restDays.contains(daysShort[parseKey(date).weekday - 1]);

/// First working day on/after [fromKey] (Sunday/rest days skipped).
/// For offline month+ packages this first-session date is worked out
/// internally — the user only picks the daily slot, never a date.
String _nextWorkingDay(_Coach coach, String fromKey) {
  var d = fromKey;
  while (_isRestDayFor(coach, d)) {
    d = _addDays(d, 1);
  }
  return d;
}

String _firstSessionDate(_Coach coach) =>
    _nextWorkingDay(coach, _addDays(todayKey(), 1));
int _slotMins(String slot) {
  final m = RegExp(
    r'(\d+):(\d+)\s*(AM|PM)',
    caseSensitive: false,
  ).firstMatch(slot);
  if (m == null) return 0;
  var h = int.parse(m.group(1)!) % 12;
  if (m.group(3)!.toUpperCase() == 'PM') h += 12;
  return h * 60 + int.parse(m.group(2)!);
}

List<String> _sortedSlotsOf(_Coach coach) =>
    [...coach.slots]..sort((a, b) => _slotMins(a).compareTo(_slotMins(b)));

/// Daily slots held by OTHER members' active offline month+ packages
/// (prototype regularTakenSlots). A purchased 1 Session never holds
/// the daily slot; your own regular slot stays available to you.
Set<String> _regularTakenSlots(FFStore store, _Coach coach) {
  final taken = <String>{};
  for (final e in store.list('enrollments')) {
    if (!_recordIsCoach(e, coach)) continue;
    if ('${e['status'] ?? 'active'}' != 'active') continue;
    if ('${e['expiry'] ?? '9999-12-31'}'.compareTo(todayKey()) < 0) continue;
    final mode = '${e['mode'] ?? e['service'] ?? ''}';
    if (!mode.contains('offline') && !mode.contains('Offline')) continue;
    final duration = '${e['durationLabel'] ?? e['package'] ?? ''}';
    if (duration.contains('1 Session')) continue;
    final owner = '${e['clientPhone'] ?? e['ownerKey'] ?? e['phone'] ?? ''}';
    if (owner.isNotEmpty && owner == store.phone) continue;
    final slot = '${e['slotTime'] ?? e['slot'] ?? ''}';
    if (slot.isNotEmpty) taken.add(slot);
  }
  return taken;
}

/// Slots a new offline member can still take as their daily slot.
List<String> _availableSlots(FFStore store, _Coach coach) {
  final taken = _regularTakenSlots(store, coach);
  return _sortedSlotsOf(coach).where((s) => !taken.contains(s)).toList();
}

/// 1 Session options for one date: not a rest day, not booked that
/// date, not held as a regular slot, not already past today.
List<({String slot, bool available})> _oneSessionOptions(
  FFStore store,
  _Coach coach,
  String date,
) {
  if (_isRestDayFor(coach, date)) return const [];
  final booked = _takenSlots(store, date, coach);
  final regular = _regularTakenSlots(store, coach);
  final now = DateTime.now();
  final nowMins = now.hour * 60 + now.minute;
  return [
    for (final slot in _sortedSlotsOf(coach))
      (
        slot: slot,
        available:
            !booked.contains(slot) &&
            !regular.contains(slot) &&
            (date != todayKey() || _slotMins(slot) > nowMins),
      ),
  ];
}

bool _oneSessionAvailable(
  FFStore store,
  _Coach coach,
  String date,
  String slot,
) => _oneSessionOptions(
  store,
  coach,
  date,
).any((o) => o.slot == slot && o.available);

/// Next 30 days for the offline 1 Session date picker.
List<({String date, int available, bool dayOff})> _oneSessionDates(
  FFStore store,
  _Coach coach,
) => [
  for (var i = 0; i < 30; i++)
    () {
      final date = _addDays(todayKey(), i);
      final dayOff = _isRestDayFor(coach, date);
      return (
        date: date,
        available: dayOff
            ? 0
            : _oneSessionOptions(
                store,
                coach,
                date,
              ).where((o) => o.available).length,
        dayOff: dayOff,
      );
    }(),
];

/// Earliest bookable 1 Session date+slot, preferring [preferredSlot].
({String date, String slot})? _earliestOneSession(
  FFStore store,
  _Coach coach, {
  String? preferredSlot,
}) {
  ({String date, String slot})? first;
  for (final d in _oneSessionDates(store, coach)) {
    if (d.dayOff || d.available == 0) continue;
    final options = _oneSessionOptions(
      store,
      coach,
      d.date,
    ).where((o) => o.available).map((o) => o.slot).toList();
    if (options.isEmpty) continue;
    first ??= (date: d.date, slot: options.first);
    if (preferredSlot != null && options.contains(preferredSlot)) {
      return (date: d.date, slot: preferredSlot);
    }
    if (preferredSlot == null) return first;
  }
  return first;
}

// ------------------------------------------------------- coach entity

/// One discovery coach: the real approved Yedhu Murali, or a seeded
/// TEST dummy trainer from the store (always labelled, never approved).
class _Coach {
  const _Coach({
    required this.id,
    required this.name,
    required this.isTest,
    required this.tier,
    required this.gender,
    required this.specialty,
    required this.bio,
    required this.tags,
    required this.categoryKeys,
    required this.modes,
    required this.languagesText,
    required this.area,
    required this.city,
    required this.experience,
    required this.transformations,
    required this.slots,
    required this.workingDays,
    required this.radiusKm,
  });
  final String id;
  final String name;
  final bool isTest;
  final String tier;
  final String gender;
  final String specialty;
  final String bio;
  final List<String> tags;
  final List<String> categoryKeys;
  final List<String> modes;
  final String languagesText;
  final String area;
  final String city;
  final int experience;
  final int transformations;
  final List<String> slots;
  final List<String> workingDays;
  final int radiusKm;

  /// "TEST Aarav Sharma" -> "Aarav"; "Yedhu Murali" -> "Yedhu".
  String get firstName {
    final parts = name.split(' ').where((x) => x.isNotEmpty).toList();
    if (parts.length > 1 && parts.first == 'TEST') return parts[1];
    return parts.isEmpty ? name : parts.first;
  }

  List<String> get restDays => const [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ].where((d) => !workingDays.contains(d)).toList();
}

const _realCoach = _Coach(
  id: 'yedhu-murali',
  name: Catalogue.trainerName,
  isTest: false,
  tier: _coachTier,
  gender: _coachGender,
  specialty: _coachSpecialty,
  bio: _coachBio,
  tags: _coachTags,
  categoryKeys: [
    'fitness-nutrition',
    'personal-training',
    'weight-loss',
    'muscle-strength',
    'hybrid',
  ],
  modes: ['online', 'offline'],
  languagesText: '',
  area: '',
  city: '',
  experience: 6,
  transformations: 68,
  slots: _slots,
  workingDays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
  radiusKm: 8,
);

List<String> _strList(dynamic v) => v is List
    ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList()
    : const [];

_Coach _dummyCoach(Map<String, dynamic> t) => _Coach(
  id: '${t['id'] ?? t['name']}',
  name: '${t['name'] ?? 'TEST Trainer'}',
  isTest: true,
  tier: '${t['tier'] ?? 'FitFreaker Coach'}',
  gender: '${t['gender'] ?? ''}',
  specialty: '${t['specialty'] ?? ''}',
  bio: '${t['bio'] ?? ''}',
  tags: _strList(t['tags']),
  categoryKeys: _strList(t['categoryKeys']),
  modes: _strList(t['modes']).isEmpty ? const ['online'] : _strList(t['modes']),
  languagesText: '${t['languagesText'] ?? _strList(t['languages']).join(', ')}',
  area: '${t['area'] ?? ''}',
  city: '${t['city'] ?? ''}',
  experience: asInt(t['experienceYears'] ?? t['experience']),
  transformations: asInt(t['transformations']),
  slots: _strList(t['slots']).isEmpty ? _slots : _strList(t['slots']),
  workingDays: _strList(t['availabilityDays'] ?? t['workingDays']).isEmpty
      ? const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
      : _strList(t['availabilityDays'] ?? t['workingDays']),
  radiusKm: asInt(t['radiusKm'], 8),
);

/// Real coach first, then the labelled TEST dummy trainers.
List<_Coach> _allCoaches(FFStore store) => [
  _realCoach,
  ...store.dummyTrainers.map(_dummyCoach),
];

_Coach _coachById(FFStore store, String? id) =>
    _allCoaches(store).firstWhere((c) => c.id == id, orElse: () => _realCoach);

/// A store record (enrollment/booking/chat/review/transformation)
/// belongs to this coach by trainerId, else by trainerName (legacy
/// records written before trainerId existed).
bool _recordIsCoach(Map<String, dynamic> r, _Coach coach) {
  final tid = r['trainerId'];
  if (tid != null && '$tid'.isNotEmpty) return '$tid' == coach.id;
  final name = r['trainerName'] ?? r['proName'];
  if (name != null && '$name'.isNotEmpty) return '$name' == coach.name;
  return !coach.isTest; // unlabelled legacy records are the real coach's
}

/// Active (not cancelled, not expired) enrollment with THIS coach —
/// enrolling with a TEST trainer never unlocks the real coach, or
/// the other way round.
bool _isEnrolledWith(FFStore store, _Coach coach) {
  final phone = store.phone;
  if (phone == null) return false;
  return store
      .enrollmentsForClient(phone)
      .any(
        (e) =>
            _recordIsCoach(e, coach) &&
            '${e['status'] ?? 'active'}' == 'active' &&
            '${e['expiry'] ?? '9999-12-31'}'.compareTo(todayKey()) >= 0,
      );
}

List<Map<String, dynamic>> _reviewsFor(FFStore store, _Coach coach) {
  final out = store
      .list('reviews')
      .where((r) => _recordIsCoach(r, coach) && r['hidden'] != true)
      .toList()
      .reversed
      .toList();
  out.sort(
    (a, b) => (b['featured'] == true ? 1 : 0) - (a['featured'] == true ? 1 : 0),
  );
  return out;
}

double _ratingAvg(FFStore store, _Coach coach) {
  final reviews = _reviewsFor(store, coach);
  if (reviews.isEmpty) return 0;
  final sum = reviews.fold<double>(
    0,
    (a, r) => a + (r['overall'] is num ? (r['overall'] as num).toDouble() : 0),
  );
  return sum / reviews.length;
}

/// Prototype gymDistance, area-text variant (no coordinates in the
/// native catalogue yet): eligible when the coach's area words appear
/// in the selected gym's name/address.
({bool eligible, String basis}) _gymDistance(FFStore store, _Coach coach) {
  final gym = _gymName(store);
  if (gym.isEmpty) {
    return (eligible: true, basis: 'Select your gym to check service area');
  }
  if (!coach.isTest) {
    // Yedhu Murali has no area/radius in the native catalogue yet
    // (store gap) — never hide the real approved coach offline.
    return (
      eligible: true,
      basis: 'FitFreaker approved coach · visits your gym',
    );
  }
  final gymText = '${_gymAddress(store)} $gym'.toLowerCase();
  final areaHit = '${coach.area} ${coach.city}'
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((w) => w.length > 3)
      .any((w) => gymText.contains(w));
  if (areaHit) {
    return (eligible: true, basis: 'Serves ${coach.area} (serviceable area)');
  }
  return (
    eligible: false,
    basis: coach.area.isNotEmpty
        ? 'Service area ${coach.area} does not cover this gym'
        : 'Service area not set by trainer yet',
  );
}

/// Per-coach chat thread (enquiry and enrolled never mixed, and one
/// trainer's thread is never another trainer's).
Map<String, dynamic> _chatFor(FFStore store, _Coach coach, String kind) {
  final phone = store.phone ?? '';
  for (final c in store.list('chats')) {
    if (c['clientPhone'] == phone &&
        c['kind'] == kind &&
        _recordIsCoach(c, coach)) {
      return c;
    }
  }
  final c = <String, dynamic>{
    'id': '$kind-$phone-${coach.id}',
    'kind': kind,
    'clientPhone': phone,
    'trainerId': coach.id,
    'trainerName': coach.name,
    if (coach.isTest) 'isTestDummy': true,
    'messages': <dynamic>[],
  };
  store.addTo('chats', c);
  return c;
}

Widget _testBadge([String label = 'TEST']) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  decoration: BoxDecoration(
    color: FFColors.warning,
    borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
  ),
  child: Text(
    label,
    style: _t(FFDesign.textCaption, FontWeight.w800, color: Colors.black, ls: 0.4),
  ),
);

// ------------------------------------------------------------- primitives

TextStyle _t(
  double size,
  FontWeight weight, {
  Color color = FFColors.text,
  double? height,
  double? ls,
}) => TextStyle(
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: height,
  letterSpacing: ls,
);

/// Button standard (review 2026-12-30): primary/secondary are always
/// 48 tall (compact standard) with 15px extrabold one-line text. Callers passing a
/// smaller height/font are clamped up; stacked callers use full width.
Widget _lime(
  String label,
  VoidCallback? onPressed, {
  IconData? icon,
  double height = FFDesign.buttonHeight,
  double fontSize = FFDesign.buttonFontSize,
}) {
  final trailing =
      icon == LucideIcons.chevronRight || icon == LucideIcons.arrowRight;
  final child = Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (icon != null && !trailing) ...[
        Icon(icon, size: FFDesign.iconMd),
        const SizedBox(width: FFDesign.spaceSm),
      ],
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, softWrap: false),
        ),
      ),
      if (icon != null && trailing) ...[
        const SizedBox(width: FFDesign.spaceSm),
        Icon(icon, size: FFDesign.iconMd),
      ],
    ],
  );
  return FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: Size(
        0,
        height < FFDesign.buttonHeight ? FFDesign.buttonHeight : height,
      ),
      padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
      overlayColor: ffPressOverlay(FFColors.onAccent),
      textStyle: TextStyle(
        fontSize: fontSize < FFDesign.buttonFontSize
            ? FFDesign.buttonFontSize
            : fontSize,
        fontWeight: FontWeight.w800,
        height: 1.25,
      ),
    ),
    child: child,
  );
}

Widget _ghost(
  String label,
  VoidCallback? onPressed, {
  IconData? icon,
  double height = FFDesign.buttonHeight,
}) {
  return OutlinedButton(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      minimumSize: Size(
        0,
        height < FFDesign.buttonHeight ? FFDesign.buttonHeight : height,
      ),
      padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
      overlayColor: ffPressOverlay(FFColors.text),
      textStyle: const TextStyle(
        fontSize: FFDesign.buttonFontSize,
        fontWeight: FontWeight.w800,
        height: 1.25,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null &&
            icon != LucideIcons.chevronRight &&
            icon != LucideIcons.arrowRight) ...[
          Icon(icon, size: FFDesign.iconMd, color: FFColors.accent),
          const SizedBox(width: FFDesign.spaceSm),
        ],
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, softWrap: false),
          ),
        ),
        if (icon == LucideIcons.chevronRight ||
            icon == LucideIcons.arrowRight) ...[
          const SizedBox(width: FFDesign.spaceSm),
          Icon(icon, size: FFDesign.iconMd, color: FFColors.accent),
        ],
      ],
    ),
  );
}

Widget _checkRow(String text, {bool dim = false, double size = FFDesign.textBody}) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(LucideIcons.check, size: size + 2, color: FFColors.accent),
      ),
      const SizedBox(width: FFDesign.spaceSm),
      Expanded(
        child: Text(
          text,
          style: _t(
            size,
            FontWeight.w400,
            color: dim ? FFColors.muted : FFColors.text,
            height: 1.4,
          ),
        ),
      ),
    ],
  ),
);

Widget _stat(String label, String value, [String? sub]) => FFCard(
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          maxLines: 1,
          softWrap: false,
          style: _t(FFDesign.textTitle, FontWeight.w800, height: 1, ls: -0.4),
        ),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          label.toUpperCase(),
          maxLines: 1,
          softWrap: false,
          style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.muted, ls: 0.3),
        ),
      ),
      if (sub != null) ...[
        const SizedBox(height: FFDesign.spaceXs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            sub,
            maxLines: 1,
            softWrap: false,
            style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted),
          ),
        ),
      ],
    ],
  ),
);

Widget _backHeader({
  required String title,
  String? subtitle,
  Color? subtitleColor,
  required VoidCallback onBack,
  Widget? trailing,
  double titleSize = 20,
}) => SizedBox(
  height: 40,
  child: Row(
    children: [
      GestureDetector(
        onTap: onBack,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: FFColors.surface,
            shape: BoxShape.circle,
            border: Border.all(color: FFColors.border),
          ),
          child: const Icon(
            LucideIcons.arrowLeft,
            size: FFDesign.iconMd,
            color: FFColors.text,
          ),
        ),
      ),
      const SizedBox(width: FFDesign.spaceMd),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _t(titleSize, FontWeight.w800, height: 1.15, ls: -0.3),
        ),
      ),
      if (trailing != null) ...[const SizedBox(width: FFDesign.spaceMd), trailing],
    ],
  ),
);

Widget _softPill(
  String text, {
  Color bg = FFColors.accentSoft,
  Color fg = FFColors.accent2,
  double size = FFDesign.textCaption,
}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  decoration: BoxDecoration(
    color: bg,
    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
  ),
  child: Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _t(size, FontWeight.w800, color: fg),
  ),
);

Widget _iconBox(IconData icon, {double size = 48, bool filled = true}) =>
    Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? FFColors.accent : FFColors.accentSoft2,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
      ),
      child: Icon(
        icon,
        size: size / 2,
        color: filled ? FFColors.onAccent : FFColors.accent,
      ),
    );

/// CoachMeta from the prototype (name + TEST badge or approved check
/// + rating pill, transformations, reviews/languages/gender line).
Widget _coachMeta(FFStore store, [_Coach coach = _realCoach]) {
  final reviews = _reviewsFor(store, coach);
  final rating = _ratingAvg(store, coach);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              coach.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(FFDesign.textBody, FontWeight.w700),
            ),
          ),
          const SizedBox(width: FFDesign.spaceSm),
          if (coach.isTest)
            _testBadge()
          else
            const Icon(
              LucideIcons.shieldCheck,
              size: FFDesign.iconSm,
              color: FFColors.accent,
            ),
          if (reviews.isNotEmpty) ...[
            const SizedBox(width: FFDesign.spaceSm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: FFColors.accent,
                borderRadius: BorderRadius.circular(FFDesign.radiusInner),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    rating.toStringAsFixed(1),
                    style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.onAccent),
                  ),
                  const SizedBox(width: FFDesign.spaceXs),
                  const Icon(
                    LucideIcons.star,
                    size: FFDesign.iconSm,
                    color: FFColors.onAccent,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      Text(
        coach.transformations > 0
            ? '${coach.transformations} transformations'
                  '${coach.experience > 0 ? ' · ${coach.experience} yrs exp' : ''}'
            : coach.specialty.isNotEmpty
            ? coach.specialty
            : 'Trainer · workout + nutrition',
        style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
      ),
      Text(
        '${reviews.isNotEmpty ? '${reviews.length} review${reviews.length > 1 ? 's' : ''} from completed sessions' : 'No reviews yet'}'
        '${coach.languagesText.isNotEmpty ? ' · ${coach.languagesText}' : ''}'
        '${coach.gender.isNotEmpty ? ' · ${coach.gender}' : ''}',
        style: _t(FFDesign.textCaption, FontWeight.w600, color: FFColors.muted),
      ),
    ],
  );
}

void _openChat(
  BuildContext context,
  FFStore store,
  String kind, [
  _Coach coach = _realCoach,
]) {
  final chat = _chatFor(store, coach, kind);
  store.save();
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ChatThreadPage(store: store, chat: chat),
    ),
  );
}

void _closeThen(BuildContext context, VoidCallback fn) {
  Navigator.pop(context);
  Future.microtask(fn);
}

/// PreEnrollContact: chat open before enrolling; call/video unlock after.
Widget _preEnrollContact(
  BuildContext context,
  FFStore store, {
  VoidCallback? before,
  _Coach coach = _realCoach,
}) => Column(
  children: [
    SizedBox(
      width: double.infinity,
      child: _lime('Chat · Ask doubts', () {
        if (before != null) {
          before();
        } else {
          _openChat(context, store, 'enquiry', coach);
        }
      }, icon: LucideIcons.messageCircle),
    ),
    const SizedBox(height: FFDesign.spaceSm),
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(LucideIcons.lock, size: FFDesign.iconSm, color: FFColors.accent),
        const SizedBox(width: FFDesign.spaceSm),
        Flexible(
          child: Text(
            'Chat free · calls after joining',
            textAlign: TextAlign.center,
            style: _t(FFDesign.textCaption, FontWeight.w600, color: FFColors.muted),
          ),
        ),
      ],
    ),
  ],
);

/// ContactButtons for a hired trainer: Chat / Call / Video. Call and
/// Video open the enrolled-only call screen (chat.dart), exactly like
/// the prototype startCall — no dialog stub.
Widget _contactButtons(
  BuildContext context,
  FFStore store, {
  VoidCallback? before,
  _Coach coach = _realCoach,
}) {
  void call(String type) {
    final chat = _chatFor(store, coach, 'enrolled');
    store.save();
    showFFCallScreen(
      context,
      store: store,
      chat: chat,
      callType: type,
      peerName: coach.name,
    );
  }

  return Row(
    children: [
      Expanded(
        child: _lime('Chat', () {
          if (before != null) {
            before();
          } else {
            _openChat(context, store, 'enrolled', coach);
          }
        }, icon: LucideIcons.messageCircle),
      ),
      const SizedBox(width: FFDesign.spaceSm),
      Expanded(
        child: _ghost('Call', () => call('voice'), icon: LucideIcons.phone),
      ),
      const SizedBox(width: FFDesign.spaceSm),
      Expanded(
        child: _ghost('Video', () => call('video'), icon: LucideIcons.video),
      ),
    ],
  );
}

Widget _transformationCard({
  required String clientName,
  required String coachName,
  String goal = 'Natural transformation',
  String duration = '',
  String result = '',
  String story = '',
  String showcased = '',
  String beforePhoto = '',
  String afterPhoto = '',
  bool isTest = false,
}) {
  final hasPhotos = beforePhoto.isNotEmpty || afterPhoto.isNotEmpty;
  return Container(
    decoration: BoxDecoration(
      gradient: ffCardGradient,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasPhotos)
          Row(
            children: [
              for (final (label, photo) in [
                ('BEFORE', beforePhoto),
                ('AFTER', afterPhoto),
              ])
                Expanded(
                  child: Stack(
                    children: [
                      if (photo.isNotEmpty)
                        ffStoredImage(photo, height: 132)
                      else
                        Container(
                          height: 132,
                          color: FFColors.well,
                          alignment: Alignment.center,
                          child: Text(
                            clientName.isEmpty ? '?' : clientName[0],
                            style: _t(
                              30,
                              FontWeight.w800,
                              color: FFColors.accent,
                            ),
                          ),
                        ),
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: label == 'AFTER'
                                ? FFColors.accent
                                : Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(FFDesign.radiusSmall),
                          ),
                          child: Text(
                            label,
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w800,
                              color: label == 'AFTER'
                                  ? FFColors.onAccent
                                  : FFColors.text,
                              ls: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [FFColors.accentSoft, Color(0xFF0B100D)],
              ),
            ),
            child: Row(
              children: [
                Avatar(clientName, size: 48),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Text(
                    isTest
                        ? 'TEST transformation · dummy data for testing only'
                        : 'Natural transformation · photos added by trainer in Showcase',
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w700,
                      color: FFColors.accent2,
                      height: 1.35,
                    ),
                  ),
                ),
                if (isTest) _testBadge(),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: FFDesign.spaceSm,
                runSpacing: FFDesign.spaceSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(clientName, style: _t(FFDesign.textBody, FontWeight.w800)),
                  if (goal.isNotEmpty) _softPill(goal),
                  if (duration.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.surface2,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(duration, style: _t(FFDesign.textCaption, FontWeight.w800)),
                    ),
                  if (result.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.accent,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        result,
                        style: _t(
                          FFDesign.textCaption,
                          FontWeight.w800,
                          color: FFColors.onAccent,
                        ),
                      ),
                    ),
                ],
              ),
              if (story.isNotEmpty) ...[
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  story,
                  style: _t(
                    FFDesign.textBody,
                    FontWeight.w400,
                    color: FFColors.muted,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                'Coached by $coachName${showcased.isNotEmpty ? ' · showcased $showcased' : ''}',
                style: _t(FFDesign.textCaption, FontWeight.w600, color: FFColors.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Showcase transformations for a coach. Yedhu Murali: his two real
/// clients (prototype seed — Abishek has no duration there, Akshay
/// 3 months). TEST trainers: their labelled dummy showcase records.
List<Widget> _transformationCards(FFStore store, [_Coach coach = _realCoach]) {
  if (!coach.isTest) {
    return [
      _transformationCard(
        clientName: 'Abishek',
        coachName: Catalogue.trainerName,
        story: 'Natural transformation client of Yedhu Murali, featured by FitFreaker.',
        showcased: '23 Dec 2026',
      ),
      _transformationCard(
        clientName: 'Akshay',
        coachName: Catalogue.trainerName,
        duration: '3 months',
        story: 'Natural transformation client of Yedhu Murali, featured by FitFreaker.',
        showcased: '24 Dec 2026',
      ),
    ];
  }
  return store
      .list('transformations')
      .where((t) => _recordIsCoach(t, coach) && t['published'] != false)
      .map(
        (t) => _transformationCard(
          clientName:
              '${t['clientName'] ?? t['name'] ?? 'TEST Client (DUMMY)'}',
          coachName: coach.name,
          goal: '${t['goal'] ?? ''}',
          duration: '${t['duration'] ?? ''}',
          result: '${t['result'] ?? ''}',
          story: '${t['story'] ?? ''}',
          beforePhoto: '${t['beforePhotoPath'] ?? t['beforePhotoUrl'] ?? ''}',
          afterPhoto: '${t['afterPhotoPath'] ?? t['afterPhotoUrl'] ?? ''}',
          isTest: true,
        ),
      )
      .toList();
}

/// ReviewCard from the prototype (featured pill, rating pill, stars,
/// dimension line, trainer reply, report review).
Widget _reviewCard(
  BuildContext context,
  FFStore store,
  Map<String, dynamic> r,
) {
  final by = '${r['by'] ?? r['clientName'] ?? 'Client'}';
  final overall = r['overall'] is num ? (r['overall'] as num).toDouble() : 0.0;
  final isTest = r['dummySeed'] == true || by.startsWith('TEST');
  String dim(String key) => r[key] == null ? '—' : '${r[key]}';
  return FFCard(
    padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Avatar(by, size: 36),
            const SizedBox(width: FFDesign.spaceSm),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      by,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(FFDesign.textBody, FontWeight.w800),
                    ),
                  ),
                  if (isTest) ...[const SizedBox(width: FFDesign.spaceSm), _testBadge()],
                ],
              ),
            ),
            if ('${r['clientPhone'] ?? r['ownerKey'] ?? ''}' ==
                store.phone) ...[
              _softPill('YOUR REVIEW', size: FFDesign.textCaption),
              const SizedBox(width: FFDesign.spaceSm),
            ],
            if (r['featured'] == true) ...[
              _softPill('FEATURED', size: FFDesign.textCaption),
              const SizedBox(width: FFDesign.spaceSm),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: FFColors.accent,
                borderRadius: BorderRadius.circular(FFDesign.radiusInner),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    overall == overall.roundToDouble()
                        ? '${overall.toInt()}'
                        : '$overall',
                    style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.onAccent),
                  ),
                  const SizedBox(width: FFDesign.spaceXs),
                  const Icon(
                    LucideIcons.star,
                    size: FFDesign.iconSm,
                    color: FFColors.onAccent,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceSm),
        Row(
          children: [
            for (var i = 1; i <= 5; i++)
              Icon(
                i <= overall.round() ? LucideIcons.star : LucideIcons.star,
                size: FFDesign.iconSm,
                color: FFColors.accent,
              ),
          ],
        ),
        if ('${r['text'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceSm),
          Text(
            '${r['text']}',
            style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.45),
          ),
        ],
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          '${r['subscriptionId'] != null ? 'Package client' : 'Completed session'} · Verified client',
          style: _t(FFDesign.textCaption, FontWeight.w700, color: FFColors.accent2),
        ),
        const SizedBox(height: FFDesign.spaceXs),
        Text(
          'Professionalism ${dim('professionalism')} · Punctuality ${dim('punctuality')} · '
          'Communication ${dim('communication')} · Quality ${dim('quality')}'
          '${r['at'] != null || r['date'] != null ? ' · ${fmtDate('${r['at'] ?? r['date']}'.substring(0, 10))}' : ''}',
          style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted, height: 1.4),
        ),
        if ('${r['reply'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.well,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r['proName'] ?? r['trainerName'] ?? 'Trainer'} replied',
                  style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.accent),
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  '${r['reply']}',
                  style: _t(FFDesign.textBody, FontWeight.w400, height: 1.45),
                ),
              ],
            ),
          ),
        ],
        if (r['reported'] != true)
          GestureDetector(
            onTap: () {
              r['reported'] = true;
              store.save();
              toast(context, 'Review reported.');
            },
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Report review',
                style: _t(FFDesign.textCaption, FontWeight.w700, color: FFColors.danger),
              ),
            ),
          ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ sheets

class _Filters {
  String budget = '';
  String gender = '';
  String language = '';
  String tier = '';
  String period = '';
  String tag = '';
  String sort = 'recommended';
  double minRating = 0;

  int get activeCount =>
      [
        budget,
        gender,
        language,
        tier,
        period,
        tag,
      ].where((v) => v.isNotEmpty).length +
      (minRating > 0 ? 1 : 0);

  void clear() {
    budget = '';
    gender = '';
    language = '';
    tier = '';
    period = '';
    tag = '';
    minRating = 0;
  }

  String get budgetLabel => budget == 'above'
      ? 'Above ₹10,000/mo'
      : budget.isEmpty
      ? ''
      : 'Under ${inr(int.parse(budget))}/mo';
}

void _showSupportSheet(BuildContext context, FFStore store) {
  final subject = TextEditingController();
  final details = TextEditingController();
  var category = 'Booking';
  showFFSheet(
    context,
    title: 'Contact support',
    child: StatefulBuilder(
      builder: (sheetContext, setLocal) {
        final tickets = store
            .list('tickets')
            .where((t) => t['clientPhone'] == (store.phone ?? ''))
            .toList()
            .reversed
            .take(5)
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FFField(controller: subject, label: 'Subject'),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              'CATEGORY',
              style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.muted, ls: 0.88),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            DropdownButtonFormField<String>(
              isExpanded: true,
              alignment: Alignment.centerLeft,
              initialValue: category,
              dropdownColor: FFColors.surface,
              items: const [
                'Booking',
                'Payment',
                'Account',
                'Professional',
                'Safety',
                'Other',
              ].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
              onChanged: (v) => setLocal(() => category = v ?? 'Booking'),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: details,
              label: 'Details',
              hint: 'Describe the issue, booking reference if any…',
              maxLines: 4,
            ),
            const SizedBox(height: FFDesign.spaceMd),
            SizedBox(
              width: double.infinity,
              child: _lime('Create ticket', () {
                if (subject.text.trim().isEmpty) {
                  toast(sheetContext, 'Add a subject first');
                  return;
                }
                store.addTo('tickets', <String, dynamic>{
                  'subject': subject.text.trim(),
                  'category': category,
                  'body': details.text.trim(),
                  'who': store.myName,
                  'clientPhone': store.phone ?? '',
                  'status': 'open',
                  'priority': 'normal',
                  'assignee': 'Support',
                  'replies': <dynamic>[],
                  'at': DateTime.now().toIso8601String(),
                });
                store.save();
                Navigator.pop(sheetContext);
                toast(
                  context,
                  'Support ticket created. Our team will reply here.',
                );
              }),
            ),
            if (tickets.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text('My tickets', style: _t(FFDesign.textBody, FontWeight.w800)),
              const SizedBox(height: FFDesign.spaceMd),
              ...tickets.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FFCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${t['subject'] ?? ''}',
                                style: _t(FFDesign.textBody, FontWeight.w700),
                              ),
                            ),
                            StatusPill('${t['status'] ?? 'open'}'),
                          ],
                        ),
                        for (final r
                            in (t['replies'] is List
                                ? t['replies'] as List
                                : const []))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: RichText(
                              text: TextSpan(
                                style: _t(
                                  FFDesign.textBody,
                                  FontWeight.w400,
                                  color: FFColors.muted,
                                  height: 1.4,
                                ),
                                children: [
                                  TextSpan(
                                    text:
                                        '${r is Map ? (r['by'] ?? 'Support') : 'Support'}: ',
                                    style: _t(
                                      FFDesign.textBody,
                                      FontWeight.w800,
                                      color: FFColors.text,
                                    ),
                                  ),
                                  TextSpan(
                                    text: r is Map
                                        ? '${r['text'] ?? ''}'
                                        : '$r',
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}

/// My gym sheet (prototype GymSheet): search saved gyms, current
/// location / area chips set the pin, name/address/access-notes/
/// coordinates fields with exact errors, saved-gym management.
/// Selecting a gym moves upcoming offline sessions and notifies
/// the trainer. The full map picker page remains for deep links.
void _selectGym(
  FFStore store, {
  required String name,
  required String address,
  double? lat,
  double? lng,
  String accessNotes = '',
  String? gymId,
}) {
  final me = store.me;
  if (me == null) return;
  me['gymName'] = name;
  me['gymAddress'] = address;
  me['gymLat'] = lat;
  me['gymLng'] = lng;
  me['gymAccessNotes'] = accessNotes;
  if (gymId != null) me['gymId'] = gymId;
  me.remove('dummyGym');
  var moved = 0;
  String? trainerName;
  for (final b in store.list('bookings')) {
    if (b['clientPhone'] != store.phone) continue;
    if ('${b['mode'] ?? b['service'] ?? ''}' != 'offline') continue;
    if ('${b['date'] ?? ''}'.compareTo(todayKey()) < 0) continue;
    const active = {
      'pending',
      'accepted',
      'payment_pending',
      'confirmed',
      'in_progress',
    };
    if (!active.contains('${b['status'] ?? 'confirmed'}')) continue;
    b['gymName'] = name;
    b['gymAddress'] = address;
    b['gymLat'] = lat;
    b['gymLng'] = lng;
    moved++;
    trainerName = '${b['trainerName'] ?? ''}';
  }
  if (moved > 0) {
    ffAddNotification(
      store,
      toRole: 'trainer',
      toClientPhone: store.phone ?? '',
      title: 'Client changed gym',
      body:
          '${store.myName} moved to $name ($address). $moved upcoming '
          'offline session${moved == 1 ? '' : 's'} moved to the new gym'
          '${trainerName != null && trainerName.isNotEmpty ? ' with $trainerName' : ''}.',
      kind: 'bookings',
    );
  }
  store.save();
}

void _showGymSheet(
  BuildContext context,
  FFStore store,
  VoidCallback onChanged,
) {
  final search = TextEditingController();
  final name = TextEditingController(text: _gymName(store));
  final address = TextEditingController(text: _gymAddress(store));
  final accessNotes = TextEditingController(
    text: '${store.me?['gymAccessNotes'] ?? ''}',
  );
  final lat = TextEditingController(
    text: _gymLat(store)?.toStringAsFixed(6) ?? '',
  );
  final lng = TextEditingController(
    text: _gymLng(store)?.toStringAsFixed(6) ?? '',
  );
  var error = '';
  var busy = false;
  var locating = false;
  var detailsOpen = false;
  String? editingId;
  String? confirmDeleteId;
  const areas = <(String, double, double)>[
    ('Electronic City', 12.84541, 77.66434),
    ('Koramangala', 12.92004, 77.62546),
    ('HSR Layout', 12.90052, 77.65744),
    ('Whitefield', 12.97869, 77.69453),
  ];
  showFFSheet(
    context,
    title: 'My gym',
    child: StatefulBuilder(
      builder: (sheetContext, setLocal) {
        final query = search.text.trim().toLowerCase();
        final gyms = store.list('gyms');
        final matches = query.isEmpty
            ? const <Map<String, dynamic>>[]
            : gyms
                  .where(
                    (g) => '${g['name'] ?? ''} ${g['address'] ?? ''}'
                        .toLowerCase()
                        .contains(query),
                  )
                  .toList();
        final upcoming = store.list('bookings').where((b) {
          const active = {
            'pending',
            'accepted',
            'payment_pending',
            'confirmed',
            'in_progress',
          };
          return b['clientPhone'] == store.phone &&
              '${b['mode'] ?? b['service'] ?? ''}' == 'offline' &&
              '${b['date'] ?? ''}'.compareTo(todayKey()) >= 0 &&
              active.contains('${b['status'] ?? 'confirmed'}');
        }).length;
        final hasPin =
            double.tryParse(lat.text.trim()) != null &&
            double.tryParse(lng.text.trim()) != null;
        bool own(Map<String, dynamic> g) =>
            '${g['ownerKey'] ?? g['clientPhone'] ?? ''}' == store.phone;
        void pick(Map<String, dynamic> g) {
          _selectGym(
            store,
            name: '${g['name'] ?? ''}',
            address: '${g['address'] ?? ''}',
            lat: g['lat'] is num ? (g['lat'] as num).toDouble() : null,
            lng: g['lng'] is num ? (g['lng'] as num).toDouble() : null,
            accessNotes: '${g['accessNotes'] ?? ''}',
            gymId: '${g['id'] ?? ''}',
          );
          Navigator.pop(sheetContext);
          onChanged();
          toast(context, 'Gym saved: ${g['name'] ?? ''}');
        }

        Future<void> currentLocation() async {
          if (locating) return;
          setLocal(() {
            locating = true;
            error = '';
          });
          try {
            final serviceOn = await Geolocator.isLocationServiceEnabled();
            if (!serviceOn) {
              setLocal(
                () => error = 'Location is not available here — search an area or type the gym address.',
              );
              return;
            }
            var permission = await Geolocator.checkPermission();
            if (permission == LocationPermission.denied) {
              permission = await Geolocator.requestPermission();
            }
            if (permission == LocationPermission.denied ||
                permission == LocationPermission.deniedForever) {
              setLocal(
                () => error = 'Location permission declined — search an area, tap an area chip, or type the address.',
              );
              return;
            }
            final position = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high,
                timeLimit: Duration(seconds: 15),
              ),
            );
            setLocal(() {
              lat.text = position.latitude.toStringAsFixed(6);
              lng.text = position.longitude.toStringAsFixed(6);
            });
          } catch (_) {
            setLocal(
              () => error = 'Location is not available here — search an area or type the gym address.',
            );
          } finally {
            if (sheetContext.mounted) setLocal(() => locating = false);
          }
        }

        void save() {
          if (name.text.trim().isEmpty || address.text.trim().isEmpty) {
            setLocal(() => error = 'Gym name and address are required.');
            return;
          }
          final latV = lat.text.trim().isEmpty
              ? null
              : double.tryParse(lat.text.trim());
          final lngV = lng.text.trim().isEmpty
              ? null
              : double.tryParse(lng.text.trim());
          if ((lat.text.trim().isNotEmpty &&
                  (latV == null || latV < -90 || latV > 90)) ||
              (lng.text.trim().isNotEmpty &&
                  (lngV == null || lngV < -180 || lngV > 180)) ||
              (latV == null) != (lngV == null)) {
            setLocal(
              () => error = 'Pin coordinates look wrong — use current location, an area chip, or clear them.',
            );
            return;
          }
          setLocal(() {
            busy = true;
            error = '';
          });
          try {
            final id =
                editingId ??
                'gym-${store.phone ?? ''}-${DateTime.now().millisecondsSinceEpoch}';
            final entry = <String, dynamic>{
              'id': id,
              'name': name.text.trim(),
              'address': address.text.trim(),
              'lat': latV,
              'lng': lngV,
              'accessNotes': accessNotes.text.trim(),
              'ownerKey': store.phone ?? '',
            };
            final list = store.db['gyms'];
            if (list is List) {
              final i = list.indexWhere((g) => g is Map && g['id'] == id);
              if (i >= 0) {
                list[i] = entry;
              } else {
                list.add(entry);
              }
            } else {
              store.db['gyms'] = <dynamic>[entry];
            }
            _selectGym(
              store,
              name: entry['name'] as String,
              address: entry['address'] as String,
              lat: latV,
              lng: lngV,
              accessNotes: entry['accessNotes'] as String,
              gymId: id,
            );
            Navigator.pop(sheetContext);
            onChanged();
            toast(context, 'Gym saved: ${entry['name']}');
          } catch (_) {
            setLocal(() {
              busy = false;
              error = "Couldn't save the gym — try again.";
            });
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Offline trainers visit this gym',
              style: _t(FFDesign.textBody, FontWeight.w600, color: FFColors.muted),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            TextField(
              controller: search,
              onChanged: (_) => setLocal(() {}),
              textAlignVertical: TextAlignVertical.center,
              style: _t(FFDesign.textBody, FontWeight.w400),
              decoration: InputDecoration(
                hintText: 'Search gym or area',
                hintStyle: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.placeholder),
                filled: true,
                fillColor: FFColors.well,
                constraints: const BoxConstraints(minHeight: FFDesign.fieldHeight),
                prefixIcon: const Icon(
                  LucideIcons.search,
                  size: FFDesign.iconMd,
                  color: FFColors.muted,
                ),
                suffixIcon: search.text.isEmpty
                    ? null
                    : GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setLocal(search.clear),
                        child: const Icon(
                          LucideIcons.x,
                          size: FFDesign.iconMd,
                          color: FFColors.muted,
                        ),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  borderSide: const BorderSide(color: FFColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  borderSide: const BorderSide(color: FFColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  borderSide: const BorderSide(color: FFColors.accent),
                ),
              ),
            ),
            for (final g in matches)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => pick(g),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      const Icon(
                        LucideIcons.mapPin,
                        size: FFDesign.iconMd,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${g['name'] ?? ''}',
                              style: _t(FFDesign.textBody, FontWeight.w800),
                            ),
                            Text(
                              '${g['address'] ?? ''}',
                              style: _t(
                                FFDesign.textCaption,
                                FontWeight.w400,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        LucideIcons.chevronRight,
                        size: FFDesign.iconMd,
                        color: FFColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  child: _ghost(
                    locating ? 'Locating…' : 'Current location',
                    currentLocation,
                    icon: LucideIcons.navigation,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              hasPin
                  ? 'Pin set · ${double.parse(lat.text.trim()).toStringAsFixed(5)}, ${double.parse(lng.text.trim()).toStringAsFixed(5)} — check the gym name and address below.'
                  : 'Search, use current location, or tap an area to drop the pin.',
              style: _t(
                FFDesign.textBody,
                FontWeight.w400,
                color: FFColors.muted,
                height: 1.45,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: FFDesign.spaceSm,
              runSpacing: FFDesign.spaceSm,
              children: [
                for (final area in areas)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setLocal(() {
                      lat.text = area.$2.toStringAsFixed(6);
                      lng.text = area.$3.toStringAsFixed(6);
                      if (address.text.trim().isEmpty) {
                        address.text = '${area.$1}, Bengaluru';
                      }
                      error = '';
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.surface,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        border: Border.all(color: FFColors.border),
                      ),
                      child: Text(area.$1, style: _t(FFDesign.textBody, FontWeight.w800)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: name,
              label: 'Gym name',
              hint: 'e.g. Cult.fit Electronic City',
            ),
            const SizedBox(height: FFDesign.spaceMd),
            FFField(
              controller: address,
              label: 'Gym address',
              hint: 'Street, area, city, PIN',
              maxLines: 2,
            ),
            const SizedBox(height: FFDesign.spaceMd),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setLocal(() => detailsOpen = !detailsOpen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Access notes & pin coordinates',
                        style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent2),
                      ),
                    ),
                    Icon(
                      detailsOpen
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: FFDesign.iconMd,
                      color: FFColors.muted,
                    ),
                  ],
                ),
              ),
            ),
            if (detailsOpen) ...[
              FFField(
                controller: accessNotes,
                label: 'Gym access notes (optional)',
                hint: 'e.g. Guest entry allowed with member',
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FFField(
                      controller: lat,
                      label: 'Latitude',
                      hint: '12.8456',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      onChanged: (_) => setLocal(() {}),
                    ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  Expanded(
                    child: FFField(
                      controller: lng,
                      label: 'Longitude',
                      hint: '77.6603',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      onChanged: (_) => setLocal(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                'Location is used only to set your gym pin so nearby offline trainers can be matched — no background tracking.',
                style: _t(
                  FFDesign.textCaption,
                  FontWeight.w400,
                  color: FFColors.muted,
                  height: 1.5,
                ),
              ),
            ],
            if (upcoming > 0) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(FFDesign.cardPadding),
                decoration: BoxDecoration(
                  color: const Color(0xFF451A03).withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                  border: Border.all(color: const Color(0xFF92400E)),
                ),
                child: Text(
                  'Changing gym moves your $upcoming upcoming offline session${upcoming == 1 ? '' : 's'} to the new gym and notifies your trainer.',
                  style: _t(
                    FFDesign.textBody,
                    FontWeight.w700,
                    color: FFColors.warningSoft,
                    height: 1.45,
                  ),
                ),
              ),
            ],
            if (error.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                error,
                style: _t(
                  FFDesign.textBody,
                  FontWeight.w700,
                  color: FFColors.danger,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: FFDesign.spaceMd),
            SizedBox(
              width: double.infinity,
              child: _lime(
                busy ? 'Saving…' : 'Save gym location',
                busy ? null : save,
                icon: LucideIcons.check,
              ),
            ),
            if (gyms.isNotEmpty) ...[
              const SizedBox(height: FFDesign.spaceMd),
              Text('Saved gyms', style: _t(FFDesign.textBody, FontWeight.w800)),
              const SizedBox(height: FFDesign.spaceMd),
              for (final g in gyms) ...[
                Builder(
                  builder: (context) {
                    final current =
                        '${g['name'] ?? ''}' == _gymName(store) &&
                        '${g['address'] ?? ''}' == _gymAddress(store);
                    return Container(
                      padding: const EdgeInsets.all(FFDesign.cardPadding),
                      decoration: BoxDecoration(
                        color: FFColors.surface,
                        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                        border: Border.all(
                          color: current ? FFColors.accent : FFColors.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${g['name'] ?? ''}',
                                  style: _t(FFDesign.textBody, FontWeight.w800),
                                ),
                              ),
                              if (g['dummySeed'] == true) _testBadge(),
                              if (current) ...[
                                const SizedBox(width: FFDesign.spaceSm),
                                _softPill('CURRENT', size: FFDesign.textCaption),
                              ],
                            ],
                          ),
                          Text(
                            '${g['address'] ?? ''}',
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w400,
                              color: FFColors.muted,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceMd),
                          Wrap(
                            spacing: FFDesign.spaceSm,
                            runSpacing: FFDesign.spaceSm,
                            children: [
                              if (!current)
                                _ghost('Use this gym', () => pick(g)),
                              if (own(g))
                                _ghost('Edit', () {
                                  setLocal(() {
                                    editingId = '${g['id'] ?? ''}';
                                    name.text = '${g['name'] ?? ''}';
                                    address.text = '${g['address'] ?? ''}';
                                    accessNotes.text =
                                        '${g['accessNotes'] ?? ''}';
                                    lat.text = g['lat'] is num
                                        ? (g['lat'] as num).toStringAsFixed(6)
                                        : '';
                                    lng.text = g['lng'] is num
                                        ? (g['lng'] as num).toStringAsFixed(6)
                                        : '';
                                    error = '';
                                  });
                                }),
                              if (!current && own(g))
                                _ghost(
                                  confirmDeleteId == '${g['id']}'
                                      ? 'Tap again to delete'
                                      : 'Delete',
                                  () {
                                    if (confirmDeleteId != '${g['id']}') {
                                      setLocal(
                                        () => confirmDeleteId = '${g['id']}',
                                      );
                                      return;
                                    }
                                    final list = store.db['gyms'];
                                    if (list is List) list.remove(g);
                                    store.save();
                                    setLocal(() => confirmDeleteId = null);
                                    onChanged();
                                    toast(
                                      context,
                                      'Saved gym removed: ${g['name'] ?? ''}.',
                                    );
                                  },
                                  icon: LucideIcons.trash2,
                                ),
                            ],
                          ),
                          if (current)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                'To remove this gym, first change to another gym.',
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w400,
                                  color: FFColors.muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: FFDesign.spaceMd),
              ],
            ],
          ],
        );
      },
    ),
  );
}

class _GymPlace {
  const _GymPlace({
    required this.name,
    required this.address,
    required this.point,
    this.placeId = '',
  });
  final String name;
  final String address;
  final LatLng point;
  final String placeId;
}

Future<dynamic> _nominatim(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 8));
    // Nominatim usage policy: identify the app, max ~1 request/second
    // (callers debounce), show OSM attribution on the map.
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'FitFreaker/1.1.0 (com.welness; gym location picker)',
    );
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    request.headers.set('Accept-Language', 'en');
    final response = await request.close().timeout(const Duration(seconds: 8));
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw HttpException('Nominatim ${response.statusCode}');
    }
    return jsonDecode(body);
  } finally {
    client.close(force: true);
  }
}

String _placeName(Map<String, dynamic> r) {
  final named = r['namedetails'];
  if (named is Map && '${named['name'] ?? ''}'.trim().isNotEmpty) {
    return '${named['name']}'.trim();
  }
  if ('${r['name'] ?? ''}'.trim().isNotEmpty) return '${r['name']}'.trim();
  return '${r['display_name'] ?? ''}'.split(',').first.trim();
}

_GymPlace? _placeFromJson(Map<String, dynamic> r) {
  final lat = double.tryParse('${r['lat'] ?? ''}');
  final lng = double.tryParse('${r['lon'] ?? ''}');
  if (lat == null || lng == null) return null;
  final osmType = '${r['osm_type'] ?? ''}';
  final osmId = '${r['osm_id'] ?? ''}';
  return _GymPlace(
    name: _placeName(r),
    address: '${r['display_name'] ?? ''}'.trim(),
    point: LatLng(lat, lng),
    placeId: osmId.isEmpty ? '' : '$osmType/$osmId',
  );
}

/// Public entry for the debug screenshot harness (FF_SCREEN=gym-map).
class GymPickerPage extends StatelessWidget {
  const GymPickerPage({super.key, required this.store});
  final FFStore store;
  @override
  Widget build(BuildContext context) =>
      _GymPickerPage(store: store, onChanged: () {});
}

class _GymPickerPage extends StatefulWidget {
  const _GymPickerPage({required this.store, required this.onChanged});
  final FFStore store;
  final VoidCallback onChanged;
  @override
  State<_GymPickerPage> createState() => _GymPickerPageState();
}

class _GymPickerPageState extends State<_GymPickerPage> {
  final _search = TextEditingController();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _map = MapController();
  // Bengaluru default only until the user searches / taps / locates.
  LatLng _pin = const LatLng(12.9716, 77.5946);
  bool _pinSet = false;
  bool _searching = false;
  bool _locating = false;
  bool _reversing = false;
  bool _nameAuto = false;
  String _source = '';
  String _placeId = '';
  String _error = '';
  String _notice = '';
  List<_GymPlace> _results = const [];
  Timer? _debounce;
  int _searchToken = 0;
  int _reverseToken = 0;

  FFStore get store => widget.store;
  bool get _hasGym => _gymName(store).isNotEmpty;

  @override
  void initState() {
    super.initState();
    _name.text = _gymName(store);
    _address.text = _gymAddress(store);
    final me = store.me;
    final lat = asDouble(me?['gymLat'], double.nan);
    final lng = asDouble(me?['gymLng'], double.nan);
    if (lat.isFinite && lng.isFinite && (lat != 0 || lng != 0)) {
      _pin = LatLng(lat, lng);
      _pinSet = true;
      _source = '${me?['gymSource'] ?? 'map'}';
      _placeId = '${me?['gymPlaceId'] ?? ''}';
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _name.dispose();
    _address.dispose();
    _map.dispose();
    super.dispose();
  }

  void _setPin(LatLng point, String source, {double zoom = 16}) {
    setState(() {
      _pin = point;
      _pinSet = true;
      _source = source;
      _error = '';
    });
    _map.move(point, zoom);
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 3) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    // Debounce keeps us inside Nominatim's ~1 req/sec policy.
    _debounce = Timer(
      const Duration(milliseconds: 650),
      () => _runSearch(query),
    );
  }

  Future<void> _runSearch(String query) async {
    final token = ++_searchToken;
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'jsonv2',
        'q': query,
        'limit': '6',
        'countrycodes': 'in',
        'addressdetails': '1',
        'namedetails': '1',
        // Bias to the area on screen without excluding other cities.
        'viewbox':
            '${_pin.longitude - 0.35},${_pin.latitude + 0.35},${_pin.longitude + 0.35},${_pin.latitude - 0.35}',
      });
      final data = await _nominatim(uri);
      if (!mounted || token != _searchToken) return;
      final places = <_GymPlace>[];
      if (data is List) {
        for (final r in data) {
          if (r is Map) {
            final place = _placeFromJson(r.cast<String, dynamic>());
            if (place != null) places.add(place);
          }
        }
      }
      setState(() {
        _results = places;
        _searching = false;
        _notice = places.isEmpty
            ? 'No places found. Try the gym name with its area, or drop the pin on the map.'
            : '';
      });
    } catch (_) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _searching = false;
        _results = const [];
        _notice = 'Search is unavailable right now. Check your connection, or drop the pin on the map.';
      });
    }
  }

  void _pickPlace(_GymPlace place) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _results = const [];
      _notice = '';
      _placeId = place.placeId;
      if (place.name.isNotEmpty) {
        _name.text = place.name;
        _nameAuto = true;
      }
      if (place.address.isNotEmpty) _address.text = place.address;
    });
    _setPin(place.point, 'search');
  }

  Future<void> _reverseGeocode(LatLng point) async {
    final token = ++_reverseToken;
    setState(() => _reversing = true);
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': '${point.latitude}',
        'lon': '${point.longitude}',
        'zoom': '18',
        'addressdetails': '1',
        'namedetails': '1',
      });
      final data = await _nominatim(uri);
      if (!mounted || token != _reverseToken) return;
      if (data is Map) {
        final place = _placeFromJson(data.cast<String, dynamic>());
        if (place != null) {
          setState(() {
            if (place.address.isNotEmpty) _address.text = place.address;
            // Only auto-fill the gym name when the user has not typed
            // their own (or the last value came from the map too).
            if (place.name.isNotEmpty &&
                (_name.text.trim().isEmpty || _nameAuto)) {
              _name.text = place.name;
              _nameAuto = true;
            }
            _placeId = place.placeId;
          });
        }
      }
    } catch (_) {
      // Pin + coordinates are still saved; address stays editable.
      if (mounted && token == _reverseToken) {
        setState(
          () => _notice = 'Could not read the address for this pin. Type it below — the pin location is saved.',
        );
      }
    } finally {
      if (mounted && token == _reverseToken) {
        setState(() => _reversing = false);
      }
    }
  }

  Future<void> _useCurrentLocation() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _error = '';
      _notice = '';
    });
    try {
      final serviceOn = await Geolocator.isLocationServiceEnabled();
      if (!serviceOn) {
        if (!mounted) return;
        setState(
          () => _error = 'Location is off on this device. Turn it on, or search / drop the pin instead.',
        );
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(
          () => _error = 'Location permission is off for FitFreaker. Allow it in Settings, or search / drop the pin instead.',
        );
        return;
      }
      if (permission == LocationPermission.denied) {
        if (!mounted) return;
        setState(
          () => _error = 'Location permission was not allowed. Search for your gym or drop the pin instead.',
        );
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      _placeId = '';
      _setPin(point, 'current_location', zoom: 17);
      await _reverseGeocode(point);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not get your current location. Search for your gym or drop the pin instead.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _save() {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Add your gym name.');
      return;
    }
    if (!_pinSet) {
      setState(
        () => _error = 'Place the pin on your gym — search, tap the map, drag it, or use current location.',
      );
      return;
    }
    if (_address.text.trim().isEmpty) {
      setState(() => _error = 'Add your gym address.');
      return;
    }
    final me = store.me;
    if (me != null) {
      me['gymName'] = _name.text.trim();
      me['gymAddress'] = _address.text.trim();
      me['gymLat'] = _pin.latitude;
      me['gymLng'] = _pin.longitude;
      me['gymPlaceId'] = _placeId;
      me['gymSource'] = _source.isEmpty ? 'map' : _source;
    }
    store.save();
    widget.onChanged();
    Navigator.pop(context);
    toast(
      context,
      'Gym saved. Offline trainers will be matched to this location.',
    );
  }

  void _remove() {
    final me = store.me;
    if (me != null) {
      me['gymName'] = '';
      me['gymAddress'] = '';
      me.remove('gymLat');
      me.remove('gymLng');
      me.remove('gymPlaceId');
      me.remove('gymSource');
    }
    store.save();
    widget.onChanged();
    Navigator.pop(context);
    toast(context, 'Gym removed.');
  }

  Widget _searchField() => Container(
    height: FFDesign.fieldHeight,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: FFColors.well,
      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
      border: Border.all(color: FFColors.border),
    ),
    child: Row(
      children: [
        const Icon(LucideIcons.search, size: FFDesign.iconMd, color: FFColors.muted),
        const SizedBox(width: FFDesign.spaceMd),
        Expanded(
          child: TextField(
            controller: _search,
            textAlign: TextAlign.left,
            textAlignVertical: TextAlignVertical.center,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            onChanged: _onSearchChanged,
            style: _t(FFDesign.textBody, FontWeight.w600, height: 1.25),
            decoration: InputDecoration(
              hintText: 'Search gym or area',
              hintStyle: _t(
                FFDesign.textBody,
                FontWeight.w500,
                color: FFColors.placeholder,
                height: 1.25,
              ),
              filled: false,
              isCollapsed: true,
              constraints: const BoxConstraints(minHeight: 0),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
        if (_searching)
          const SizedBox(
            width: FFDesign.iconSm,
            height: FFDesign.iconSm,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: FFColors.accent,
            ),
          )
        else if (_search.text.isNotEmpty)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _search.clear();
              _results = const [];
              _notice = '';
            }),
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(LucideIcons.x, size: FFDesign.iconMd, color: FFColors.muted),
            ),
          ),
      ],
    ),
  );

  Widget _suggestions() => Container(
    constraints: const BoxConstraints(maxHeight: 240),
    decoration: BoxDecoration(
      color: FFColors.surface,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border),
    ),
    child: ListView.separated(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: _results.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final place = _results[i];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _pickPlace(place),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    LucideIcons.mapPin,
                    size: FFDesign.iconMd,
                    color: FFColors.accent,
                  ),
                ),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        place.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(FFDesign.textBody, FontWeight.w800, height: 1.3),
                      ),
                      if (place.address.isNotEmpty)
                        Text(
                          place.address,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _t(
                            FFDesign.textBody,
                            FontWeight.w400,
                            color: FFColors.muted,
                            height: 1.4,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _mapView() => Container(
    decoration: BoxDecoration(
      color: FFColors.surface2,
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
    ),
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(FFDesign.cardRadius),
      border: Border.all(color: FFColors.border, width: 1.5),
    ),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: _pin,
            initialZoom: _pinSet ? 16 : 12,
            minZoom: 4,
            maxZoom: 19,
            backgroundColor: FFColors.surface2,
            interactionOptions: const InteractionOptions(
              flags:
                  InteractiveFlag.drag |
                  InteractiveFlag.pinchZoom |
                  InteractiveFlag.doubleTapZoom |
                  InteractiveFlag.flingAnimation,
            ),
            onTap: (_, point) {
              _placeId = '';
              _setPin(point, 'map');
              _reverseGeocode(point);
            },
            onPositionChanged: (camera, hasGesture) {
              if (!hasGesture) return;
              // Centre pin: dragging the map moves the pin.
              setState(() {
                _pin = camera.center;
                _pinSet = true;
                _source = 'map';
                _placeId = '';
              });
            },
            onMapEvent: (event) {
              if (event is MapEventMoveEnd &&
                  event.source != MapEventSource.mapController) {
                _reverseGeocode(_pin);
              }
            },
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.welness',
              maxNativeZoom: 19,
            ),
          ],
        ),
        // Fixed centre pin (tip on the exact centre point).
        const IgnorePointer(
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 36),
              child: Icon(LucideIcons.mapPin, size: 40, color: FFColors.accent),
            ),
          ),
        ),
        const IgnorePointer(
          child: Center(
            child: SizedBox(
              width: FFDesign.spaceSm,
              height: FFDesign.spaceSm,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: FFColors.onAccent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _useCurrentLocation,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Text(
                    _locating ? 'Finding…' : 'Current location',
                    maxLines: 1,
                    softWrap: false,
                    style: _t(FFDesign.textBody, FontWeight.w800),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: FFColors.border),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: _locating
                      ? const Padding(
                          padding: EdgeInsets.all(FFDesign.cardPadding),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: FFColors.accent,
                          ),
                        )
                      : const Icon(
                          LucideIcons.target,
                          size: FFDesign.iconLg,
                          color: FFColors.accent,
                        ),
                ),
              ],
            ),
          ),
        ),
        const Positioned(
          left: 10,
          bottom: 8,
          child: IgnorePointer(
            child: Text(
              '© OpenStreetMap contributors',
              style: TextStyle(
                fontSize: FFDesign.textCaption,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FFColors.bg,
      resizeToAvoidBottomInset: true,
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _backHeader(
                  title: 'My gym',
                  subtitle: 'Offline trainers visit this gym',
                  subtitleColor: FFColors.muted,
                  titleSize: 20,
                  onBack: () => Navigator.pop(context),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _searchField(),
                const SizedBox(height: FFDesign.spaceMd),
                Expanded(
                  flex: 2,
                  child: Stack(
                    children: [
                      Positioned.fill(child: _mapView()),
                      if (_results.isNotEmpty)
                        Positioned(
                          top: 8,
                          left: 8,
                          right: 8,
                          child: _suggestions(),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Flexible(
                  flex: 3,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              LucideIcons.mapPin,
                              size: FFDesign.iconSm,
                              color: FFColors.accent,
                            ),
                            const SizedBox(width: FFDesign.spaceSm),
                            Expanded(
                              child: Text(
                                _reversing
                                    ? 'Reading address for this pin…'
                                    : _pinSet
                                    ? 'Pin: ${_pin.latitude.toStringAsFixed(5)}, ${_pin.longitude.toStringAsFixed(5)} · drag or tap to adjust'
                                    : 'Search, tap the map, drag the pin, or use current location',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w700,
                                  color: FFColors.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_notice.isNotEmpty) ...[
                          const SizedBox(height: FFDesign.spaceSm),
                          Text(
                            _notice,
                            style: _t(
                              FFDesign.textBody,
                              FontWeight.w600,
                              color: FFColors.muted,
                              height: 1.4,
                            ),
                          ),
                        ],
                        if (_error.isNotEmpty) ...[
                          const SizedBox(height: FFDesign.spaceMd),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: FFColors.dangerBg,
                              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                              border: Border.all(
                                color: FFColors.dangerBorder,
                              ),
                            ),
                            child: Text(
                              _error,
                              style: _t(
                                FFDesign.textBody,
                                FontWeight.w600,
                                color: FFColors.danger,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: FFDesign.spaceMd),
                        FFField(
                          controller: _name,
                          label: 'Gym name',
                          hint: 'e.g. FitFreaker Gym',
                          onChanged: (_) => _nameAuto = false,
                        ),
                        const SizedBox(height: FFDesign.spaceMd),
                        FFField(
                          controller: _address,
                          label: 'Gym address',
                          hint: 'Area, city — where your trainer should come',
                          maxLines: 2,
                        ),
                        if (store.dummyGyms.isNotEmpty) ...[
                          const SizedBox(height: FFDesign.spaceMd),
                          Wrap(
                            spacing: FFDesign.spaceSm,
                            runSpacing: FFDesign.spaceSm,
                            children: [
                              for (final g in store.dummyGyms)
                                GestureDetector(
                                  onTap: () => setState(() {
                                    _name.text = '${g['name']}';
                                    _address.text = '${g['address']}';
                                    _nameAuto = false;
                                    _error = '';
                                    _notice = 'TEST gym filled. Drop the pin on the map, then save.';
                                  }),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: FFColors.surface,
                                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                      border: Border.all(
                                        color: FFColors.border,
                                      ),
                                    ),
                                    child: Text(
                                      'TEST · ${g['area'] ?? g['name']}',
                                      style: _t(
                                        FFDesign.textCaption,
                                        FontWeight.w800,
                                        color: FFColors.muted,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: FFDesign.spaceMd),
                        SizedBox(
                          width: double.infinity,
                          child: _lime(
                            _hasGym ? 'Save gym location' : 'Save gym',
                            _save,
                            icon: LucideIcons.check,
                            fontSize: FFDesign.buttonFontSize,
                          ),
                        ),
                        if (_hasGym) ...[
                          const SizedBox(height: FFDesign.spaceMd),
                          SizedBox(
                            width: double.infinity,
                            child: _ghost(
                              'Remove gym',
                              _remove,
                              icon: LucideIcons.trash,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(height: MediaQuery.paddingOf(context).bottom),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Short category names exactly as shown on Get a Coach (prototype
/// order: Fitness & Nutrition, Personal Training, Weight/Fat Loss,
/// Muscle & Strength, Hybrid Athlete, Nutrition Coaching, Mindset,
/// General Wellbeing, Women's Health, Diabetes).
String _shortTitle(_Plan plan) => switch (plan.key) {
  'weight-loss' => 'Weight/Fat Loss',
  'hybrid' => 'Hybrid Athlete',
  'mindset' => 'Mindset',
  'womens-health' => "Women's Health",
  'metabolic' => 'Diabetes',
  _ => plan.title,
};

/// One-line check point used inside the fixed-height creative cards,
/// so every category / mode card aligns identically.
Widget _compactCheck(String text) => SizedBox(
  height: FFDesign.spaceXl,
  child: Row(
    children: [
      const Icon(LucideIcons.check, size: FFDesign.iconSm, color: FFColors.accent),
      const SizedBox(width: FFDesign.spaceSm),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _t(FFDesign.textBody, FontWeight.w600, height: 1.25),
        ),
      ),
    ],
  ),
);

/// Tinted creative banner: professional icon in a lime tile, title and
/// one-line tagline. No photo, no floating chips, no emojis.
/// Prototype category/mode card: banner h-132 (category) / h-108
/// (mode), p-4, decorative rings right, 64px icon tile radius20
/// accent/15 border accent/30 icon30 accent2, eyebrow row h-6
/// (badge pill h-6 px-2.5 11/800 + count 11/800 white/60 uppercase),
/// title mt-1.5 20/800 lh24, price mt-1 13/700 accent2 lh18;
/// body p-4, bullets space-y-1.5 CheckCircle2 17 + 14/500 lh20,
/// actions mt-3.5 h-11 radius14 14/800. Radius20, popular border
/// accent/60.
Widget _creativeCard({
  required IconData icon,
  required String title,
  required String tagline,
  required List<Color> banner,
  required String countLabel,
  required String priceLabel,
  required List<String> bullets,
  required Widget actions,
  String? badge,
  IconData badgeIcon = LucideIcons.crown,
  double bannerHeight = 132,
  bool featured = false,
  Widget? footer,
}) => Container(
  decoration: BoxDecoration(
    color: FFColors.surface,
    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
    border: Border.all(
      color: featured
          ? FFColors.accent.withValues(alpha: 0.6)
          : FFColors.border,
    ),
  ),
  clipBehavior: Clip.antiAlias,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        height: bannerHeight,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: banner,
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: -40,
              top: -56,
              child: Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: FFColors.accent.withValues(alpha: 0.15),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -16,
              top: -32,
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: FFColors.accent.withValues(alpha: 0.2),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: FFColors.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    border: Border.all(
                      color: FFColors.accent.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Icon(icon, size: 30, color: FFColors.accent2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 76),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: FFDesign.spaceXxl,
                    child: Row(
                      children: [
                        if (badge != null) ...[
                          Container(
                            height: 24,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: FFColors.accent,
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  badgeIcon,
                                  size: FFDesign.iconSm,
                                  color: FFColors.onAccent,
                                ),
                                const SizedBox(width: FFDesign.spaceXs),
                                Text(
                                  badge.toUpperCase(),
                                  style: _t(
                                    FFDesign.textCaption,
                                    FontWeight.w800,
                                    color: FFColors.onAccent,
                                    ls: 0.88,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                        ],
                        Flexible(
                          child: Text(
                            countLabel.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w800,
                              color: FFColors.text.withValues(alpha: 0.6),
                              ls: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    title,
                    maxLines: bannerHeight > 120 ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(FFDesign.textSection, FontWeight.w800, height: 1.2, ls: -0.3),
                  ),
                  const SizedBox(height: FFDesign.spaceXs),
                  Text(
                    priceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w700,
                      color: FFColors.accent2,
                      height: 18 / 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(FFDesign.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final b in bullets.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        LucideIcons.circleCheck,
                        size: FFDesign.iconMd,
                        color: FFColors.accent,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Text(
                        b,
                        style: _t(
                          FFDesign.textBody,
                          FontWeight.w500,
                          color: FFColors.text.withValues(alpha: 0.9),
                          height: 20 / 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (footer != null) ...[const SizedBox(height: FFDesign.spaceSm), footer],
            const SizedBox(height: FFDesign.spaceMd),
            actions,
          ],
        ),
      ),
    ],
  ),
);

/// h-11 radius-14 card action (prototype category/mode buttons).
Widget _cardBtn(
  String label,
  VoidCallback onTap, {
  bool primary = false,
  IconData? icon,
}) => SizedBox(
  height: 44,
  child: primary
      ? FilledButton.icon(
          onPressed: onTap,
          icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: FFDesign.iconSm),
          label: Text(label, maxLines: 1, softWrap: false),
          style: FilledButton.styleFrom(
            backgroundColor: FFColors.accent,
            foregroundColor: FFColors.onAccent,
            textStyle: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w800,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
          ),
        )
      : OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            backgroundColor: FFColors.well,
            foregroundColor: FFColors.text,
            side: const BorderSide(color: FFColors.border),
            textStyle: const TextStyle(
              fontSize: FFDesign.textBody,
              fontWeight: FontWeight.w800,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            ),
          ),
          child: Text(label, maxLines: 1, softWrap: false),
        ),
);

/// Compact coach identity for the list and Quick View: avatar, name,
/// Trained X people, rating star pill. Tier is rendered top-right by
/// the caller, exactly like the approved reference.
Widget _compactCoachMeta(FFStore store, _Coach coach) {
  final reviews = _reviewsFor(store, coach);
  final rating = _ratingAvg(store, coach);
  return Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Avatar(coach.name, size: 52),
      const SizedBox(width: FFDesign.spaceMd),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    coach.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(FFDesign.textBody, FontWeight.w800, height: 1.2),
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                if (coach.isTest)
                  _testBadge()
                else
                  const Icon(
                    LucideIcons.shieldCheck,
                    size: FFDesign.iconSm,
                    color: FFColors.accent,
                  ),
              ],
            ),
            const SizedBox(height: FFDesign.spaceXs),
            Text(
              coach.transformations > 0
                  ? 'Trained ${coach.transformations} people'
                  : coach.specialty.isNotEmpty
                  ? coach.specialty
                  : 'Trainer · workout + nutrition',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(FFDesign.textBody, FontWeight.w600, color: FFColors.muted),
            ),
          ],
        ),
      ),
      const SizedBox(width: FFDesign.spaceSm),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: FFColors.accent,
          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.star, size: FFDesign.iconSm, color: FFColors.onAccent),
            const SizedBox(width: FFDesign.spaceXs),
            Text(
              reviews.isEmpty ? '—' : rating.toStringAsFixed(1),
              style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.onAccent),
            ),
          ],
        ),
      ),
    ],
  );
}

void _showKnowMore(
  BuildContext context, {
  required FFStore store,
  required _Plan plan,
  required VoidCallback onSeeCoaches,
}) {
  final inCategory = _allCoaches(store)
      .where((c) => c.categoryKeys.contains(plan.key))
      .toList();
  final approvedCount = inCategory.where((c) => !c.isTest).length;
  var cheapestMode = 'online';
  var cheapestIdx = 0;
  for (final m in const ['online', 'offline']) {
    for (var i = 0; i < Catalogue.durations.length; i++) {
      if (_price(m, i) < _price(cheapestMode, cheapestIdx)) {
        cheapestMode = m;
        cheapestIdx = i;
      }
    }
  }
  final testCount = inCategory.where((c) => c.isTest).length;
  showFFSheet(
    context,
    title: plan.title,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: plan.banner,
            ),
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: FFColors.accent,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                ),
                child: Icon(plan.icon, size: FFDesign.iconLg, color: FFColors.onAccent),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(plan.tagline, style: _t(FFDesign.textSection, FontWeight.w800)),
              const SizedBox(height: FFDesign.spaceSm),
              Wrap(
                spacing: FFDesign.spaceSm,
                runSpacing: FFDesign.spaceSm,
                children: [
                  for (final pill in plan.pills)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.text.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(pill, style: _t(FFDesign.textCaption, FontWeight.w800)),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text("What's included", style: _t(FFDesign.textBody, FontWeight.w800)),
        const SizedBox(height: FFDesign.spaceSm),
        ...plan.includes.map((b) => _checkRow(b, size: FFDesign.textBody)),
        const SizedBox(height: FFDesign.spaceMd),
        Text("Who it's for", style: _t(FFDesign.textBody, FontWeight.w800)),
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          plan.who,
          style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.5),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text('How it works', style: _t(FFDesign.textBody, FontWeight.w800)),
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          '1. Tap See Coaches and select Online Training or Offline Training.\n'
          '2. Online: browse online trainers, check reviews and transformations, '
          'chat and ask doubts, then enroll in a package — no slot booking needed. '
          'Offline: nearby trainers for your gym\'s location; your trainer '
          'visits your gym at your chosen slot — for 1 Session you pick the '
          'date and an available slot.\n'
          '3. Pick a package (1 Session, 1 Month, 3 Months, 6 Months or 1 Year) '
          'and pay to enroll — call and video call unlock, and your trainer '
          'assigns workout + diet.',
          style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.55),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        FFCard(
          padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  approvedCount > 0
                      ? '$approvedCount approved coach${approvedCount > 1 ? 'es' : ''} available'
                            '${testCount > 0 ? ' · $testCount TEST coach${testCount > 1 ? 'es' : ''} (testing only)' : ''}'
                      : testCount > 0
                      ? '$testCount TEST coach${testCount > 1 ? 'es' : ''} available (testing only)'
                      : 'Coaches joining soon',
                  style: _t(FFDesign.textBody, FontWeight.w700, height: 1.4),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  RichText(
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: 'Packages from ',
                          style: _t(FFDesign.textBody, FontWeight.w400),
                        ),
                        TextSpan(
                          text: inr(_price(cheapestMode, cheapestIdx)),
                          style: _t(
                            FFDesign.textSection,
                            FontWeight.w800,
                            color: FFColors.accent2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${_durationLabel(cheapestIdx)} · ${cheapestMode == 'online' ? 'Online' : 'Offline'} Training · up to 1 Year',
                    style: _t(FFDesign.textCaption, FontWeight.w700, color: FFColors.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        SizedBox(
          width: double.infinity,
          child: _lime('See Coaches', () => _closeThen(context, onSeeCoaches)),
        ),
      ],
    ),
  );
}

/// Trainer Quick View (prototype CoachQuickView): real available
/// slots left, real About (bio, prototype fallback only when no
/// bio), up to two reviews, rate/review when eligible, and the
/// mode-correct enroll CTA (offline See Slots, online See Packages).
void _showQuickView(
  BuildContext context, {
  required FFStore store,
  required String mode,
  required VoidCallback onProfile,
  required VoidCallback onEnroll,
  _Coach coach = _realCoach,
}) {
  final enrolled = _isEnrolled(store, coach);
  final reviews = _reviewsFor(store, coach);
  final slotsLeft = _availableSlots(store, coach).length;
  final about = coach.bio.isNotEmpty
      ? coach.bio
      : '${coach.firstName} coaches ${coach.specialty.isNotEmpty ? coach.specialty : 'personalised workout and nutrition'} '
            'with ${coach.experience} years of experience and '
            '${coach.transformations} client transformations.'
            '${coach.tags.isEmpty ? '' : ' Known for ${coach.tags.join(', ')}.'}';
  var aboutExpanded = false;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: FFColors.sheet,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
    ),
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setLocal) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.92,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 6,
                    decoration: BoxDecoration(
                      color: FFColors.border,
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    ),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.pop(sheetContext),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: FFColors.surface2,
                          shape: BoxShape.circle,
                          border: Border.all(color: FFColors.border),
                        ),
                        child: const Icon(
                          LucideIcons.x,
                          size: FFDesign.iconMd,
                          color: FFColors.text,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'Quick View',
                        textAlign: TextAlign.center,
                        style: _t(FFDesign.textSection, FontWeight.w800, ls: -0.3),
                      ),
                    ),
                    const SizedBox(width: 40),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Container(
                  padding: const EdgeInsets.all(FFDesign.cardPadding),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            slotsLeft > 0
                                ? '$slotsLeft SLOTS LEFT'
                                : 'SLOTS FULL',
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w800,
                              color: FFColors.accent2,
                              ls: 0.8,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            coach.tier.toUpperCase(),
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w800,
                              color: FFColors.accent,
                              ls: 1.2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                      _compactCoachMeta(store, coach),
                      const SizedBox(height: FFDesign.spaceMd),
                      Row(
                        children: [
                          Expanded(
                            child: _ghost(
                              'Chat',
                              () => _closeThen(
                                sheetContext,
                                () => _openChat(
                                  context,
                                  store,
                                  enrolled ? 'enrolled' : 'enquiry',
                                  coach,
                                ),
                              ),
                              icon: LucideIcons.messageCircle,
                            ),
                          ),
                          const SizedBox(width: FFDesign.spaceMd),
                          Expanded(
                            child: _ghost(
                              'View Profile',
                              () => _closeThen(sheetContext, onProfile),
                              icon: LucideIcons.chevronRight,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    const Icon(
                      LucideIcons.messageCircle,
                      size: FFDesign.iconMd,
                      color: FFColors.accent,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Text('About ${coach.name}', style: _t(FFDesign.textBody, FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  about,
                  maxLines: aboutExpanded ? null : 4,
                  overflow: aboutExpanded
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: _t(
                    FFDesign.textBody,
                    FontWeight.w400,
                    color: FFColors.muted,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setLocal(() => aboutExpanded = !aboutExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      aboutExpanded ? 'Read less' : 'Read more',
                      style: _t(
                        FFDesign.textBody,
                        FontWeight.w800,
                        color: FFColors.accent,
                      ).copyWith(decoration: TextDecoration.underline),
                    ),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  'AI-generated summary based on coach expertise and reviews.',
                  style: _t(
                    FFDesign.textCaption,
                    FontWeight.w600,
                    color: FFColors.muted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (reviews.isEmpty)
                  Text(
                    'No reviews yet — verified clients review after a completed session or from a package.',
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w400,
                      color: FFColors.muted,
                      height: 1.45,
                    ),
                  )
                else
                  for (final review in reviews.take(2)) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(FFDesign.cardPadding),
                      decoration: BoxDecoration(
                        color: FFColors.surface,
                        borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                        border: Border.all(color: FFColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: const BoxDecoration(
                                  color: FFColors.accentSoft2,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  LucideIcons.user,
                                  size: FFDesign.iconMd,
                                  color: FFColors.accent,
                                ),
                              ),
                              const SizedBox(width: FFDesign.spaceMd),
                              Expanded(
                                child: Text(
                                  '${review['by'] ?? review['clientName'] ?? 'Client'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _t(FFDesign.textBody, FontWeight.w800),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: FFColors.accent,
                                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${review['overall'] ?? ''}',
                                      style: _t(
                                        FFDesign.textCaption,
                                        FontWeight.w800,
                                        color: FFColors.onAccent,
                                      ),
                                    ),
                                    const SizedBox(width: FFDesign.spaceXs),
                                    const Icon(
                                      LucideIcons.star,
                                      size: FFDesign.iconSm,
                                      color: FFColors.onAccent,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if ('${review['text'] ?? ''}'.isNotEmpty) ...[
                            const SizedBox(height: FFDesign.spaceMd),
                            Text(
                              '${review['text']}',
                              style: _t(
                                FFDesign.textBody,
                                FontWeight.w400,
                                color: FFColors.muted,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                  ],
                if (_rateReviewButton(
                      context,
                      store,
                      coach,
                      before: () => Navigator.pop(sheetContext),
                    )
                    case final rateBtn?) ...[
                  const SizedBox(height: FFDesign.spaceSm),
                  rateBtn,
                ],
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Plans starting from',
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w700,
                              color: FFColors.muted,
                            ),
                          ),
                          const SizedBox(height: FFDesign.spaceXs),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${inr(Catalogue.monthlyBase(mode))} for 1 Month Package',
                              maxLines: 1,
                              softWrap: false,
                              style: _t(
                                FFDesign.textSection,
                                FontWeight.w800,
                                color: FFColors.accent2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    SizedBox(
                      width: 148,
                      child: _lime(
                        mode == 'offline' ? 'See Slots' : 'See Packages',
                        () => _closeThen(sheetContext, onEnroll),
                        icon: LucideIcons.chevronRight,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void _showFilterSheet(
  BuildContext context, {
  required String kind,
  required _Filters filters,
  required VoidCallback onChanged,
  List<String> languages = const [],
  List<String> tiers = const [_coachTier],
  List<String> tags = _coachTags,
}) {
  final options =
      <
        String,
        ({
          String title,
          List<(String, String)> items,
          String Function() get,
          void Function(String) set,
        })
      >{
        'budget': (
          title: 'Budget (per month)',
          items: const [
            ('', 'Any budget'),
            ('2000', 'Under ₹2,000/mo'),
            ('5000', 'Under ₹5,000/mo'),
            ('10000', 'Under ₹10,000/mo'),
            ('above', 'Above ₹10,000/mo'),
          ],
          get: () => filters.budget,
          set: (v) => filters.budget = v,
        ),
        'gender': (
          title: 'Gender',
          items: const [
            ('', 'Any gender'),
            ('Male', 'Male'),
            ('Female', 'Female'),
            ('Other', 'Other'),
          ],
          get: () => filters.gender,
          set: (v) => filters.gender = v,
        ),
        'language': (
          title: 'Language',
          items: [('', 'Any language'), ...languages.map((l) => (l, l))],
          get: () => filters.language,
          set: (v) => filters.language = v,
        ),
        'period': (
          title: 'Available slots',
          items: const [
            ('', 'Any time'),
            ('Morning', 'Morning slots'),
            ('Afternoon', 'Afternoon slots'),
            ('Evening', 'Evening slots'),
          ],
          get: () => filters.period,
          set: (v) => filters.period = v,
        ),
        'tier': (
          title: 'Coach tier',
          items: [('', 'Any tier'), ...tiers.map((t) => (t, t))],
          get: () => filters.tier,
          set: (v) => filters.tier = v,
        ),
        'sort': (
          title: 'Sort coaches',
          items: const [
            ('recommended', 'Recommended'),
            ('price', 'Price: low to high'),
            ('rating', 'Rating: high to low'),
            ('experience', 'Experience: most first'),
          ],
          get: () => filters.sort,
          set: (v) => filters.sort = v,
        ),
      };

  if (kind != 'all') {
    final o = options[kind]!;
    showFFSheet(
      context,
      title: o.title,
      child: Column(
        children: [
          ...o.items.map((item) {
            final selected = o.get() == item.$1;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GestureDetector(
                onTap: () {
                  o.set(item.$1);
                  Navigator.pop(context);
                  onChanged();
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? FFColors.accentSoft : FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    border: Border.all(
                      color: selected ? FFColors.accent : FFColors.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(item.$2, style: _t(FFDesign.textBody, FontWeight.w700)),
                      ),
                      if (selected)
                        const Icon(
                          LucideIcons.check,
                          size: FFDesign.iconMd,
                          color: FFColors.accent,
                        ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (o.items.length <= 1)
            Text(
              'No options yet — coaches add these details to their profile.',
              style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
            ),
        ],
      ),
    );
    return;
  }

  showFFSheet(
    context,
    title: 'Filters',
    child: StatefulBuilder(
      builder: (sheetContext, setLocal) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'MINIMUM RATING',
            style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.muted),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceSm,
            children: [
              for (final (value, label) in const [
                (0.0, 'Any'),
                (4.0, '4.0 & above'),
                (4.5, '4.5 & above'),
              ])
                GestureDetector(
                  onTap: () => setLocal(() => filters.minRating = value),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: filters.minRating == value
                          ? FFColors.accent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      border: filters.minRating == value
                          ? null
                          : Border.all(color: FFColors.border),
                    ),
                    child: Text(
                      label,
                      style: _t(
                        FFDesign.textBody,
                        FontWeight.w800,
                        color: filters.minRating == value
                            ? FFColors.onAccent
                            : FFColors.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            'SPECIALISATION',
            style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.muted),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Wrap(
            spacing: FFDesign.spaceSm,
            runSpacing: FFDesign.spaceSm,
            children: [
              for (final tag in tags)
                GestureDetector(
                  onTap: () => setLocal(
                    () => filters.tag = filters.tag == tag ? '' : tag,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: filters.tag == tag
                          ? FFColors.accent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      border: filters.tag == tag
                          ? null
                          : Border.all(color: FFColors.border),
                    ),
                    child: Text(
                      tag,
                      style: _t(
                        FFDesign.textBody,
                        FontWeight.w800,
                        color: filters.tag == tag
                            ? FFColors.onAccent
                            : FFColors.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            'Budget, gender, language and tier have their own filter buttons on the coach list.',
            style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.5),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Row(
            children: [
              Expanded(
                child: _ghost('Clear all', () => setLocal(filters.clear)),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              Expanded(
                child: _lime('Show coaches', () {
                  Navigator.pop(sheetContext);
                  onChanged();
                }),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Rate a completed booking (prototype ReviewSheet): five dimensions
/// + written review; one review per booking.
/// Own review of this coach, if any (matched by phone, never name).
Map<String, dynamic>? _ownReview(FFStore store, _Coach coach) {
  for (final r in _reviewsFor(store, coach)) {
    if ('${r['clientPhone'] ?? r['ownerKey'] ?? ''}' == store.phone) {
      return r;
    }
  }
  return null;
}

/// Prototype RateReviewButton: unreviewed completed booking first,
/// else unreviewed package (only when no own review yet), else edit
/// own review. Null when not eligible.
Widget? _rateReviewButton(
  BuildContext context,
  FFStore store,
  _Coach coach, {
  VoidCallback? before,
  VoidCallback? onChanged,
}) {
  final own = _ownReview(store, coach);
  Map<String, dynamic>? booking;
  for (final b in store.list('bookings')) {
    if (b['clientPhone'] != store.phone) continue;
    if (!_recordIsCoach(b, coach)) continue;
    if ('${b['status'] ?? ''}' != 'completed') continue;
    final id = '${b['id'] ?? b['ref'] ?? ''}';
    final reviewed = store
        .list('reviews')
        .any((r) => '${r['bookingId'] ?? ''}' == id);
    if (!reviewed) {
      booking = b;
      break;
    }
  }
  Map<String, dynamic>? enrollment;
  if (booking == null && own == null) {
    for (final e in store.enrollmentsForClient(store.phone ?? '')) {
      if (!_recordIsCoach(e, coach)) continue;
      final id = '${e['id'] ?? e['ref'] ?? ''}';
      final reviewed = store
          .list('reviews')
          .any((r) => '${r['subscriptionId'] ?? ''}' == id);
      if (!reviewed) {
        enrollment = e;
        break;
      }
    }
  }
  if (booking == null && enrollment == null && own == null) return null;
  final label = own != null && booking == null
      ? 'Your rating ${own['overall'] ?? ''} · Edit review'
      : 'Rate & review';
  return SizedBox(
    width: double.infinity,
    child: _ghost(label, () {
      before?.call();
      _showReviewSheet(
        context,
        store,
        coach,
        booking: booking,
        enrollment: enrollment,
        existing: booking == null ? own : null,
        onChanged: onChanged,
      );
    }, icon: LucideIcons.star),
  );
}

void _showReviewSheet(
  BuildContext context,
  FFStore store,
  _Coach coach, {
  Map<String, dynamic>? booking,
  Map<String, dynamic>? enrollment,
  Map<String, dynamic>? existing,
  VoidCallback? onChanged,
}) {
  int scoreOf(String key) =>
      existing?[key] is num ? (existing![key] as num).toInt() : 5;
  final scores = <String, int>{
    'professionalism': scoreOf('professionalism'),
    'punctuality': scoreOf('punctuality'),
    'communication': scoreOf('communication'),
    'quality': scoreOf('quality'),
    'overall': scoreOf('overall'),
  };
  final text = TextEditingController(text: '${existing?['text'] ?? ''}');
  const overallWords = ['Poor', 'Fair', 'Good', 'Very good', 'Excellent'];
  Widget stars(String key, double size, StateSetter setLocal) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 1; i <= 5; i++)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setLocal(() => scores[key] = i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Icon(
              LucideIcons.star,
              size: size,
              color: i <= scores[key]! ? FFColors.accent : FFColors.muted,
            ),
          ),
        ),
    ],
  );
  showFFSheet(
    context,
    title: existing != null
        ? 'Your review of ${coach.name}'
        : 'Rate ${coach.name}',
    child: StatefulBuilder(
      builder: (sheetContext, setLocal) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: Column(
              children: [
                Text(
                  'OVERALL EXPERIENCE',
                  style: _t(
                    FFDesign.textCaption,
                    FontWeight.w800,
                    color: FFColors.muted,
                    ls: 0.88,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceSm),
                stars('overall', 30, setLocal),
                const SizedBox(height: FFDesign.spaceSm),
                Text(
                  '${scores['overall']}/5 · ${overallWords[scores['overall']! - 1]}',
                  style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent2),
                ),
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          for (final (key, label) in const [
            ('professionalism', 'Professionalism'),
            ('punctuality', 'Punctuality'),
            ('communication', 'Communication'),
            ('quality', 'Quality'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: _t(FFDesign.textBody, FontWeight.w700))),
                  stars(key, 22, setLocal),
                ],
              ),
            ),
          FFField(
            controller: text,
            label: 'Written review (optional)',
            hint: 'How was the coaching? What improved?',
            maxLines: 3,
            onChanged: (_) => setLocal(() {}),
          ),
          const SizedBox(height: FFDesign.spaceSm),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${text.text.length}/600',
              style: _t(FFDesign.textCaption, FontWeight.w600, color: FFColors.muted),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
          SizedBox(
            width: double.infinity,
            child: _lime(
              existing != null ? 'Save review' : 'Publish review',
              () {
                final body = text.text.trim();
                final capped = body.length > 600
                    ? body.substring(0, 600)
                    : body;
                if (existing != null) {
                  existing.addAll(scores);
                  existing['text'] = capped;
                } else {
                  store.addTo('reviews', <String, dynamic>{
                    ...scores,
                    'trainerId': coach.id,
                    'proId': coach.id,
                    'trainerName': coach.name,
                    'proName': coach.name,
                    'bookingId': booking == null
                        ? null
                        : '${booking['id'] ?? booking['ref'] ?? ''}',
                    'subscriptionId': enrollment == null
                        ? null
                        : '${enrollment['id'] ?? enrollment['ref'] ?? ''}',
                    'clientPhone': store.phone ?? '',
                    'ownerKey': store.phone ?? '',
                    'verified': true,
                    'by': store.myName,
                    'clientName': store.myName,
                    'text': capped,
                    'at': todayKey(),
                    'date': todayKey(),
                    'reported': false,
                    'hidden': false,
                    if (coach.isTest) 'isTestDummy': true,
                  });
                }
                store.save();
                Navigator.pop(sheetContext);
                onChanged?.call();
                toast(
                  context,
                  existing != null
                      ? 'Your review is updated.'
                      : 'Thanks — your review is published.',
                );
              },
            ),
          ),
          if (existing != null) ...[
            const SizedBox(height: FFDesign.spaceMd),
            SizedBox(
              width: double.infinity,
              child: _ghost('Delete my review', () async {
                final ok = await showDialog<bool>(
                  context: sheetContext,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Delete your review?'),
                    content: Text(
                      'Your ${existing['overall'] ?? ''}-star review of ${coach.name} will be removed from their profile and rating. This cannot be undone.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Keep review'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Delete review'),
                      ),
                    ],
                  ),
                );
                if (ok != true) return;
                final reviews = store.db['reviews'];
                if (reviews is List) reviews.remove(existing);
                store.save();
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                onChanged?.call();
                toast(context, 'Your review is deleted.');
              }, icon: LucideIcons.trash2),
            ),
          ],
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            'Only verified clients can review — after a completed session or from a package. ${coach.name} can reply, but cannot edit your rating.',
            style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted, height: 1.5),
          ),
        ],
      ),
    ),
  );
}
// --------------------------------------------------------------- CoachTab

/// Signature kept compatible with user_app.dart:
/// CoachTab(store: ..., onChat: ...). Internal screens mirror the
/// prototype FindTab state machine (coach/mode/list/profile/slots/plans),
/// so detail screens carry their own back + title row and the top
/// actions only show on the Get a Coach landing.
class CoachTab extends StatefulWidget {
  const CoachTab({
    super.key,
    required this.store,
    required this.onChat,
    this.initialCoachId,
    this.initialMode,
    this.initialProfileTab,
    this.initialScreen,
  });
  final FFStore store;
  final VoidCallback onChat;

  /// Deep link from chat (Reviews & transformations / Enroll now):
  /// open straight on this coach's profile.
  final String? initialCoachId;
  final String? initialMode;
  final String? initialProfileTab;
  final String? initialScreen; // profile | slots | plans (deep link/harness)

  @override
  State<CoachTab> createState() => _CoachTabState();
}

class _CoachTabState extends State<CoachTab> {
  String _screen = 'coach';
  int _planIdx = 0;
  String _mode = 'online';
  String? _slotDate;
  String? _slot;

  /// Package chosen on Select Package (6 Months pre-selected).
  int _durationIdx = 3;

  /// Slot chip tapped on the list/profile; pre-selected on the
  /// offline slot step (slot first, then package).
  String? _presetSlot;
  int _plansNonce = 0;
  String _coachId = _realCoach.id;
  bool _showAllOffline = false;
  final Set<String> _historyOpen = {};
  // Read More state survives builder disposal of off-screen cards.
  final Set<String> _expandedCoachIds = {};
  final _query = TextEditingController();
  final _filters = _Filters();

  FFStore get store => widget.store;
  _Plan get _plan => _plans[_planIdx];
  _Coach get _coach => _coachById(store, _coachId);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialCoachId;
    if (initial != null) {
      _coachId = initial;
      final coach = _coachById(store, initial);
      _mode =
          widget.initialMode ??
          (coach.modes.contains('online') ? 'online' : 'offline');
      final idx = _plans.indexWhere(
        (pl) => coach.categoryKeys.contains(pl.key),
      );
      if (idx >= 0) _planIdx = idx;
      _screen = widget.initialScreen ?? 'profile';
      if (_screen == 'slots') {
        // Deep link: the offline daily-slot step (no date). Continue
        // goes to Choose Package.
        _mode = 'offline';
        _slotDate = _firstSessionDate(coach);
      }
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _remember([_Coach? coach]) {
    final me = store.me;
    if (me == null) return;
    final id = (coach ?? _coach).id;
    final ids = [
      id,
      ..._strList(me['recentCoachIds']).where((x) => x != id),
    ].take(6).toList();
    me['recentCoachIds'] = ids;
    me['recentCoachViewed'] = true;
    store.save();
  }

  void _openList(int idx) => setState(() {
    _planIdx = idx;
    _screen = 'mode';
  });

  void _chooseMode(String mode) => setState(() {
    _mode = mode;
    _slot = null;
    _slotDate = null;
    _presetSlot = null;
    _durationIdx = 3;
    _showAllOffline = false;
    if (mode == 'online') _filters.period = '';
    _screen = 'list';
  });

  void _select(_Coach coach) => _coachId = coach.id;

  void _openQuick([_Coach? coach]) {
    if (coach != null) _select(coach);
    _remember();
    _showQuickView(
      context,
      store: store,
      mode: _mode,
      coach: _coach,
      onProfile: _openProfile,
      onEnroll: _openPlans,
    );
  }

  void _openProfile([_Coach? coach]) {
    if (coach != null) _select(coach);
    _remember();
    setState(() => _screen = 'profile');
  }

  /// Offline slot step first: pick the daily gym-visit slot (no
  /// date), then Choose Package. The 1 Session date+slot exception
  /// lives inside Choose Package.
  void _openSlots([_Coach? coach, String? presetSlot]) {
    if (coach != null) _select(coach);
    _remember();
    setState(() {
      _presetSlot = presetSlot;
      _slot = presetSlot;
      _slotDate = _firstSessionDate(_coach);
      _screen = 'slots';
    });
  }

  /// Enroll entry: online goes straight to Choose Package (no slot
  /// booking); offline goes to the slot step first, unless a slot is
  /// already chosen (renewal same slot / back from plans).
  void _openPlans([
    _Coach? coach,
    String? presetSlot,
    int? durationIdx,
    bool slotChosen = false,
  ]) {
    if (coach != null) _select(coach);
    _remember();
    if (!slotChosen && presetSlot == null) _slot = null;
    if (_mode == 'offline' && !slotChosen && _slot == null) {
      _openSlots(null, presetSlot);
      return;
    }
    setState(() {
      _durationIdx = durationIdx ?? 3; // 6 Months RECOMMENDED
      _presetSlot = _mode == 'offline' ? presetSlot : null;
      if (_mode == 'online') {
        _slot = null;
        _slotDate = null;
      }
      _plansNonce++;
      _screen = 'plans';
    });
  }

  /// Choose Package enroll: slot/date already validated on the plans
  /// page, so both modes go straight to payment.
  void _choosePackage(int durationIdx, {String? slotDate, String? slot}) {
    setState(() {
      _durationIdx = durationIdx;
      if (slot != null) _slot = slot;
      if (slotDate != null) _slotDate = slotDate;
    });
    _pay(durationIdx, slotDate, slot);
  }

  void _pay(int durationIdx, [String? slotDate, String? slot]) {
    _showPaymentSheet(
      context,
      store: store,
      plan: _plan,
      coach: _coach,
      mode: _mode,
      durationIdx: durationIdx,
      slotDate: _mode == 'offline' ? (slotDate ?? _slotDate) : null,
      slot: _mode == 'offline' ? (slot ?? _slot) : null,
      onDone: () => setState(() => _screen = 'coach'),
    );
  }

  void _back() {
    setState(() {
      _screen = switch (_screen) {
        'mode' => 'coach',
        'list' => 'mode',
        'profile' => 'list',
        'slots' => 'list',
        'plans' => (_mode == 'offline' && _slot != null) ? 'slots' : 'list',
        _ => 'coach',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget page = switch (_screen) {
      'mode' => _modeSelect(),
      'list' => _coachList(),
      'profile' => _coachProfile(),
      'slots' => _CoachSlotsPage(
        key: ValueKey('slots-$_coachId-$_durationIdx-$_slot'),
        store: store,
        plan: _plan,
        coach: _coach,
        durationIdx: _durationIdx,
        initialDate: _slotDate ?? _firstSessionDate(_coach),
        initialSlot: _slot,
        onBack: () => setState(() => _screen = 'list'),
        onContinue: (date, slot) {
          setState(() {
            _slotDate = date;
            _slot = slot;
            _presetSlot = slot;
            _plansNonce++;
            _screen = 'plans';
          });
        },
      ),
      'plans' => _coachPlans(),
      _ => _landing(),
    };
    return PopScope(
      canPop:
          _screen == 'coach' ||
          (widget.initialCoachId != null && _screen == 'profile'),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: page,
    );
  }

  // ---------------------------------------------------------- landing

  /// Get a Coach landing, exactly the approved prototype: title +
  /// Talk to expert pill, Health Plans For You, then the 10 category
  /// creative compact cards in order. No packages hero. Existing
  /// coaching (enrollments/bookings) stays below the categories so
  /// renew/cancel/contact logic is preserved.
  Widget _landing() {
    final enrollments = store.enrollmentsForClient(store.phone ?? '');
    final bookings = store
        .list('bookings')
        .where((b) => b['clientPhone'] == (store.phone ?? ''))
        .toList();
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 124),
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Get a Coach',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _t(FFDesign.textTitle, FontWeight.w800, height: 1.15, ls: -0.3),
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              GestureDetector(
                onTap: () => _showSupportSheet(context, store),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.headphones,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Text('Talk to expert', style: _t(FFDesign.textBody, FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          'Health Plans For You',
          style: _t(FFDesign.textSection, FontWeight.w800, height: 1.25, ls: -0.27),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        for (var i = 0; i < _plans.length; i++) ...[
          _categoryCard(i),
          if (i < _plans.length - 1) const SizedBox(height: FFDesign.spaceMd),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        Builder(
          builder: (context) {
            final coaches = _allCoaches(store);
            final transformed = coaches.fold<int>(
              0,
              (a, c) => a + c.transformations,
            );
            final reviews = coaches
                .expand((c) => _reviewsFor(store, c))
                .toList();
            final avg = reviews.isEmpty
                ? 0.0
                : reviews.fold<double>(
                        0,
                        (a, r) =>
                            a +
                            (r['overall'] is num
                                ? (r['overall'] as num).toDouble()
                                : 0),
                      ) /
                      reviews.length;
            return Row(
              children: [
                Expanded(child: _stat('Coaches', '${coaches.length}')),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(child: _stat('Transformed', '$transformed')),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: _stat(
                    'Rating',
                    reviews.isEmpty ? 'New' : avg.toStringAsFixed(1),
                    reviews.isEmpty
                        ? null
                        : '${reviews.length} review${reviews.length == 1 ? '' : 's'}',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: FFDesign.spaceMd),
        FFCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How it works', style: _t(FFDesign.textBody, FontWeight.w800)),
              const SizedBox(height: FFDesign.spaceMd),
              for (final (title, sub) in const [
                ('Pick goal', 'Choose the coaching plan for your goal.'),
                ('Chat', 'Ask the trainer your doubts before enrolling.'),
                (
                  'Online / Offline',
                  'Online anywhere, or offline at your gym at your slot.',
                ),
                ('Package', '1 Session to 1 Year — 6 Months recommended.'),
                ('Call · Video', 'Unlock after you enroll.'),
                ('Your plans', 'Workout + diet assigned and monitored daily.'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        LucideIcons.check,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: RichText(
                          text: TextSpan(
                            style: _t(
                              FFDesign.textBody,
                              FontWeight.w400,
                              color: FFColors.muted,
                              height: 1.4,
                            ),
                            children: [
                              TextSpan(
                                text: '$title — ',
                                style: _t(FFDesign.textBody, FontWeight.w800),
                              ),
                              TextSpan(text: sub),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        FFCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TRAINING AT A GYM?',
                style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.muted, ls: 0.88),
              ),
              const SizedBox(height: FFDesign.spaceSm),
              Text(
                _gymName(store).isNotEmpty
                    ? _gymName(store)
                    : 'No gym selected',
                style: _t(FFDesign.textBody, FontWeight.w800),
              ),
              Text(
                _gymName(store).isNotEmpty
                    ? _gymAddress(store)
                    : 'Offline trainers near you',
                style: _t(
                  FFDesign.textBody,
                  FontWeight.w400,
                  color: FFColors.muted,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              SizedBox(
                width: double.infinity,
                child: _ghost(
                  _gymName(store).isNotEmpty ? 'Change gym' : 'Select your gym',
                  () => _showGymSheet(context, store, () => setState(() {})),
                  icon: LucideIcons.mapPin,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        FFCard(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Need help choosing?', style: _t(FFDesign.textBody, FontWeight.w800)),
                    Text(
                      'Tell us your goal and we will point you to the right coach.',
                      style: _t(
                        FFDesign.textBody,
                        FontWeight.w400,
                        color: FFColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FFDesign.spaceMd),
              _ghost(
                'Talk to us',
                () => _showSupportSheet(context, store),
                icon: LucideIcons.headphones,
              ),
            ],
          ),
        ),
        if (enrollments.isNotEmpty || bookings.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Text('My coaching', style: _t(FFDesign.textSection, FontWeight.w800, ls: -0.3)),
          const SizedBox(height: FFDesign.spaceMd),
          for (final e in enrollments) ...[
            _enrollmentCard(e),
            const SizedBox(height: FFDesign.spaceMd),
          ],
          for (final b in bookings) ...[
            _bookingCard(b),
            const SizedBox(height: FFDesign.spaceMd),
          ],
        ],
      ],
    );
  }

  Widget _categoryCard(int i) {
    final plan = _plans[i];
    final count = _allCoaches(store)
        .where((c) => c.categoryKeys.contains(plan.key))
        .length;
    return _creativeCard(
      icon: plan.icon,
      title: plan.title,
      tagline: plan.tagline,
      banner: plan.banner,
      featured: i == 0,
      countLabel: count > 0
          ? '$count coach${count > 1 ? 'es' : ''}${i == 0 ? '' : ' available'}'
          : 'Coaches joining soon',
      priceLabel:
          'Packages from ${inr(Catalogue.monthlyBase('online'))} · 1 Month',
      bullets: plan.bullets,
      actions: Row(
        children: [
          Expanded(
            child: _cardBtn(
              'Know more',
              () => _showKnowMore(
                context,
                store: store,
                plan: plan,
                onSeeCoaches: () => _openList(i),
              ),
            ),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: _cardBtn(
              'See Coaches',
              () => _openList(i),
              primary: true,
              icon: LucideIcons.arrowRight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _enrollmentCard(Map<String, dynamic> e) {
    final coach = _allCoaches(store)
        .firstWhere((c) => _recordIsCoach(e, c), orElse: () => _realCoach);
    final status = '${e['status'] ?? 'active'}';
    final mode = '${e['mode'] ?? e['service'] ?? 'online'}';
    final start = '${e['start'] ?? e['date'] ?? todayKey()}';
    final expiry = '${e['expiry'] ?? _addDays(start, 30)}';
    final isActive = status == 'active' && expiry.compareTo(todayKey()) >= 0;
    final title =
        '${e['planTitle'] ?? '${mode == 'offline' ? 'Offline' : 'Online'} Training — ${e['package'] ?? ''}'}';
    return FFCard(
      padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '$title · ${coach.name}',
                            style: _t(FFDesign.textBody, FontWeight.w800, height: 1.35),
                          ),
                        ),
                        if (coach.isTest) ...[
                          const SizedBox(width: FFDesign.spaceSm),
                          _testBadge(),
                        ],
                      ],
                    ),
                    Text(
                      '${fmtDate(start)} → ${fmtDate(expiry)} · ${inr(asInt(e['price']))}'
                      '${e['ref'] != null ? ' · ref ${e['ref']}' : ''} · test gateway',
                      style: _t(
                        FFDesign.textCaption,
                        FontWeight.w400,
                        color: FFColors.muted,
                        height: 1.4,
                      ),
                    ),
                    Text(
                      mode == 'offline'
                          ? 'Offline Training at ${e['gymName'] ?? _gymName(store)}'
                                '${e['slotTime'] != null ? ' · slot ${e['slotTime']}' : ''}'
                                '${e['slotDate'] != null ? ' · first session ${fmtDate('${e['slotDate']}')}' : ''}'
                          : 'Online Training · ${e['durationLabel'] ?? e['package'] ?? ''} · no slot booking',
                      style: _t(
                        FFDesign.textCaption,
                        FontWeight.w700,
                        color: FFColors.accent2,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: FFDesign.spaceSm),
              StatusPill(status),
            ],
          ),
          if (isActive) ...[
            const SizedBox(height: FFDesign.spaceMd),
            _contactButtons(context, store, coach: coach),
          ],
          if (_rateReviewButton(
                context,
                store,
                coach,
                onChanged: () => setState(() {}),
              )
              case final rateBtn?) ...[
            const SizedBox(height: FFDesign.spaceMd),
            rateBtn,
          ],
          if (status == 'active') ...[
            const SizedBox(height: FFDesign.spaceMd),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: _ghost(
                    mode == 'offline' &&
                            '${e['durationLabel'] ?? e['package'] ?? ''}'
                                .contains('1 Session')
                        ? 'Renew 1 session'
                        : mode == 'offline'
                        ? 'Renew · same slot'
                        : 'Renew package',
                    () {
                      final idx = Catalogue.durations.indexWhere(
                        (d) =>
                            d['label'] == (e['durationLabel'] ?? e['package']),
                      );
                      if (idx < 0) {
                        toast(
                          context,
                          'This package is no longer sold — choose a current plan.',
                        );
                        return;
                      }
                      setState(() {
                        _select(coach);
                        final planIdx = _plans.indexWhere(
                          (pl) => pl.key == '${e['planKey'] ?? ''}',
                        );
                        if (planIdx >= 0) _planIdx = planIdx;
                        _mode = mode;
                      });
                      // Renewal lands on Choose Package with the same
                      // package pre-selected; offline keeps the same
                      // slot (1 Session picks a fresh date+slot there).
                      // No saved offline slot: slot step first.
                      setState(() {
                        _slot = mode == 'offline'
                            ? e['slotTime'] as String?
                            : null;
                        _slotDate = mode == 'offline' && _slot != null
                            ? _nextWorkingDay(
                                coach,
                                _addDays(
                                  expiry.compareTo(todayKey()) >= 0
                                      ? expiry
                                      : todayKey(),
                                  1,
                                ),
                              )
                            : null;
                      });
                      _openPlans(
                        coach,
                        e['slotTime'] as String?,
                        idx,
                        _slot != null,
                      );
                    },
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: _ghost('Cancel package', () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Cancel this package?'),
                        content: Text(
                          'Your $title package with ${coach.name} will end now. Call and video lock again, and chat with the trainer moves back to Enquiries. This cannot be undone.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, false),
                            child: const Text('Keep package'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('Cancel package'),
                          ),
                        ],
                      ),
                    );
                    if (ok != true || !mounted) return;
                    e['status'] = 'cancelled';
                    store.save();
                    setState(() {});
                    toast(
                      context,
                      'Package cancelled. Call/video are locked again; chat with the trainer is back in Enquiries.',
                    );
                  }),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _bookingCard(Map<String, dynamic> b) {
    final coach = _allCoaches(store)
        .firstWhere((c) => _recordIsCoach(b, c), orElse: () => _realCoach);
    final status = '${b['status'] ?? 'confirmed'}';
    final date = '${b['date'] ?? todayKey()}';
    final slot = '${b['slot'] ?? b['time'] ?? ''}';
    final service = '${b['service'] ?? b['mode'] ?? 'offline'}';
    const active = {
      'pending',
      'accepted',
      'payment_pending',
      'confirmed',
      'in_progress',
    };
    final reviewed = store
        .list('reviews')
        .any(
          (r) => '${r['bookingId'] ?? ''}' == '${b['id'] ?? b['ref'] ?? ''}',
        );
    void setStatus(String next, String note) {
      b['status'] = next;
      final history = b['history'];
      if (history is List) {
        history.add(note);
      } else {
        b['history'] = <dynamic>[note];
      }
      store.save();
      setState(() {});
    }

    return FFCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(coach.name, size: 44),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            coach.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(FFDesign.textBody, FontWeight.w800),
                          ),
                        ),
                        if (coach.isTest) ...[
                          const SizedBox(width: FFDesign.spaceSm),
                          _testBadge(),
                        ],
                      ],
                    ),
                    Text(
                      '${date == todayKey() ? 'Today' : fmtDate(date)} · $slot',
                      style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
                    ),
                    Text(
                      '${service == 'offline' ? 'Offline${(b['gymName'] as String?)?.isNotEmpty == true ? ' at ${b['gymName']}' : ''}' : 'Online'}'
                      ' · ${b['includedInPackage'] == true ? 'Included in ${b['packageTitle'] ?? 'package'}' : '${inr(asInt(b['total']))}${b['paymentStatus'] == 'paid' ? ' · paid' : ''}'}'
                      '${asInt(b['sessions'], 1) > 1 ? ' · ${b['sessions']} sessions' : ''}'
                      '${b['checkedInAt'] != null ? ' · checked in ${b['checkedInAt']}' : ''}',
                      style: _t(
                        FFDesign.textCaption,
                        FontWeight.w400,
                        color: FFColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(status),
            ],
          ),
          const SizedBox(height: FFDesign.spaceMd),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final action in <Widget>[
                if ((status == 'accepted' || status == 'payment_pending') &&
                    b['paymentStatus'] != 'paid')
                  _lime('Pay ${inr(asInt(b['total']))} to confirm', () {
                    // Test payment for a booking: no real money, labelled.
                    b['paymentStatus'] = 'paid';
                    b['paymentMethod'] = 'Test payment';
                    b['gateway'] = 'FitFreaker Test Gateway';
                    setStatus(
                      'confirmed',
                      'Payment successful via test gateway (Test payment)',
                    );
                    toast(
                      context,
                      'Payment successful — booking confirmed (test mode).',
                    );
                  }),
                if (service == 'online' &&
                    (status == 'confirmed' || status == 'in_progress')) ...[
                  _lime('Join video session', () {
                    final chat = _chatFor(store, coach, 'enrolled');
                    store.save();
                    showFFCallScreen(
                      context,
                      store: store,
                      chat: chat,
                      callType: 'video',
                      peerName: coach.name,
                    );
                  }, icon: LucideIcons.video),
                  _ghost('Call', () {
                    final chat = _chatFor(store, coach, 'enrolled');
                    store.save();
                    showFFCallScreen(
                      context,
                      store: store,
                      chat: chat,
                      callType: 'voice',
                      peerName: coach.name,
                    );
                  }, icon: LucideIcons.phone),
                ],
                if (active.contains(status) && status != 'in_progress')
                  _ghost('Cancel booking', () {
                    final paid = b['paymentStatus'] == 'paid';
                    setStatus(
                      paid ? 'refund_pending' : 'cancelled',
                      paid
                          ? 'Cancelled by user — refund pending'
                          : 'Cancelled by user',
                    );
                  }),
                if (status == 'completed' && b['userConfirmed'] != true) ...[
                  _lime('Confirm completion', () {
                    b['userConfirmed'] = true;
                    setStatus('completed', 'Completion confirmed by user');
                  }),
                  _ghost('Raise dispute', () {
                    setStatus('disputed', 'Dispute raised by user');
                    store.addTo('tickets', <String, dynamic>{
                      'subject': 'Booking dispute — ${coach.name} $date',
                      'category': 'Booking',
                      'body': 'Dispute for booking ref ${b['ref'] ?? ''}',
                      'who': store.myName,
                      'clientPhone': store.phone ?? '',
                      'status': 'open',
                      'priority': 'high',
                      'assignee': 'Support',
                      'replies': <dynamic>[],
                      'bookingRef': b['ref'],
                      'at': DateTime.now().toIso8601String(),
                    });
                    store.save();
                    toast(context, 'Dispute raised — Support will review it.');
                  }),
                ],
                if (status == 'completed' && reviewed)
                  _ghost(
                    'Your rating ${_ownReview(store, coach)?['overall'] ?? ''} · Edit',
                    () => _showReviewSheet(
                      context,
                      store,
                      coach,
                      existing: _ownReview(store, coach),
                      onChanged: () => setState(() {}),
                    ),
                    icon: LucideIcons.star,
                  ),
                if (status == 'completed' && !reviewed)
                  _ghost(
                    'Rate & review',
                    () => _showReviewSheet(
                      context,
                      store,
                      coach,
                      booking: b,
                      onChanged: () => setState(() {}),
                    ),
                    icon: LucideIcons.star,
                  ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: action,
                ),
            ],
          ),
          if ('${b['sessionNote'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              'Session note: ${b['sessionNote']}',
              style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
            ),
          ],
          const SizedBox(height: FFDesign.spaceSm),
          GestureDetector(
            onTap: () => setState(() {
              final key = '${b['ref'] ?? b['id'] ?? ''}';
              _historyOpen.contains(key)
                  ? _historyOpen.remove(key)
                  : _historyOpen.add(key);
            }),
            child: Text(
              _historyOpen.contains('${b['ref'] ?? b['id'] ?? ''}')
                  ? 'Hide history'
                  : 'History',
              style: _t(FFDesign.textBody, FontWeight.w700, color: FFColors.accent),
            ),
          ),
          if (_historyOpen.contains('${b['ref'] ?? b['id'] ?? ''}')) ...[
            const SizedBox(height: FFDesign.spaceMd),
            const Divider(height: 1),
            const SizedBox(height: FFDesign.spaceMd),
            Text(
              'Ref ${b['ref'] ?? ''}${(b['gymAddress'] as String?)?.isNotEmpty == true ? ' · ${b['gymAddress']}' : ''}',
              style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted),
            ),
            for (final h
                in (b['history'] is List ? b['history'] as List : const []))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '• $h',
                  style: _t(
                    FFDesign.textCaption,
                    FontWeight.w400,
                    color: FFColors.muted,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------- mode select

  /// Online/Offline in the same creative compact category style:
  /// tinted banner icon, coach count, price, three check points and
  /// Know more / See Coaches actions, identical height to categories.
  Widget _modeCard({
    required String mode,
    required IconData icon,
    required List<Color> banner,
    required String title,
    required String tagline,
    required List<String> bullets,
    required String countText,
    required String buttonLabel,
  }) {
    return _creativeCard(
      icon: icon,
      title: title,
      tagline: tagline,
      banner: banner,
      bannerHeight: 108,
      featured: mode == 'online',
      badge: mode == 'online' ? 'No slot booking' : null,
      badgeIcon: LucideIcons.zap,
      countLabel: countText,
      priceLabel:
          '${inr(Catalogue.monthlyBase(mode))}/month · 1 Session trial ${inr(Catalogue.sessionPrice(mode))}',
      bullets: bullets,
      footer: mode == 'offline' ? _gymRow() : null,
      actions: SizedBox(
        width: double.infinity,
        child: _cardBtn(
          'See coaches',
          () => _chooseMode(mode),
          primary: true,
          icon: LucideIcons.arrowRight,
        ),
      ),
    );
  }

  Widget _gymRow() {
    final hasGym = _gymName(store).isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
      decoration: BoxDecoration(
        color: FFColors.well,
        borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
        border: Border.all(color: FFColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(LucideIcons.mapPin, size: FFDesign.iconMd, color: FFColors.accent),
          ),
          const SizedBox(width: FFDesign.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasGym ? _gymName(store) : 'Select your gym',
                  style: _t(FFDesign.textBody, FontWeight.w800),
                ),
                Text(
                  hasGym
                      ? _gymAddress(store)
                      : 'So nearby offline trainers can be shown',
                  style: _t(
                    FFDesign.textCaption,
                    FontWeight.w400,
                    color: FFColors.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => _showGymSheet(context, store, () => setState(() {})),
            child: Text(
              hasGym ? 'Change' : 'Select gym',
              style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeSelect() {
    final inCategory = _allCoaches(store)
        .where((c) => c.categoryKeys.contains(_plan.key))
        .toList();
    final online = inCategory.where((c) => c.modes.contains('online')).toList();
    final offline = inCategory
        .where((c) => c.modes.contains('offline'))
        .toList();
    final nearby = offline
        .where((c) => _gymDistance(store, c).eligible)
        .toList();
    String countLabel(List<_Coach> list, {bool nearbyLabel = false}) =>
        list.isEmpty
        ? 'Coaches joining soon'
        : '${list.length} ${nearbyLabel ? 'nearby ' : ''}coach${list.length == 1 ? '' : 'es'} available';
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 124),
      children: [
        _backHeader(
          title: _plan.listTitle,
          onBack: () => setState(() => _screen = 'coach'),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _modeCard(
          mode: 'online',
          icon: LucideIcons.video,
          banner: const [FFColors.accentSoft2, FFColors.surfaceAlt, Colors.black],
          title: 'Online Training',
          tagline: 'Browse online trainers from anywhere.',
          bullets: const [
            'No slot booking — enroll and start',
            'Personalised plans, chat, call, video',
            'Packages: 1 Session · 1 Month · 3 Months · 6 Months · 1 Year',
          ],
          countText: online.isEmpty
              ? 'Coaches joining soon'
              : '${online.length} coach${online.length == 1 ? '' : 'es'}',
          buttonLabel: 'See Coaches',
        ),
        const SizedBox(height: FFDesign.spaceMd),
        _modeCard(
          mode: 'offline',
          icon: LucideIcons.mapPin,
          banner: const [Color(0xFF243B08), FFColors.sheet, Colors.black],
          title: 'Offline Training',
          tagline: 'Nearby trainers — visits your gym.',
          bullets: const [
            '1:1 personal training at your own gym',
            'Pick your gym-visit slot, then your package',
            'Packages: 1 Session · 1 Month · 3 Months · 6 Months · 1 Year',
          ],
          countText: _gymName(store).isNotEmpty
              ? countLabel(nearby, nearbyLabel: true)
              : countLabel(offline),
          buttonLabel: 'See Coaches',
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            'Check reviews and transformations and chat with the trainer before enrolling — in both Online and Offline Training.',
            textAlign: TextAlign.center,
            style: _t(
              FFDesign.textCaption,
              FontWeight.w400,
              color: FFColors.muted,
              height: 16 / 12,
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------- coach list

  /// Coaches in this category + mode, before search/filters.
  List<_Coach> get _inPlan => _allCoaches(store)
      .where(
        (c) => c.categoryKeys.contains(_plan.key) && c.modes.contains(_mode),
      )
      .toList();

  /// Prototype CoachList filtering + sorting, over the real coach and
  /// the labelled TEST dummy trainers alike.
  List<_Coach> get _visibleCoaches {
    final f = _filters;
    // Rating/distance scan the store; the filter + sort comparator
    // used to recompute them for every comparison.
    final ratingCache = <String, double>{};
    double ratingOf(_Coach c) =>
        ratingCache.putIfAbsent(c.id, () => _ratingAvg(store, c));
    final distanceCache = <String, ({bool eligible, String basis})>{};
    ({bool eligible, String basis}) distanceOf(_Coach c) =>
        distanceCache.putIfAbsent(c.id, () => _gymDistance(store, c));
    final q = _query.text.trim().toLowerCase();
    final out = _inPlan.where((c) {
      if (q.isNotEmpty &&
          !'${c.name} ${c.specialty} ${c.tags.join(' ')} ${c.languagesText} ${c.area}'
              .toLowerCase()
              .contains(q)) {
        return false;
      }
      if (f.budget.isNotEmpty) {
        final monthly = Catalogue.monthlyBase(_mode);
        if (f.budget == 'above'
            ? monthly <= 10000
            : monthly > int.parse(f.budget)) {
          return false;
        }
      }
      if (f.gender.isNotEmpty && f.gender != c.gender) return false;
      if (f.language.isNotEmpty &&
          !c.languagesText.toLowerCase().contains(f.language.toLowerCase())) {
        return false;
      }
      if (f.tier.isNotEmpty && f.tier != c.tier) return false;
      if (_mode == 'offline' &&
          f.period.isNotEmpty &&
          !_availableSlots(store, c).any((x) => _slotPeriod(x) == f.period)) {
        return false;
      }
      if (_mode == 'offline' &&
          _gymName(store).isNotEmpty &&
          !_showAllOffline &&
          !distanceOf(c).eligible) {
        return false;
      }
      if (f.minRating > 0 && ratingOf(c) < f.minRating) return false;
      if (f.tag.isNotEmpty && !c.tags.contains(f.tag)) return false;
      return true;
    }).toList();
    out.sort((a, b) {
      switch (f.sort) {
        case 'price':
          return 0; // same configured packages for every coach
        case 'rating':
          return ratingOf(b).compareTo(ratingOf(a));
        case 'experience':
          return b.experience.compareTo(a.experience);
        default:
          if (_mode == 'offline') {
            final ea = distanceOf(a).eligible ? 1 : 0;
            final eb = distanceOf(b).eligible ? 1 : 0;
            if (ea != eb) return eb - ea;
            return ratingOf(b).compareTo(ratingOf(a));
          }
          final byRating = ratingOf(b).compareTo(ratingOf(a));
          return byRating != 0
              ? byRating
              : b.transformations.compareTo(a.transformations);
      }
    });
    return out;
  }

  List<_Coach> get _recentCoaches {
    final ids = _strList(store.me?['recentCoachIds']);
    final all = _allCoaches(store);
    return [
      for (final id in ids)
        ...all.where((c) => c.id == id && c.modes.contains(_mode)),
    ];
  }

  int get _hiddenOffline =>
      _mode == 'offline' && _gymName(store).isNotEmpty && !_showAllOffline
      ? _inPlan.where((c) => !_gymDistance(store, c).eligible).length
      : 0;

  Widget _filterChip(String kind, String label, String value) {
    final active = value.isNotEmpty;
    final inPlan = _inPlan;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FFPressDim(
        onTap: () => _showFilterSheet(
          context,
          kind: kind,
          filters: _filters,
          onChanged: () => setState(() {}),
          languages: inPlan
              .expand((c) => c.languagesText.split(','))
              .map((x) => x.trim())
              .where((x) => x.isNotEmpty)
              .toSet()
              .toList(),
          tiers: inPlan.map((c) => c.tier).toSet().toList(),
          tags: inPlan.expand((c) => c.tags).toSet().toList(),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: active ? FFColors.accentSoft : FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            border: Border.all(
              color: active ? FFColors.accent : FFColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                active ? value : label,
                style: _t(
                  FFDesign.textBody,
                  FontWeight.w800,
                  color: active ? FFColors.accent2 : FFColors.text,
                ),
              ),
              const SizedBox(width: FFDesign.spaceXs),
              Icon(
                LucideIcons.chevronDown,
                size: FFDesign.iconSm,
                color: active ? FFColors.accent2 : FFColors.text,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Compact coach list, approved reference: simple header (title
  /// only, no clutter), Filters / Budget / Gender / Language, then
  /// compact cards. Search, gym matching and empty states keep their
  /// existing logic.
  Widget _coachList() {
    final offline = _mode == 'offline';
    final visible = _visibleCoaches;
    final inPlan = _inPlan;
    final hiddenOffline = _hiddenOffline;
    final recentCoaches = _recentCoaches;
    final f = _filters;
    // Sliver list: coach cards build only near the viewport.
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      cacheExtent: 600,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _backHeader(
                  title: _plan.listTitle,
                  onBack: () => setState(() => _screen = 'mode'),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Container(
                  height: 40,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: FFColors.surface,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                    border: Border.all(color: FFColors.border),
                  ),
                  child: Row(
                    children: [
                      for (final m in const ['online', 'offline'])
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _chooseMode(m),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _mode == m
                                    ? FFColors.accent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              ),
                              child: Text(
                                m == 'online'
                                    ? 'Online Training'
                                    : 'Offline Training',
                                maxLines: 1,
                                style: _t(
                                  FFDesign.textBody,
                                  FontWeight.w800,
                                  color: _mode == m
                                      ? FFColors.onAccent
                                      : FFColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (offline) ...[
                  const SizedBox(height: FFDesign.spaceMd),
                  Row(
                    children: [
                      const Icon(
                        LucideIcons.mapPin,
                        size: FFDesign.iconSm,
                        color: FFColors.accent,
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Expanded(
                        child: Text(
                          _gymName(store).isNotEmpty
                              ? 'Nearby ${_gymName(store)}'
                              : 'Select your gym · nearby trainers by gym',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(FFDesign.textBody, FontWeight.w800),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _showGymSheet(
                          context,
                          store,
                          () => setState(() {}),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Text(
                            _gymName(store).isNotEmpty
                                ? 'Change'
                                : 'Select gym',
                            style: _t(
                              FFDesign.textBody,
                              FontWeight.w800,
                              color: FFColors.accent2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: FFDesign.spaceMd),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => _showFilterSheet(
                            context,
                            kind: 'all',
                            filters: _filters,
                            onChanged: () => setState(() {}),
                            languages: inPlan
                                .expand((c) => c.languagesText.split(','))
                                .map((x) => x.trim())
                                .where((x) => x.isNotEmpty)
                                .toSet()
                                .toList(),
                            tiers: inPlan.map((c) => c.tier).toSet().toList(),
                            tags: inPlan.expand((c) => c.tags).toSet().toList(),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: f.activeCount > 0
                                  ? FFColors.accentSoft
                                  : FFColors.surface,
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              border: Border.all(
                                color: f.activeCount > 0
                                    ? FFColors.accent
                                    : FFColors.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.slidersHorizontal,
                                  size: FFDesign.iconSm,
                                  color: f.activeCount > 0
                                      ? FFColors.accent2
                                      : FFColors.text,
                                ),
                                const SizedBox(width: FFDesign.spaceSm),
                                Text(
                                  'Filters${f.activeCount > 0 ? ' (${f.activeCount})' : ''}',
                                  style: _t(
                                    FFDesign.textBody,
                                    FontWeight.w800,
                                    color: f.activeCount > 0
                                        ? FFColors.accent2
                                        : FFColors.text,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      _filterChip('budget', 'Budget', f.budgetLabel),
                      _filterChip('gender', 'Gender', f.gender),
                      _filterChip('language', 'Language', f.language),
                      if (offline)
                        _filterChip(
                          'period',
                          'Slots',
                          f.period.isEmpty ? '' : '${f.period} slots',
                        ),
                      _filterChip('tier', 'Tier', f.tier),
                      _filterChip(
                        'sort',
                        'Sort',
                        f.sort == 'recommended' ? '' : f.sort,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                TextField(
                  textAlign: TextAlign.left,
                  textAlignVertical: TextAlignVertical.center,
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  scrollPadding: const EdgeInsets.only(bottom: 140),
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                  style: _t(FFDesign.textBody, FontWeight.w400, height: 1.25),
                  decoration: InputDecoration(
                    hintText: 'Search language speaking coach',
                    hintStyle: _t(
                      FFDesign.textBody,
                      FontWeight.w400,
                      color: FFColors.placeholder,
                      height: 1.25,
                    ),
                    isDense: false,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                    constraints: const BoxConstraints(
                      minHeight: FFDesign.fieldHeight,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: FFDesign.fieldHeight,
                    ),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: 12, right: 6),
                      child: Icon(
                        LucideIcons.search,
                        size: FFDesign.iconMd,
                        color: FFColors.muted,
                      ),
                    ),
                    suffixIcon: _query.text.isEmpty
                        ? null
                        : GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(_query.clear),
                            child: const Icon(
                              LucideIcons.x,
                              size: FFDesign.iconMd,
                              color: FFColors.muted,
                            ),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      borderSide: const BorderSide(color: FFColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      borderSide: const BorderSide(color: FFColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      borderSide: const BorderSide(color: FFColors.accent),
                    ),
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${visible.length} ${offline && _gymName(store).isNotEmpty ? 'nearby ' : ''}$_mode coach${visible.length == 1 ? '' : 'es'}',
                        style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.muted),
                      ),
                    ),
                    if (f.activeCount > 0)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(f.clear),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Clear filters',
                            style: _t(
                              FFDesign.textBody,
                              FontWeight.w800,
                              color: FFColors.accent2,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (recentCoaches.isNotEmpty) ...[
                  const SizedBox(height: FFDesign.spaceSm),
                  Text(
                    'RECENTLY VIEWED',
                    style: _t(
                      FFDesign.textCaption,
                      FontWeight.w800,
                      color: FFColors.muted,
                      ls: 0.88,
                    ),
                  ),
                  const SizedBox(height: FFDesign.spaceSm),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final coach in recentCoaches)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _openQuick(coach),
                              child: Container(
                                width: 168,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: FFColors.surface,
                                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                                  border: Border.all(color: FFColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Avatar(coach.name, size: 40),
                                    const SizedBox(width: FFDesign.spaceMd),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  coach.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: _t(
                                                    FFDesign.textBody,
                                                    FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                              if (coach.isTest) ...[
                                                const SizedBox(width: FFDesign.spaceXs),
                                                _testBadge(),
                                              ],
                                            ],
                                          ),
                                          Text(
                                            coach.transformations > 0
                                                ? '${coach.transformations} transformations'
                                                : coach.tier,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: _t(
                                              FFDesign.textCaption,
                                              FontWeight.w400,
                                              color: FFColors.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: FFDesign.spaceMd),
              ],
            ),
          ),
        ),
        if (visible.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
            sliver: SliverToBoxAdapter(
              child: EmptyState(
                icon: LucideIcons.sparkles,
                title: inPlan.isEmpty
                    ? 'No $_mode coaches for ${_plan.title} yet'
                    : offline && hiddenOffline > 0
                    ? 'No nearby offline trainers for your gym yet'
                    : 'No coaches match these filters',
                body: inPlan.isEmpty
                    ? 'New $_mode coaches are added after FitFreaker approval. Try '
                          '${offline ? 'Online' : 'Offline'} Training or talk to an expert meanwhile.'
                    : offline && hiddenOffline > 0
                    ? 'No trainer covers your gym yet. Change gym, show all, or try Online Training.'
                    : "Try clearing a filter or two — or talk to an expert and we'll help you choose.",
                action: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (f.activeCount > 0) ...[
                      _ghost('Clear filters', () => setState(f.clear)),
                      const SizedBox(height: FFDesign.spaceMd),
                    ],
                    if (hiddenOffline > 0) ...[
                      _lime(
                        'Show $hiddenOffline more trainer${hiddenOffline == 1 ? '' : 's'}',
                        () => setState(() => _showAllOffline = true),
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                    ],
                    if (offline) ...[
                      _ghost(
                        _gymName(store).isNotEmpty
                            ? 'Change gym'
                            : 'Select gym',
                        () => _showGymSheet(
                          context,
                          store,
                          () => setState(() {}),
                        ),
                        icon: LucideIcons.mapPin,
                      ),
                      const SizedBox(height: FFDesign.spaceMd),
                    ],
                    _ghost(
                      'Try ${offline ? 'Online' : 'Offline'} Training',
                      () => _chooseMode(offline ? 'online' : 'offline'),
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    _ghost(
                      'Talk to an expert',
                      () => _showSupportSheet(context, store),
                      icon: LucideIcons.headphones,
                    ),
                  ],
                ),
              ),
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: FFDesign.pagePadding),
            sliver: SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, i) => Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                child: RepaintBoundary(child: _coachCard(visible[i])),
              ),
            ),
          ),
          if (hiddenOffline > 0)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              sliver: SliverToBoxAdapter(
                child: SizedBox(
                  width: double.infinity,
                  child: _ghost(
                    'Show $hiddenOffline more trainer${hiddenOffline == 1 ? '' : 's'}',
                    () => setState(() => _showAllOffline = true),
                  ),
                ),
              ),
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 128)),
      ],
    );
  }

  /// Coach card (prototype CoachCard): tier top-right, avatar/name/
  /// trained/rating, available slot chips + See Slots (offline) or
  /// No slot booking + Packages (online), description well with
  /// Read More/Less always visible, Chat or hired contact buttons.
  Widget _coachCard(_Coach coach) {
    final offline = _mode == 'offline';
    final enrolled = _isEnrolled(store, coach);
    final dist = _gymDistance(store, coach);
    final available = _availableSlots(store, coach);
    final description = coach.bio.isNotEmpty
        ? coach.bio
        : coach.specialty.isNotEmpty
        ? coach.specialty
        : 'Personalised workout and diet coaching for your goal.';
    final details = [
      if (coach.experience > 0) '${coach.experience} yrs experience',
      if (coach.languagesText.isNotEmpty) coach.languagesText,
      if (coach.tags.isNotEmpty) coach.tags.join(' · '),
      if (offline) dist.basis,
      'Packages from ${inr(Catalogue.monthlyBase(_mode))}/month',
    ].join(' · ');
    var expanded = _expandedCoachIds.contains(coach.id);
    return StatefulBuilder(
      builder: (context, setLocal) => GestureDetector(
        onTap: () => _openQuick(coach),
        child: Container(
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Spacer(),
                  Text(
                    coach.tier.toUpperCase(),
                    style: _t(
                      FFDesign.textCaption,
                      FontWeight.w800,
                      color: FFColors.accent,
                      ls: 1.2,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              _compactCoachMeta(store, coach),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: offline
                        ? Wrap(
                            spacing: FFDesign.spaceSm,
                            runSpacing: FFDesign.spaceSm,
                            children: [
                              if (available.isEmpty)
                                _softPill('Slots full')
                              else
                                for (final slot in available.take(2))
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _openSlots(coach, slot),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: FFColors.surface2,
                                        borderRadius: BorderRadius.circular(
                                          FFDesign.radiusPill,
                                        ),
                                        border: Border.all(
                                          color: FFColors.border,
                                        ),
                                      ),
                                      child: Text(
                                        slot
                                            .replaceAll(' AM', ' am')
                                            .replaceAll(' PM', ' pm'),
                                        style: _t(FFDesign.textBody, FontWeight.w800),
                                      ),
                                    ),
                                  ),
                            ],
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: FFColors.surface2,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                                border: Border.all(color: FFColors.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.video,
                                    size: FFDesign.iconSm,
                                    color: FFColors.accent,
                                  ),
                                  const SizedBox(width: FFDesign.spaceSm),
                                  Text(
                                    'No slot booking',
                                    style: _t(FFDesign.textBody, FontWeight.w800),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: FFDesign.spaceMd),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        offline ? _openSlots(coach) : _openPlans(coach),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.accent,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        offline ? 'See Slots' : 'Packages',
                        maxLines: 1,
                        style: _t(
                          FFDesign.textBody,
                          FontWeight.w800,
                          color: FFColors.onAccent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (offline && !dist.eligible && _gymName(store).isNotEmpty) ...[
                const SizedBox(height: FFDesign.spaceMd),
                Text(
                  dist.basis,
                  style: _t(
                    FFDesign.textCaption,
                    FontWeight.w700,
                    color: FFColors.danger,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: FFDesign.spaceMd),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: FFColors.surface2,
                  borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 36),
                      child: Text(
                        description,
                        maxLines: expanded ? null : 2,
                        overflow: expanded
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        style: _t(
                          FFDesign.textBody,
                          FontWeight.w400,
                          color: FFColors.muted,
                          height: 1.4,
                        ),
                      ),
                    ),
                    if (expanded) ...[
                      const SizedBox(height: FFDesign.spaceSm),
                      Text(
                        details,
                        style: _t(
                          FFDesign.textCaption,
                          FontWeight.w600,
                          color: FFColors.muted,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: FFDesign.spaceXs),
                    Row(
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setLocal(() {
                            expanded = !expanded;
                            if (expanded) {
                              _expandedCoachIds.add(coach.id);
                            } else {
                              _expandedCoachIds.remove(coach.id);
                            }
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              expanded ? 'Read Less' : 'Read More',
                              style: _t(
                                FFDesign.textBody,
                                FontWeight.w800,
                                color: FFColors.accent,
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (!enrolled)
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                _openChat(context, store, 'enquiry', coach),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.messageCircle,
                                    size: FFDesign.iconSm,
                                    color: FFColors.accent,
                                  ),
                                  const SizedBox(width: FFDesign.spaceSm),
                                  Text(
                                    'Chat',
                                    style: _t(
                                      FFDesign.textBody,
                                      FontWeight.w800,
                                      color: FFColors.accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (enrolled) ...[
                const SizedBox(height: FFDesign.spaceMd),
                _contactButtons(context, store, coach: coach),
              ],
            ],
          ),
        ),
      ),
    );
  }
  // ------------------------------------------------------------- profile

  Widget _packageStrip(String mode, VoidCallback onEnroll) => Column(
    children: [
      for (var i = 0; i < Catalogue.durations.length; i++) ...[
        GestureDetector(
          onTap: onEnroll,
          child: Container(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              gradient: i == 3 ? ffPkgGradient : null,
              color: i == 3 ? null : FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(
                color: i == 3 ? FFColors.accent : FFColors.border,
              ),
            ),
            child: Row(
              children: [
                _iconBox(_packageMeta[i].icon, size: 44, filled: i == 3),
                const SizedBox(width: FFDesign.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: FFDesign.spaceSm,
                        runSpacing: FFDesign.spaceXs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _durationLabel(i),
                            style: _t(FFDesign.textBody, FontWeight.w700, height: 1.25),
                          ),
                          if (i == 3)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: FFColors.accent,
                                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                              ),
                              child: Text(
                                'RECOMMENDED',
                                style: _t(
                                  FFDesign.textCaption,
                                  FontWeight.w800,
                                  color: FFColors.onAccent,
                                  ls: 1,
                                ),
                              ),
                            ),
                          if (_durationOff(i) > 0)
                            _softPill(
                              'SAVE ${_durationOff(i)}% · ${inr(_gross(mode, i) - _price(mode, i))}',
                            ),
                        ],
                      ),
                      Text(
                        _packageMeta[i].tagline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(FFDesign.textCaption, FontWeight.w600, color: FFColors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      inr(_price(mode, i)),
                      style: _t(
                        FFDesign.textSection,
                        FontWeight.w800,
                        color: i == 3 ? FFColors.accent2 : FFColors.text,
                        height: 1.2,
                      ),
                    ),
                    Text(
                      _valueLine(mode, i, short: true),
                      style: _t(FFDesign.textCaption, FontWeight.w800, color: FFColors.accent),
                    ),
                  ],
                ),
                const SizedBox(width: FFDesign.spaceXs),
                const Icon(
                  LucideIcons.chevronRight,
                  size: FFDesign.iconMd,
                  color: FFColors.muted,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
      ],
    ],
  );

  Widget _coachProfile() {
    return _CoachProfileBody(
      store: store,
      plan: _plan,
      coach: _coach,
      initialTab: widget.initialProfileTab,
      mode: _mode,
      packageStrip: _packageStrip,
      onBack: () {
        if (widget.initialCoachId != null && Navigator.canPop(context)) {
          Navigator.pop(context);
        } else {
          setState(() => _screen = 'list');
        }
      },
      onEnroll: _openPlans,
      onSlot: (slot) => _openPlans(null, slot),
    );
  }

  // --------------------------------------------------------------- plans

  Widget _coachPlans() {
    return _CoachPlansBody(
      key: ValueKey('plans-$_coachId-$_mode-$_plansNonce'),
      store: store,
      plan: _plan,
      coach: _coach,
      mode: _mode,
      initialSelected: _durationIdx,
      presetSlot: _mode == 'offline' ? _slot : null,
      presetDate: _mode == 'offline' ? _slotDate : null,
      onChangeSlot: () => _openSlots(null, _slot),
      onBack: _back,
      onProfile: _openProfile,
      onContinue: _choosePackage,
    );
  }
}

class _CoachProfileBody extends StatefulWidget {
  const _CoachProfileBody({
    required this.store,
    required this.plan,
    required this.coach,
    this.initialTab,
    required this.mode,
    required this.packageStrip,
    required this.onBack,
    required this.onEnroll,
    required this.onSlot,
  });
  final FFStore store;
  final _Plan plan;
  final _Coach coach;
  final String? initialTab;
  final String mode;
  final Widget Function(String mode, VoidCallback onEnroll) packageStrip;
  final VoidCallback onBack;
  final VoidCallback onEnroll;
  final void Function(String? slot) onSlot;

  @override
  State<_CoachProfileBody> createState() => _CoachProfileBodyState();
}

class _CoachProfileBodyState extends State<_CoachProfileBody> {
  late String _tab = widget.initialTab ?? 'about';
  _Coach get coach => widget.coach;

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final offline = widget.mode == 'offline';
    final showcaseCount = _transformationCards(store, coach).length;
    final reviewCount = _reviewsFor(store, coach).length;
    final tabs = <(String, String)>[
      ('about', 'About'),
      (
        'transformations',
        'Results${showcaseCount > 0 ? ' ($showcaseCount)' : ''}',
      ),
      ('reviews', 'Reviews${reviewCount > 0 ? ' ($reviewCount)' : ''}'),
      ('availability', offline ? 'Slots' : 'Packages'),
    ];
    final enrolled = _isEnrolled(store, coach);
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 128),
      children: [
        _backHeader(
          title: coach.name,
          titleSize: 20,
          onBack: widget.onBack,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (coach.isTest) ...[_testBadge(), const SizedBox(width: FFDesign.spaceSm)],
              Text(
                coach.tier.toUpperCase(),
                style: _t(
                  FFDesign.textCaption,
                  FontWeight.w800,
                  color: FFColors.accent,
                  ls: 1.54,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          decoration: BoxDecoration(
            gradient: ffCardGradient,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border, width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CoverPhoto(height: 132),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 92),
                          child: _coachMeta(store, coach),
                        ),
                        Positioned(
                          top: -40,
                          left: 0,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: FFColors.surface,
                                width: 4,
                              ),
                            ),
                            child: Avatar(coach.name, size: 80),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    Wrap(
                      spacing: FFDesign.spaceMd,
                      runSpacing: FFDesign.spaceMd,
                      children: [
                        for (final m in coach.modes)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: m == widget.mode
                                  ? FFColors.accent
                                  : FFColors.surface2,
                              borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                            ),
                            child: Text(
                              m == 'offline'
                                  ? 'Offline Training · visits your gym'
                                  : 'Online Training · no slot booking',
                              style: _t(
                                FFDesign.textCaption,
                                FontWeight.w800,
                                color: m == widget.mode
                                    ? FFColors.onAccent
                                    : FFColors.text,
                              ),
                            ),
                          ),
                        for (final p in _plans.where(
                          (p) => coach.categoryKeys.contains(p.key),
                        ))
                          _softPill(p.title, size: FFDesign.textCaption),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    Row(
                      children: [
                        Expanded(
                          child: _stat(
                            'Experience',
                            coach.experience > 0
                                ? '${coach.experience} yrs'
                                : '—',
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: _stat(
                            'Transformed',
                            coach.transformations > 0
                                ? '${coach.transformations}'
                                : '—',
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceSm),
                        Expanded(
                          child: _stat(
                            '1 Month package',
                            inr(Catalogue.monthlyBase(widget.mode)),
                            offline ? 'Offline Training' : 'Online Training',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.radiusPill),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              for (final tab in tabs)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _tab = tab.$1),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 12,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _tab == tab.$1
                            ? FFColors.accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        tab.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(
                          FFDesign.textBody,
                          FontWeight.w800,
                          color: _tab == tab.$1
                              ? FFColors.onAccent
                              : FFColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          "See ${coach.name}'s reviews and transformations, chat and ask doubts — then enroll when you're ready.",
          textAlign: TextAlign.center,
          style: _t(FFDesign.textCaption, FontWeight.w600, color: FFColors.muted, height: 1.45),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (_tab == 'about') ..._about(store),
        if (_tab == 'transformations') ..._results(),
        if (_tab == 'reviews') ..._reviewsTab(store),
        if (_tab == 'availability') ..._availability(store),
        const SizedBox(height: FFDesign.spaceMd),
        // In-flow actions (no floating/sticky bar): chat + enroll
        // live at the end of the profile scroll, full width.
        if (enrolled)
          _contactButtons(context, store, coach: coach)
        else
          _preEnrollContact(context, store, coach: coach),
        const SizedBox(height: FFDesign.spaceMd),
        SizedBox(
          width: double.infinity,
          child: _lime(
            enrolled
                ? 'Renew package'
                : offline
                ? 'Choose slot & package'
                : 'See packages',
            widget.onEnroll,
            icon: LucideIcons.arrowRight,
            fontSize: FFDesign.buttonFontSize,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          '${widget.plan.title} · ${coach.isTest ? 'Test trainer — for app testing only, not a real coach' : 'FitFreaker approved coach'}',
          textAlign: TextAlign.center,
          style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted),
        ),
      ],
    );
  }

  List<Widget> _about(FFStore store) {
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: _t(FFDesign.textBody, FontWeight.w700, color: FFColors.muted),
            ),
          ),
          Expanded(
            child: Text(value, style: _t(FFDesign.textBody, FontWeight.w400, height: 1.4)),
          ),
        ],
      ),
    );
    return [
      if (coach.bio.isNotEmpty)
        Text(coach.bio, style: _t(FFDesign.textBody, FontWeight.w400, height: 1.625)),
      const SizedBox(height: FFDesign.spaceMd),
      Wrap(
        spacing: FFDesign.spaceSm,
        runSpacing: FFDesign.spaceSm,
        children: [
          for (final tag in coach.tags)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                border: Border.all(color: FFColors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.check,
                    size: FFDesign.iconSm,
                    color: FFColors.accent,
                  ),
                  const SizedBox(width: FFDesign.spaceXs),
                  Text(tag, style: _t(FFDesign.textBody, FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: FFDesign.spaceMd),
      FFCard(
        child: Column(
          children: [
            row(
              'Coach type',
              'trainer · ${coach.tier} · ${coach.isTest ? 'TEST — for testing only' : 'approved'}',
            ),
            if (coach.specialty.isNotEmpty)
              row('Specialisation', coach.specialty),
            if (coach.languagesText.isNotEmpty)
              row('Languages', coach.languagesText),
            if (coach.gender.isNotEmpty) row('Gender', coach.gender),
            row(
              'Service',
              '${coach.modes.join(' & ')}'
                  '${coach.area.isNotEmpty || coach.city.isNotEmpty ? ' · ${coach.area} ${coach.city}' : ''}'
                  ' · radius ${coach.radiusKm} km',
            ),
            row(
              'Packages',
              '1 Session · 1 Month · 3 Months · 6 Months · 1 Year — 1 Month '
                  '${inr(Catalogue.monthlyBase(widget.mode))} '
                  '(${widget.mode == 'online' ? 'Online' : 'Offline'} Training)',
            ),
            row('Your gym', _gymDistance(store, coach).basis),
          ],
        ),
      ),
    ];
  }

  List<Widget> _results() {
    final cards = _transformationCards(widget.store, coach);
    return [
      FFCard(
        padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
        child: Row(
          children: [
            Text(
              '${coach.transformations > 0 ? coach.transformations : cards.length}',
              style: _t(FFDesign.textTitle, FontWeight.w800),
            ),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Text(
                'transformations by ${coach.name} · ${cards.length} showcased here '
                'with client consent. Maintained by the trainer in the Trainer App.'
                '${coach.isTest ? ' TEST dummy data.' : ''}',
                style: _t(
                  FFDesign.textBody,
                  FontWeight.w400,
                  color: FFColors.muted,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      if (cards.isEmpty)
        EmptyState(
          icon: LucideIcons.sparkles,
          title: 'No transformations showcased yet',
          body:
              '${coach.name} has not published client transformations yet. '
              'Ask about results in chat before enrolling.',
          action: _isEnrolled(widget.store, coach)
              ? null
              : _ghost(
                  'Chat · Ask doubts',
                  () => _openChat(context, widget.store, 'enquiry', coach),
                  icon: LucideIcons.messageCircle,
                ),
        )
      else
        ...cards.map(
          (c) => Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
        ),
    ];
  }

  List<Widget> _reviewsTab(FFStore store) {
    final reviews = _reviewsFor(store, coach);
    final rateBtn = _rateReviewButton(
      context,
      store,
      coach,
      onChanged: () => setState(() {}),
    );
    if (reviews.isEmpty) {
      return [
        if (rateBtn != null) ...[rateBtn, const SizedBox(height: FFDesign.spaceMd)],
        EmptyState(
          icon: LucideIcons.sparkles,
          title: 'No reviews yet',
          body:
              'Only verified clients can review — after a completed session or from a package. Chat with '
              '${coach.name}, ask your doubts, and be their first '
              'reviewed client after enrolling.',
        ),
      ];
    }
    final rating = _ratingAvg(store, coach);
    return [
      if (rateBtn != null) ...[rateBtn, const SizedBox(height: FFDesign.spaceMd)],
      FFCard(
        padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
        child: Row(
          children: [
            Text(rating.toStringAsFixed(1), style: _t(FFDesign.textTitle, FontWeight.w800)),
            const SizedBox(width: FFDesign.spaceSm),
            const Icon(LucideIcons.star, size: FFDesign.iconMd, color: FFColors.accent),
            const SizedBox(width: FFDesign.spaceMd),
            Expanded(
              child: Text(
                'Verified client reviews · featured first'
                '${coach.isTest ? ' · TEST reviews' : ''}',
                style: _t(
                  FFDesign.textBody,
                  FontWeight.w400,
                  color: FFColors.muted,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      ...reviews.map(
        (r) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _reviewCard(context, store, r),
        ),
      ),
    ];
  }

  List<Widget> _availability(FFStore store) {
    if (widget.mode == 'online') {
      return [
        Text(
          'Online Training packages — no slot booking needed',
          style: _t(FFDesign.textBody, FontWeight.w800, ls: -0.3),
        ),
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          'Enroll in a package and ${coach.name} schedules your training '
          'with you on chat. Working days: ${coach.workingDays.join(', ')}'
          '${coach.restDays.isNotEmpty ? ' · Rest: ${coach.restDays.join(', ')}' : ''} (Asia/Kolkata).',
          style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.5),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        widget.packageStrip('online', widget.onEnroll),
        const SizedBox(height: FFDesign.spaceSm),
        SizedBox(
          width: double.infinity,
          child: _lime(
            'See packages',
            widget.onEnroll,
            icon: LucideIcons.arrowRight,
            fontSize: FFDesign.buttonFontSize,
          ),
        ),
      ];
    }
    return [
      FFCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Offline Training — ${coach.name} visits your gym',
              style: _t(FFDesign.textBody, FontWeight.w800, ls: -0.3),
            ),
            const SizedBox(height: FFDesign.spaceSm),
            Text(
              _gymName(store).isNotEmpty
                  ? 'Your gym: ${_gymName(store)} · ${_gymDistance(store, coach).basis}. '
                        'Working days: ${coach.workingDays.join(', ')}'
                        '${coach.restDays.isNotEmpty ? ' · Rest: ${coach.restDays.join(', ')}' : ''} (Asia/Kolkata)'
                  : 'Select your gym so nearby offline training can be matched to '
                        'your location. Working days: ${coach.workingDays.join(', ')}'
                        '${coach.restDays.isNotEmpty ? ' · Rest: ${coach.restDays.join(', ')}' : ''} (Asia/Kolkata)',
              style: _t(
                FFDesign.textBody,
                FontWeight.w400,
                color: FFColors.muted,
                height: 1.5,
              ),
            ),
            const SizedBox(height: FFDesign.spaceMd),
            Wrap(
              spacing: FFDesign.spaceSm,
              runSpacing: FFDesign.spaceSm,
              children: [
                for (final slot in _availableSlots(store, coach))
                  GestureDetector(
                    onTap: () => widget.onSlot(slot),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.surface2,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        border: Border.all(color: FFColors.border),
                      ),
                      child: Text(slot, style: _t(FFDesign.textBody, FontWeight.w800)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Text(
        'Offline Training packages',
        style: _t(FFDesign.textBody, FontWeight.w800, ls: -0.3),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        'Pick your gym-visit slot first, then your package — ${coach.name} comes to your gym. For 1 Session, you pick the date and an available slot.',
        style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.5),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      widget.packageStrip('offline', widget.onEnroll),
      const SizedBox(height: FFDesign.spaceSm),
      SizedBox(
        width: double.infinity,
        child: _lime(
          'Choose slot & package',
          widget.onEnroll,
          icon: LucideIcons.arrowRight,
          fontSize: FFDesign.buttonFontSize,
        ),
      ),
    ];
  }
}

// ------------------------------------------------------------------ slots

/// Offline slot step (prototype CoachSlots): daily gym-visit slot,
/// no date — first session date is worked out internally. Continue
/// goes to Choose Package; the 1 Session date+slot exception is
/// picked inside Choose Package.
class _CoachSlotsPage extends StatefulWidget {
  const _CoachSlotsPage({
    super.key,
    required this.store,
    required this.plan,
    required this.coach,
    required this.durationIdx,
    required this.initialDate,
    required this.initialSlot,
    required this.onBack,
    required this.onContinue,
  });
  final FFStore store;
  final _Plan plan;
  final _Coach coach;
  final int durationIdx;
  final String initialDate;
  final String? initialSlot;
  final VoidCallback onBack;
  final void Function(String date, String slot) onContinue;

  @override
  State<_CoachSlotsPage> createState() => _CoachSlotsPageState();
}

class _CoachSlotsPageState extends State<_CoachSlotsPage> {
  _Coach get coach => widget.coach;
  late String? _slot = widget.initialSlot;
  String _error = '';

  @override
  void initState() {
    super.initState();
    if (_slot != null &&
        !_availableSlots(widget.store, coach).contains(_slot)) {
      _slot = null;
    }
  }

  void _continue() {
    final store = widget.store;
    if (_gymName(store).isEmpty) {
      setState(
        () => _error =
            "Select your gym first — offline trainers are matched to your gym's "
            'location and visit that gym.',
      );
      return;
    }
    final dist = _gymDistance(store, coach);
    if (!dist.eligible) {
      setState(
        () => _error =
            'This trainer does not cover your selected gym. ${dist.basis}. '
            'Choose a nearby trainer or change your gym.',
      );
      return;
    }
    if (_slot == null) {
      setState(
        () => _error =
            'Select your gym-visit slot first to continue to packages.',
      );
      return;
    }
    if (!_availableSlots(store, coach).contains(_slot)) {
      setState(
        () => _error = 'That slot was just booked. Choose another slot.',
      );
      return;
    }
    widget.onContinue(_firstSessionDate(coach), _slot!);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final gym = _gymName(store);
    final dist = _gymDistance(store, coach);
    final taken = _regularTakenSlots(store, coach);
    final restDays = coach.restDays;
    const howItWorks = [
      'You enrol with the coach of your choice and select from available slots (Slots applicable for Personal Training only).',
      'You fill in key details (food preferences, contact time, medical issues).',
      'The Coach gets in touch within 24 hours to explain how it works and understand your goals.',
      'Time slots are displayed according to your local time. (Slots applicable for Personal Training only)',
      'Each Personal Training session is specifically 45 minutes long (Applicable for Personal Training only).',
      'On the selected slot, the coach will start training you live. (Applicable for Personal Training only)',
      'NOTE: Sunday will be a rest day. (Applicable for Personal Training only)',
    ];
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 128),
      children: [
        _backHeader(
          title: coach.name,
          trailing: coach.isTest ? _testBadge() : null,
          onBack: widget.onBack,
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          children: [
            const Icon(LucideIcons.mapPin, size: FFDesign.iconSm, color: FFColors.accent),
            const SizedBox(width: FFDesign.spaceSm),
            Expanded(
              child: Text(
                gym.isNotEmpty
                    ? '$gym · ${dist.basis}'
                    : 'Select your gym — your trainer visits you there',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _t(FFDesign.textBody, FontWeight.w800),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showGymSheet(context, store, () => setState(() {})),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Text(
                  gym.isNotEmpty ? 'Change' : 'Select gym',
                  style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent2),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Row(
          children: [
            Expanded(
              child: Text('Available slots', style: _t(FFDesign.textSection, FontWeight.w800)),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _continue,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: FFColors.accent,
                  borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                ),
                child: Text(
                  'Continue',
                  maxLines: 1,
                  style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.onAccent),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FFDesign.spaceMd),
        const Divider(height: 1),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          'Please note that the timings displayed are as per your local timings.',
          style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.45),
        ),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: FFColors.dangerBg.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.dangerBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.x, size: FFDesign.iconSm, color: FFColors.danger),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    _error,
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w700,
                      color: FFColors.danger,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        for (final period in const ['Morning', 'Afternoon', 'Evening']) ...[
          if (_sortedSlotsOf(coach).any((s) => _slotPeriod(s) == period)) ...[
            const SizedBox(height: FFDesign.spaceMd),
            Text('$period Slots', style: _t(FFDesign.textBody, FontWeight.w800)),
            const SizedBox(height: FFDesign.spaceMd),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.4,
              children: [
                for (final slot in _sortedSlotsOf(
                  coach,
                ).where((s) => _slotPeriod(s) == period))
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: taken.contains(slot)
                        ? null
                        : () => setState(() {
                            _slot = slot;
                            _error = '';
                          }),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: taken.contains(slot)
                            ? FFColors.surface2
                            : _slot == slot
                            ? FFColors.accentSoft
                            : FFColors.surface,
                        borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                        border: Border.all(
                          color: _slot == slot
                              ? FFColors.accent
                              : FFColors.border,
                        ),
                      ),
                      child: Text(
                        slot,
                        maxLines: 1,
                        style: _t(
                          FFDesign.textBody,
                          FontWeight.w800,
                          color: taken.contains(slot)
                              ? FFColors.muted
                              : _slot == slot
                              ? FFColors.accent2
                              : FFColors.text,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
        const SizedBox(height: FFDesign.spaceMd),
        RichText(
          text: TextSpan(
            style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
            children: [
              const TextSpan(text: '*Note: '),
              if (restDays.length == 1 && restDays.first == 'Sun') ...[
                TextSpan(
                  text: 'Sunday',
                  style: _t(
                    FFDesign.textBody,
                    FontWeight.w800,
                    color: FFColors.danger,
                  ),
                ),
                const TextSpan(text: ' will be a rest day.'),
              ] else
                TextSpan(
                  text:
                      'Rest days: ${restDays.map((d) => switch (d) {
                        'Mon' => 'Monday',
                        'Tue' => 'Tuesday',
                        'Wed' => 'Wednesday',
                        'Thu' => 'Thursday',
                        'Fri' => 'Friday',
                        'Sat' => 'Saturday',
                        _ => 'Sunday',
                      }).join(', ')}.',
                ),
            ],
          ),
        ),
        if (_slot != null) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.accentSoft,
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: FFColors.accent),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Selected: $_slot',
                  style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent2),
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  '${coach.name} will visit ${gym.isEmpty ? 'your gym' : gym}. Next, choose your package.',
                  style: _t(
                    FFDesign.textBody,
                    FontWeight.w400,
                    color: FFColors.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        Text('How It Works', style: _t(FFDesign.textBody, FontWeight.w800)),
        const SizedBox(height: FFDesign.spaceMd),
        for (var i = 0; i < howItWorks.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${i + 1}.',
                  style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent),
                ),
                const SizedBox(width: FFDesign.spaceSm),
                Expanded(
                  child: Text(
                    howItWorks[i],
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w400,
                      color: FFColors.muted,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: FFDesign.spaceMd),
        SizedBox(
          width: double.infinity,
          child: _lime(
            _slot != null ? 'Continue · $_slot' : 'Select a slot',
            _continue,
            icon: LucideIcons.arrowRight,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          '${widget.plan.title} · Offline Training',
          textAlign: TextAlign.center,
          style: _t(FFDesign.textCaption, FontWeight.w700, color: FFColors.muted),
        ),
      ],
    );
  }
}

/// Choose Package (prototype CoachPlans): compact radio list, 6
/// Months Recommended + pre-selected, offline slot already chosen
/// (needs-slot box otherwise), offline 1 Session date+slot picker.
class _CoachPlansBody extends StatefulWidget {
  const _CoachPlansBody({
    super.key,
    required this.store,
    required this.plan,
    required this.coach,
    required this.mode,
    required this.initialSelected,
    required this.onBack,
    required this.onProfile,
    required this.onContinue,
    this.presetSlot,
    this.presetDate,
    this.onChangeSlot,
  });
  final FFStore store;
  final _Plan plan;
  final _Coach coach;
  final String mode;
  final int initialSelected;
  final VoidCallback onBack;
  final VoidCallback onProfile;
  final void Function(int durationIdx, {String? slotDate, String? slot})
  onContinue;
  final String? presetSlot;
  final String? presetDate;
  final VoidCallback? onChangeSlot;

  @override
  State<_CoachPlansBody> createState() => _CoachPlansBodyState();
}

class _CoachPlansBodyState extends State<_CoachPlansBody> {
  late int _selected = widget.initialSelected;
  String? _sessionDate;
  String? _sessionSlot;
  String _error = '';

  bool get _offline => widget.mode == 'offline';
  bool get _oneSession => _selected == 0;

  @override
  void initState() {
    super.initState();
    if (_offline) {
      final earliest = _earliestOneSession(
        widget.store,
        widget.coach,
        preferredSlot: widget.presetSlot,
      );
      _sessionDate = earliest?.date;
      _sessionSlot = earliest?.slot;
    }
  }

  void _enroll() {
    if (_offline && widget.presetSlot == null && !_oneSession) {
      setState(
        () => _error = 'Pick your gym-visit slot first — Offline Training needs the slot your trainer visits your gym.',
      );
      return;
    }
    if (_offline && _oneSession) {
      if (_sessionDate == null || _sessionSlot == null) {
        // No slots in 30 days: enroll, trainer schedules (prototype).
        widget.onContinue(
          _selected,
          slotDate: _firstSessionDate(widget.coach),
          slot: widget.presetSlot,
        );
        return;
      }
      if (!_oneSessionAvailable(
        widget.store,
        widget.coach,
        _sessionDate!,
        _sessionSlot!,
      )) {
        setState(
          () => _error = 'That date and slot was just booked. Choose another available slot.',
        );
        return;
      }
      widget.onContinue(_selected, slotDate: _sessionDate, slot: _sessionSlot);
      return;
    }
    widget.onContinue(
      _selected,
      slotDate: widget.presetDate,
      slot: widget.presetSlot,
    );
  }

  String _saveLine(int i) {
    final off = _durationOff(i);
    if (off > 0) {
      return 'Save $off% · ${inr(_gross(widget.mode, i) - _price(widget.mode, i))}';
    }
    final months = _durationMonths(i);
    if (months > 1) {
      final monthly = Catalogue.monthlyBase(widget.mode);
      final pct = ((1 - _price(widget.mode, i) / (monthly * months)) * 100)
          .round();
      if (pct > 0) return 'Save $pct% vs monthly';
    }
    return _valueLine(widget.mode, i, short: true);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final coach = widget.coach;
    final gym = _gymName(store);
    final reviews = _reviewsFor(store, coach);
    final rating = _ratingAvg(store, coach);
    final sub = _offline
        ? _oneSession && _sessionDate != null && _sessionSlot != null
              ? '${fmtDate(_sessionDate!)} · $_sessionSlot · ${gym.isEmpty ? 'your gym' : gym}'
              : widget.presetSlot != null
              ? '${widget.presetSlot} · ${gym.isEmpty ? 'your gym' : gym}'
              : 'Offline Training · at your gym'
        : 'Online Training · no slot booking';
    final benefits = _offline && _oneSession
        ? [
            if (_sessionDate != null && _sessionSlot != null)
              '1 offline session at your gym · ${fmtDate(_sessionDate!)} · $_sessionSlot'
            else
              '1 offline session at your gym',
            '${coach.firstName} trains you in person at ${gym.isEmpty ? 'your gym' : gym}',
            'Chat, voice call & video call included',
            'Use within 30 days · trainer confirms your slot',
          ]
        : _offline
        ? [
            '${coach.firstName} visits your gym for your sessions',
            'Personalised workout plan + diet plan, meal by meal',
            'Chat, voice call & video call included',
            'Weekly progress monitoring & plan adjustments',
          ]
        : const [
            'Personalised workout plan + diet plan, meal by meal',
            'Chat, voice call & video call with your trainer',
            'Weekly progress monitoring & plan adjustments',
            'Online Training — no slot booking needed',
          ];
    final dates = _offline && _oneSession
        ? _oneSessionDates(store, coach)
        : const <({String date, int available, bool dayOff})>[];
    final noSlots =
        _offline && _oneSession && dates.every((d) => d.available == 0);
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 128),
      children: [
        _backHeader(title: 'Choose Package', onBack: widget.onBack),
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Row(
            children: [
              Avatar(coach.name, size: 48),
              const SizedBox(width: FFDesign.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            coach.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _t(FFDesign.textBody, FontWeight.w800),
                          ),
                        ),
                        if (coach.isTest) ...[
                          const SizedBox(width: FFDesign.spaceSm),
                          _testBadge(),
                        ],
                      ],
                    ),
                    Text(
                      '$sub${reviews.isNotEmpty ? ' · ${rating.toStringAsFixed(1)} rating' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _t(
                        FFDesign.textBody,
                        FontWeight.w400,
                        color: FFColors.muted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              if (_offline &&
                  widget.presetSlot != null &&
                  !_oneSession &&
                  widget.onChangeSlot != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onChangeSlot,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    child: Text(
                      'Change',
                      style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.accent2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (_offline && widget.presetSlot == null && !_oneSession) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Container(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: const Color(0xFF451A03).withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
              border: Border.all(color: const Color(0xFF92400E)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pick your gym-visit slot first.',
                  style: _t(FFDesign.textBody, FontWeight.w800, color: FFColors.warningSoft),
                ),
                const SizedBox(height: FFDesign.spaceXs),
                Text(
                  '${coach.name} visits your gym — choose your slot, then your package.',
                  style: _t(
                    FFDesign.textBody,
                    FontWeight.w400,
                    color: FFColors.muted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: FFDesign.spaceMd),
                _ghost(
                  'Choose your slot',
                  widget.onChangeSlot ?? widget.onBack,
                ),
              ],
            ),
          ),
        ],
        if (_error.isNotEmpty) ...[
          const SizedBox(height: FFDesign.spaceMd),
          Text(
            _error,
            style: _t(
              FFDesign.textBody,
              FontWeight.w700,
              color: FFColors.danger,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: FFDesign.spaceMd),
        for (var i = 0; i < Catalogue.durations.length; i++) ...[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _selected = i;
              _error = '';
            }),
            child: Container(
              padding: const EdgeInsets.all(FFDesign.cardPadding),
              decoration: BoxDecoration(
                color: _selected == i ? FFColors.accentSoft : FFColors.surface,
                borderRadius: BorderRadius.circular(FFDesign.cardRadius),
                border: Border.all(
                  color: _selected == i ? FFColors.accent : FFColors.border,
                  width: _selected == i ? 1.5 : 1,
                ),
              ),
              child: Stack(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _selected == i
                              ? FFColors.accent
                              : Colors.transparent,
                          border: Border.all(
                            color: _selected == i
                                ? FFColors.accent
                                : FFColors.border,
                          ),
                        ),
                        child: _selected == i
                            ? const Icon(
                                LucideIcons.check,
                                size: FFDesign.iconSm,
                                color: FFColors.onAccent,
                              )
                            : null,
                      ),
                      const SizedBox(width: FFDesign.spaceMd),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _durationLabel(i),
                              style: _t(FFDesign.textBody, FontWeight.w800),
                            ),
                            Text(
                              _offline && i == 0
                                  ? 'Pick your date & available slot'
                                  : _packageMeta[i].tagline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _t(
                                FFDesign.textCaption,
                                FontWeight.w600,
                                color: FFColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: FFDesign.spaceSm),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (_durationOff(i) > 0)
                            Text(
                              inr(_gross(widget.mode, i)),
                              style:
                                  _t(
                                    FFDesign.textCaption,
                                    FontWeight.w600,
                                    color: FFColors.muted,
                                  ).copyWith(
                                    decoration: TextDecoration.lineThrough,
                                  ),
                            ),
                          Text(
                            inr(_price(widget.mode, i)),
                            style: _t(FFDesign.textSection, FontWeight.w800, height: 1.2),
                          ),
                          Text(
                            _saveLine(i),
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w800,
                              color: FFColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (i == 3)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: FFColors.accent,
                          borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                        ),
                        child: Text(
                          'RECOMMENDED',
                          style: _t(
                            FFDesign.textCaption,
                            FontWeight.w800,
                            color: FFColors.onAccent,
                            ls: 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
        ],
        if (_offline && _oneSession) ...[
          Container(
            padding: const EdgeInsets.all(FFDesign.cardPadding),
            decoration: BoxDecoration(
              color: FFColors.surface,
              borderRadius: BorderRadius.circular(FFDesign.cardRadius),
              border: Border.all(color: FFColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.calendarDays,
                      size: FFDesign.iconMd,
                      color: FFColors.accent,
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Expanded(
                      child: Text(
                        'Pick date & slot',
                        style: _t(FFDesign.textBody, FontWeight.w800),
                      ),
                    ),
                    Text(
                      gym.isEmpty ? 'Your gym' : gym,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(FFDesign.textCaption, FontWeight.w700, color: FFColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: FFDesign.spaceMd),
                if (noSlots)
                  Text(
                    'No available slots in the next 30 days. Enroll and ${coach.firstName} will schedule your session with you.',
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w400,
                      color: FFColors.muted,
                      height: 1.45,
                    ),
                  )
                else ...[
                  GridView.count(
                    crossAxisCount: 7,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 4,
                    childAspectRatio: 0.72,
                    children: [
                      for (final d in dates)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: d.available == 0
                              ? null
                              : () => setState(() {
                                  _sessionDate = d.date;
                                  final options = _oneSessionOptions(
                                    store,
                                    coach,
                                    d.date,
                                  ).where((o) => o.available).toList();
                                  if (!options.any(
                                    (o) => o.slot == _sessionSlot,
                                  )) {
                                    _sessionSlot = options.isEmpty
                                        ? null
                                        : options.first.slot;
                                  }
                                  _error = '';
                                }),
                          child: Opacity(
                            opacity: d.available == 0 ? 0.35 : 1,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  daysShort[parseKey(d.date).weekday - 1],
                                  style: _t(
                                    FFDesign.textCaption,
                                    FontWeight.w800,
                                    color: FFColors.muted,
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceXs),
                                Container(
                                  width: 32,
                                  height: 32,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _sessionDate == d.date
                                        ? FFColors.accent
                                        : FFColors.surface2,
                                    border: Border.all(
                                      color: _sessionDate == d.date
                                          ? FFColors.accent
                                          : FFColors.border,
                                    ),
                                  ),
                                  child: Text(
                                    '${parseKey(d.date).day}',
                                    style: _t(
                                      FFDesign.textBody,
                                      FontWeight.w800,
                                      color: _sessionDate == d.date
                                          ? FFColors.onAccent
                                          : FFColors.text,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: FFDesign.spaceXs),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: d.available > 0
                                        ? FFColors.accent
                                        : Colors.transparent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (_sessionDate != null) ...[
                    const SizedBox(height: FFDesign.spaceMd),
                    Text(
                      '${fmtDate(_sessionDate!)} · ${_oneSessionOptions(store, coach, _sessionDate!).where((o) => o.available).length} available slot${_oneSessionOptions(store, coach, _sessionDate!).where((o) => o.available).length == 1 ? '' : 's'}',
                      style: _t(FFDesign.textBody, FontWeight.w800),
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 2.4,
                      children: [
                        for (final option in _oneSessionOptions(
                          store,
                          coach,
                          _sessionDate!,
                        ))
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: option.available
                                ? () => setState(() {
                                    _sessionSlot = option.slot;
                                    _error = '';
                                  })
                                : null,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: !option.available
                                    ? FFColors.surface2
                                    : _sessionSlot == option.slot
                                    ? FFColors.accentSoft
                                    : FFColors.surface,
                                borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                                border: Border.all(
                                  color: _sessionSlot == option.slot
                                      ? FFColors.accent
                                      : FFColors.border,
                                ),
                              ),
                              child: Text(
                                option.slot,
                                maxLines: 1,
                                style:
                                    _t(
                                      FFDesign.textBody,
                                      FontWeight.w800,
                                      color: !option.available
                                          ? FFColors.muted
                                          : _sessionSlot == option.slot
                                          ? FFColors.accent2
                                          : FFColors.text,
                                    ).copyWith(
                                      decoration: option.available
                                          ? null
                                          : TextDecoration.lineThrough,
                                    ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (_sessionSlot != null) ...[
                      const SizedBox(height: FFDesign.spaceMd),
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.check,
                            size: FFDesign.iconSm,
                            color: FFColors.accent,
                          ),
                          const SizedBox(width: FFDesign.spaceSm),
                          Expanded(
                            child: Text(
                              '${fmtDate(_sessionDate!)} · $_sessionSlot · at ${gym.isEmpty ? 'your gym' : gym}',
                              style: _t(
                                FFDesign.textBody,
                                FontWeight.w800,
                                color: FFColors.accent2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: FFDesign.spaceMd),
        ],
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('What you get', style: _t(FFDesign.textBody, FontWeight.w800)),
              const SizedBox(height: FFDesign.spaceSm),
              for (final b in benefits) _checkRow(b, size: FFDesign.textBody),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          padding: const EdgeInsets.all(FFDesign.cardPadding),
          decoration: BoxDecoration(
            color: FFColors.surface,
            borderRadius: BorderRadius.circular(FFDesign.cardRadius),
            border: Border.all(color: FFColors.border),
          ),
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: _lime(
                  'Enroll ${_durationLabel(_selected)} · ${inr(_price(widget.mode, _selected))}',
                  _enroll,
                  icon: LucideIcons.arrowRight,
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Text(
                'Test payment · no real money charged · free cancellation up to 12 hrs before a session',
                textAlign: TextAlign.center,
                style: _t(
                  FFDesign.textCaption,
                  FontWeight.w600,
                  color: FFColors.muted,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        if (_isEnrolled(store, coach))
          _contactButtons(context, store, coach: coach)
        else
          SizedBox(
            width: double.infinity,
            child: _ghost(
              'Chat · Ask doubts',
              () => _openChat(context, store, 'enquiry', coach),
              icon: LucideIcons.messageCircle,
            ),
          ),
        const SizedBox(height: FFDesign.spaceMd),
        SizedBox(
          width: double.infinity,
          child: _ghost('View Profile', widget.onProfile),
        ),
      ],
    );
  }
}

/// Test payment sheet: enrollment, session booking and enrolled
/// chat are committed together on success.
void _showPaymentSheet(
  BuildContext context, {
  required FFStore store,
  required _Plan plan,
  _Coach coach = _realCoach,
  required String mode,
  required int durationIdx,
  required String? slotDate,
  required String? slot,
  required VoidCallback onDone,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: FFColors.sheet,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(FFDesign.sheetRadius)),
    ),
    builder: (_) => _PaymentSheet(
      store: store,
      plan: plan,
      coach: coach,
      mode: mode,
      durationIdx: durationIdx,
      slotDate: slotDate,
      slot: slot,
      onDone: onDone,
    ),
  );
}

class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({
    required this.store,
    required this.plan,
    required this.coach,
    required this.mode,
    required this.durationIdx,
    required this.slotDate,
    required this.slot,
    required this.onDone,
  });
  final FFStore store;
  final _Plan plan;
  final _Coach coach;
  final String mode;
  final int durationIdx;
  final String? slotDate;
  final String? slot;
  final VoidCallback onDone;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  _Coach get coach => widget.coach;
  String _step = 'form'; // form | processing | success | failed
  String _error = '';
  String _failReason = '';
  String _txn = '';
  bool _committed = false;
  Timer? _timer;

  int get _amount => _price(widget.mode, widget.durationIdx);
  int get _grossAmount => _gross(widget.mode, widget.durationIdx);
  int get _off => _durationOff(widget.durationIdx);
  bool get _offline => widget.mode == 'offline';
  bool get _slotMissing => _offline && widget.slot == null;
  String get _title =>
      '${_offline ? 'Offline' : 'Online'} Training — ${_durationLabel(widget.durationIdx)} · ${coach.name}';

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _refCode(String prefix) {
    final stamp = DateTime.now().millisecondsSinceEpoch
        .toRadixString(36)
        .toUpperCase();
    final rand = math.Random()
        .nextInt(1296)
        .toRadixString(36)
        .toUpperCase()
        .padLeft(2, '0');
    return '$prefix-$stamp$rand';
  }

  void _commit(String ref) {
    if (_committed) return;
    _committed = true;
    final store = widget.store;
    final phone = store.phone ?? '';
    final start = todayKey();
    final expiry = _addDays(start, _cycleDays[widget.durationIdx]);
    const method = 'Test payment';
    const gateway = 'FitFreaker Test Gateway';
    final oneSession = widget.durationIdx == 0;
    const packageKeys = [
      '1-session',
      '1-month',
      '3-months',
      '6-months',
      '1-year',
    ];
    // Online 1 Session auto-assigns the earliest free slot; offline
    // uses the date+slot the user picked in Choose Package.
    final auto = !_offline && oneSession
        ? _earliestOneSession(store, coach)
        : null;
    final bookingDate = _offline ? widget.slotDate : auto?.date;
    final bookingSlot = _offline ? widget.slot : auto?.slot;
    store.addTo('enrollments', <String, dynamic>{
      'id': ref,
      'clientPhone': phone,
      'ownerKey': phone,
      'clientKey': phone,
      'trainerId': coach.id,
      'trainerName': coach.name,
      if (coach.isTest) 'isTestDummy': true,
      'planTitle': _title,
      'planKey': widget.plan.key,
      'category': widget.plan.title,
      'mode': widget.mode,
      'service': widget.mode,
      'package': _durationLabel(widget.durationIdx),
      'packageKey': packageKeys[widget.durationIdx],
      'durationLabel': _durationLabel(widget.durationIdx),
      'price': _amount,
      'basePrice': _grossAmount,
      'discountPct': _off,
      'cycleDays': _cycleDays[widget.durationIdx],
      'start': start,
      'date': start,
      'expiry': expiry,
      'status': 'active',
      'paymentStatus': 'paid',
      'payment': 'test-mode',
      'method': method,
      'ref': ref,
      'gateway': gateway,
      'testMode': true,
      'slotDate': bookingDate,
      'slotTime': bookingSlot,
      'slot': bookingSlot,
      'gymName': _offline ? _gymName(store) : '',
      'gymAddress': _offline ? _gymAddress(store) : '',
      'gymLat': _offline ? _gymLat(store) : null,
      'gymLng': _offline ? _gymLng(store) : null,
    });
    store.addTo('payments', <String, dynamic>{
      'clientPhone': phone,
      'clientName': store.myName,
      'trainerId': coach.id,
      'trainerName': coach.name,
      if (coach.isTest) 'isTestDummy': true,
      'amount': _amount,
      'date': start,
      'note':
          'Subscription: $_title · ${widget.mode} training'
          '${widget.slot != null ? ' · slot ${widget.slot}' : ''}',
      'status': 'paid',
      'method': method,
      'ref': ref,
      'gateway': gateway,
      'testMode': true,
    });
    if (bookingSlot != null) {
      store.addTo('bookings', <String, dynamic>{
        'ref': _refCode('FFB'),
        'clientPhone': phone,
        'ownerKey': phone,
        'trainerId': coach.id,
        'trainerName': coach.name,
        if (coach.isTest) 'isTestDummy': true,
        'mode': widget.mode,
        'service': widget.mode,
        'sessionType': oneSession ? 'purchased-1-session' : 'daily-workout',
        'userSelectedSlot': _offline && oneSession,
        'autoAssigned': !_offline && oneSession,
        'date': bookingDate ?? start,
        'slot': bookingSlot,
        'time': bookingSlot,
        'gymName': _offline ? _gymName(store) : '',
        'gymAddress': _offline ? _gymAddress(store) : '',
        'gymLat': _offline ? _gymLat(store) : null,
        'gymLng': _offline ? _gymLng(store) : null,
        'amount': 0,
        'total': 0,
        'includedInPackage': true,
        'packageTitle': _title,
        'status': 'pending',
        'paymentStatus': 'paid',
        'paymentMethod': method,
        'paymentRef': ref,
        'gateway': gateway,
        'history': <dynamic>[
          oneSession
              ? 'Purchased 1 session · ${fmtDate(bookingDate ?? start)} · '
                    '$bookingSlot · ${_offline ? 'date & slot selected by client' : 'auto-assigned'} · '
                    'included in package — awaiting coach confirmation'
              : 'Daily workout session · hired via test gateway · $_title · '
                    'regular slot $bookingSlot (offline) · first session '
                    '${fmtDate(bookingDate ?? start)} included in package '
                    '— awaiting coach confirmation',
        ],
      });
    }
    final chat = _chatFor(store, coach, 'enrolled');
    final messages = chat['messages'];
    final systemMessage = <String, dynamic>{
      'from': 'client',
      'fromRole': 'user',
      'system': true,
      'text': oneSession && bookingSlot != null
          ? '1 session booked with ${coach.name} · ${fmtDate(bookingDate ?? start)} · '
                '$bookingSlot · ${_offline ? 'at your gym' : 'online'} · payment successful $ref'
          : oneSession
          ? 'Enrolled with ${coach.name} · $_title · your trainer will schedule '
                'your session with you · payment successful $ref'
          : _offline
          ? 'Enrolled with ${coach.name} · $_title · Offline Training '
                'at your gym · slot ${widget.slot} · payment successful $ref'
          : 'Enrolled with ${coach.name} · $_title · Online Training '
                '· no slot booking needed · payment successful $ref',
      'ts': DateTime.now().toIso8601String(),
      'at': DateTime.now().toIso8601String(),
      'read': false,
    };
    if (messages is List) {
      messages.add(systemMessage);
    } else {
      chat['messages'] = <dynamic>[systemMessage];
    }
    // Prototype notifications: member receipt + trainer schedule/assign.
    ffAddNotification(
      store,
      toRole: 'user',
      toClientPhone: phone,
      title: "Payment successful — you're enrolled",
      body: oneSession && bookingSlot != null
          ? 'Your 1 session with ${coach.name} is booked for '
                '${fmtDate(bookingDate ?? start)} · $bookingSlot · '
                '${_offline ? 'at your gym' : 'online'} · ${inr(_amount)} · receipt $ref. '
                'Chat, call and video are unlocked.'
          : oneSession
          ? '$_title · ${inr(_amount)} · receipt $ref. No slot was free in the '
                'next 30 days — ${coach.name} will schedule your session with you on chat.'
          : '$_title · ${_offline ? 'Offline Training at your gym' : 'Online Training'} · '
                '${inr(_amount)} · active till ${fmtDate(expiry)} · receipt $ref. '
                'Chat, call and video are unlocked — your trainer assigns your workout + diet plan.',
      kind: 'payments',
    );
    ffAddNotification(
      store,
      toRole: 'trainer',
      toClientPhone: phone,
      title: 'New member enrolled — schedule & assign plans',
      body: oneSession && bookingSlot != null
          ? '${store.myName} purchased 1 session · ${fmtDate(bookingDate ?? start)} · '
                '$bookingSlot · ${_offline ? 'at their gym ${_gymName(store)}' : 'online'} — '
                'please confirm the session.'
          : oneSession
          ? '${store.myName} purchased 1 session but no slot was free — '
                'please schedule it with them on chat.'
          : _offline
          ? '${store.myName} · $_title · Offline Training at '
                '${_gymName(store).isNotEmpty ? _gymName(store) : 'their gym'} · slot ${widget.slot} · '
                'first session ${fmtDate(widget.slotDate ?? start)}. They moved from Enquiries to '
                'Enrolled clients — please schedule sessions and assign their workout and diet plan.'
          : '${store.myName} · $_title · Online Training (no slot booking). They moved from '
                'Enquiries to Enrolled clients — please schedule training with them on chat and '
                'assign their workout and diet plan.',
      kind: 'payments',
    );
    store.save();
  }

  void _pay({bool simulateFail = false}) {
    if (_amount <= 0) {
      setState(
        () => _error = 'Amount is not set for this item. Ask the professional/Admin to set the price first.',
      );
      return;
    }
    if (_slotMissing) {
      setState(
        () => _error =
            'Pick your gym-visit slot first — Offline Training needs the '
            'slot your trainer visits your gym.',
      );
      return;
    }
    if (_offline &&
        widget.durationIdx == 0 &&
        widget.slotDate != null &&
        widget.slot != null &&
        !_oneSessionAvailable(
          widget.store,
          coach,
          widget.slotDate!,
          widget.slot!,
        )) {
      setState(
        () => _error = 'That date and slot was just booked. Go back and choose another available slot.',
      );
      return;
    }
    final ref = _refCode('FFPAY');
    setState(() {
      _error = '';
      _txn = ref;
      _step = 'processing';
    });
    _timer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      if (simulateFail) {
        setState(() {
          _failReason = 'The test payment was declined. No amount was charged.';
          _step = 'failed';
        });
      } else {
        _commit(ref);
        setState(() => _step = 'success');
      }
    });
  }

  void _close() {
    Navigator.pop(context);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (mq.size.height - mq.viewInsets.bottom) * 0.92,
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(16, 10, 16, 20 + mq.viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 6,
                  decoration: BoxDecoration(
                    color: FFColors.border,
                    borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Payment',
                      style: _t(FFDesign.textTitle, FontWeight.w800, ls: -0.3),
                    ),
                  ),
                  GestureDetector(
                    onTap: _step == 'processing'
                        ? null
                        : () => Navigator.pop(context),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: FFColors.surface2,
                        shape: BoxShape.circle,
                        border: Border.all(color: FFColors.border),
                      ),
                      child: const Icon(
                        LucideIcons.x,
                        size: FFDesign.iconMd,
                        color: FFColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: FFDesign.spaceMd),
              FFCard(
                padding: const EdgeInsets.all(FFDesign.cardPadding),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(FFDesign.radiusInner),
                      child: Image.asset(
                        'assets/brand/logo.jpg',
                        width: 44,
                        height: 44,
                        cacheWidth: 132,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceMd),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'FitFreaker Payment',
                            style: _t(FFDesign.textBody, FontWeight.w800),
                          ),
                          Text(
                            'Test mode — no real money is charged. Live gateway connects at launch.',
                            style: _t(
                              FFDesign.textCaption,
                              FontWeight.w400,
                              color: FFColors.muted,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: FFDesign.spaceSm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: FFColors.warning,
                        borderRadius: BorderRadius.circular(FFDesign.radiusPill),
                      ),
                      child: Text(
                        'TEST MODE',
                        style: _t(FFDesign.textCaption, FontWeight.w800, color: Colors.black),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              FFCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            _title,
                            style: _t(FFDesign.textBody, FontWeight.w700, height: 1.4),
                          ),
                        ),
                        const SizedBox(width: FFDesign.spaceMd),
                        Text(inr(_amount), style: _t(FFDesign.textSection, FontWeight.w800)),
                      ],
                    ),
                    const SizedBox(height: FFDesign.spaceSm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        widget.slot != null
                            ? 'Offline Training · trainer visits '
                                  '${_gymName(widget.store).isNotEmpty ? _gymName(widget.store) : 'your gym'}'
                                  ' · ${fmtDate(widget.slotDate ?? todayKey())} · ${widget.slot}'
                            : 'Online Training · no slot booking required',
                        style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted),
                      ),
                    ),
                    const SizedBox(height: FFDesign.spaceMd),
                    _row('Base price', inr(_grossAmount), FFColors.muted),
                    if (_off > 0)
                      _row(
                        'Package discount $_off%',
                        '− ${inr(_grossAmount - _amount)}',
                        FFColors.accent,
                      ),
                    const Divider(height: 12),
                    _row(
                      'Total payable',
                      inr(_amount),
                      FFColors.text,
                      bold: true,
                    ),
                  ],
                ),
              ),
              if (_slotMissing && _step == 'form') ...[
                const SizedBox(height: FFDesign.spaceMd),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: FFColors.warningBg,
                    borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
                    border: Border.all(
                      color: FFColors.warning.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    'Pick your gym-visit slot first — for Offline '
                    'Training your trainer needs your slot to visit your gym.',
                    style: _t(
                      FFDesign.textBody,
                      FontWeight.w700,
                      color: FFColors.warningPale,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: FFDesign.spaceMd),
              if (_step == 'processing') _processing(),
              if (_step == 'success') _success(),
              if (_step == 'failed') _failed(),
              if (_step == 'form') _form(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, Color color, {bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: _t(
                  FFDesign.textBody,
                  bold ? FontWeight.w800 : FontWeight.w400,
                  color: color,
                ),
              ),
            ),
            Text(
              value,
              style: _t(
                FFDesign.textBody,
                bold ? FontWeight.w800 : FontWeight.w400,
                color: color,
              ),
            ),
          ],
        ),
      );

  Widget _form() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.shieldCheck,
              size: FFDesign.iconSm,
              color: FFColors.accent,
            ),
          ),
          const SizedBox(width: FFDesign.spaceSm),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: _t(
                  FFDesign.textBody,
                  FontWeight.w400,
                  color: FFColors.muted,
                  height: 1.55,
                ),
                children: const [
                  TextSpan(text: 'This is a '),
                  TextSpan(
                    text: 'test payment',
                    style: TextStyle(
                      color: FFColors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(
                    text:
                        ' — no real money is charged and no card or UPI details are '
                        'asked for. Your receipt is saved in Account → Payments. '
                        'Live payments connect at launch.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      if (_error.isNotEmpty) ...[
        const SizedBox(height: FFDesign.spaceMd),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
          decoration: BoxDecoration(
            color: FFColors.dangerBg,
            borderRadius: BorderRadius.circular(FFDesign.fieldRadius),
            border: Border.all(color: FFColors.dangerBorder),
          ),
          child: Text(
            _error,
            style: _t(
              FFDesign.textBody,
              FontWeight.w700,
              color: FFColors.dangerSoft,
              height: 1.45,
            ),
          ),
        ),
      ],
      const SizedBox(height: FFDesign.spaceMd),
      SizedBox(
        width: double.infinity,
        child: _lime(
          'Pay ${inr(_amount)} · Test payment',
          _slotMissing ? null : () => _pay(),
          fontSize: FFDesign.buttonFontSize,
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Cancel payment',
                style: _t(FFDesign.textBody, FontWeight.w700, color: FFColors.muted),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _pay(simulateFail: true),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Simulate failed payment',
                style: _t(FFDesign.textBody, FontWeight.w700, color: FFColors.muted),
              ),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _processing() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        const SizedBox(
          width: 40,
          height: 40,
          child: CircularProgressIndicator(
            color: FFColors.accent,
            strokeWidth: 3,
          ),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text('Processing payment…', style: _t(FFDesign.textBody, FontWeight.w800)),
        const SizedBox(height: FFDesign.spaceSm),
        Text(
          'Test payment · ${inr(_amount)} · no real money moves.\n'
          'Do not press back or close this screen.',
          textAlign: TextAlign.center,
          style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted, height: 1.5),
        ),
        const SizedBox(height: FFDesign.spaceMd),
        Text(
          'Transaction $_txn',
          style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted),
        ),
      ],
    ),
  );

  Widget _success() => Column(
    children: [
      const Icon(LucideIcons.circleCheck, size: 72, color: FFColors.accent),
      const SizedBox(height: FFDesign.spaceMd),
      Text('Payment successful', style: _t(FFDesign.textBody, FontWeight.w800)),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        '${inr(_amount)} test payment complete — no real money was charged.',
        textAlign: TextAlign.center,
        style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      FFCard(
        padding: const EdgeInsets.symmetric(horizontal: FFDesign.cardPadding, vertical: FFDesign.cardPadding),
        child: Column(
          children: [
            _row('Transaction ID', _txn, FFColors.text, bold: true),
            _row('Status', 'SUCCESS (test mode)', FFColors.accent, bold: true),
            _row('Amount', inr(_amount), FFColors.text, bold: true),
            _row(
              'Enrolled trainer',
              '${coach.name}${coach.isTest ? ' (TEST)' : ''}',
              FFColors.text,
              bold: true,
            ),
            _row(
              'Training mode',
              _offline ? 'Offline · at your gym' : 'Online · no slot booking',
              FFColors.text,
              bold: true,
            ),
            if (widget.slot != null)
              _row(
                widget.durationIdx == 0 ? 'Your session' : 'Your slot',
                widget.durationIdx == 0
                    ? '${fmtDate(widget.slotDate ?? todayKey())} · ${widget.slot}'
                    : widget.slot!,
                FFColors.text,
                bold: true,
              ),
          ],
        ),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Text(
        'Enrolled with ${coach.name}. Call and video are unlocked; '
        'your plans are on the way.',
        textAlign: TextAlign.center,
        style: _t(FFDesign.textBody, FontWeight.w600, height: 1.45),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      _contactButtons(
        context,
        widget.store,
        coach: coach,
        before: () {
          final nav = Navigator.of(context);
          final chat = _chatFor(widget.store, coach, 'enrolled');
          widget.store.save();
          nav.pop();
          widget.onDone();
          nav.push(
            MaterialPageRoute(
              builder: (_) => ChatThreadPage(store: widget.store, chat: chat),
            ),
          );
        },
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Row(
        children: [
          Expanded(child: _ghost('View receipt', _close)),
          const SizedBox(width: FFDesign.spaceSm),
          Expanded(child: _lime('Go to Home', _close)),
        ],
      ),
    ],
  );

  Widget _failed() => Column(
    children: [
      Container(
        width: 72,
        height: 72,
        decoration: const BoxDecoration(
          color: FFColors.dangerBg,
          shape: BoxShape.circle,
        ),
        child: const Icon(LucideIcons.x, size: 40, color: FFColors.danger),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Text('Payment did not go through', style: _t(FFDesign.textBody, FontWeight.w800)),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        _failReason,
        textAlign: TextAlign.center,
        style: _t(FFDesign.textBody, FontWeight.w400, color: FFColors.muted),
      ),
      const SizedBox(height: FFDesign.spaceSm),
      Text(
        'Transaction $_txn · No amount was charged (test mode).',
        textAlign: TextAlign.center,
        style: _t(FFDesign.textCaption, FontWeight.w400, color: FFColors.muted),
      ),
      const SizedBox(height: FFDesign.spaceMd),
      Row(
        children: [
          Expanded(child: _ghost('Cancel', () => Navigator.pop(context))),
          const SizedBox(width: FFDesign.spaceSm),
          Expanded(
            child: _lime(
              'Try again',
              () => setState(() {
                _step = 'form';
                _error = '';
              }),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Standalone coach profile page (chat banner: Reviews &
/// transformations / Enroll now). Same screens as the Coach tab,
/// opened straight on the coach; back returns to chat.
class CoachDetailPage extends StatelessWidget {
  const CoachDetailPage({
    super.key,
    required this.store,
    required this.coachId,
    this.profileTab,
    this.mode,
    this.screen,
  });
  final FFStore store;
  final String coachId;
  final String? profileTab;
  final String? mode;
  final String? screen;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FFBackground(
        child: SafeArea(
          bottom: false,
          child: CoachTab(
            store: store,
            onChat: () {},
            initialCoachId: coachId,
            initialProfileTab: profileTab,
            initialMode: mode,
            initialScreen: screen,
          ),
        ),
      ),
    );
  }
}
