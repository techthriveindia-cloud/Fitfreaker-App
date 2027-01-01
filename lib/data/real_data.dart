import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Real-data wiring (Supabase REST, read-only catalogue) behind a flag.
///
/// OFF by default and UI-invisible: with no `--dart-define=FF_REAL_DATA=true`
/// nothing here runs, no network call is made, and pricing stays exactly
/// the local [Catalogue] values in store.dart. With the flag on, app
/// startup fire-and-forgets [loadRealDataOnce] after the first frame; on
/// success the remote package prices are held in [RemoteCatalogue] and
/// `Catalogue.price/monthlyBase/sessionPrice` read them, so every existing
/// screen shows real prices with zero widget changes. On ANY failure
/// (flag off, missing/invalid config, non-200, timeout, malformed or
/// incomplete rows) the local catalogue is kept untouched — the app must
/// never show a half-mapped price list.
///
/// Scope of this step (deliberately small):
///  * `packages` (id, name, duration_days, online_price_paise,
///    offline_price_paise, active) -> the 5 existing duration slots.
///  * `coach_categories` fetched best-effort and held in
///    [RemoteCatalogue.categories]; NOT rewired into coach UI yet,
///    because coach filters key off local category keys/titles and a
///    title-only swap could break matching. `Catalogue.coachCategories`
///    exposes it for the next step.
///  * No login/OTP change, no writes, no user data. Anon/publishable
///    key only, and only safe with RLS anon-read on active catalogue
///    rows applied server-side first (see docs/REAL_DATA.md).
///
/// Next step (not here): Firebase Phone OTP -> verify ID token in an
/// Edge Function -> mint Supabase JWT (app_metadata account_id/role)
/// -> per-login RLS data. Until then dummy OTP/local store remain.
///
/// Exact flag usage:
///   flutter run --dart-define=FF_REAL_DATA=true \
///     --dart-define=FF_SUPABASE_ANON_KEY=<publishable anon key>
/// URL defaults to the FitFreaker project below; override with
/// FF_SUPABASE_URL (or the existing SUPABASE_URL / FF_AI_VISION_URL).
/// SUPABASE_ANON_KEY is accepted as a fallback key name. Never pass a
/// service-role key: anything in the binary is extractable.

/// Public project URL (already in .env.example.json; not a secret).
const ffSupabaseDefaultUrl = 'https://xzmsbvtwnpmferdkmnbs.supabase.co';

class RealDataConfig {
  const RealDataConfig({
    required this.enabled,
    required this.baseUrl,
    required this.anonKey,
  });

  final bool enabled;
  final String baseUrl;
  final String anonKey;

  factory RealDataConfig.fromEnvironment() => RealDataConfig.resolve(
    enabled: const bool.fromEnvironment('FF_REAL_DATA'),
    ffUrl: const String.fromEnvironment('FF_SUPABASE_URL'),
    supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
    aiVisionUrl: const String.fromEnvironment('FF_AI_VISION_URL'),
    ffAnonKey: const String.fromEnvironment('FF_SUPABASE_ANON_KEY'),
    supabaseAnonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
  );

  /// Pure/testable resolution. First non-empty value wins per field;
  /// the AI vision URL contributes only its origin.
  factory RealDataConfig.resolve({
    required bool enabled,
    String ffUrl = '',
    String supabaseUrl = '',
    String aiVisionUrl = '',
    String ffAnonKey = '',
    String supabaseAnonKey = '',
  }) {
    var url = ffUrl.trim();
    if (url.isEmpty) url = supabaseUrl.trim();
    if (url.isEmpty && aiVisionUrl.trim().isNotEmpty) {
      final ai = Uri.tryParse(aiVisionUrl.trim());
      if (ai != null && ai.hasScheme && ai.host.isNotEmpty) {
        url = ai.origin;
      }
    }
    if (url.isEmpty) url = ffSupabaseDefaultUrl;
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    final key = ffAnonKey.trim().isNotEmpty
        ? ffAnonKey.trim()
        : supabaseAnonKey.trim();
    return RealDataConfig(enabled: enabled, baseUrl: url, anonKey: key);
  }

