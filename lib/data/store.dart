import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'real_data.dart';

/// Shared local data model for User + Trainer apps (one record, both sides).
/// Trainer assigns -> user sees it. User records/edits -> trainer monitor sees it.
///
/// TESTING BUILD dummy seed (Mahesh, 2026-12-29: "Add some dummy data for
/// now"): clearly-labelled TEST/DUMMY records are seeded so screens look
/// full like the prototype during testing. Every seeded record carries
/// `dummySeed: true` plus a stable `id`, and visible strings say TEST /
/// DUMMY (trainer names are prefixed "TEST ", bios say "TEST TRAINER ·
/// FOR TESTING ONLY", plan/booking/notification titles are TEST-labelled).
/// Dummy data must never be presented as real. The only real catalogue is
/// [Catalogue] below (trainer Yedhu Murali, his Abishek/Akshay
/// transformations, approved package base prices) — the seed never touches
/// it, and dummy package prices are derived from those same base prices.
///
/// Seed control is the single db key `dummySeedVersion`:
///   absent/null -> never seeded, seed on load
///   == [dummySeedVersion] -> seeded; relaunch only merges/rolls dates
///                            forward, never duplicates
///   other positive -> old seed version; dummy records are replaced,
///                     real/user-created records are left alone
///   0 -> cleared by [clearDummyData]; never reseeds
/// Setting [dummySeedEnabled] to false and rebuilding purges dummy data on
/// next launch (see README "Dummy / testing seed data" for exact steps).
/// Replaced by Supabase central DB at launch; UI reads only through this store.
///
/// SECURITY (2027-01-01 audit, docs/SECURITY_AUDIT_2027-01-01.md):
/// this is a plaintext SharedPreferences JSON blob holding EVERY
/// account on the device (health, medications, chats, push tokens).
/// Guards below (session validation, canAccessClient, logout clearing)
/// reduce cross-login leakage inside the prototype; they are NOT a
/// security boundary against device/root/backup extraction. Real
/// launch needs server auth + RLS + secure storage, and per-login
/// data must come from the server, not a shared local blob.
class FFStore extends ChangeNotifier {
  Map<String, dynamic> db = _empty();
  bool loaded = false;
  SharedPreferences? _prefs;

  /// Master switch for the TEST/DUMMY seed. Flip to false + rebuild to
  /// purge all dummy data on next launch (real data is kept).
  static const dummySeedEnabled = true;

  /// Bump when the seed content changes: the next launch replaces old
  /// dummy records with the new seed, without touching real/user data.
  static const dummySeedVersion = 1;

