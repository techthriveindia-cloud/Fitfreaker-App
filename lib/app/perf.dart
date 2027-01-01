import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/theme.dart';

/// Performance foundations (docs/PERFORMANCE.md). No design, function
/// or security behaviour lives here: these are opt-in helpers plus the
/// bootstrap limits applied from main*.dart. Anything user-visible
/// (skeletons) uses the existing theme tokens and is only shown where
/// a caller explicitly adopts it.

/// Budgets to measure against on a mid-range Android + iPhone, profile
/// build. Targets, not claims: see docs/PERFORMANCE.md for how to
/// verify (flutter run --profile --trace-startup, DevTools timeline).
abstract final class FFPerfTargets {
  /// Process start -> first splash frame.
  static const coldStartFirstFrameMs = 800;

  /// Splash done -> dashboard interactive (store already loaded).
  static const dashboardInteractiveMs = 300;

  /// 60fps frame budget; frames over [jankFrameMs] count as jank.
  static const frameBudgetMs = 16.7;
  static const jankFrameMs = 32.0;

  /// Decoded-image memory ceiling. Flutter defaults are 1000 images /
  /// 100MiB, which is a lot next to 549 exercise animations on
  /// low-RAM phones; 64MiB / 300 still holds several screens of
  /// thumbnails. Disk cache (cached_network_image) is configured by
  /// its callers; see docs/PERFORMANCE.md.
  static const imageCacheMaxBytes = 64 * 1024 * 1024;
  static const imageCacheMaxCount = 300;

  /// Default freshness window for deduped API reads.
  static const apiCacheTtl = Duration(seconds: 30);
}

/// Lightweight marks + frame stats. Logging and the frame callback
/// are debug/profile only, so release builds pay ~nothing; marks are
/// kept in a small map either way for a future diagnostics surface.
abstract final class FFPerf {
  static final Stopwatch _clock = Stopwatch();
  static final Map<String, int> _marksMs = <String, int>{};
  static bool _frameMonitorOn = false;
  static int _frames = 0;
  static int _jankFrames = 0;
  static double _worstFrameMs = 0;

  /// Call once from main() before runApp.
  static void start() {
    if (!_clock.isRunning) _clock.start();
    mark('bootstrap');
    if (!kReleaseMode) startFrameMonitor();
  }

  static void mark(String name) {
    final ms = _clock.elapsedMilliseconds;
    _marksMs[name] = ms;
    if (!kReleaseMode) debugPrint('FF_PERF $name ${ms}ms');
  }

  static int? markMs(String name) => _marksMs[name];

  static Future<T> measure<T>(String name, Future<T> Function() fn) async {
    final sw = Stopwatch()..start();
    try {
      return await fn();
    } finally {
      sw.stop();
      if (!kReleaseMode) {
        debugPrint('FF_PERF $name took ${sw.elapsedMilliseconds}ms');
      }
    }
  }

  static void startFrameMonitor() {
    if (_frameMonitorOn || kReleaseMode) return;
    _frameMonitorOn = true;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        final ms = t.totalSpan.inMicroseconds / 1000.0;
        _frames++;
        if (ms > FFPerfTargets.jankFrameMs) _jankFrames++;
        if (ms > _worstFrameMs) _worstFrameMs = ms;
      }
    });
  }

  static String summary() {
    final marks = _marksMs.entries.map((e) => '${e.key}=${e.value}ms');
    return 'marks[${marks.join(' ')}] frames=$_frames '
        'jank=$_jankFrames worst=${_worstFrameMs.toStringAsFixed(1)}ms';
  }
}

/// Apply decoded-image cache limits. Call after
/// WidgetsFlutterBinding.ensureInitialized(), before runApp.
void ffConfigureImageCache({
  int maxBytes = FFPerfTargets.imageCacheMaxBytes,
  int maxCount = FFPerfTargets.imageCacheMaxCount,
}) {
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSizeBytes = maxBytes;
  cache.maximumSize = maxCount;
}

/// OS memory pressure: drop decoded images (they re-decode on demand)
/// instead of letting the OS kill the app. Live (on-screen) images
/// are kept so nothing flickers.
void ffTrimImageCacheOnPressure() {
  PaintingBinding.instance.imageCache.clear();
}

/// Run non-critical work after the first frame has painted, so it
/// never competes with splash/dashboard first paint.
void ffAfterFirstFrame(void Function() work) {
  WidgetsBinding.instance.addPostFrameCallback((_) => work());
}

/// Run deferrable work (prefetch, cache warm-up) at idle priority:
/// the scheduler runs it only when no frame/animation work is due.
void ffScheduleIdleWork(void Function() work) {
  SchedulerBinding.instance.scheduleTask<void>(
    work,
    Priority.idle,
    debugLabel: 'ffIdleWork',
  );
}

