/// FitFreaker UX writing system — one friendly coach voice for the
/// Client and Trainer apps (Mahesh, 2027-01-01).
///
/// Rules baked in here:
/// - Simple English, short sentences, positive — never guilt.
/// - Personalise with real data only (name, goal, plan, actual
///   activity). Unknown values fall back gracefully; nothing is
///   invented (no fake streaks, meals, calories or achievements).
/// - No emojis anywhere in app UI or notification text (standing
///   rule: "Never use emojis in my app").
/// - Copy is sized for its container: titles stay short, bodies fit
///   a lock-screen notification, button labels are 1–3 words.
/// - Variations rotate deterministically by day so the same message
///   never repeats two days in a row, without random surprises in
///   tests.

/// First name only — "Maramreddy Mahesh" -> "Mahesh" is wrong, so we
/// take the first token as written; empty/TEST names fall back.
String ffFirstName(String? name) {
  final n = (name ?? '').trim();
  if (n.isEmpty || n.toLowerCase().startsWith('test')) return '';
  final first = n.split(RegExp(r'\s+')).first;
  // A single very long token would overflow greeting rows.
  return first.length > 14 ? '' : first;
}

String _withName(String template, String name) => name.isEmpty
    ? template
          .replaceAll(', {name}', '')
          .replaceAll('{name}, ', '')
          .replaceAll('{name} ', '')
          .replaceAll('{name}', 'there')
    : template.replaceAll('{name}', name);

/// Deterministic daily rotation: same day -> same variant (stable
/// across resyncs), next day -> next variant.
int ffVariantIndex(DateTime day, int count, {int salt = 0}) {
  if (count <= 1) return 0;
  final epochDay = DateTime(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime(2026, 1, 1)).inDays;
  return (epochDay + salt) % count;
}

String _pick(
  List<String> variants,
  DateTime day,
  String name, {
  int salt = 0,
}) =>
    _withName(variants[ffVariantIndex(day, variants.length, salt: salt)], name);

// ---------------------------------------------------------------------
// In-app microcopy
// ---------------------------------------------------------------------

/// Time-aware greeting for Home headers. [goal] is the user's real
/// goal text when known (e.g. "Lose fat"); kept short.
String ffGreeting(
  DateTime now,
  String? name, {
  String goal = '',
  bool trainer = false,
}) {
  final first = ffFirstName(name);
  final part = now.hour < 12
      ? 'Good morning'
      : now.hour < 17
      ? 'Good afternoon'
      : 'Good evening';
  final hello = first.isEmpty ? part : '$part, $first';
  if (trainer) return '$hello. Your clients are counting on you.';
  final g = goal.trim();
  if (g.isNotEmpty && g.length <= 24 && !g.toLowerCase().startsWith('test')) {
    return '$hello. One step closer to: $g.';
  }
  return '$hello. Ready to get stronger?';
}

class FFCopy {
  const FFCopy._();

  // Empty states — say what is missing + the one next step.
  static const noWorkoutToday =
      'No workout planned today. Enjoy your recovery.';
  static const noWorkoutPlan =
      'No workout plan yet. Create one, or hire a coach to build it for you.';
  static const noDietPlan =
      'No diet plan yet. Create one, or let a coach plan your meals.';
  static const noMealsLogged = 'Nothing logged yet. Tap a meal after you eat.';
  static const noReports =
      'No reports yet. Add one and we will explain it simply.';
  static const noChats = 'No chats yet. Say hello to a coach to get started.';
  static const noClients = 'No clients yet. They appear here once they enroll.';
  static const noBookings =
      'No sessions booked. New bookings will show up here.';
  static const noReviews = 'No reviews yet. Great coaching earns them.';
  static const noNotifications =
      'All quiet here. Updates will land in this list.';
  static const noResults = 'Nothing matches that. Try a different search.';
  static const noFavourites =
      'No favourites yet. Tap the heart on any exercise to save it.';

  // Success — celebrate briefly, name what happened.
  static const workoutDone = 'Another workout in the books. Great job.';
  static const mealLogged = 'Meal logged. Your body thanks you.';
  static const reportAdded =
      'Your report is in. Let us understand your progress.';
  static const planAssigned = 'Plan assigned. Your client can see it now.';
  static const saved = 'Saved. All set.';
  static const sent = 'Sent.';

  // Errors — plain words, what to do next, no blame, no jargon.
  static const genericError = 'That did not work. Please try again.';
  static const offlineError =
      'You seem offline. Check your connection and try again.';
  static const loadError = 'We could not load this. Pull to retry.';
  static const otpWrong = 'That code does not match. Check it and try again.';
  static const phoneInvalid = 'Enter a valid 10-digit mobile number.';
  static const photoFailed = 'That photo could not be read. Try a clearer one.';
  static const paymentFailed =
      'Payment did not go through. No money was taken. Try again.';
  static const uploadFailed =
      'Upload did not finish. Check your connection and retry.';