  static Map<String, dynamic> _empty() => <String, dynamic>{
    'accounts': <dynamic>[],
    'session': null,
    'enrollments': <dynamic>[],
    'bookings': <dynamic>[],
    'workoutPlans': <dynamic>[],
    'workoutSessions': <dynamic>[],
    'tracker': <dynamic>[],
    'dietPlans': <dynamic>[],
    'mealLogs': <String, dynamic>{},
    'water': <String, dynamic>{},
    'weights': <dynamic>[],
    'chats': <dynamic>[],
    // User-app parity additions (prototype): in-progress workout
    // draft for resume, per-entry water log (remove-last), private
    // progress photos, and local support tickets.
    'workoutDraft': null,
    'waterEntries': <dynamic>[],
    'progressPhotos': <dynamic>[],
    'supportTickets': <dynamic>[],
    'medicalReports': <dynamic>[],
    'medications': <dynamic>[],
    'medicationLogs': <dynamic>[],
    // Lists other screens already read generically (trainer showcase,
    // notifications bell, earnings, support) plus the TEST/DUMMY seed
    // catalogue (trainers/gyms). Defaulted here so they always exist.
    'trainers': <dynamic>[],
    'gyms': <dynamic>[],
    'reviews': <dynamic>[],
    'transformations': <dynamic>[],
    'notifications': <dynamic>[],
    'payments': <dynamic>[],
    'callLogs': <dynamic>[],
    'tickets': <dynamic>[],
    'favourites': <dynamic>[],
    'recipes': <dynamic>[],
    // Trainer templates, extra-workout additions and diet comments
    // (final_sync.dart) — defaulted so they always exist.
    'myTemplates': <dynamic>[],
    'extraExercises': <dynamic>[],
    'dietComments': <dynamic>[],
    // Single dummy-seed flag/version key (see class doc). Null until
    // first seed; 0 means cleared and must not reseed.
    'dummySeedVersion': null,
  };

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString('ff_db_v1');
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          db = _empty()..addAll(decoded);
        }
      } catch (_) {
        db = _empty();
      }
    }
    _applyDummySeed();
    _validateSession();
    loaded = true;
    _prefs?.setString('ff_db_v1', jsonEncode(db));
    notifyListeners();
  }

  void save() {
    _prefs?.setString('ff_db_v1', jsonEncode(db));
    notifyListeners();
  }

  List<Map<String, dynamic>> list(String key) {
    final v = db[key];
    if (v is List) {
      return v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    }
    return <Map<String, dynamic>>[];
  }

  void addTo(String key, Map<String, dynamic> item) {
    final v = db[key];
    if (v is List) {
      v.add(item);
    } else {
      db[key] = <dynamic>[item];
    }
  }

  Map<String, dynamic> mapOf(String key) {
    final v = db[key];
    if (v is Map) return v.cast<String, dynamic>();
    final m = <String, dynamic>{};
    db[key] = m;
    return m;
  }

  static bool isValidPhone(String phone) =>
      RegExp(r'^[6-9]\d{9}$').hasMatch(phone);
  static bool isValidRole(String role) => role == 'user' || role == 'trainer';

  /// A persisted session is only honoured if it names a real account
  /// with a well-formed phone/role. A tampered/corrupt blob must not
  /// resurrect a session for a deleted or invented identity.
  void _validateSession() {
    final s = session;
    if (s == null) return;
    final p = '${s['phone'] ?? ''}';
    final r = '${s['role'] ?? ''}';
    if (!isValidPhone(p) || !isValidRole(r) || account(p, r) == null) {
      db['session'] = null;
    }
  }

  /// Isolation guard for client-scoped queries (IDOR defence in the
  /// prototype): a user may read only their own records; a trainer
  /// only records of clients enrolled with them (labelled TEST dummy
  /// enrollments included while the dummy seed is on — prototype
  /// limitation, see audit doc). No session = no client data.
  bool canAccessClient(String clientPhone) {
    final p = phone;
    if (p == null || clientPhone.isEmpty) return false;
    if (!isTrainer) return clientPhone == p;
    if (clientPhone == p) return true;
    return list('enrollments').any(
      (e) => e['clientPhone'] == clientPhone && trainerOwns(e),
    );
  }

  // ---- session / accounts ----
  Map<String, dynamic>? get session {
    final s = db['session'];
    return s is Map ? s.cast<String, dynamic>() : null;
  }

  String? get phone => session?['phone'] as String?;
  String get role => (session?['role'] as String?) ?? 'user';
  bool get isTrainer => role == 'trainer';

  Map<String, dynamic>? account(String phone, String role) {
    for (final a in list('accounts')) {
      if (a['phone'] == phone && a['role'] == role) return a;
    }
    return null;
  }

  Map<String, dynamic>? get me {
    final p = phone;
    return p == null ? null : account(p, role);
  }

  String get myName => (me?['name'] as String?)?.trim().isNotEmpty == true
      ? me!['name'] as String
      : (isTrainer ? 'Coach' : 'Friend');

  void signIn(String phone, String role) {
    if (!isValidPhone(phone) || !isValidRole(role)) {
      throw ArgumentError('Invalid phone or role.');
    }
    db['session'] = <String, dynamic>{'phone': phone, 'role': role};
    // A signed-in test user gets the labelled dummy flow (assigned plans,
    // bookings, chats...) so Home/Workout/Diet/Progress look full. New
    // signup still onboards normally; nothing here sets onboarded/name.
    if (role == 'user') _ensureDummyForUser(phone);
    save();
  }

  /// Logout clears the session AND per-login residue that would leak
  /// to the next login on a shared device: remembered phone/role,
  /// this login's push token, its in-progress workout draft, and
  /// queued push payloads/plan (scheduled device notifications are
  /// cancelled by PushService.resync on the store change). Account
  /// data itself stays in the local blob — prototype limitation;
  /// server logout must also revoke Firebase/Supabase sessions.
  void signOut() {
    final p = phone;
    final r = role;
    db['session'] = null;
    db.remove('lastPhone');
    db.remove('lastRole');
    final tokens = db['pushTokens'];
    if (tokens is Map) tokens.remove('$r:${p ?? 'device'}');
    final draft = db['workoutDraft'];
    if (draft is Map && '${draft['phone'] ?? ''}' == (p ?? '')) {
      db['workoutDraft'] = null;
    }
    _prefs?.remove('ff_push_tap');
    _prefs?.remove('ff_push_inbox');
    _prefs?.remove('ff_push_plan_v1');
    save();
  }

  Map<String, dynamic> ensureAccount(String phone, String role) {
    if (!isValidPhone(phone) || !isValidRole(role)) {
      throw ArgumentError('Invalid phone or role.');
    }
    var a = account(phone, role);
    if (a == null) {
      a = <String, dynamic>{
        'phone': phone,
        'role': role,
        'name': '',
        'onboarded': false,
        'createdAt': DateTime.now().toIso8601String(),
      };
      addTo('accounts', a);
    }
    return a;
  }

  // ---- enrollments / clients ----
  List<Map<String, dynamic>> enrollmentsForClient(String clientPhone) =>
      canAccessClient(clientPhone)
      ? list(
          'enrollments',
        ).where((e) => e['clientPhone'] == clientPhone).toList()
      : <Map<String, dynamic>>[];

  bool isEnrolled(String clientPhone) =>
      enrollmentsForClient(clientPhone).isNotEmpty;

  /// Trainer data isolation (prototype: own professional id + labelled
  /// test trainers). A signed-in trainer sees records that are theirs
  /// (trainerPhone / trainerName / assignedBy) plus clearly TEST-labelled
  /// dummySeed records for testing — never another real trainer's data.
  /// Legacy unowned records belong to the real catalogue trainer only.
  bool trainerOwns(Map<String, dynamic> r) {
    if (!isTrainer) return false;
    // Labelled TEST records are shared across trainer logins while the
    // dummy seed is on (prototype limitation; purge before launch).
    if (r['dummySeed'] == true) return dummySeedEnabled;
    final p = phone ?? '';
    // Phone is authoritative when present: a trainer renaming their
    // profile must not inherit another trainer's records by name.
    final tp = '${r['trainerPhone'] ?? ''}'.trim();
    if (tp.isNotEmpty) return tp == p;
    // Legacy name-only records: still name-matched (spoofable by
    // renaming — remaining risk until records carry trainerPhone/id
    // and identity is server-bound; see audit doc).
    final tn = '${r['trainerName'] ?? r['assignedBy'] ?? ''}'.trim();
    if (tn.isNotEmpty) return tn == myName;
    return myName == Catalogue.trainerName;
  }

  List<Map<String, dynamic>> trainerList(String key) =>
      list(key).where(trainerOwns).toList();

  /// Enrolled clients only. No manual Add client anywhere.
  List<Map<String, dynamic>> get enrolledClients {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final e in list('enrollments').where(trainerOwns)) {
      final cp = e['clientPhone'] as String? ?? '';
      if (cp.isEmpty || seen.contains(cp)) continue;
      seen.add(cp);
      final acc = account(cp, 'user');
      out.add(<String, dynamic>{
        'phone': cp,
        'name': (acc?['name'] as String?)?.isNotEmpty == true
            ? acc!['name']
            : 'Client',
        'goal': acc?['goal'] ?? '',
        'enrollment': e,
      });
    }
    return out;
  }

  // ---- workout ----
  /// Governing workout plan for a day: an exact-date plan wins;
  /// otherwise a range plan (template/own plan with start/end dates)
  /// covering the day governs. Replaced/inactive plans never govern.
  Map<String, dynamic>? workoutPlanFor(String clientPhone, String date) {
    if (!canAccessClient(clientPhone)) return null;
    Map<String, dynamic>? exact;
    Map<String, dynamic>? ranged;
    for (final p in list('workoutPlans')) {
      if (p['clientPhone'] != clientPhone) continue;
      if (p['active'] == false || p['replaced'] == true) continue;
      if (p['date'] == date) exact = p;
      final start = '${p['startDate'] ?? ''}';
      final end = '${p['endDate'] ?? ''}';
      if (start.length == 10 &&
          end.length == 10 &&
          date.compareTo(start) >= 0 &&
          date.compareTo(end) <= 0) {
        ranged = p;
      }
    }
    return exact ?? ranged;
  }

  Map<String, dynamic>? workoutSessionFor(String clientPhone, String date) {
    if (!canAccessClient(clientPhone)) return null;
    Map<String, dynamic>? found;
    for (final s in list('workoutSessions')) {
      if (s['clientPhone'] == clientPhone && s['date'] == date) found = s;
    }
    return found;
  }

  // ---- diet ----
  Map<String, dynamic>? dietPlanFor(String clientPhone, String date) {
    if (!canAccessClient(clientPhone)) return null;
    Map<String, dynamic>? found;
    for (final p in list('dietPlans')) {
      if (p['clientPhone'] != clientPhone) continue;
      if (p['active'] == false || p['replaced'] == true) continue;
      var start = '${p['startDate'] ?? ''}';
      if (start.length != 10) start = '${p['date'] ?? p['assignedAt'] ?? ''}';
      if (start.length > 10) start = start.substring(0, 10);
      var end = '${p['endDate'] ?? ''}';
      if (end.length != 10) end = '9999-12-31';
      if (start.length == 10 &&
          date.compareTo(start) >= 0 &&
          date.compareTo(end) <= 0) {
        found = p;
      }
    }
    return found;
  }

  Map<String, dynamic>? mealLog(String clientPhone, String date, String meal) {
    if (!canAccessClient(clientPhone)) return null;
    final v = mapOf('mealLogs')['$clientPhone|$date|$meal'];
    return v is Map ? v.cast<String, dynamic>() : null;
  }

  int waterFor(String clientPhone, String date) =>
      canAccessClient(clientPhone) ? _waterRaw(clientPhone, date) : 0;

  int _waterRaw(String clientPhone, String date) {
    final v = mapOf('water')['$clientPhone|$date'];
    return v is num ? v.toInt() : 0;
  }

  // ---- diet / medication monitor (trainer side reads the same records
  // the user writes; see phase2.dart p2DietDaySummary) ----

  /// All meal logs for one client on one day, each carrying `_mealKey`
  /// (the slot/title key the log was stored under).
  List<Map<String, dynamic>> mealLogsOn(String clientPhone, String date) {
    if (!canAccessClient(clientPhone)) return <Map<String, dynamic>>[];
    final out = <Map<String, dynamic>>[];
    mapOf('mealLogs').forEach((k, v) {
      final parts = k.split('|');
      if (parts.length == 3 &&
          parts[0] == clientPhone &&
          parts[1] == date &&
          v is Map) {
        out.add(<String, dynamic>{
          ...v.cast<String, dynamic>(),
          '_mealKey': parts[2],
        });
      }
    });
    return out;
  }

  /// Log for one planned meal, matched by slot (Meal 1…) or food name —
  /// both key shapes exist in stored logs.
  Map<String, dynamic>? mealLogForMeal(
    String clientPhone,
    String date,
    Map<String, dynamic> meal,
  ) {
    for (final key in ['${meal['slot'] ?? ''}', '${meal['name'] ?? ''}']) {
      if (key.isEmpty) continue;
      final log = mealLog(clientPhone, date, key);
      if (log != null) return log;
    }
    return null;
  }

  Set<String> mealLogDates(String clientPhone) {
    if (!canAccessClient(clientPhone)) return <String>{};
    final out = <String>{};
    for (final k in mapOf('mealLogs').keys) {
      final parts = k.split('|');
      if (parts.length == 3 && parts[0] == clientPhone) out.add(parts[1]);
    }
    return out;
  }

  List<Map<String, dynamic>> medicationsFor(String clientPhone) =>
      canAccessClient(clientPhone)
      ? list('medications')
            .where((m) => m['phone'] == clientPhone && m['active'] != false)
            .toList()
      : <Map<String, dynamic>>[];

  List<Map<String, dynamic>> medicationLogsOn(
    String clientPhone,
    String date,
  ) => canAccessClient(clientPhone)
      ? list('medicationLogs')
            .where((l) => l['phone'] == clientPhone && l['date'] == date)
            .toList()
      : <Map<String, dynamic>>[];

  // ---- chat ----
  List<Map<String, dynamic>> chatsFor({required bool trainerSide}) {
    final p = phone ?? '';
    if (p.isEmpty || trainerSide != isTrainer) {
      return <Map<String, dynamic>>[];
    }
    return list('chats')
        .where((c) => trainerSide ? trainerOwns(c) : c['clientPhone'] == p)
        .toList();
  }

  Map<String, dynamic> ensureChat(String clientPhone, String kind) {
    if (!isValidPhone(clientPhone) ||
        !const {'enquiry', 'enrolled'}.contains(kind)) {
      throw ArgumentError('Invalid chat.');
    }
    // A user may only open their own thread; a trainer may open a
    // thread for a client (enquiry/enrolled checked by caller + RLS
    // at launch). No session = no thread creation.
    if (phone == null || (!isTrainer && clientPhone != phone)) {
      throw StateError('Not signed in as this client.');
    }
    for (final c in list('chats')) {
      if (c['clientPhone'] == clientPhone && c['kind'] == kind) return c;
    }
    final c = <String, dynamic>{
      'id': '$kind-$clientPhone',
      'kind': kind, // enquiry | enrolled — never mixed
      'clientPhone': clientPhone,
      'trainerName': Catalogue.trainerName,
      'messages': <dynamic>[],
    };
    addTo('chats', c);
    return c;
  }

  // =====================================================================
  // TEST/DUMMY seed data (testing build only, clearly labelled)
  // =====================================================================

  /// Seeded TEST trainers for Get-a-Coach wiring. Shape per record: id,
  /// phone, name ("TEST ..."), title, specialty, bio ("TEST TRAINER · FOR
  /// TESTING ONLY ..."), gender, tier, languages (list) + languagesText,
  /// area, city, serviceArea, radiusKm, modes (['online'|'offline']),
  /// categoryKeys + categories (Catalogue.categories titles),
  /// experienceYears, transformations (count), rating, reviewCount,
  /// tags (first is "TEST DUMMY"), slots, availabilityDays,
  /// sessionPrice/monthlyBase per mode and packages (per mode x duration,
  /// priced from Catalogue), status 'test-dummy', approved false,
  /// isTestDummy true, dummySeed true.
  List<Map<String, dynamic>> get dummyTrainers =>
      list('trainers').where((t) => t['dummySeed'] == true).toList();

  /// Seeded TEST gyms: id, name ("TEST Gym · ... (DUMMY)"), address
  /// ("TEST ADDRESS · ..."), area, city, timings, dummySeed true.
  List<Map<String, dynamic>> get dummyGyms =>
      list('gyms').where((g) => g['dummySeed'] == true).toList();

  bool get dummySeedActive =>
      dummySeedEnabled && db['dummySeedVersion'] == dummySeedVersion;

  /// Remove every TEST/DUMMY seeded record and stop reseeding
  /// (dummySeedVersion = 0). Real accounts, real enrollments/plans/chats
  /// and anything the user created or edited over a dummy record (e.g. a
  /// meal tick that replaced a dummy log, messages sent in a dummy chat)
  /// are kept. If the signed-in account itself is a TEST account, the
  /// session is signed out. See README for how to invoke this today.
  void clearDummyData() {
    _purgeDummyData();
    db['dummySeedVersion'] = 0;
    save();
  }

  void _applyDummySeed() {
    final v = db['dummySeedVersion'];
    if (!dummySeedEnabled) {
      // Code switch off: purge once, keep the version so flipping it back
      // on reseeds. A cleared seed (0) stays cleared either way.
      if (v is num && v > 0) _purgeDummyData();
      return;
    }
    if (v == 0) return; // cleared: never reseed
    if (v is num && v > 0 && v != dummySeedVersion) {
      _purgeDummyData(); // old seed version: replace dummy, keep real
    }
    _seedDummyData();
    db['dummySeedVersion'] = dummySeedVersion;
    final p = phone;
    if (p != null && role == 'user') _ensureDummyForUser(p);
  }

  bool get _seedOn => dummySeedEnabled && db['dummySeedVersion'] != 0;

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Date key [offset] days from today (seed dates roll forward daily).
  static String _day(int offset) {
    final now = DateTime.now();
    return _dateKey(DateTime(now.year, now.month, now.day + offset));
  }

  static String _ts(int hoursAgo) =>
      DateTime.now().subtract(Duration(hours: hoursAgo)).toIso8601String();

  /// Insert a dummy record, or merge into the existing one with the same
  /// stable id: user edits/status changes are preserved, only seed date
  /// fields (dummyOffsets: field -> day offset) and timestamps
  /// (dummyHoursAgo -> at/ts/completedAt) roll forward. Idempotent.
  Map<String, dynamic> _upsertDummy(
    String key,
    Map<String, dynamic> item, {
    bool insertFront = false,
  }) {
    for (final e in list(key)) {
      if (e['id'] == item['id']) {
        _rollDummyDates(e);
        return e;
      }
    }
    if (insertFront && db[key] is List) {
      (db[key] as List).insert(0, item);
    } else {
      addTo(key, item);
    }
    return item;
  }

  void _rollDummyDates(Map<String, dynamic> e) {
    final offsets = e['dummyOffsets'];
    if (offsets is Map) {
      // A booking whose status the trainer/user already changed keeps its
      // date; only untouched seed bookings roll forward.
      final seedStatus = e['dummySeedStatus'];
      if (seedStatus == null || e['status'] == seedStatus) {
        offsets.forEach((field, offset) {
          if (offset is num) e['$field'] = _day(offset.toInt());
        });
      }
    }
    final hoursAgo = e['dummyHoursAgo'];
    if (hoursAgo is num) {
      for (final f in const ['at', 'ts', 'completedAt']) {
        if (e.containsKey(f)) e[f] = _ts(hoursAgo.toInt());
      }
    }
  }

  /// Remove all dummySeed-tagged records. Meal logs the user overwrote
  /// (tag gone) and chat threads containing user-sent messages survive:
  /// only the seed messages are stripped from those threads.
  void _purgeDummyData() {
    // Give back seeded water before dropping its entries.
    final water = mapOf('water');
    for (final e in list('waterEntries')) {
      if (e['dummySeed'] != true) continue;
      final k = '${e['clientPhone']}|${e['date']}';
      final left =
          _waterRaw('${e['clientPhone']}', '${e['date']}') -
          ((e['ml'] as num?)?.toInt() ?? 0);
      if (left <= 0) {
        water.remove(k);
      } else {
        water[k] = left;
      }
    }
    const listKeys = [
      'accounts',
      'trainers',
      'gyms',
      'reviews',
      'transformations',
      'enrollments',
      'payments',
      'bookings',
      'workoutPlans',
      'workoutSessions',
      'tracker',
      'dietPlans',
      'weights',
      'waterEntries',
      'notifications',
    ];
    for (final key in listKeys) {
      final v = db[key];
      if (v is List) {
        db[key] = v
            .where((e) => !(e is Map && e['dummySeed'] == true))
            .toList();
      }
    }
    final logs = mapOf('mealLogs');
    logs.removeWhere((k, v) => v is Map && v['dummySeed'] == true);
    final chats = db['chats'];
    if (chats is List) {
      final kept = <dynamic>[];
      for (final c in chats) {
        if (c is Map && c['dummySeed'] == true) {
          final msgs = c['messages'];
          final userMsgs = msgs is List
              ? msgs
                    .where((m) => !(m is Map && m['dummySeed'] == true))
                    .toList()
              : <dynamic>[];
          if (userMsgs.isEmpty) continue; // pure dummy thread: drop
          c['messages'] = userMsgs;
          c.remove('dummySeed'); // thread now holds user messages only
        }
        kept.add(c);
      }
      db['chats'] = kept;
    }
    // TEST gym attached to a real account (only if still the dummy value).
    for (final a in list('accounts')) {
      if (a['dummyGym'] == true) {
        if ('${a['gymName'] ?? ''}'.startsWith('TEST Gym')) {
          a['gymName'] = '';
          a['gymAddress'] = '';
        }
        a.remove('dummyGym');
      }
    }
    // Signed in as a TEST account that just vanished: sign out cleanly.
    final p = phone;
    if (p != null && account(p, role) == null) db['session'] = null;
  }

  // ---- seed catalogue: TEST trainers / gyms / reviews / transformations ----

  /// Category keys match coach.dart _Plan keys; titles match
  /// Catalogue.categories. 12 TEST trainers cover all 10 categories.
  static const _dummyTrainerRows = <Map<String, dynamic>>[
    {
      'name': 'TEST Aarav Sharma',
      'gender': 'Male',
      'tier': 'Advance',
      'specialty': 'Transformation coaching',
      'categories': ['fitness-nutrition', 'personal-training'],
      'languages': ['English', 'Hindi', 'Telugu'],
      'area': 'Electronic City',
      'modes': ['online', 'offline'],
      'experienceYears': 6,
      'transformations': 54,
    },
    {
      'name': 'TEST Priya Nair',
      'gender': 'Female',
      'tier': 'Pro',
      'specialty': 'Fat-loss coaching',
      'categories': ['weight-loss', 'womens-health'],
      'languages': ['English', 'Malayalam', 'Hindi'],
      'area': 'Koramangala',
      'modes': ['online', 'offline'],
      'experienceYears': 7,
      'transformations': 72,
    },
    {
      'name': 'TEST Rohan Verma',
      'gender': 'Male',
      'tier': 'Elite',
      'specialty': 'Muscle & strength coaching',
      'categories': ['muscle-strength', 'personal-training'],
      'languages': ['English', 'Hindi'],
      'area': 'HSR Layout',
      'modes': ['offline'],
      'experienceYears': 9,
      'transformations': 88,
    },
    {
      'name': 'TEST Sneha Kulkarni',
      'gender': 'Female',
      'tier': 'Advance',
      'specialty': 'Nutrition coaching',
      'categories': ['nutrition', 'fitness-nutrition'],
      'languages': ['English', 'Hindi', 'Marathi'],
      'area': 'Indiranagar',
      'modes': ['online'],
      'experienceYears': 5,
      'transformations': 41,
    },
    {
      'name': 'TEST Vikram Reddy',
      'gender': 'Male',
      'tier': 'Pro',
      'specialty': 'Hybrid athlete coaching',
      'categories': ['hybrid', 'muscle-strength'],
      'languages': ['English', 'Telugu', 'Kannada'],
      'area': 'Whitefield',
      'modes': ['online', 'offline'],
      'experienceYears': 8,
      'transformations': 63,
    },
    {
      'name': 'TEST Ananya Iyer',
      'gender': 'Female',
      'tier': 'Advance',
      'specialty': 'Mindset & habit coaching',
      'categories': ['mindset', 'general-wellbeing'],
      'languages': ['English', 'Tamil', 'Hindi'],
      'area': 'JP Nagar',
      'modes': ['online'],
      'experienceYears': 4,
      'transformations': 29,
    },
    {
      'name': 'TEST Kabir Singh',
      'gender': 'Male',
      'tier': 'Elite',
      'specialty': '1:1 personal training',
      'categories': ['personal-training', 'hybrid'],
      'languages': ['English', 'Hindi', 'Punjabi'],
      'area': 'Bellandur',
      'modes': ['offline'],
      'experienceYears': 10,
      'transformations': 96,
    },
    {
      'name': 'TEST Meera Joshi',
      'gender': 'Female',
      'tier': 'Pro',
      'specialty': "Women's health coaching",
      'categories': ['womens-health', 'nutrition'],
      'languages': ['English', 'Hindi', 'Marathi'],
      'area': 'HSR Layout',
      'modes': ['online', 'offline'],
      'experienceYears': 6,
      'transformations': 57,
    },
    {
      'name': 'TEST Arjun Menon',
      'gender': 'Male',
      'tier': 'Advance',
      'specialty': 'Metabolic lifestyle support',
      'categories': ['metabolic', 'weight-loss'],
      'languages': ['English', 'Malayalam', 'Tamil'],
      'area': 'Electronic City',
      'modes': ['online', 'offline'],
      'experienceYears': 7,
      'transformations': 48,
    },
    {
      'name': 'TEST Kavitha Rao',
      'gender': 'Female',
      'tier': 'Pro',
      'specialty': 'General wellbeing coaching',
      'categories': ['general-wellbeing', 'mindset'],
      'languages': ['English', 'Telugu', 'Kannada'],
      'area': 'Koramangala',
      'modes': ['online'],
      'experienceYears': 8,
      'transformations': 66,
    },
    {
      'name': 'TEST Nikhil Patil',
      'gender': 'Male',
      'tier': 'Advance',
      'specialty': 'Weight-loss coaching',
      'categories': ['weight-loss', 'fitness-nutrition'],
      'languages': ['English', 'Hindi', 'Kannada'],
      'area': 'Whitefield',
      'modes': ['online', 'offline'],
      'experienceYears': 5,
      'transformations': 38,
    },
    {
      'name': 'TEST Divya Shetty',
      'gender': 'Female',
      'tier': 'Elite',
      'specialty': 'Fitness & nutrition coaching',
      'categories': ['fitness-nutrition', 'womens-health'],
      'languages': ['English', 'Kannada', 'Hindi'],
      'area': 'Indiranagar',
      'modes': ['offline'],
      'experienceYears': 9,
      'transformations': 81,
    },
  ];

  static const _categoryTitles = <String, String>{
    'fitness-nutrition': 'Fitness & Nutrition',
    'personal-training': 'Personal Training',
    'weight-loss': 'Weight / Fat Loss',
    'muscle-strength': 'Muscle & Strength',
    'hybrid': 'Hybrid Athlete Plan',
    'nutrition': 'Nutrition Coaching',
    'mindset': 'Mindset Coaching',
    'general-wellbeing': 'General Wellbeing',
    'womens-health': "Women's Health & Wellness",
    'metabolic': 'Diabetes & Metabolic Support',
  };

  static const _dummyGymRows = <Map<String, String>>[
    {
      'name': 'TEST Gym · Iron Paradise (DUMMY)',
      'address': 'TEST ADDRESS · Phase 1, Electronic City, Bengaluru',
      'area': 'Electronic City',
    },
    {
      'name': 'TEST Gym · FitZone Studio (DUMMY)',
      'address': 'TEST ADDRESS · 5th Block, Koramangala, Bengaluru',
      'area': 'Koramangala',
    },
    {
      'name': 'TEST Gym · Strength House (DUMMY)',
      'address': 'TEST ADDRESS · Sector 1, HSR Layout, Bengaluru',
      'area': 'HSR Layout',
    },
    {
      'name': 'TEST Gym · Pulse Fitness (DUMMY)',
      'address': 'TEST ADDRESS · ITPL Main Road, Whitefield, Bengaluru',
      'area': 'Whitefield',
    },
  ];

  /// TEST client accounts for the Trainer app (enrolled, labelled TEST).
  /// Phones are obviously fake 99999xxxxx numbers; dummy OTP signs in.
  static const _dummyClientRows = <Map<String, dynamic>>[
    {
      'phone': '9999900001',
      'name': 'TEST Aarav Mehta',
      'goal': 'Lose fat',
      'gender': 'Male',
      'age': 29,
      'heightCm': 172,
      'weightKg': 78.4,
      'targetWeightKg': 70,
      'trainer': 0,
      'mode': 'offline',
      'packageIdx': 2,
      'category': 'fitness-nutrition',
      'slot': '07:00 AM',
    },
    {
      'phone': '9999900002',
      'name': 'TEST Sneha Reddy',
      'goal': 'Lose fat',
      'gender': 'Female',
      'age': 26,
      'heightCm': 160,
      'weightKg': 64.2,
      'targetWeightKg': 56,
      'trainer': 1,
      'mode': 'online',
      'packageIdx': 1,
      'category': 'weight-loss',
      'slot': '06:00 AM',
    },
    {
      'phone': '9999900003',
      'name': 'TEST Rohit Kumar',
      'goal': 'Build muscle',
      'gender': 'Male',
      'age': 24,
      'heightCm': 176,
      'weightKg': 68.9,
      'targetWeightKg': 76,
      'trainer': 2,
      'mode': 'offline',
      'packageIdx': 3,
      'category': 'muscle-strength',
      'slot': '06:00 PM',
    },
    {
      'phone': '9999900004',
      'name': 'TEST Divya Nair',
      'goal': 'Stay fit',
      'gender': 'Female',
      'age': 31,
      'heightCm': 163,
      'weightKg': 59.6,
      'targetWeightKg': 57,
      'trainer': 7,
      'mode': 'online',
      'packageIdx': 2,
      'category': 'womens-health',
      'slot': '08:00 AM',
    },
  ];

  static String _dummyTrainerPhone(int i) =>
      '99999100${(i + 1).toString().padLeft(2, '0')}';
  static String _dummyTrainerId(int i) => 'dummy-trainer-${i + 1}';

  Map<String, dynamic> _dummyTrainerRecord(int i) {
    final r = _dummyTrainerRows[i];
    final modes = (r['modes'] as List).cast<String>();
    final keys = (r['categories'] as List).cast<String>();
    final languages = (r['languages'] as List).cast<String>();
    // 1 review each, a second for the first four trainers (see seed).
    final reviewCount = i < 4 ? 2 : 1;
    final rating = 4.5 + (i % 5) * 0.1;
    return <String, dynamic>{
      'id': _dummyTrainerId(i),
      'phone': _dummyTrainerPhone(i),
      'name': r['name'],
      'title': 'Fitness Coach',
      'specialty': r['specialty'],
      'bio':
          'TEST TRAINER · FOR TESTING ONLY · ${r['specialty']} in '
          '${r['area']}, Bengaluru. Dummy profile seeded for app testing — '
          'not a real coach.',
      'gender': r['gender'],
      'tier': r['tier'],
      'languages': languages,
      'languagesText': languages.join(', '),
      'area': r['area'],
      'city': 'Bengaluru',
      'serviceArea': '${r['area']}, Bengaluru',
      'radiusKm': 8,
      'modes': modes,
      'categoryKeys': keys,
      'categories': keys.map((k) => _categoryTitles[k]).toList(),
      'experienceYears': r['experienceYears'],
      'transformations': r['transformations'],
      'rating': double.parse(rating.toStringAsFixed(1)),
      'reviewCount': reviewCount,
      'ratingIsTest': true,
      'tags': <String>['TEST DUMMY', '${r['specialty']}', 'Personalised plans'],
      'availabilityDays': <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'],
      'slots': <String>[
        '06:00 AM',
        '07:00 AM',
        '08:00 AM',
        '10:00 AM',
        '05:00 PM',
        '06:00 PM',
        '07:00 PM',
        '08:00 PM',
      ],
      // Existing approved package pricing only (Catalogue), per mode.
      'sessionPrice': <String, dynamic>{
        for (final m in modes) m: Catalogue.sessionPrice(m),
      },
      'monthlyBase': <String, dynamic>{
        for (final m in modes) m: Catalogue.monthlyBase(m),
      },
      'packages': <dynamic>[
        for (final m in modes)
          for (final d in Catalogue.durations)
            <String, dynamic>{
              'mode': m,
              'label': d['label'],
              'months': d['months'],
              'off': d['off'],
              'price': Catalogue.price(m, d),
              'gross': Catalogue.gross(m, d),
            },
      ],
      'status': 'test-dummy',
      'approved': false,
      'isTestDummy': true,
      'dummySeed': true,
    };
  }

  void _seedDummyCatalogue() {
    for (var i = 0; i < _dummyTrainerRows.length; i++) {
      final t = _dummyTrainerRecord(i);
      _upsertDummy('trainers', t);
      // Matching trainer account so the TEST trainer can sign in with the
      // dummy OTP and land in the Trainer app fully onboarded.
      _upsertDummy('accounts', <String, dynamic>{
        'id': 'dummy-account-${t['phone']}',
        'phone': t['phone'],
        'role': 'trainer',
        'name': t['name'],
        'onboarded': true,
        'specialty': t['specialty'],
        'experienceYears': t['experienceYears'],
        'transformations': t['transformations'],
        'languages': t['languagesText'],
        'bio': t['bio'],
        'modes': List<dynamic>.from(t['modes'] as List),
        'serviceArea': t['serviceArea'],
        'city': 'Bengaluru',
        'radiusKm': 8,
        'sessionPrice': Catalogue.sessionPrice(
          (t['modes'] as List).first as String,
        ),
        'travelFee': 0,
        'consultationFee': 0,
        'availabilityDays': List<dynamic>.from(t['availabilityDays'] as List),
        'slots': List<dynamic>.from(t['slots'] as List),
        'tier': t['tier'],
        'categoryKeys': List<dynamic>.from(t['categoryKeys'] as List),
        'categories': List<dynamic>.from(t['categories'] as List),
        'gender': t['gender'],
        'status': 'test-dummy',
        'createdAt': _ts(24 * 30),
        'dummySeed': true,
      });
      // Labelled TEST review(s) + transformation for this trainer. These
      // also fill the Trainer app Profile > Showcase lists.
      final reviewCount = t['reviewCount'] as int;
      for (var j = 0; j < reviewCount; j++) {
        _upsertDummy('reviews', <String, dynamic>{
          'id': 'dummy-review-${i + 1}-${j + 1}',
          'trainerId': t['id'],
          'trainerName': t['name'],
          'clientName': 'TEST Client ${i + 1}${j == 0 ? '' : 'B'} (DUMMY)',
          'overall': 4.5 + ((i + j) % 5) * 0.1,
          'rating': 4.5 + ((i + j) % 5) * 0.1,
          'text':
              'TEST REVIEW · FOR TESTING ONLY · Dummy review seeded '
              'for ${t['name']}. Not a real client review.',
          'featured': j == 0 && i < 4,
          'date': _day(-6 - i - j * 9),
          'dummyOffsets': <String, dynamic>{'date': -6 - i - j * 9},
          'dummySeed': true,
        });
      }
      _upsertDummy('transformations', <String, dynamic>{
        'id': 'dummy-transformation-${i + 1}',
        'trainerId': t['id'],
        'trainerName': t['name'],
        'clientName': 'TEST Client ${i + 1} (DUMMY)',
        'name': 'TEST Client ${i + 1} (DUMMY)',
        'goal': 'TEST DUMMY goal',
        'duration': 'TEST · 12 weeks (dummy)',
        'result': 'TEST DUMMY result · for testing only',
        'story':
            'TEST TRANSFORMATION · FOR TESTING ONLY · Dummy '
            'transformation seeded for ${t['name']}. Not a real client.',
        'beforePhotoPath': '',
        'afterPhotoPath': '',
        'published': true,
        'showcase': true,
        'dummySeed': true,
      });
    }
    for (var i = 0; i < _dummyGymRows.length; i++) {
      final g = _dummyGymRows[i];
      _upsertDummy('gyms', <String, dynamic>{
        'id': 'dummy-gym-${i + 1}',
        'name': g['name'],
        'address': g['address'],
        'area': g['area'],
        'city': 'Bengaluru',
        'timings': 'TEST timings · 5 AM – 10 PM',
        'dummySeed': true,
      });
    }
    // Trainer-side notifications (bell in Trainer app / chat).
    const trainerNotifs = <(String, String, String, int)>[
      (
        'booking',
        'TEST DUMMY · Booking request waiting',
        'TEST Aarav Mehta requested an offline session at TEST Gym · '
            'Iron Paradise (DUMMY). Dummy notification for testing.',
        5,
      ),
      (
        'plans',
        'TEST DUMMY · Diet logs updated',
        'TEST Sneha Reddy ticked meals today. Dummy notification for '
            'testing only.',
        26,
      ),
      (
        'chat',
        'TEST DUMMY · New enquiry message',
        'TEST Divya Nair asked about online coaching. Dummy '
            'notification for testing only.',
        50,
      ),
    ];
    for (var i = 0; i < trainerNotifs.length; i++) {
      final n = trainerNotifs[i];
      _upsertDummy('notifications', <String, dynamic>{
        'id': 'dummy-notif-trainer-${i + 1}',
        'toRole': 'trainer',
        'toClientPhone': _dummyClientRows[i]['phone'],
        'title': n.$2,
        'body': n.$3,
        'kind': n.$1,
        'at': _ts(n.$4),
        'read': false,
        'dummyHoursAgo': n.$4,
        'dummySeed': true,
      });
    }
  }

  // ---- seed client flow: enrollment, plans, diet, progress, chat ----

  static Map<String, dynamic> _dummyEx(
    String name,
    int sets,
    String reps,
    double kg,
    int restSec, [
    String instructions = '',
  ]) => <String, dynamic>{
    'name': name,
    'rest': restSec,
    'instructions': instructions,
    'demo': '',
    'demoType': '',
    'demoUrl': '',
    'sets': List.generate(
      sets,
      (_) => <String, dynamic>{
        'kg': kg,
        'reps':
            int.tryParse(RegExp(r'\d+').firstMatch(reps)?.group(0) ?? '') ?? 10,
        'done': false,
      },
    ),
    'setDetails': List.generate(
      sets,
      (_) => <String, dynamic>{'weight': kg > 0 ? '$kg' : '', 'reps': reps},
    ),
  };

  /// (title, focus, minutes, dayOffset, exercises) — insertion order puts
  /// today first, tomorrow second, so the one-plan-per-day rotation reads
  /// Push today -> Legs tomorrow. Titles are TEST-labelled.
  static List<(String, String, int, int, List<Map<String, dynamic>>)>
  _dummyWorkoutPlans() => [
    (
      'TEST · Push Day',
      'Chest · Shoulders · Triceps',
      45,
      0,
      [
        _dummyEx(
          'Barbell Bench Press',
          4,
          '8-10',
          40,
          90,
          'TEST DUMMY plan · controlled descent, full lockout.',
        ),
        _dummyEx('Incline Dumbbell Press', 3, '10-12', 16, 60),
        _dummyEx('Overhead Press', 3, '8', 25, 90),
        _dummyEx('Cable Fly', 3, '12-15', 12.5, 45),
        _dummyEx('Lateral Raises', 3, '15', 7.5, 45),
        _dummyEx('Tricep Pushdown', 3, '12-15', 20, 45),
      ],
    ),
    (
      'TEST · Legs & Glutes',
      'Squat focus',
      50,
      1,
      [
        _dummyEx(
          'Barbell Squat',
          4,
          '6-8',
          50,
          120,
          'TEST DUMMY plan · brace core, knees track over toes.',
        ),
        _dummyEx('Romanian Deadlift', 3, '10', 40, 90),
        _dummyEx('Leg Press', 3, '12', 90, 90),
        _dummyEx('Walking Lunges', 3, '12 / leg', 10, 60),
        _dummyEx('Standing Calf Raises', 4, '15', 0, 45),
      ],
    ),
    (
      'TEST · Upper Body Power',
      'Push · Pull · Arms',
      45,
      2,
      [
        _dummyEx('Barbell Bench Press', 4, '8', 42.5, 90),
        _dummyEx('Lat Pulldown', 4, '10-12', 45, 60),
        _dummyEx('Seated Cable Row', 3, '12', 40, 60),
        _dummyEx('Shoulder Press', 3, '12', 14, 60),
        _dummyEx('Barbell Curl', 3, '10', 20, 60),
      ],
    ),
    (
      'TEST · Pull Day',
      'Back · Biceps · Rear delts',
      45,
      -1,
      [
        _dummyEx(
          'Cable Lat Pulldown',
          4,
          '10',
          45,
          90,
          'TEST DUMMY plan · chest up, elbows down.',
        ),
        _dummyEx('Barbell Bent Over Row', 4, '8', 40, 90),
        _dummyEx('Cable Rope Seated Row', 3, '10', 37.5, 90),
        _dummyEx('Face Pull', 3, '15', 15, 45),
        _dummyEx('Dumbbell Hammer Curl', 3, '12', 10, 60),
      ],
    ),
    (
      'TEST · Full Body Strength',
      'Compound · Core',
      55,
      -4,
      [
        _dummyEx('Goblet Squat', 3, '10', 20, 90),
        _dummyEx('Push-Ups', 3, '12-15', 0, 60),
        _dummyEx('One-Arm DB Row', 3, '10 / side', 18, 60),
        _dummyEx('Hip Thrust', 3, '12', 50, 90),
        _dummyEx('Plank', 3, '45s', 0, 45),
      ],
    ),
  ];

  static Map<String, dynamic> _dummyFood(
    String name,
    num qty,
    String unit,
    int kcal,
    double protein,
    double carbs,
    double fat,
    double fibre,
  ) => <String, dynamic>{
    'name': name,
    'qty': qty,
    'unit': unit,
    'kcal': kcal,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'fibre': fibre,
    'micros': <String, dynamic>{'fibre': fibre, 'sodium_mg': 420},
    'veg': true,
    'equivalentNote': 'TEST DUMMY meal item · estimate for testing',
    'source': 'catalogue',
  };

  static Map<String, dynamic> _dummyMeal(
    String slot,
    String time,
    List<Map<String, dynamic>> items,
    String alternative,
  ) {
    double sum(String k) =>
        items.fold(0.0, (a, i) => a + ((i[k] as num?)?.toDouble() ?? 0));
    double r1(double v) => (v * 10).round() / 10;
    return <String, dynamic>{
      'slot': slot,
      'time': time,
      'name': items.map((i) => '${i['name']}').join(' + '),
      'items': items,
      'itemsText': items
          .map((i) => '${i['qty']} ${i['unit']} ${i['name']}')
          .join(', '),
      'qty': 1,
      'unit': 'serving',
      'kcal': sum('kcal').round(),
      'protein': r1(sum('protein')),
      'carbs': r1(sum('carbs')),
      'fat': r1(sum('fat')),
      'fibre': r1(sum('fibre')),
      'micros': <String, dynamic>{
        'fibre': r1(sum('fibre')),
        'sodium_mg': 420 * items.length,
      },
      'alternative': alternative,
    };
  }

  static List<Map<String, dynamic>> _dummyDietMeals() => [
    _dummyMeal('Breakfast', '08:00', [
      _dummyFood('Idli', 3, 'piece', 180, 6, 36, 1.5, 2.4),
      _dummyFood('Sambar', 1, 'bowl', 150, 6, 20, 4.5, 4),
      _dummyFood('Whey Protein Shake', 1, 'scoop', 120, 24, 3, 2, 0),
    ], 'Masala Dosa + Sambar'),
    _dummyMeal('Mid-Morning', '11:00', [
      _dummyFood('Roasted Chana', 40, 'g', 150, 8, 22, 3, 5),
      _dummyFood('Buttermilk', 1, 'glass', 60, 3, 6, 2, 0),
    ], 'Sprouts Salad'),
    _dummyMeal('Lunch', '13:00', [
      _dummyFood('Roti', 3, 'piece', 300, 9, 54, 6, 6),
      _dummyFood('Dal Tadka', 1, 'bowl', 190, 10, 24, 6, 6),
      _dummyFood('Mixed Veg Sabzi', 1, 'bowl', 130, 4, 16, 5, 5),
      _dummyFood('Curd', 100, 'g', 60, 3.5, 5, 3, 0),
    ], 'Rice + Dal + Sabzi'),
    _dummyMeal('Evening Snack', '17:00', [
      _dummyFood('Sprouts Salad', 1, 'bowl', 180, 12, 26, 2, 7),
      _dummyFood('Tea / Coffee with Milk', 1, 'cup', 60, 2, 8, 2.2, 0),
    ], 'Roasted Chana + Buttermilk'),
    _dummyMeal('Dinner', '20:00', [
      _dummyFood('Grilled Chicken', 150, 'g', 250, 46, 0, 6, 0),
      _dummyFood('Jeera Rice', 1, 'bowl', 280, 5, 56, 4, 2),
      _dummyFood('Cucumber Salad', 1, 'bowl', 30, 1, 6, 0.2, 1.5),
    ], 'Paneer Bhurji + Roti'),
  ];

  Map<String, dynamic> _dummyMealLog(
    String phone,
    int dayOffset,
    int mealIndex,
    Map<String, dynamic> meal, {
    required bool different,
  }) {
    final plannedName = '${meal['name']}';
    final name = different
        ? 'TEST DUMMY log · Poha + Whey Protein Shake'
        : plannedName;
    final kcal = different ? 420 : (meal['kcal'] as num).round();
    return <String, dynamic>{
      'id': 'dummy-meallog-$phone-$dayOffset-$mealIndex',
      'date': _day(dayOffset),
      'slot': meal['slot'],
      'done': true,
      'fromPlan': !different,
      'planMealIndex': mealIndex,
      'plannedName': plannedName,
      'plannedKcal': (meal['kcal'] as num).round(),
      'kind': different ? 'ai_text' : 'plan',
      'detail': name,
      'ts': _ts(dayOffset == 0 ? 3 : 27),
      'name': name,
      'qty': 1,
      'unit': 'serving',
      'kcal': kcal,
      'protein': different ? 31.0 : meal['protein'],
      'carbs': different ? 52.0 : meal['carbs'],
      'fat': different ? 9.0 : meal['fat'],
      'fibre': different ? 4.0 : meal['fibre'],
      'micros': jsonDecode(jsonEncode(meal['micros'])),
      'items': different
          ? <dynamic>[
              _dummyFood('Poha', 1, 'plate', 300, 7, 52, 7, 3.4),
              _dummyFood('Whey Protein Shake', 1, 'scoop', 120, 24, 3, 2, 0),
            ]
          : jsonDecode(jsonEncode(meal['items'])),
      'source': different ? 'ai_text' : 'plan',
      'dummySeed': true,
    };
  }

  /// Seed one client's full dummy flow. With [guarded] (a real signed-in
  /// user), each section is skipped when that user already has real
  /// (non-dummy) data of that kind, so real enrollments/plans/chats are
  /// never shadowed. TEST clients seed unguarded.
  void _seedDummyClientFlow({
    required String phone,
    required String clientName,
    required int trainerIdx,
    required String mode,
    required int packageIdx,
    required String categoryKey,
    required String slot,
    required double baseWeightKg,
    required bool guarded,
  }) {
    final trainer = _dummyTrainerRecord(trainerIdx);
    final trainerName = '${trainer['name']}';
    final category = _categoryTitles[categoryKey] ?? categoryKey;
    final duration = Catalogue.durations[packageIdx];
    final packageLabel = '${duration['label']}';
    final price = Catalogue.price(mode, duration);
    final gym = _dummyGymRows[trainerIdx % _dummyGymRows.length];
    final planTitle =
        'TEST DUMMY · ${mode == 'offline' ? 'Offline' : 'Online'} Training — $packageLabel';
    bool hasReal(String key, bool Function(Map<String, dynamic>) test) =>
        list(key).any((e) => e['dummySeed'] != true && test(e));

    // Enrollment + test payment + bookings.
    if (!guarded || !hasReal('enrollments', (e) => e['clientPhone'] == phone)) {
      _upsertDummy('enrollments', <String, dynamic>{
        'id': 'dummy-enrollment-$phone',
        'clientPhone': phone,
        'trainerId': trainer['id'],
        'trainerName': trainerName,
        'planTitle': planTitle,
        'planKey': categoryKey,
        'category': category,
        'mode': mode,
        'service': mode,
        'package': packageLabel,
        'durationLabel': packageLabel,
        'price': price,
        'basePrice': Catalogue.gross(mode, duration),
        'discountPct': duration['off'],
        'cycleDays': const [30, 30, 90, 180, 365][packageIdx],
        'start': _day(-14),
        'date': _day(-14),
        'expiry': _day(-14 + const [30, 30, 90, 180, 365][packageIdx]),
        'status': 'active',
        'paymentStatus': 'paid',
        'payment': 'test-mode',
        'method': 'TEST DUMMY',
        'ref': 'TEST-DUMMY-$phone',
        'gateway': 'test',
        'testMode': true,
        'slotDate': _day(0),
        'slotTime': slot,
        'slot': slot,
        'gymName': mode == 'offline' ? gym['name'] : '',
        'gymAddress': mode == 'offline' ? gym['address'] : '',
        'dummyOffsets': <String, dynamic>{
          'start': -14,
          'date': -14,
          'expiry': -14 + const [30, 30, 90, 180, 365][packageIdx],
          'slotDate': 0,
        },
        'dummySeed': true,
      });
      _upsertDummy('payments', <String, dynamic>{
        'id': 'dummy-payment-$phone',
        'clientPhone': phone,
        'clientName': clientName,
        'trainerName': trainerName,
        'amount': price,
        'date': _day(-14),
        'note': 'TEST DUMMY payment · no real money · $planTitle',
        'status': 'paid',
        'method': 'test-mode',
        'ref': 'TEST-DUMMY-$phone',
        'gateway': 'test',
        'testMode': true,
        'dummyOffsets': <String, dynamic>{'date': -14},
        'dummySeed': true,
      });
      const bookingRows = <(int, String)>[
        (-3, 'completed'),
        (0, 'confirmed'),
        (2, 'pending'),
        (5, 'confirmed'),
      ];
      for (var i = 0; i < bookingRows.length; i++) {
        final (offset, status) = bookingRows[i];
        _upsertDummy('bookings', <String, dynamic>{
          'id': 'dummy-booking-$phone-$i',
          'ref': 'TEST-FFB-$phone-$i',
          'clientPhone': phone,
          'userName': clientName,
          'trainerId': trainer['id'],
          'trainerName': trainerName,
          'mode': mode,
          'service': mode,
          'date': _day(offset),
          'slot': slot,
          'time': slot,
          'sessions': 1,
          'gymName': mode == 'offline' ? gym['name'] : '',
          'gymAddress': mode == 'offline' ? gym['address'] : '',
          'amount': 0,
          'total': 0,
          'includedInPackage': true,
          'packageTitle': planTitle,
          'status': status,
          'paymentStatus': 'paid',
          'paymentMethod': 'test-mode',
          'paymentRef': 'TEST-DUMMY-$phone',
          'gateway': 'test',
          'testMode': true,
          'sessionNote': 'TEST DUMMY booking · for testing only',
          'history': <dynamic>['TEST DUMMY · seeded for testing'],
          'dummySeedStatus': status,
          'dummyOffsets': <String, dynamic>{'date': offset},
          'dummySeed': true,
        });
      }
    }

    // Assigned workout plans (today + tomorrow + rotation) and recorded
    // sessions for Progress / trainer monitor.
    if (!guarded ||
        !hasReal('workoutPlans', (p) => p['clientPhone'] == phone)) {
      final plans = _dummyWorkoutPlans();
      for (var i = 0; i < plans.length; i++) {
        final (title, focus, minutes, offset, exercises) = plans[i];
        _upsertDummy('workoutPlans', <String, dynamic>{
          'id': 'dummy-workoutplan-$phone-$i',
          'clientPhone': phone,
          'assignedName': clientName,
          'date': _day(offset),
          'title': title,
          'focus': focus,
          'minutes': minutes,
          'exercises': exercises,
          'assignedBy': trainerName,
          'active': true,
          'version': 1,
          'history': <dynamic>[],
          'assignedAt': _day(-14),
          'modifiedAt': _day(offset),
          'dummyOffsets': <String, dynamic>{
            'date': offset,
            'modifiedAt': offset,
          },
          'dummySeed': true,
        });
        if (offset < 0) {
          final doneExercises = (jsonDecode(jsonEncode(exercises)) as List)
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList();
          for (final e in doneExercises) {
            for (final s in e['sets'] as List) {
              (s as Map)['done'] = true;
            }
          }
          final setsDone = doneExercises.fold<int>(
            0,
            (a, e) => a + (e['sets'] as List).length,
          );
          _upsertDummy('workoutSessions', <String, dynamic>{
            'id': 'dummy-workoutsession-$phone-$i',
            'clientPhone': phone,
            'date': _day(offset),
            'title': title,
            'focus': focus,
            'minutes': minutes,
            'durationSec': minutes * 60,
            'exercises': doneExercises,
            'exercisesDone': doneExercises.length,
            'setsDone': setsDone,
            'volumeKg': 4200 + i * 350,
            'note': 'TEST DUMMY session · for testing only',
            'completedAt': _ts(-offset * 24),
            'editHistory': <dynamic>[],
            'dummyOffsets': <String, dynamic>{'date': offset},
            'dummyHoursAgo': -offset * 24,
            'dummySeed': true,
          });
        }
      }
      _upsertDummy('tracker', <String, dynamic>{
        'id': 'dummy-tracker-$phone',
        'clientPhone': phone,
        'tracker': true,
        'source': 'tracker',
        'title': 'TEST · Evening Walk + Mobility',
        'name': 'TEST · Evening Walk + Mobility',
        'date': _day(-2),
        'minutes': 35,
        'durationSec': 35 * 60,
        'note': 'TEST DUMMY tracker entry · for testing only',
        'exercisesDone': 2,
        'setsDone': 4,
        'volumeKg': 0,
        'actuals': <dynamic>[],
        'exercises': <dynamic>[
          _dummyEx('Cat-Cow Stretch', 2, '10', 0, 30),
          _dummyEx('Deep Squat Hold', 2, '30s', 0, 30),
        ],
        'dummyOffsets': <String, dynamic>{'date': -2},
        'dummySeed': true,
      });
    }

    // Diet plan + meal logs (today partial, yesterday full) + water.
    if (!guarded || !hasReal('dietPlans', (p) => p['clientPhone'] == phone)) {
      final meals = _dummyDietMeals();
      _upsertDummy('dietPlans', <String, dynamic>{
        'id': 'dummy-dietplan-$phone',
        'clientPhone': phone,
        'assignedName': clientName,
        'assignedBy': trainerName,
        'title': 'TEST · High-Protein Indian Diet (DUMMY)',
        'meals': meals,
        'startDate': _day(-13),
        'endDate': _day(16),
        'active': true,
        'version': 1,
        'history': <dynamic>[],
        'assignedAt': _day(-13),
        'modifiedAt': _day(-13),
        'dummyOffsets': <String, dynamic>{'startDate': -13, 'endDate': 16},
        'dummySeed': true,
      });
      final logs = mapOf('mealLogs');
      void seedLog(int dayOffset, int mealIndex, bool different) {
        final meal = meals[mealIndex];
        final key = '$phone|${_day(dayOffset)}|${meal['name']}';
        final existing = logs[key];
        // Never overwrite a log the user ticked/edited over the dummy one.
        if (existing is Map && existing['dummySeed'] != true) return;
        logs[key] = _dummyMealLog(
          phone,
          dayOffset,
          mealIndex,
          meal,
          different: different,
        );
      }

      seedLog(0, 0, false); // today breakfast: ate as planned
      seedLog(0, 2, true); // today lunch: ate different (AI log shape)
      for (var i = 0; i < meals.length; i++) {
        seedLog(-1, i, false); // yesterday: full day ticked
      }
      // Prune stale dummy meal logs from earlier days (keys carry dates).
      final keepDates = {_day(0), _day(-1)};
      logs.removeWhere(
        (k, v) =>
            k.startsWith('$phone|') &&
            v is Map &&
            v['dummySeed'] == true &&
            !keepDates.contains(k.split('|').length > 1 ? k.split('|')[1] : ''),
      );
      final water = mapOf('water');
      water.putIfAbsent('$phone|${_day(0)}', () => 1500);
      water.putIfAbsent('$phone|${_day(-1)}', () => 2000);
      for (var i = 0; i < 3; i++) {
        _upsertDummy('waterEntries', <String, dynamic>{
          'id': 'dummy-water-$phone-$i',
          'clientPhone': phone,
          'date': _day(0),
          'ml': 500,
          'at': _ts(6 - i * 2),
          'dummyOffsets': <String, dynamic>{'date': 0},
          'dummyHoursAgo': 6 - i * 2,
          'dummySeed': true,
        });
      }
    }

    // Weight / measurement history for Progress.
    final realWeights = list(
      'weights',
    ).where((w) => w['phone'] == phone && w['dummySeed'] != true).length;
    if (!guarded || realWeights <= 1) {
      const offsets = [-35, -28, -21, -14, -7, -2];
      for (var i = 0; i < offsets.length; i++) {
        final kg = baseWeightKg + (offsets.length - 1 - i) * 0.6;
        _upsertDummy('weights', <String, dynamic>{
          'id': 'dummy-weight-$phone-$i',
          'phone': phone,
          'date': _day(offsets[i]),
          'kg': double.parse(kg.toStringAsFixed(1)),
          'bodyFat': 24.5 - i * 0.4,
          'waist': 92 - i * 0.8,
          'chest': 98 + i * 0.2,
          'arms': 34 + i * 0.1,
          'hip': 96 - i * 0.5,
          'note': 'TEST DUMMY weight · for testing only',
          'dummyOffsets': <String, dynamic>{'date': offsets[i]},
          'dummySeed': true,
        });
      }
      // Keep weights date-ordered: Home reads the last entry as latest,
      // so a real onboarding weight (today) stays latest over dummy ones.
      final weights = db['weights'];
      if (weights is List) {
        weights.sort(
          (a, b) => '${(a as Map)['date'] ?? ''}'.compareTo(
            '${(b as Map)['date'] ?? ''}',
          ),
        );
      }
    }

    // Enquiry + enrolled chat threads (never mixed), TEST-labelled.
    _seedDummyChat(
      phone: phone,
      clientName: clientName,
      kind: 'enquiry',
      trainerIdx: (trainerIdx + 3) % _dummyTrainerRows.length,
      guarded: guarded,
    );
    _seedDummyChat(
      phone: phone,
      clientName: clientName,
      kind: 'enrolled',
      trainerIdx: trainerIdx,
      guarded: guarded,
    );

    // User notifications (bell sheet).
    final notifs = <(String, String, String, int)>[
      (
        'plans',
        'TEST DUMMY · Workout plan assigned',
        '$trainerName assigned TEST · Push Day for today. Dummy '
            'notification for testing only.',
        4,
      ),
      (
        'booking',
        'TEST DUMMY · Session confirmed',
        'Offline session today at $slot · ${gym['name']}. Dummy '
            'notification for testing only.',
        9,
      ),
      (
        'chat',
        'TEST DUMMY · New message',
        '$trainerName: TEST DUMMY · How was yesterday\'s Pull Day? '
            'Dummy notification for testing only.',
        2,
      ),
    ];
    for (var i = 0; i < notifs.length; i++) {
      final n = notifs[i];
      _upsertDummy('notifications', <String, dynamic>{
        'id': 'dummy-notif-$phone-$i',
        'toRole': 'user',
        'toClientPhone': phone,
        'title': n.$2,
        'body': n.$3,
        'kind': n.$1,
        'at': _ts(n.$4),
        'read': i == 2 ? false : true,
        'dummyHoursAgo': n.$4,
        'dummySeed': true,
      });
    }
  }

  void _seedDummyChat({
    required String phone,
    required String clientName,
    required String kind,
    required int trainerIdx,
    required bool guarded,
  }) {
    if (guarded &&
        list('chats').any(
          (c) =>
              c['clientPhone'] == phone &&
              c['kind'] == kind &&
              c['dummySeed'] != true,
        )) {
      return; // real thread exists: do not shadow it
    }
    final trainer = _dummyTrainerRecord(trainerIdx);
    final trainerName = '${trainer['name']}';
    Map<String, dynamic> msg(
      String id,
      bool fromTrainer,
      String text,
      int hoursAgo, {
      bool system = false,
      bool read = true,
    }) => <String, dynamic>{
      'id': id,
      'from': fromTrainer ? 'trainer' : 'client',
      'fromRole': fromTrainer ? 'trainer' : 'user',
      'fromName': fromTrainer ? trainerName : clientName,
      'text': text,
      'ts': _ts(hoursAgo),
      'at': _ts(hoursAgo),
      'read': read,
      if (system) 'system': true,
      'dummyHoursAgo': hoursAgo,
      'dummySeed': true,
    };
    final seedMessages = kind == 'enquiry'
        ? <Map<String, dynamic>>[
            msg(
              'dummy-msg-$phone-enquiry-1',
              false,
              'TEST DUMMY · Hi, I want to know about your training '
                  'plans and price.',
              30,
            ),
            msg(
              'dummy-msg-$phone-enquiry-2',
              true,
              'TEST DUMMY · Hi! I am a dummy trainer seeded for '
                  'testing. Ask me anything about the plans.',
              29,
              read: false,
            ),
            msg(
              'dummy-msg-$phone-enquiry-3',
              false,
              'TEST DUMMY · Will you give me a diet plan also?',
              28,
            ),
          ]
        : <Map<String, dynamic>>[
            msg(
              'dummy-msg-$phone-enrolled-1',
              false,
              'TEST DUMMY · Enrolled with $trainerName · test-mode '
                  'payment, no real money charged.',
              26,
              system: true,
            ),
            msg(
              'dummy-msg-$phone-enrolled-2',
              true,
              'TEST DUMMY · Welcome aboard! Today is TEST · Push Day '
                  'and your diet plan is assigned meal by meal.',
              25,
            ),
            msg(
              'dummy-msg-$phone-enrolled-3',
              false,
              'TEST DUMMY · Done with breakfast as planned. Lunch I '
                  'ate something different and logged it.',
              3,
            ),
            msg(
              'dummy-msg-$phone-enrolled-4',
              true,
              'TEST DUMMY · Good logging. How was yesterday\'s Pull '
                  'Day? Tick dinner in the Diet tab tonight.',
              2,
              read: false,
            ),
          ];
    Map<String, dynamic>? chat;
    for (final c in list('chats')) {
      if (c['id'] == 'dummy-chat-$phone-$kind') chat = c;
    }
    if (chat == null) {
      chat = <String, dynamic>{
        'id': 'dummy-chat-$phone-$kind',
        'kind': kind,
        'clientPhone': phone,
        'trainerId': trainer['id'],
        'trainerName': trainerName,
        'messages': seedMessages,
        'dummySeed': true,
      };
      addTo('chats', chat);
      return;
    }
    // Merge: add missing seed messages, roll their timestamps, and keep
    // every message the user/trainer actually sent in this thread.
    final existing = chat['messages'];
    final msgs = existing is List ? existing : <dynamic>[];
    final haveIds = msgs
        .whereType<Map>()
        .map((m) => '${m['id'] ?? ''}')
        .toSet();
    for (final m in msgs.whereType<Map>()) {
      if (m['dummySeed'] == true) {
        _rollDummyDates(m.cast<String, dynamic>());
      }
    }
    for (final m in seedMessages) {
      if (!haveIds.contains(m['id'])) msgs.add(m);
    }
    chat['messages'] = msgs;
  }

  void _seedDummyData() {
    _seedDummyCatalogue();
    for (final row in _dummyClientRows) {
      final phone = '${row['phone']}';
      final gym = _dummyGymRows[(row['trainer'] as int) % _dummyGymRows.length];
      _upsertDummy('accounts', <String, dynamic>{
        'id': 'dummy-account-$phone',
        'phone': phone,
        'role': 'user',
        'name': row['name'],
        'onboarded': true,
        'goal': row['goal'],
        'level': 'Intermediate',
        'workoutsPerWeek': 5,
        'age': row['age'],
        'gender': row['gender'],
        'heightCm': row['heightCm'],
        'weightKg': row['weightKg'],
        'targetWeightKg': row['targetWeightKg'],
        'activity': 'Moderately active',
        'foodPreference': 'Non-vegetarian',
        'calorieTarget': 2100,
        'proteinTarget': 150,
        'carbsTarget': 210,
        'fatTarget': 65,
        'waterTargetMl': 3000,
        'gymName': gym['name'],
        'gymAddress': gym['address'],
        'bio':
            'TEST CLIENT · FOR TESTING ONLY · Dummy client seeded '
            'for app testing — not a real user.',
        'createdAt': _ts(24 * 20),
        'dummySeed': true,
      });
      _seedDummyClientFlow(
        phone: phone,
        clientName: '${row['name']}',
        trainerIdx: row['trainer'] as int,
        mode: '${row['mode']}',
        packageIdx: row['packageIdx'] as int,
        categoryKey: '${row['category']}',
        slot: '${row['slot']}',
        baseWeightKg: (row['weightKg'] as num).toDouble(),
        guarded: false,
      );
    }
  }

  /// Attach the labelled dummy flow to a real signed-in user so their
  /// Home/Coach/Workout/Diet/Progress look full during testing. Guarded:
  /// real enrollments, plans, diet, chats and gym are never overwritten
  /// or shadowed, and onboarding fields (name/goal/targets) are untouched.
  void _ensureDummyForUser(String phone) {
    if (!_seedOn) return;
    if (_dummyClientRows.any((r) => r['phone'] == phone)) return;
    final acc = account(phone, 'user');
    if (acc == null || acc['dummySeed'] == true) return;
    if ('${acc['gymName'] ?? ''}'.trim().isEmpty) {
      acc['gymName'] = _dummyGymRows[0]['name'];
      acc['gymAddress'] = _dummyGymRows[0]['address'];
      acc['dummyGym'] = true;
    }
    final name = '${acc['name'] ?? ''}'.trim();
    _seedDummyClientFlow(
      phone: phone,
      clientName: name.isEmpty ? 'TEST User (DUMMY)' : name,
      trainerIdx: 0,
      mode: 'offline',
      packageIdx: 2, // 3 Months, Catalogue pricing
      categoryKey: 'fitness-nutrition',
      slot: '07:00 AM',
      baseWeightKg: 76.0,
      guarded: true,
    );
  }
}

