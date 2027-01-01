import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fitfreaker/data/real_data.dart';
import 'package:fitfreaker/data/store.dart';

/// Real-data layer (FF_REAL_DATA): fake transport only, no network,
/// no real key. Local Catalogue values are the expected fallback:
/// online monthly 1400 / session 499, offline monthly 10000 / 999.

const _testKey = 'test-anon-key-1234567890';

RealDataConfig _config({bool enabled = true, String key = _testKey}) =>
    RealDataConfig.resolve(enabled: enabled, ffAnonKey: key);

List<Map<String, Object?>> _packageRows() => [
  {
    'id': 'p1',
    'name': '1 Session',
    'duration_days': 1,
    'online_price_paise': 59900,
    'offline_price_paise': 119900,
    'active': true,
  },
  {
    'id': 'p2',
    'name': '1 Month',
    'duration_days': 30,
    'online_price_paise': 150000,
    'offline_price_paise': 1100000,
    'active': true,
  },
  {
    'id': 'p3',
    'name': '3 Months',
    'duration_days': 90,
    'online_price_paise': 382500,
    'offline_price_paise': 2805000,
    'active': true,
  },
  {
    'id': 'p4',
    'name': '6 Months',
    'duration_days': 180,
    'online_price_paise': 675000,
    'offline_price_paise': 4950000,
    'active': true,
  },
  {
    'id': 'p5',
    'name': '1 Year',
    'duration_days': 365,
    'online_price_paise': 1170000,
    'offline_price_paise': 8580000,
    'active': true,
  },
];

class _FakeTransport {
  _FakeTransport(this.handler);
  final RealDataResponse Function(Uri uri) handler;
  final calls = <({Uri uri, Map<String, String> headers})>[];

  Future<RealDataResponse> call(Uri uri, Map<String, String> headers) async {
    calls.add((uri: uri, headers: headers));
    return handler(uri);
  }
}

_FakeTransport _okTransport({bool categories = true}) => _FakeTransport((uri) {
  if (uri.path.endsWith('/packages')) {
    return RealDataResponse(200, jsonEncode(_packageRows()));
  }
  if (uri.path.endsWith('/coach_categories')) {
    return categories
        ? RealDataResponse(
            200,
            jsonEncode([
              {'id': 'c2', 'title': 'Personal Training', 'sort_order': 2},
              {'id': 'c1', 'name': 'Fitness & Nutrition', 'sort_order': 1},
              {'id': 'c3', 'title': 'Hidden', 'active': false},
            ]),
          )
        : const RealDataResponse(404, '{"message":"not found"}');
  }
  return const RealDataResponse(404, '{}');
});