/// IndexedStack that builds each tab only the first time it is
/// selected, then keeps it alive (same state/scroll behaviour as
/// IndexedStack afterwards). The shells currently build all 5 tabs
/// on the dashboard's first frame; adopting this there is the single
/// biggest dashboard win (docs/PERFORMANCE.md, adoption note).
class FFLazyIndexedStack extends StatefulWidget {
  const FFLazyIndexedStack({
    super.key,
    required this.index,
    required this.builders,
  });

  final int index;
  final List<WidgetBuilder> builders;

  @override
  State<FFLazyIndexedStack> createState() => _FFLazyIndexedStackState();
}

class _FFLazyIndexedStackState extends State<FFLazyIndexedStack> {
  final Set<int> _built = <int>{};

  @override
  Widget build(BuildContext context) {
    _built.add(widget.index);
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.builders.length; i++)
          if (_built.contains(i))
            widget.builders[i](context)
          else
            const SizedBox.shrink(),
      ],
    );
  }
}

/// Placeholder block for loading states, in existing theme colours.
/// Pulses gently; static when the OS asks for reduced motion.
class FFSkeletonBox extends StatefulWidget {
  const FFSkeletonBox({
    super.key,
    this.width,
    this.height = 16,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<FFSkeletonBox> createState() => _FFSkeletonBoxState();
}

class _FFSkeletonBoxState extends State<FFSkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 0.5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(
              FFColors.surface,
              FFColors.surface2,
              _pulse.value,
            ),
            borderRadius: BorderRadius.circular(widget.radius),
            border: Border.all(color: FFColors.border),
          ),
        ),
      ),
    );
  }
}

/// Skeleton rows for a list that is still loading (coach list, chat
/// list, exercise library). Purely a placeholder: callers swap it for
/// real content, or for their existing empty/error state.
class FFSkeletonList extends StatelessWidget {
  const FFSkeletonList({super.key, this.rows = 5, this.rowHeight = 72});

  final int rows;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: rows,
      separatorBuilder: (_, __) => const SizedBox(height: FFDesign.itemGap),
      itemBuilder: (_, __) =>
          FFSkeletonBox(height: rowHeight, radius: FFDesign.cardRadius),
    );
  }
}

/// Retry with exponential backoff + jitter. Only for idempotent
/// reads (or writes carrying an idempotency key): never blindly
/// retry payments, OTP sends or other non-idempotent calls.
class FFRetryPolicy {
  const FFRetryPolicy({
    this.maxAttempts = 3,
    this.initialDelay = const Duration(milliseconds: 400),
    this.maxDelay = const Duration(seconds: 8),
    this.attemptTimeout,
  });

  final int maxAttempts;
  final Duration initialDelay;
  final Duration maxDelay;

  /// Per-attempt timeout; null = rely on the caller's own timeout.
  final Duration? attemptTimeout;
}

Future<T> ffRetry<T>(
  Future<T> Function() fn, {
  FFRetryPolicy policy = const FFRetryPolicy(),

  /// Which errors may retry. Default: timeouts only. Callers add
  /// their transport's network/5xx errors; never retry 4xx/auth.
  bool Function(Object error)? retryable,
  void Function(int attempt, Object error)? onRetry,
}) async {
  final random = math.Random();
  var delay = policy.initialDelay;
  for (var attempt = 1; ; attempt++) {
    try {
      final future = fn();
      final timeout = policy.attemptTimeout;
      return timeout == null ? await future : await future.timeout(timeout);
    } catch (e) {
      final mayRetry = retryable?.call(e) ?? e is TimeoutException;
      if (!mayRetry || attempt >= policy.maxAttempts) rethrow;
      onRetry?.call(attempt, e);
      // Full jitter: uniform in [delay/2, delay].
      final jitterMs =
          delay.inMilliseconds ~/ 2 +
          random.nextInt(delay.inMilliseconds ~/ 2 + 1);
      await Future<void>.delayed(Duration(milliseconds: jitterMs));
      delay = delay * 2;
      if (delay > policy.maxDelay) delay = policy.maxDelay;
    }
  }
}

class _CacheEntry<V> {
  _CacheEntry(this.value, this.storedAt);
  final V value;
  final DateTime storedAt;
}