/// Real catalogue only. No test trainers, no invented prices.
/// (TEST/DUMMY seed data lives in FFStore above and never alters this.)
abstract final class Catalogue {
  static const trainerName = 'Yedhu Murali';
  static const trainerTitle = 'Fitness Coach';
  static const trainerBio =
      '6 years of coaching experience and 68 transformations done. '
      'Personalised workout and diet plans with daily follow-up.';
  static const categories = <String>[
    'Fitness & Nutrition',
    'Personal Training',
    'Weight / Fat Loss',
    'Muscle & Strength',
    'Hybrid Athlete Plan',
    'Nutrition Coaching',
    'Mindset Coaching',
    'General Wellbeing',
    "Women's Health & Wellness",
    'Diabetes & Metabolic Support',
  ];
  static const transformations = <Map<String, String>>[
    {'name': 'Abishek', 'detail': 'Natural transformation · 17 months'},
    {'name': 'Akshay', 'detail': 'Natural transformation · 3 months'},
  ];

  /// duration label, months, discount %, days for per-day price
  static const durations = <Map<String, dynamic>>[
    {'label': '1 Session', 'months': 0, 'off': 0, 'days': 1},
    {'label': '1 Month', 'months': 1, 'off': 0, 'days': 30},
    {'label': '3 Months', 'months': 3, 'off': 15, 'days': 90},
    {'label': '6 Months', 'months': 6, 'off': 25, 'days': 180},
    {'label': '1 Year', 'months': 12, 'off': 35, 'days': 365},
  ];