void main() {
  tearDown(RemoteCatalogue.clearForTest);

  group('config resolution', () {
    test('defaults to FitFreaker project URL, flag off by default shape', () {
      final c = RealDataConfig.resolve(enabled: false);
      expect(c.baseUrl, ffSupabaseDefaultUrl);
      expect(c.hasUsableEndpoint, isFalse); // no key
    });

    test('FF_ values win, SUPABASE_ fallback, AI URL gives origin', () {
      final c = RealDataConfig.resolve(
        enabled: true,
        aiVisionUrl:
            'https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/meal-vision',
        supabaseAnonKey: _testKey,
      );
      expect(c.baseUrl, ffSupabaseDefaultUrl);
      expect(c.anonKey, _testKey);
      expect(c.hasUsableEndpoint, isTrue);

      final ff = RealDataConfig.resolve(
        enabled: true,
        ffUrl: 'https://example.supabase.co/',
        supabaseUrl: 'https://other.supabase.co',
        ffAnonKey: _testKey,
        supabaseAnonKey: 'other-key-1234567890123',
      );
      expect(ff.baseUrl, 'https://example.supabase.co');
      expect(ff.anonKey, _testKey);
    });

    test('service_role / placeholder / non-https keys rejected', () {
      expect(
        _config(key: 'x.service_role.y123456789').hasUsableEndpoint,
        isFalse,
      );
      expect(
        _config(key: 'REPLACE_WITH_PUBLISHABLE_ANON_KEY').hasUsableEndpoint,
        isFalse,
      );
      final http = RealDataConfig.resolve(
        enabled: true,
        ffUrl: 'http://xzmsbvtwnpmferdkmnbs.supabase.co',
        ffAnonKey: _testKey,
      );
      expect(http.hasUsableEndpoint, isFalse);
    });
  });

  group('package parsing', () {
    test('complete set maps paise to rupees per slot/mode', () {
      final prices = parseRemotePackages(_packageRows())!;
      expect(prices.sessionPrice('online'), 599);
      expect(prices.monthlyBase('online'), 1500);
      expect(prices.priceFor('offline', '6 Months'), 49500);
      expect(prices.priceFor('online', '1 Year'), 11700);
    });

    test('name variants and day ranges map to canonical slots', () {
      final rows = _packageRows();
      rows[0]['name'] = 'Single Session';
      rows[1]['name'] = 'Monthly';
      rows[1]['duration_days'] = 31;
      rows[4]['name'] = '12 Months';
      rows[4]['duration_days'] = 360;
      expect(parseRemotePackages(rows), isNotNull);
    });

    test('incomplete / duplicate / mismatch / bad price rejected', () {
      expect(parseRemotePackages(_packageRows().sublist(0, 4)), isNull);

      final dup = _packageRows()..add({..._packageRows()[1], 'id': 'px'});
      expect(parseRemotePackages(dup), isNull);

      final mismatch = _packageRows();
      mismatch[3]['duration_days'] = 30; // named 6 Months, 30 days
      expect(parseRemotePackages(mismatch), isNull);

      final badPrice = _packageRows();
      badPrice[1]['online_price_paise'] = 0;
      expect(parseRemotePackages(badPrice), isNull);

      final inactive = _packageRows();
      inactive[2]['active'] = false;
      expect(parseRemotePackages(inactive), isNull);

      expect(parseRemotePackages({'not': 'a list'}), isNull);
      expect(parseRemotePackages(null), isNull);
    });

    test('unknown extra package ignored, set still applies', () {
      final rows = _packageRows()
        ..add({
          'id': 'p9',
          'name': '2 Weeks',
          'duration_days': 14,
          'online_price_paise': 99900,
          'offline_price_paise': 599900,
          'active': true,
        });
      expect(parseRemotePackages(rows), isNotNull);
    });
  });

  group('coach categories parsing', () {
    test('flexible schema, sorted, inactive skipped, deduped', () {
      final titles = parseCoachCategories([
        {'label': 'Yoga', 'position': 2},
        {'title': 'Fitness & Nutrition', 'sort_order': 1},
        {'name': 'yoga', 'sort_order': 3},
        {'title': 'Off', 'is_active': false},
        'Mindset Coaching',
      ]);
      expect(titles, ['Fitness & Nutrition', 'Yoga', 'Mindset Coaching']);
    });

    test('absent/empty/garbage is null, never throws', () {
      expect(parseCoachCategories(null), isNull);
      expect(parseCoachCategories([]), isNull);
      expect(
        parseCoachCategories([
          42,
          {'x': 1},
        ]),
        isNull,
      );
    });
  });

  group('service load + Catalogue integration', () {
    test('flag off: no network call, local prices untouched', () async {
      final fake = _okTransport();
      final result = await SupabaseRealDataService(
        config: _config(enabled: false),
        fetcher: fake.call,
      ).load();
      expect(result.status, RealDataStatus.disabled);
      expect(fake.calls, isEmpty);
      expect(Catalogue.monthlyBase('online'), 1400);
      expect(Catalogue.hasRemotePrices, isFalse);
    });

    test('flag on, no key: notConfigured, no network call', () async {
      final fake = _okTransport();
      final result = await SupabaseRealDataService(
        config: _config(key: ''),
        fetcher: fake.call,
      ).load();
      expect(result.status, RealDataStatus.notConfigured);
      expect(fake.calls, isEmpty);
    });

    test('success: REST shape, headers, prices + categories applied', () async {
      final fake = _okTransport();
      final result = await SupabaseRealDataService(
        config: _config(),
        fetcher: fake.call,
      ).load();
      expect(result.status, RealDataStatus.applied);
      expect(result.packagesApplied, isTrue);
      expect(result.categoriesApplied, isTrue);

      final pkgCall = fake.calls.first;
      expect(pkgCall.uri.path, '/rest/v1/packages');
      expect(pkgCall.uri.queryParameters['active'], 'eq.true');
      expect(pkgCall.uri.queryParameters['select'], contains('duration_days'));
      expect(pkgCall.headers['apikey'], _testKey);
      expect(pkgCall.headers['Authorization'], 'Bearer $_testKey');

      // Existing UI pricing surface now serves remote values.
      expect(Catalogue.monthlyBase('online'), 1500);
      expect(Catalogue.sessionPrice('offline'), 1199);
      expect(Catalogue.price('online', Catalogue.durations[3]), 6750);
      // Gross = remote monthly x months (savings display basis).
      expect(Catalogue.gross('online', Catalogue.durations[3]), 9000);
      expect(Catalogue.coachCategories, [
        'Fitness & Nutrition',
        'Personal Training',
      ]);
      expect(RemoteCatalogue.version, greaterThan(0));
    });

    test('missing coach_categories table is graceful', () async {
      final fake = _okTransport(categories: false);
      final result = await SupabaseRealDataService(
        config: _config(),
        fetcher: fake.call,
      ).load();
      expect(result.status, RealDataStatus.applied);
      expect(result.categoriesApplied, isFalse);
      expect(Catalogue.coachCategories, Catalogue.categories);
    });

    test('HTTP error / throw / partial rows fall back to local', () async {
      for (final handler in <RealDataResponse Function(Uri)>[
        (_) => const RealDataResponse(401, '{"message":"denied"}'),
        (_) => throw StateError('offline'),
        (uri) => uri.path.endsWith('/packages')
            ? RealDataResponse(200, jsonEncode(_packageRows().sublist(0, 3)))
            : const RealDataResponse(404, '{}'),
        (_) => const RealDataResponse(200, 'not json'),
      ]) {
        RemoteCatalogue.clearForTest();
        final result = await SupabaseRealDataService(
          config: _config(),
          fetcher: _FakeTransport(handler).call,
        ).load();
        expect(result.status, RealDataStatus.fallback);
        expect(result.packagesApplied, isFalse);
        expect(Catalogue.monthlyBase('online'), 1400);
        expect(Catalogue.sessionPrice('online'), 499);
        expect(Catalogue.price('offline', Catalogue.durations[4]), 78000);
      }
    });
  });
}