  // Loading — short and calm.
  static const loading = 'Loading…';
  static const saving = 'Saving…';
  static const analysing = 'Reading your report…';
}

// ---------------------------------------------------------------------
// Notification copy engine
// ---------------------------------------------------------------------

enum FFNotifyKind {
  morning,
  workoutReminder,
  workoutMissed, // gentle, no guilt
  workoutDone,
  mealReminder,
  mealMissed,
  water,
  trainerAssignedWorkout,
  trainerAssignedDiet,
  trainerUpdatedPlan,
  trainerMessage,
  clientWorkoutDone,
  clientMealLogged,
  clientReport,
  clientAttention,
  progress,
  streak,
  birthday,
  newYear,
  festival,
  anniversary,
  sessionSoon,
  subscriptionExpiry,
  paymentDone,
  reportReady,
  weeklySummary,
  monthlySummary,
  inactivity,
  restDay,
  eodSummary,
}

class FFNotifyCopy {
  const FFNotifyCopy(this.title, this.body, this.route);
  final String title;
  final String body;

  /// In-app tab this notification opens (allowlisted in push_service).
  final String route;
}

/// Build personalised notification copy. Only pass values that are
/// real; empty strings fall back to clean generic wording.
FFNotifyCopy ffNotifyCopy(
  FFNotifyKind kind, {
  required DateTime day,
  String? name,
  String trainerName = '',
  String clientName = '',
  String workoutTitle = '',
  String mealTitle = '',
  String goal = '',
  int count = 0,
  int daysLeft = 0,
  String occasion = '',
  bool trainer = false,
}) {
  final first = ffFirstName(name);
  final coach = ffFirstName(trainerName);
  final client = ffFirstName(clientName);
  String pick(List<String> v, {int salt = 0}) =>
      _pick(v, day, first, salt: salt);

  switch (kind) {
    case FFNotifyKind.morning:
      return FFNotifyCopy(
        pick([
          'Good morning, {name}',
          'New day, {name}',
          'Rise and shine, {name}',
        ], salt: 1),
        trainer
            ? pick([
                'Your clients are counting on you. Check today\'s sessions.',
                'A fresh day to coach well. See which clients need you today.',
                'Small check-ins today. Big results for your clients.',
              ], salt: 2)
            : pick([
                'Your goals are not going to chase themselves. Let\'s go.',
                'New day, new strength. Ready to make today count?',
                'Your future stronger self is cheering for you.',
                'Small steps today. Big transformation tomorrow.',
                goal.trim().isEmpty
                    ? 'One good choice at a time. You have got this.'
                    : 'One step closer to your goal today. You have got this.',
              ], salt: 2),
        trainer ? 'trainer-home' : 'home',
      );
    case FFNotifyKind.workoutReminder:
      final w = workoutTitle.trim();
      return FFNotifyCopy(
        w.isEmpty ? 'Workout time' : 'Today: $w',
        pick([
          'Hey {name}, your workout is waiting. Let\'s make those muscles happy.',
          'Time to switch from scrolling to sweating.',
          'Your muscles are waiting. Let\'s get moving.',
          'Show up for yourself today, {name}. Future you says thanks.',
        ], salt: 3),
        'workout',
      );
    case FFNotifyKind.workoutMissed:
      return FFNotifyCopy(
        'No stress, {name}'.replaceAll(
          '{name}',
          first.isEmpty ? 'champion' : first,
        ),
        pick([
          'Missed today? It happens. Tomorrow is a fresh chance.',
          'Rest is part of training too. We go again tomorrow.',
          'One missed day changes nothing. Consistency wins.',
        ], salt: 4),
        'workout',
      );
    case FFNotifyKind.workoutDone:
      return FFNotifyCopy(
        'Workout complete',
        pick([
          'Another workout in the books, {name}. Great job.',
          'Done and dusted. You have earned that post-workout smile.',
          'Boom. You just crushed that workout.',
        ], salt: 5),
        'workout',
      );
    case FFNotifyKind.mealReminder:
      final m = mealTitle.trim().isEmpty ? 'Your next meal' : mealTitle.trim();
      return FFNotifyCopy(
        '$m time',
        pick([
          'Your body is ready for some good fuel, {name}.',
          'Healthy food, happy mood. Time for your planned meal.',
          'Your muscles need their nutrition. Eat well.',
        ], salt: 6),
        'diet',
      );
    case FFNotifyKind.mealMissed:
      final m = mealTitle.trim().isEmpty ? 'Your meal' : mealTitle.trim();
      return FFNotifyCopy(
        '$m still pending',
        'Ate already? Tap to tick it off. Not yet? No rush, eat when ready.',
        'diet',
      );
    case FFNotifyKind.water:
      return FFNotifyCopy(
        'Water break',
        pick([
          'Even your muscles need hydration, {name}. Take a sip.',
          'A glass of water now keeps the energy up.',
          'Sip, sip. Your body runs better hydrated.',
        ], salt: 7),
        'diet',
      );
    case FFNotifyKind.trainerAssignedWorkout:
      return FFNotifyCopy(
        'New workout plan',
        coach.isEmpty
            ? 'Your trainer assigned a new workout plan. Ready for a challenge?'
            : '$coach assigned a new workout plan. Ready for a challenge?',
        'workout',
      );
    case FFNotifyKind.trainerAssignedDiet:
      return FFNotifyCopy(
        'New diet plan',
        coach.isEmpty
            ? 'New diet plan unlocked. Check out what is on your menu.'
            : '$coach set your new diet plan. Check out your menu.',
        'diet',
      );
    case FFNotifyKind.trainerUpdatedPlan:
      return FFNotifyCopy(
        'Plan updated',
        coach.isEmpty
            ? 'Your trainer updated your plan. Take a look.'
            : '$coach updated your plan. Take a look.',
        'workout',
      );
    case FFNotifyKind.trainerMessage:
      return FFNotifyCopy(
        coach.isEmpty ? 'New message' : 'Message from $coach',
        'Your trainer left you a message. Someone is cheering you on.',
        'chat',
      );
    case FFNotifyKind.clientWorkoutDone:
      return FFNotifyCopy(
        'Client workout done',
        client.isEmpty
            ? 'A client finished today\'s workout. A quick cheer goes far.'
            : '$client finished today\'s workout. A quick cheer goes far.',
        'trainer-clients',
      );
    case FFNotifyKind.clientMealLogged:
      return FFNotifyCopy(
        'Meal logged',
        client.isEmpty
            ? 'A client logged a meal. Take a quick look.'
            : '$client logged a meal. Take a quick look.',
        'trainer-clients',
      );
    case FFNotifyKind.clientReport:
      return FFNotifyCopy(
        'New health report',
        client.isEmpty
            ? 'A client added a health report. Review it when you can.'
            : '$client added a health report. Review it when you can.',
        'trainer-clients',
      );
    case FFNotifyKind.clientAttention:
      return FFNotifyCopy(
        'Client needs attention',
        client.isEmpty
            ? 'A client may need a check-in today.'
            : '$client may need a check-in today.',
        'trainer-clients',
      );
    case FFNotifyKind.progress:
      return FFNotifyCopy(
        'Progress alert',
        count > 0
            ? 'Amazing, ${first.isEmpty ? 'champion' : first}. That is $count workouts this week.'
            : pick([
                'You are getting closer to your goal, {name}. Keep going.',
                'Consistency looks good on you. Another milestone unlocked.',
              ], salt: 8),
        'progress',
      );
    case FFNotifyKind.streak:
      return FFNotifyCopy(
        count > 0 ? '$count-day streak' : 'Streak growing',
        'Your streak is growing, ${first.isEmpty ? 'champion' : first}. Keep that energy going.',
        'home',
      );
    case FFNotifyKind.birthday:
      return FFNotifyCopy(
        first.isEmpty ? 'Happy Birthday' : 'Happy Birthday, $first',
        'May your year be full of strength, happiness and amazing personal records.',
        trainer ? 'trainer-home' : 'home',
      );
    case FFNotifyKind.newYear:
      return FFNotifyCopy(
        first.isEmpty ? 'Happy New Year' : 'Happy New Year, $first',
        'New year, stronger you. Let\'s make this your healthiest chapter yet.',
        trainer ? 'trainer-home' : 'home',
      );
    case FFNotifyKind.festival:
      final f = occasion.trim().isEmpty ? 'the festival' : occasion.trim();
      return FFNotifyCopy(
        'Warm wishes',
        'Wishing you a happy and healthy $f, ${first.isEmpty ? 'champion' : first}.',
        trainer ? 'trainer-home' : 'home',
      );
    case FFNotifyKind.anniversary:
      return FFNotifyCopy(
        count > 0
            ? '$count ${count == 1 ? 'year' : 'years'} stronger'
            : 'Fitness anniversary',
        'Look how far you have come. Keep smashing those goals.',
        trainer ? 'trainer-home' : 'home',
      );
    case FFNotifyKind.sessionSoon:
      return FFNotifyCopy(
        'Session soon',
        trainer
            ? (client.isEmpty
                  ? 'Your session starts soon. Be ready to coach.'
                  : 'Your session with $client starts soon.')
            : pick([
                'Your session starts soon, {name}. Gym bag ready?',
                'Almost time. Warm up and show up strong.',
              ], salt: 9),
        trainer ? 'trainer-bookings' : 'coach',
      );
    case FFNotifyKind.subscriptionExpiry:
      return FFNotifyCopy(
        daysLeft <= 0
            ? 'Package ends today'
            : 'Package ends in $daysLeft ${daysLeft == 1 ? 'day' : 'days'}',
        trainer
            ? 'Follow up so your client renews without a break.'
            : 'Renew to keep training with your coach without a break.',
        trainer ? 'trainer-home' : 'coach',
      );
    case FFNotifyKind.paymentDone:
      return FFNotifyCopy(
        'Payment done',
        'All set, ${first.isEmpty ? 'champion' : first}. Your package is active.',
        trainer ? 'trainer-home' : 'coach',
      );
    case FFNotifyKind.reportReady:
      return FFNotifyCopy(
        'Report ready',
        'Your report is in. Let\'s understand your progress, simply.',
        'health',
      );
    case FFNotifyKind.weeklySummary:
      return FFNotifyCopy(
        'Your week in review',
        count > 0
            ? '$count workouts done this week. Tap to see your progress.'
            : 'Tap to see how your week went and plan the next one.',
        trainer ? 'trainer-home' : 'progress',
      );
    case FFNotifyKind.monthlySummary:
      return FFNotifyCopy(
        'Your month in review',
        'A month of effort adds up. Tap to see how far you have come.',
        trainer ? 'trainer-home' : 'progress',
      );
    case FFNotifyKind.inactivity:
      return FFNotifyCopy(
        first.isEmpty ? 'We miss you' : 'We miss you, $first',
        pick([
          'No pressure. A short walk today is a great restart.',
          'Your dumbbells miss you a little. Start small today.',
          'Every comeback starts with one session. Today works.',
        ], salt: 10),
        trainer ? 'trainer-home' : 'workout',
      );
    case FFNotifyKind.restDay:
      return FFNotifyCopy(
        'Rest day',
        'No workout planned today, ${first.isEmpty ? 'champion' : first}. Enjoy your recovery.',
        'workout',
      );
    case FFNotifyKind.eodSummary:
      return FFNotifyCopy(
        'Your day, wrapped up',
        'Tap to see how today went.',
        'home',
      );
  }
}

