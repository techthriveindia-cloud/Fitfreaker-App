import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'coach.dart';
import 'common.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../data/real_data.dart';
import '../data/store.dart';
import '../features/auth/auth_service.dart';
import '../features/notifications/push_service.dart';
import 'auth_flow.dart';
import 'chat.dart';
import 'final_sync.dart';
import 'perf.dart';
import 'phase2.dart';
import 'trainer_app.dart';
import 'user_app.dart';

/// Debug/profile-only screenshot harness for simulator testing:
///   flutter run --dart-define=FF_SCREEN=home --dart-define=FF_ROLE=user
/// FF_SCREEN: splash|welcome|login|otp|home|coach|workout|diet|progress|
/// chat|trainer-home|trainer-bookings|trainer-clients|trainer-plans|
/// trainer-profile. FF_ROLE: user|trainer (trainer-* screens imply trainer).
/// Signed-in screens bypass login with the labelled TEST dummy account and
/// dummy data. Inert in release builds and when FF_SCREEN is unset, so a
/// normal build is unaffected. See README "Simulator screenshot harness".
const _ffScreenDefine = String.fromEnvironment('FF_SCREEN');
const _ffRoleDefine = String.fromEnvironment('FF_ROLE');
// iOS simulator: SIMCTL_CHILD_ env does not reach the Flutter process, so
// the fast batch writes flutter.ff_screen / flutter.ff_role via
// `simctl spawn booted defaults write com.welness ...` and we read them
// from SharedPreferences on load (debug/profile only, see _harness).
String _ffScreenPref = '';
String _ffRolePref = '';
String get _ffScreen => kReleaseMode
    ? ''
    : _ffScreenDefine.isNotEmpty
    ? _ffScreenDefine
    : (_ffScreenPref.isNotEmpty
          ? _ffScreenPref
          : (Platform.environment['FF_SCREEN'] ?? ''));
String get _ffRole => kReleaseMode
    ? ''
    : _ffRoleDefine.isNotEmpty
    ? _ffRoleDefine
    : (_ffRolePref.isNotEmpty
          ? _ffRolePref
          : (Platform.environment['FF_ROLE'] ?? ''));
bool get _harness => (kDebugMode || kProfileMode) && _ffScreen.isNotEmpty;
bool get _harnessTrainer =>
    _ffRole == 'trainer' || _ffScreen.startsWith('trainer-');

/// FitFreaker native app: separate User / Trainer flavors, one codebase,
/// shared local data model. Approved UI preserved (docs/UI_PRESERVATION.md).
class FitFreakerApp extends StatefulWidget {
  const FitFreakerApp({super.key, required this.flavor});
  final AppFlavor flavor;
  @override
  State<FitFreakerApp> createState() => _FitFreakerAppState();
}

