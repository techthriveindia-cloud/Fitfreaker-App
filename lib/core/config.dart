abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const cashfreeEnabled = bool.fromEnvironment('CASHFREE_ENABLED');
  static const cashfreeEnv = String.fromEnvironment(
    'CASHFREE_ENV',
    defaultValue: 'test',
  );

  /// Public config only. The anon/publishable key is safe to ship ONLY
  /// with RLS enabled + tested on every table (see
  /// docs/SECURITY_AUDIT_2027-01-01.md). A service-role key, payment
  /// secret or Gemini key must never be passed via --dart-define:
  /// anything in the binary is extractable.
  // Env values are compile-time constants, so validate once.
  static final bool supabaseConfigValid = _validateSupabaseConfig();

  static bool _validateSupabaseConfig() {
    final uri = Uri.tryParse(supabaseUrl);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.endsWith('.supabase.co') &&
        supabaseAnonKey.isNotEmpty &&
        // Tripwire against pasting the wrong key (role claim is plain
        // base64 in a JWT). Not a substitute for server-side secrets.
        !supabaseAnonKey.contains('service_role');
  }

  static void assertReady() {
    assert(
      supabaseConfigValid,
      'Pass --dart-define-from-file=.env.<flavor>.json (public config only, '
      'https Supabase URL + publishable anon key, RLS applied first)',
    );
    // Asserts are stripped in release; fail closed instead of silently
    // talking to a plaintext/wrong endpoint with a user session.
    if (!supabaseConfigValid) {
      throw StateError('Backend is not configured securely.');
    }
  }
}

enum AppFlavor { user, trainer }