  /// Real-data override (lib/data/real_data.dart): null unless the
  /// FF_REAL_DATA flag fetched a complete valid remote price list, in
  /// which case remote prices win and local values below are the
  /// fallback. No UI reads change: screens already price via here.
  /// gross() derives from monthlyBase(), so remote savings display
  /// stays "remote monthly x months" vs the remote package total.
  static bool get hasRemotePrices => RemoteCatalogue.hasRemotePrices;

  /// Remote coach category titles when fetched, else the local list.
  /// Exposed for the next wiring step; coach UI still keys off the
  /// local categories above (see real_data.dart scope note).
  static List<String> get coachCategories =>
      RemoteCatalogue.categories ?? categories;

  static int monthlyBase(String mode) =>
      RemoteCatalogue.prices?.monthlyBase(mode) ??
      (mode == 'online' ? 1400 : 10000);
  static int sessionPrice(String mode) =>
      RemoteCatalogue.prices?.sessionPrice(mode) ??
      (mode == 'online' ? 499 : 999);

  static int price(String mode, Map<String, dynamic> d) {
    final remote = RemoteCatalogue.prices?.priceFor(mode, '${d['label']}');
    if (remote != null) return remote;
    final months = d['months'] as int;
    if (months == 0) return sessionPrice(mode);
    final gross = monthlyBase(mode) * months;
    final off = d['off'] as int;
    return (gross * (100 - off) / 100).round();
  }

  static int gross(String mode, Map<String, dynamic> d) {
    final months = d['months'] as int;
    if (months == 0) return sessionPrice(mode);
    return monthlyBase(mode) * months;
  }
}