/// End-of-day summary from ACTUAL activity only. Pass null for
/// anything not tracked — those lines are omitted, never invented.
FFNotifyCopy ffEodSummary({
  required DateTime day,
  String? name,
  bool? workoutDone,
  String workoutTitle = '',
  int? exercisesDone,
  int? workoutMinutes,
  int? mealsDone,
  int? mealsPlanned,
  int? kcal,
  int? waterMl,
  int? steps,
  String tomorrowMission = '',
}) {
  final first = ffFirstName(name);
  final lines = <String>[];
  if (workoutDone == true) {
    final bits = <String>[
      workoutTitle.trim().isEmpty
          ? 'Workout completed'
          : '${workoutTitle.trim()} completed',
      if (exercisesDone != null && exercisesDone > 0)
        '$exercisesDone exercises',
      if (workoutMinutes != null && workoutMinutes > 0) '$workoutMinutes min',
    ];
    lines.add('${bits.join(' · ')}. Your muscles deserve a high-five.');
  } else if (workoutDone == false) {
    lines.add('Workout pending today. Tomorrow is a fresh chance.');
  }
  if (mealsDone != null && mealsPlanned != null && mealsPlanned > 0) {
    lines.add(
      'Nutrition: $mealsDone of $mealsPlanned planned meals done${kcal != null && kcal > 0 ? ' · $kcal kcal' : ''}.',
    );
  } else if (kcal != null && kcal > 0) {
    lines.add('Nutrition: $kcal kcal logged today.');
  }
  if (waterMl != null && waterMl > 0) {
    final litres = (waterMl / 1000).toStringAsFixed(
      waterMl % 1000 == 0 ? 0 : 1,
    );
    lines.add('Hydration: $litres L logged. Keep sipping.');
  }
  if (steps != null && steps > 0) lines.add('Activity: $steps steps today.');
  if (lines.isEmpty) {
    return FFNotifyCopy(
      'Your day, wrapped up',
      first.isEmpty
          ? 'Nothing logged today. Tomorrow, one small win is enough.'
          : 'Nothing logged today, $first. Tomorrow, one small win is enough.',
      'home',
    );
  }
  final mission = tomorrowMission.trim().isEmpty
      ? 'Tomorrow: stay consistent and finish your planned workout.'
      : 'Tomorrow: ${tomorrowMission.trim()}';
  return FFNotifyCopy(
    first.isEmpty ? 'Here is how today went' : '$first, here is how today went',
    '${lines.join('\n')}\n$mission\nSleep well, champion.',
    'home',
  );
}