class _FitFreakerAppState extends State<FitFreakerApp>
    with WidgetsBindingObserver {
  final _store = FFStore();
  bool _splashDone = false;
  String? _role; // chosen once on welcome; flavor is the default
  bool _showLogin = false;
  bool _harnessSeeded = false;
  int? _pushTab; // tab requested by push tap routing
  Timer? _reminderTimer;
  // Perf: the shells already listen to the store themselves, so a
  // store notify must not also rebuild the whole home subtree from
  // here. Cache the home widget; rebuild only when the routing
  // inputs in _homeCacheKey() actually change.
  String? _homeKey;
  Widget? _homeWidget;

  @override
  void initState() {
    super.initState();
    _role = _harness
        ? (_harnessTrainer ? 'trainer' : 'user')
        : (widget.flavor == AppFlavor.trainer ? 'trainer' : 'user');
    // Seed the harness account after load, never during build: signIn()
    // calls save()/notifyListeners(), and notifying AnimatedBuilder
    // listeners mid-build left the first signed-in frame blank (nav +
    // background only, page content never painted).
    PushService.instance.onRoute = _routePush;
    WidgetsBinding.instance.addObserver(this);
    _startReminderTimer();
    ffAfterFirstFrame(() => FFPerf.mark('firstFrame'));
    // Real-data catalogue (packages/coach_categories) behind
    // --dart-define=FF_REAL_DATA=true; default off = immediate no-op,
    // no network, local prices. Fire-and-forget after first frame so
    // startup/splash are never blocked; on apply, rebuild so existing
    // screens repaint with remote prices (no UI change). Any failure
    // keeps local pricing (lib/data/real_data.dart).
    ffAfterFirstFrame(() {
      loadRealDataOnce().then((result) {
        if (!mounted) return;
        if (!kReleaseMode && result.status != RealDataStatus.disabled) {
          debugPrint(
            'FF_REAL_DATA ${result.status.name} ${result.detail}',
          );
        }
        if (result.packagesApplied || result.categoriesApplied) {
          setState(() {});
        }
      });
    });
    Future.wait([
      // Screenshot-harness prefs exist only in debug/profile; release
      // launches skip the platform-channel read + reload entirely.
      if (kDebugMode || kProfileMode)
        SharedPreferences.getInstance()
            .then((p) async {
              // Harness prefs are written externally (simctl defaults):
              // reload so a cached instance cannot hide them.
              await p.reload();
              _ffScreenPref = p.getString('ff_screen') ?? '';
              _ffRolePref = p.getString('ff_role') ?? '';
              if (_ffScreenPref.isEmpty && kDebugMode) {
                // Fallback channel: Documents/ff_harness.txt in the app
                // container (written by the screenshot batch via simctl
                // get_app_container). External defaults writes are not
                // reliably visible to SharedPreferences on current iOS.
                try {
                  // HOME is empty in Dart on iOS; systemTemp is
                  // <container>/tmp, so Documents is its sibling.
                  final tmp = Directory.systemTemp.path;
                  for (final path in [
                    '$tmp/../Documents/ff_harness.txt',
                    '$tmp/ff_harness.txt',
                  ]) {
                    final f = File(path);
                    if (kDebugMode) {
                      debugPrint(
                        'FF_HARNESS path=$path exists=${f.existsSync()}',
                      );
                    }
                    if (!f.existsSync()) continue;
                    final lines = f.readAsLinesSync();
                    if (lines.isNotEmpty) _ffScreenPref = lines[0].trim();
                    if (lines.length > 1) _ffRolePref = lines[1].trim();
                    break;
                  }
                } catch (_) {}
              }
              if (kDebugMode) {
                debugPrint(
                  'FF_HARNESS screen=$_ffScreenPref role=$_ffRolePref',
                );
              }
            })
            .catchError((_) {}),
      _store.load(),
    ]).then((_) {
      FFPerf.mark('storeLoaded');
      if (_harness) _role = _harnessTrainer ? 'trainer' : 'user';
      // Rebuild once harness prefs land (entry screens seed nothing,
      // so without this the first frame's home/login choice sticks).
      if (mounted && _harness) setState(() {});
      // Push init parses the tz database and talks to Firebase/the
      // notification plugin: start it after the dashboard's first
      // frame instead of competing with it. Tap routing/permission
      // behaviour is unchanged, just one frame later.
      ffAfterFirstFrame(() {
        FFPerf.mark('pushInitStart');
        PushService.instance.init(_store);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _store.session != null) {
          p2GenerateDueReminders(_store);
        }
      });
      if (!mounted || !_harness || _harnessSeeded) return;
      const entry = {'splash', 'welcome', 'login', 'otp'};
      if (entry.contains(_ffScreen)) return;
      _harnessSeeded = true;
      final role = _harnessTrainer ? 'trainer' : 'user';
      final phone = role == 'trainer' ? '9999910001' : '9999900001';
      final me = _store.ensureAccount(phone, role);
      me['onboarded'] = true;
      // Harness trainer is an approved TEST trainer so trainer
      // screens screenshot past the Admin approval gate.
      if (role == 'trainer') me['approvalStatus'] = 'approved';
      if ((me['name'] as String? ?? '').isEmpty) {
        me['name'] = role == 'trainer' ? 'TEST Trainer 1' : 'TEST User';
      }
      if (role == 'user' &&
          !_store
              .list('medicalReports')
              .any((r) => r['id'] == 'harness-mr-2')) {
        _store.addTo('medicalReports', {
          'id': 'harness-mr-1',
          'phone': phone,
          'title': 'TEST Blood report · previous',
          'lab': 'TEST Lab',
          'date': '2026-11-30',
          'private': true,
          'values': [
            {
              'name': 'HbA1c',
              'value': 6.4,
              'displayValue': '6.4',
              'unit': '%',
              'low': 4.2,
              'high': 5.7,
              'rangeText': '4.2 - 5.7',
              'category': 'Diabetes',
            },
          ],
        });
        _store.addTo('medicalReports', {
          'id': 'harness-mr-2',
          'phone': phone,
          'title': 'TEST Blood report · latest',
          'lab': 'TEST Lab',
          'date': '2026-12-30',
          'private': true,
          'values': [
            {
              'name': 'HbA1c',
              'value': 5.9,
              'displayValue': '5.9',
              'unit': '%',
              'low': 4.2,
              'high': 5.7,
              'rangeText': '4.2 - 5.7',
              'category': 'Diabetes',
            },
          ],
        });
      }
      if (role == 'user' &&
          !_store.list('medications').any((m) => m['id'] == 'harness-med-1')) {
        _store.addTo('medications', {
          'id': 'harness-med-1',
          'phone': phone,
          'name': 'TEST Vitamin D3',
          'dose': '1 tablet',
          'when': 'After food',
          // Harness: late time keeps reminder banner off screenshots.
          'times': ['23:59'],
          'days': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
          'startDate': '2026-12-01',
          'endDate': '2027-01-30',
          'active': true,
        });
      }
      _store.signIn(phone, role);
      if (role == 'trainer') {
        // Harness: client meal photo so the diet monitor thumbnail
        // (bug 16) is visible in screenshots. TEST data only.
        final clients = _store.enrolledClients;
        if (clients.isNotEmpty) {
          final cp = '${clients.first['phone']}';
          rootBundle
              .load('assets/brand/gym.jpg')
              .then((data) {
                final logs = _store.mapOf('mealLogs');
                final key = '$cp|${todayKey()}|Meal 1';
                final existing = logs[key];
                final log = existing is Map
                    ? existing.cast<String, dynamic>()
                    : <String, dynamic>{
                        'name': 'TEST Meal 1',
                        'kcal': 520,
                        'source': 'ai_photo',
                        'kind': 'photo',
                        'dummySeed': true,
                      };
                log['photoBase64'] = base64Encode(data.buffer.asUint8List());
                logs[key] = log;
                _store.save();
              })
              .catchError((_) {});
        }
      }
    });
  }

  @override
  void _startReminderTimer() {
    _reminderTimer?.cancel();
    _reminderTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_store.loaded && _store.session != null) {
        p2GenerateDueReminders(_store);
        // Keep the OS schedule in sync (ticked/taken cancels, refill).
        // resync() itself skips unchanged plans (push_service.dart).
        PushService.instance.resync();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Foreground: refill scheduled-notification window, record any
    // that fired on the lock screen, route stashed taps.
    if (state == AppLifecycleState.resumed) {
      _startReminderTimer();
      PushService.instance.onForeground();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // No per-minute work while backgrounded; onForeground() above
      // reconciles everything on return. Scheduled OS notifications
      // are unaffected (they live in the OS, not this timer).
      _reminderTimer?.cancel();
      _reminderTimer = null;
    }
  }

  @override
  void didHaveMemoryPressure() {
    ffTrimImageCacheOnPressure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reminderTimer?.cancel();
    _store.dispose();
    super.dispose();
  }

  void _routePush(String route, Map<String, dynamic> data) {
    if (!mounted) return;
    if (route == 'chat') {
      PushService.instance.navigatorKey.currentState?.push(
        ffPageRoute((_) => ChatListPage(store: _store)),
      );
      return;
    }
    if (route == 'notifications') {
      final context = PushService.instance.navigatorKey.currentContext;
      if (context != null) showFFNotificationsSheet(context, _store);
      return;
    }
    const userTabs = {
      'home': 0,
      'coach': 1,
      'workout': 2,
      'diet': 3,
      'progress': 4,
      'health': 4,
    };
    const trainerTabs = {
      'trainer-home': 0, 'trainer-bookings': 1, 'trainer-clients': 2,
      'trainer-plans': 3, 'trainer-profile': 4,
      // Cross-role payloads land on the nearest trainer tab.
      'home': 0, 'coach': 1, 'workout': 3, 'diet': 3, 'progress': 2,
      'health': 2,
    };
    final tab = _store.isTrainer ? trainerTabs[route] : userTabs[route];
    if (tab != null) setState(() => _pushTab = tab);
  }

  Widget _harnessHome() {
    if (!_store.loaded)
      return const Scaffold(
        backgroundColor: FFColors.bg,
        body: SizedBox.shrink(),
      );
    final role = _harnessTrainer ? 'trainer' : 'user';
    switch (_ffScreen) {
      case 'splash':
        return SplashScreen(onDone: () {});
      case 'welcome':
        return WelcomeScreen(initialRole: role, onRole: (_) {});
      case 'login':
        return LoginScreen(
          store: _store,
          role: role,
          onBack: () {},
          onSwitchRole: (r) => setState(() => _role = r),
          onVerified: (_, __) {},
        );
      case 'otp':
        return OtpScreen(
          phone: role == 'trainer' ? '9999910001' : '9999900001',
          isNew: false,
          auth: DummyAuthService(),
          onBack: (_) {},
          onVerified: () {},
        );
    }
    // Signed-in screens: TEST dummy account seeded in initState after
    // store load (see above); build must stay side-effect free. Until
    // seeding lands, show the same blank scaffold as the loading state.
    if (!_harnessSeeded)
      return const Scaffold(
        backgroundColor: FFColors.bg,
        body: SizedBox.shrink(),
      );
    const userTabs = {
      'home': 0,
      'coach': 1,
      'workout': 2,
      'diet': 3,
      'progress': 4,
      'health': 4,
    };
    const trainerTabs = {
      'trainer-home': 0,
      'trainer-bookings': 1,
      'trainer-clients': 2,
      'trainer-plans': 3,
      'trainer-profile': 4,
    };
    if (_ffScreen == 'chat') return ChatListPage(store: _store);
    if (_ffScreen == 'final-library')
      return FinalExerciseLibraryPage(store: _store);
    if (_ffScreen == 'final-templates')
      return FinalTemplatesPage(store: _store);
    if (_ffScreen == 'final-kyc') return FinalKycBankPage(store: _store);
    if (_ffScreen == 'final-share') return FinalShareProfilePage(store: _store);
    if (_ffScreen == 'final-schedule')
      return FinalScheduleSessionPage(store: _store);
    // Phase 2 pending-screen harness (debug only, TEST account).
    final clients = _store.enrolledClients;
    final client = clients.isNotEmpty
        ? clients.first
        : <String, dynamic>{'phone': '9999900001', 'name': 'TEST User'};
    switch (_ffScreen) {
      case 'trainer-client-diet':
        return ClientDetailPage(
          store: _store,
          client: client,
          initialTab: 'diet',
        );
      case 'trainer-client-diet-meals':
        // Scrolled to the meals list (meal photo thumbnail, bug 16).
        return ClientDetailPage(
          store: _store,
          client: client,
          initialTab: 'diet',
          debugScroll: 1500,
        );
      case 'trainer-client-workout':
        return ClientDetailPage(
          store: _store,
          client: client,
          initialTab: 'workout',
        );
      case 'trainer-client-workout-day':
        return ClientDetailPage(
          store: _store,
          client: client,
          initialTab: 'workout',
          debugScroll: 1100,
        );
      case 'trainer-workout-builder':
        return TrainerWorkoutBuilderPage(store: _store);
      case 'trainer-diet-builder':
        return TrainerDietBuilderPage(store: _store);
      case 'trainer-slots':
        return TrainerShell(
          store: _store,
          initialTab: 4,
          initialProfileSeg: 'availability',
        );
      case 'trainer-showcase':
        return TrainerShell(
          store: _store,
          initialTab: 4,
          initialProfileSeg: 'showcase',
        );
      case 'trainer-earnings':
        return TrainerShell(
          store: _store,
          initialTab: 4,
          initialProfileSeg: 'earnings',
        );
      case 'coach-about':
        return CoachDetailPage(
          store: _store,
          coachId: 'yedhu-murali',
          profileTab: 'about',
        );
      case 'coach-results':
        return CoachDetailPage(
          store: _store,
          coachId: 'yedhu-murali',
          profileTab: 'transformations',
        );
      case 'coach-reviews':
        return CoachDetailPage(
          store: _store,
          coachId: 'yedhu-murali',
          profileTab: 'reviews',
        );
      case 'coach-packages':
        return CoachDetailPage(
          store: _store,
          coachId: 'yedhu-murali',
          profileTab: 'availability',
        );
      case 'coach-offline-slots':
        return CoachDetailPage(
          store: _store,
          coachId: 'yedhu-murali',
          mode: 'offline',
          screen: 'slots',
        );
      case 'video-call':
        return FFCallPage(
          store: _store,
          chat: _store.ensureChat(_store.phone ?? '9999900001', 'enrolled'),
          callType: 'video',
          peerName: 'Yedhu Murali',
        );
      case 'account':
        return AccountPage(store: _store, onChat: () {});
      case 'help':
        return HelpFaqPage(store: _store);
      case 'crop':
        return const _CropHarness();
      case 'health-compare':
        return _harnessPage(
          'Health · compare',
          Phase2HealthSection(store: _store, initialSeg: 'Overview'),
        );
      case 'health-reports':
        return _harnessPage(
          'Health · reports',
          Phase2HealthSection(store: _store, initialSeg: 'Reports'),
        );
      case 'own-diet':
        return _harnessPage(
          'My diet plan',
          Phase2OwnPlanCard(store: _store, kind: 'diet'),
        );
      case 'workout-record-demo':
        return RecordWorkoutPage(
          store: _store,
          session: null,
          plan: {
            'title': 'Upper Body — Week 1',
            'exercises': [
              {
                'name': 'Barbell Squat',
                'rest': '90s',
                'sets': [
                  {'kg': 60, 'reps': 10, 'done': false},
                  {'kg': 60, 'reps': 10, 'done': false},
                ],
              },
            ],
          },
        );
      case 'meal-photo':
        return MealPhotoAiPage(store: _store);
      case 'gym-map':
        return GymPickerPage(store: _store);
      case 'user-create-workout':
        return _AutoOpenPage(
          title: 'Create workout plan',
          child: Phase2OwnPlanCard(store: _store, kind: 'workout'),
          open: (c) =>
              Phase2OwnPlanCard(store: _store, kind: 'workout').createPlan(c),
        );
      case 'medication':
        return _harnessPage(
          'Supplements & medication',
          Phase2MedicationCard(store: _store),
        );
      case 'medication-add':
        return _AutoOpenPage(
          title: 'Add medication',
          child: Phase2MedicationCard(store: _store),
          open: (c) => Phase2MedicationCard(store: _store).addMedication(c),
        );
      case 'health-detail':
        return _harnessPage(
          'Health · report insights',
          p2InsightsCard(
            p2BuildInsights(
              values: [
                {
                  'name': 'HbA1c',
                  'value': 5.9,
                  'displayValue': '5.9',
                  'unit': '%',
                  'low': 4.2,
                  'high': 5.7,
                  'rangeText': '4.2 - 5.7',
                  'category': 'Diabetes',
                },
                {
                  'name': 'Haemoglobin',
                  'value': 14.2,
                  'displayValue': '14.2',
                  'unit': 'g/dL',
                  'low': 13.0,
                  'high': 17.0,
                  'rangeText': '13.0 - 17.0',
                  'category': 'Blood',
                },
              ],
              previousValues: [
                {
                  'name': 'HbA1c',
                  'value': 6.4,
                  'displayValue': '6.4',
                  'unit': '%',
                  'low': 4.2,
                  'high': 5.7,
                  'rangeText': '4.2 - 5.7',
                  'category': 'Diabetes',
                },
              ],
            ),
          ),
        );
      case 'workout-finish':
        return RecordWorkoutPage(
          store: _store,
          session: null,
          debugFinishSheet: true,
          plan: {
            'title': 'Upper Body — Week 1',
            'exercises': [
              {
                'name': 'Barbell Squat',
                'rest': '90s',
                'sets': [
                  {'kg': 60, 'reps': 10, 'done': true},
                  {'kg': 60, 'reps': 10, 'done': true},
                ],
              },
            ],
          },
        );
    }
    if (trainerTabs.containsKey(_ffScreen)) {
      return TrainerShell(store: _store, initialTab: trainerTabs[_ffScreen]!);
    }
    return UserShell(store: _store, initialTab: userTabs[_ffScreen] ?? 0);
  }

  Widget _harnessPage(String title, Widget child) => Scaffold(
    body: FFBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(FFDesign.pagePadding),
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: FFDesign.textTitle, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            child,
          ],
        ),
      ),
    ),
  );

  String _homeCacheKey() {
    final me = _store.me;
    return [
      _splashDone,
      _store.loaded,
      _store.session == null ? '' : '${_store.role}:${_store.phone}',
      _store.isTrainer,
      me?['onboarded'],
      _role,
      _pushTab,
      // Remote catalogue version: 0 unless FF_REAL_DATA applied real
      // prices, then the cached home rebuilds with them.
      RemoteCatalogue.version,
    ].join('|');
  }

  Widget _home() {
    if (_harness) return _harnessHome();
    final key = _homeCacheKey();
    final cached = _homeWidget;
    if (cached != null && key == _homeKey) return cached;
    final home = _buildHome();
    _homeKey = key;
    _homeWidget = home;
    return home;
  }

  Widget _buildHome() {
    if (!_splashDone || !_store.loaded) {
      return SplashScreen(onDone: () => setState(() => _splashDone = true));
    }
    final me = _store.me;
    if (_store.session != null && me != null) {
      if (me['onboarded'] != true) {
        return OnboardingScreen(store: _store, onDone: () => setState(() {}));
      }
      // Due reminders are generated post-frame + on the 1-minute
      // timer, never during build (banner overlay insert in build
      // red-screens the app).
      // TrainerShell renders the full approval gate when unapproved.
      return _store.isTrainer
          ? TrainerShell(
              key: ValueKey('trainer-$_pushTab'),
              store: _store,
              initialTab: _pushTab ?? 0,
            )
          : UserShell(
              key: ValueKey('user-$_pushTab'),
              store: _store,
              initialTab: _pushTab ?? 0,
            );
    }
    // Phase 2: How-it-works removed — app opens straight on login.
    return LoginScreen(
      store: _store,
      role: _role ?? 'user',
      onBack: () {},
      onSwitchRole: (role) => setState(() => _role = role),
      onVerified: (phone, isNew) {
        _store.ensureAccount(phone, _role ?? 'user');
        _store.signIn(phone, _role ?? 'user');
        setState(() => _showLogin = false);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: widget.flavor == AppFlavor.user
          ? 'FitFreaker'
          : 'FitFreaker Trainer',
      debugShowCheckedModeBanner: false,
      theme: ffTheme(),
      navigatorKey: PushService.instance.navigatorKey,
      builder: (context, child) {
        // Prototype: -webkit-text-size-adjust:100%. Clamp Dynamic Type so
        // alignment holds at 375/390/430 widths; light status bar on dark bg.
        final mq = MediaQuery.of(context);
        final scale = mq.textScaler.scale(1).clamp(0.9, 1.15).toDouble();
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(scale)),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      },
      home: AnimatedBuilder(
        animation: _store,
        builder: (context, _) {
          // After logout, return to welcome (role chosen once per entry).
          if (_store.session == null && _splashDone && _store.loaded) {
            // _showLogin stays as-is; welcome shows when false.
          }
          return _home();
        },
      ),
    );
  }
}