  /// Endpoint + key are safe to call. The service_role / placeholder
  /// checks are tripwires against pasting the wrong key, mirroring
  /// AppConfig; they are not a substitute for RLS.
  bool get hasUsableEndpoint {
    final uri = Uri.tryParse(baseUrl);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.endsWith('.supabase.co') &&
        anonKey.length >= 20 &&
        !anonKey.contains('service_role') &&
        !anonKey.startsWith('REPLACE');
  }
}

/// One HTTP response, abstracted so tests inject a fake transport.
class RealDataResponse {
  const RealDataResponse(this.statusCode, this.body);
  final int statusCode;
  final String body;
}

typedef RealDataFetcher = Future<RealDataResponse> Function(
  Uri uri,
  Map<String, String> headers,
);

/// Default transport: dart:io HttpClient, same pattern as the existing
/// AI calls (phase2.dart / ai_nutrition.dart). Body capped so a wrong
/// endpoint cannot stream unbounded data into memory.
Future<RealDataResponse> ffHttpGet(Uri uri, Map<String, String> headers) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(uri);
    headers.forEach(req.headers.set);
    final resp = await req.close().timeout(const Duration(seconds: 10));
    final bytes = <int>[];
    await for (final chunk in resp) {
      bytes.addAll(chunk);
      if (bytes.length > 512 * 1024) {
        throw const FormatException('response too large');
      }
    }
    return RealDataResponse(resp.statusCode, utf8.decode(bytes));
  } finally {
    client.close(force: true);
  }
}

/// Remote prices in whole rupees, keyed by the existing duration label
/// ('1 Session', '1 Month', '3 Months', '6 Months', '1 Year') so
/// Catalogue lookups need no model change.
class RemotePackagePrices {
  const RemotePackagePrices(this._byLabel);

  /// label -> (onlineRupees, offlineRupees)
  final Map<String, ({int online, int offline})> _byLabel;

  int? priceFor(String mode, String durationLabel) {
    final p = _byLabel[durationLabel];
    if (p == null) return null;
    return mode == 'online' ? p.online : p.offline;
  }

  int? monthlyBase(String mode) => priceFor(mode, '1 Month');
  int? sessionPrice(String mode) => priceFor(mode, '1 Session');

  Map<String, ({int online, int offline})> get byLabel =>
      Map.unmodifiable(_byLabel);
}

/// Process-wide holder consulted by Catalogue (store.dart). Null until
/// a complete, valid remote catalogue has been applied.
abstract final class RemoteCatalogue {
  static RemotePackagePrices? _prices;
  static List<String>? _categories;
  static int _version = 0;

  static RemotePackagePrices? get prices => _prices;
  static List<String>? get categories => _categories;
  static bool get hasRemotePrices => _prices != null;

  /// Bumped on every apply; the app shell mixes it into its home
  /// cache key so already-built screens repaint with real prices.
  static int get version => _version;

  static void apply({RemotePackagePrices? prices, List<String>? categories}) {
    if (prices == null && categories == null) return;
    if (prices != null) _prices = prices;
    if (categories != null) _categories = List.unmodifiable(categories);
    _version++;
  }

  static void clearForTest() {
    _prices = null;
    _categories = null;
    _version = 0;
  }
}

