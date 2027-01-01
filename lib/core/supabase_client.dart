import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';

/// Central DB. Anon key only + RLS. Service-role never in app.
///
/// NOT YET WIRED into the prototype (local store is the data layer).
/// Before connecting real accounts:
///  1. Apply + pen-test RLS (supabase/SECURITY_RLS_HARDENING.sql after
///     the central-db schema/policies) — anon key + no RLS = open DB.
///  2. Bind identity server-side: verify the Firebase ID token in an
///     Edge Function and mint a Supabase JWT whose app_metadata carries
///     account_id/role. Never trust a client-supplied phone/role.
///  3. Session storage: supabase_flutter's default local storage is
///     plaintext SharedPreferences. Pass a flutter_secure_storage-backed
///     LocalStorage (Keychain/Keystore) before real sessions land, and
///     call db.auth.signOut() on logout (store.signOut alone does not
///     revoke a server session).
Future<void>? _initSupabaseFuture;

/// Deduped: concurrent callers share one initialise, and repeat
/// calls after success are free. A failed attempt clears the memo
/// so a later call can retry. Still never called at app startup:
/// connect lazily when the backend is actually needed.
Future<void> initSupabase() {
  return _initSupabaseFuture ??= () async {
    try {
      AppConfig.assertReady();
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        anonKey: AppConfig.supabaseAnonKey,
      );
    } catch (_) {
      _initSupabaseFuture = null;
      rethrow;
    }
  }();
}

SupabaseClient get db => Supabase.instance.client;