/// Debug harness: page that auto-opens a sheet (create-plan /
/// add-medication) so screenshots show the sheet, not just the card.
class _AutoOpenPage extends StatefulWidget {
  const _AutoOpenPage({
    required this.title,
    required this.child,
    required this.open,
  });
  final String title;
  final Widget child;
  final void Function(BuildContext) open;
  @override
  State<_AutoOpenPage> createState() => _AutoOpenPageState();
}

class _AutoOpenPageState extends State<_AutoOpenPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.open(context);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FFBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(FFDesign.pagePadding),
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontSize: FFDesign.textTitle, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            widget.child,
          ],
        ),
      ),
    ),
  );
}

/// Debug harness: crop sheet on the bundled gym photo.
class _CropHarness extends StatefulWidget {
  const _CropHarness();
  @override
  State<_CropHarness> createState() => _CropHarnessState();
}

class _CropHarnessState extends State<_CropHarness> {
  String? _path;
  @override
  void initState() {
    super.initState();
    rootBundle
        .load('assets/brand/gym.jpg')
        .then((data) async {
          final f = File('${Directory.systemTemp.path}/ff-harness-gym.jpg');
          await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
          if (mounted) setState(() => _path = f.path);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FFBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(FFDesign.pagePadding),
          children: [
            const Text(
              'Profile / cover crop',
              style: TextStyle(fontSize: FFDesign.textTitle, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: FFDesign.spaceLg),
            if (_path == null)
              const Text('Preparing photo…')
            else ...[
              FilledButton(
                onPressed: () => showFFPhotoCrop(
                  context,
                  path: _path!,
                  aspect: 1,
                  title: 'Crop profile picture',
                ),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Crop profile picture',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
              const SizedBox(height: FFDesign.spaceMd),
              OutlinedButton(
                onPressed: () => showFFPhotoCrop(
                  context,
                  path: _path!,
                  aspect: 3,
                  title: 'Crop cover photo',
                ),
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Crop cover photo',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