/// Canonical slots: label must match Catalogue.durations exactly.
/// duration_days ranges tolerate 28-31-day months / 360-day years.
const _slots = <({String label, int minDays, int maxDays, Set<String> names})>[
  (
    label: '1 Session',
    minDays: 1,
    maxDays: 2,
    names: {'1session', 'onesession', 'single session', 'session'},
  ),
  (
    label: '1 Month',
    minDays: 25,
    maxDays: 35,
    names: {'1month', 'onemonth', 'monthly'},
  ),
  (
    label: '3 Months',
    minDays: 80,
    maxDays: 100,
    names: {'3months', 'threemonths', 'quarterly'},
  ),
  (
    label: '6 Months',
    minDays: 170,
    maxDays: 200,
    names: {'6months', 'sixmonths', 'halfyearly'},
  ),
  (
    label: '1 Year',
    minDays: 350,
    maxDays: 380,
    names: {'1year', 'oneyear', '12months', 'yearly', 'annual'},
  ),
];

String _normaliseName(Object? raw) =>
    '${raw ?? ''}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Parse `packages` rows. Returns null (=> local fallback) unless ALL
/// five slots map exactly once with positive prices: the UI indexes
/// durations 0-4, so a partial remote list is worse than local prices.
/// Unknown extra packages are ignored; a name/duration_days mismatch
/// on a canonical slot is treated as corrupt data and rejected.
RemotePackagePrices? parseRemotePackages(Object? decoded) {
  if (decoded is! List) return null;
  final byLabel = <String, ({int online, int offline})>{};
  for (final row in decoded) {
    if (row is! Map) return null;
    if (row['active'] == false) continue;
    final name = _normaliseName(row['name']);
    final days = row['duration_days'];
    ({String label, int minDays, int maxDays, Set<String> names})? byName;
    ({String label, int minDays, int maxDays, Set<String> names})? byDays;
    for (final slot in _slots) {
      if (slot.names.contains(name)) byName = slot;
      if (days is num && days >= slot.minDays && days <= slot.maxDays) {
        byDays = slot;
      }
    }
    if (byName != null && byDays != null && byName.label != byDays.label) {
      return null; // corrupt row: name and duration disagree
    }
    final slot = byName ?? byDays;
    if (slot == null) continue; // unknown extra package: ignore
    if (byLabel.containsKey(slot.label)) return null; // ambiguous duplicate
    final online = _paiseToRupees(row['online_price_paise']);
    final offline = _paiseToRupees(row['offline_price_paise']);
    if (online == null || offline == null) return null;
    byLabel[slot.label] = (online: online, offline: offline);
  }
  if (byLabel.length != _slots.length) return null; // incomplete set
  return RemotePackagePrices(byLabel);
}

int? _paiseToRupees(Object? raw) {
  if (raw is! num || raw <= 0) return null;
  final rupees = (raw / 100).round();
  return rupees > 0 ? rupees : null;
}

/// Parse `coach_categories` rows of unknown exact schema: title from
/// title/name/label/display_name, inactive rows skipped, sorted by
/// sort_order/order/position when present, de-duplicated. Null when
/// nothing usable (table absent / no anon policy / empty) — graceful.
List<String>? parseCoachCategories(Object? decoded) {
  if (decoded is! List) return null;
  final rows = <({int index, num order, String title})>[];
  for (var i = 0; i < decoded.length; i++) {
    final row = decoded[i];
    String title;
    num order = i;
    if (row is String) {
      title = row.trim();
    } else if (row is Map) {
      if (row['active'] == false || row['is_active'] == false) continue;
      title =
          '${row['title'] ?? row['name'] ?? row['label'] ?? row['display_name'] ?? ''}'
              .trim();
      final rawOrder = row['sort_order'] ?? row['order'] ?? row['position'];
      if (rawOrder is num) order = rawOrder;
    } else {
      continue;
    }
    if (title.isNotEmpty) rows.add((index: i, order: order, title: title));
  }
  if (rows.isEmpty) return null;
  rows.sort((a, b) {
    final byOrder = a.order.compareTo(b.order);
    return byOrder != 0 ? byOrder : a.index.compareTo(b.index);
  });
  final seen = <String>{};
  final titles = <String>[
    for (final r in rows)
      if (seen.add(r.title.toLowerCase())) r.title,
  ];
  return titles.isEmpty ? null : titles;
}