/// In-flight dedupe + TTL cache for API reads: concurrent callers for
/// the same key share one request, fresh values are served from
/// memory, and the map is bounded (oldest evicted first). Keys must
/// include the account/role scope (per-login isolation) and values
/// must not outlive sign-out: call [clear] on logout.
class FFDedupeCache<K, V> {
  FFDedupeCache({
    this.ttl = FFPerfTargets.apiCacheTtl,
    this.maxEntries = 100,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _clock;
  final Map<K, _CacheEntry<V>> _entries = <K, _CacheEntry<V>>{};
  final Map<K, Future<V>> _inFlight = <K, Future<V>>{};

  int hits = 0;
  int misses = 0;
  int deduped = 0;

  Future<V> getOrLoad(
    K key,
    Future<V> Function() loader, {
    Duration? ttl,

    /// Serve the stale value immediately and refresh in the
    /// background (errors on refresh are swallowed, stale kept).
    bool staleWhileRevalidate = false,
  }) {
    final entry = _entries[key];
    if (entry != null) {
      final fresh = _clock().difference(entry.storedAt) < (ttl ?? this.ttl);
      if (fresh) {
        hits++;
        return Future<V>.value(entry.value);
      }
      if (staleWhileRevalidate) {
        hits++;
        if (!_inFlight.containsKey(key)) {
          unawaited(_load(key, loader).catchError((_) => entry.value));
        }
        return Future<V>.value(entry.value);
      }
    }
    final pending = _inFlight[key];
    if (pending != null) {
      deduped++;
      return pending;
    }
    misses++;
    return _load(key, loader);
  }

  Future<V> _load(K key, Future<V> Function() loader) {
    final future = loader()
        .then((value) {
          _entries.remove(key);
          _entries[key] = _CacheEntry<V>(value, _clock());
          while (_entries.length > maxEntries) {
            _entries.remove(_entries.keys.first);
          }
          return value;
        })
        .whenComplete(() => _inFlight.remove(key));
    _inFlight[key] = future;
    return future;
  }

  void invalidate(K key) => _entries.remove(key);
  void clear() => _entries.clear();
  int get size => _entries.length;
}

class FFOfflineEntry {
  FFOfflineEntry({
    required this.id,
    required this.type,
    required this.payload,
    DateTime? enqueuedAt,
    this.attempts = 0,
  }) : enqueuedAt = enqueuedAt ?? DateTime.now();

  /// Idempotency key: enqueueing the same id twice is a no-op, and
  /// the server must treat a replayed id as already-applied.
  final String id;
  final String type;

  /// JSON-safe payload. Never put secrets, OTPs or payment data here;
  /// persistence (if any) is the caller's choice via [toJson].
  final Map<String, dynamic> payload;
  final DateTime enqueuedAt;
  int attempts;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'type': type,
    'payload': payload,
    'enqueuedAt': enqueuedAt.toIso8601String(),
    'attempts': attempts,
  };

  static FFOfflineEntry fromJson(Map<String, dynamic> json) => FFOfflineEntry(
    id: '${json['id']}',
    type: '${json['type']}',
    payload: (json['payload'] as Map).cast<String, dynamic>(),
    enqueuedAt: DateTime.tryParse('${json['enqueuedAt']}'),
    attempts: (json['attempts'] as num?)?.toInt() ?? 0,
  );
}

/// Ordered offline write queue: actions taken without connectivity
/// replay in order on reconnect. Flush stops at the first failure
/// (order preserved, nothing dropped); pair with [ffRetry] inside
/// the sender for transient errors.
class FFOfflineQueue {
  FFOfflineQueue({this.maxEntries = 200});

  final int maxEntries;
  final List<FFOfflineEntry> _entries = <FFOfflineEntry>[];
  bool _flushing = false;

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  /// False when full or when [FFOfflineEntry.id] is already queued.
  bool enqueue(FFOfflineEntry entry) {
    if (_entries.length >= maxEntries) return false;
    if (_entries.any((e) => e.id == entry.id)) return false;
    _entries.add(entry);
    return true;
  }

  /// Sends queued entries oldest-first. Returns how many were sent;
  /// the rest stay queued for the next reconnect.
  Future<int> flush(Future<void> Function(FFOfflineEntry) sender) async {
    if (_flushing) return 0;
    _flushing = true;
    var sent = 0;
    try {
      while (_entries.isNotEmpty) {
        final entry = _entries.first;
        entry.attempts++;
        try {
          await sender(entry);
        } catch (_) {
          break;
        }
        _entries.removeAt(0);
        sent++;
      }
    } finally {
      _flushing = false;
    }
    return sent;
  }

  List<Map<String, dynamic>> toJson() =>
      _entries.map((e) => e.toJson()).toList();

  void restore(List<dynamic> json) {
    _entries
      ..clear()
      ..addAll(
        json.whereType<Map>().map(
          (e) => FFOfflineEntry.fromJson(e.cast<String, dynamic>()),
        ),
      );
  }
}