enum RealDataStatus { disabled, notConfigured, applied, fallback }

class RealDataLoadResult {
  const RealDataLoadResult(
    this.status, {
    this.packagesApplied = false,
    this.categoriesApplied = false,
    this.detail = '',
  });

  final RealDataStatus status;
  final bool packagesApplied;
  final bool categoriesApplied;

  /// Safe diagnostic (status codes only; never key or response body).
  final String detail;
}

class SupabaseRealDataService {
  SupabaseRealDataService({
    required this.config,
    RealDataFetcher fetcher = ffHttpGet,
    this.timeout = const Duration(seconds: 10),
  }) : _fetcher = fetcher;

  final RealDataConfig config;
  final RealDataFetcher _fetcher;
  final Duration timeout;

  Map<String, String> get _headers => {
    'apikey': config.anonKey,
    'Authorization': 'Bearer ${config.anonKey}',
    'Accept': 'application/json',
  };

  Uri _restUri(String table, Map<String, String> query) =>
      Uri.parse('${config.baseUrl}/rest/v1/$table')
          .replace(queryParameters: query);

  /// Fetch + apply. Never throws: every failure path keeps local data.
  Future<RealDataLoadResult> load() async {
    if (!config.enabled) {
      return const RealDataLoadResult(
        RealDataStatus.disabled,
        detail: 'FF_REAL_DATA off; local catalogue',
      );
    }
    if (!config.hasUsableEndpoint) {
      return const RealDataLoadResult(
        RealDataStatus.notConfigured,
        detail: 'missing/invalid Supabase URL or anon key; local catalogue',
      );
    }

    var packagesApplied = false;
    var detail = '';
    try {
      final resp = await _fetcher(
        _restUri('packages', {
          'select': 'id,name,duration_days,online_price_paise,offline_price_paise,active',
          'active': 'eq.true',
          'order': 'duration_days.asc',
        }),
        _headers,
      ).timeout(timeout);
      if (resp.statusCode != 200) {
        detail = 'packages HTTP ${resp.statusCode}; local catalogue';
      } else {
        final prices = parseRemotePackages(jsonDecode(resp.body));
        if (prices == null) {
          detail = 'packages incomplete/invalid; local catalogue';
        } else {
          RemoteCatalogue.apply(prices: prices);
          packagesApplied = true;
        }
      }
    } catch (_) {
      detail = 'packages fetch failed; local catalogue';
    }

    // Categories are independent and best-effort: a missing table or
    // missing anon policy (404/401/403) must not block package prices.
    var categoriesApplied = false;
    try {
      final resp = await _fetcher(
        _restUri('coach_categories', {'select': '*', 'limit': '100'}),
        _headers,
      ).timeout(timeout);
      if (resp.statusCode == 200) {
        final categories = parseCoachCategories(jsonDecode(resp.body));
        if (categories != null) {
          RemoteCatalogue.apply(categories: categories);
          categoriesApplied = true;
        }
      }
    } catch (_) {
      // Graceful: local categories stay.
    }

    return RealDataLoadResult(
      packagesApplied ? RealDataStatus.applied : RealDataStatus.fallback,
      packagesApplied: packagesApplied,
      categoriesApplied: categoriesApplied,
      detail: detail,
    );
  }
}

Future<RealDataLoadResult>? _loadOnceFuture;

/// Deduped startup load (concurrent callers share one fetch). A failed
/// attempt clears the memo so a later explicit call can retry; the
/// flag-off path returns immediately with no network call.
Future<RealDataLoadResult> loadRealDataOnce({
  SupabaseRealDataService? service,
}) {
  return _loadOnceFuture ??= () async {
    final result =
        await (service ??
                SupabaseRealDataService(
                  config: RealDataConfig.fromEnvironment(),
                ))
            .load();
    if (result.status == RealDataStatus.fallback) _loadOnceFuture = null;
    return result;
  }();
}
