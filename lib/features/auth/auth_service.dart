import 'package:firebase_auth/firebase_auth.dart';

/// Auth abstraction so the UI never changes when real OTP lands.
/// Testing build: [DummyAuthService] (code 123456, labelled in UI).
/// Launch: [FirebasePhoneAuthService] — Phone Auth, India (+91) only,
/// after google-services.json / GoogleService-Info.plist + APNs are added.
/// Server must verify the ID token and bind role (user/trainer) in Supabase.
///
/// SECURITY (2027-01-01 audit): dummy OTP means anyone who knows a
/// phone number can sign in as that user/trainer on this device. It
/// must be removed (not just hidden) before any external/production
/// build with real data; see docs/SECURITY_AUDIT_2027-01-01.md.
abstract class AuthService {
  bool get isDummy;
  Future<void> sendOtp(String phone10);
  Future<bool> verifyOtp(String phone10, String code);
  Future<void> signOut();
}

/// Indian mobile: 10 digits starting 6-9 (same rule as login UI).
bool isValidIndianMobile(String phone10) =>
    RegExp(r'^[6-9]\d{9}$').hasMatch(phone10.replaceAll(RegExp(r'\D'), ''));

class DummyAuthService implements AuthService {
  static const dummyCode = '123456';
  static const maxAttempts = 5;
  int _attempts = 0;
  DateTime? _lockedUntil;
  DateTime? _lastSend;

  @override
  bool get isDummy => true;

  @override
  Future<void> sendOtp(String phone10) async {
    if (!isValidIndianMobile(phone10)) {
      throw ArgumentError('Enter a valid 10-digit Indian mobile number');
    }
    // Resend throttle (UI also has a 30s timer; enforce here too so a
    // second caller cannot bypass it). Real SMS rate limiting must be
    // server/Firebase-side: client throttles are not a security control.
    final now = DateTime.now();
    if (_lastSend != null && now.difference(_lastSend!).inSeconds < 5) {
      throw StateError('Please wait a few seconds before resending.');
    }
    _lastSend = now;
    _attempts = 0;
  }

  @override
  Future<bool> verifyOtp(String phone10, String code) async {
    if (!isValidIndianMobile(phone10)) return false;
    final now = DateTime.now();
    if (_lockedUntil != null && now.isBefore(_lockedUntil!)) return false;
    final clean = code.replaceAll(RegExp(r'\D'), '');
    if (clean.length != 6) return false;
    if (clean == dummyCode) {
      _attempts = 0;
      return true;
    }
    if (++_attempts >= maxAttempts) {
      _attempts = 0;
      _lockedUntil = now.add(const Duration(minutes: 1));
    }
    return false;
  }

  @override
  Future<void> signOut() async {}
}

class FirebasePhoneAuthService implements AuthService {
  final _auth = FirebaseAuth.instance;
  String? _verificationId;
  String? _phone;
  @override
  bool get isDummy => false;

  @override
  Future<void> sendOtp(String phone10) async {
    final number = phone10.replaceAll(RegExp(r'\D'), '');
    if (!isValidIndianMobile(number)) {
      throw ArgumentError('Enter a valid 10-digit Indian mobile number');
    }
    _phone = number;
    _verificationId = null;
    // verificationFailed fires asynchronously; throwing inside it (old
    // code) was an uncaught error and leaked provider detail. Capture
    // and surface one sanitized message instead.
    Object? failure;
    await _auth.verifyPhoneNumber(
      phoneNumber: '+91$number',
      timeout: const Duration(seconds: 60),
      verificationCompleted: (c) async {
        try {
          await _auth.signInWithCredential(c);
        } catch (_) {
          failure = StateError('Could not verify. Please try again.');
        }
      },
      verificationFailed: (_) =>
          failure = StateError('Could not send OTP. Please try again.'),
      codeSent: (id, _) => _verificationId = id,
      codeAutoRetrievalTimeout: (_) {},
    );
    if (failure != null) throw failure!;
  }

  @override
  Future<bool> verifyOtp(String phone10, String code) async {
    final id = _verificationId;
    final clean = code.replaceAll(RegExp(r'\D'), '');
    // Bind the code to the number it was sent to.
    if (id == null || clean.length != 6) return false;
    if (phone10.replaceAll(RegExp(r'\D'), '') != _phone) return false;
    try {
      final cred = await _auth.signInWithCredential(
        PhoneAuthProvider.credential(verificationId: id, smsCode: clean),
      );
      if (cred.user != null) _verificationId = null;
      return cred.user != null;
    } on FirebaseAuthException {
      // Wrong/expired code: generic false, no provider detail to UI.
      return false;
    }
  }

  Future<String?> idToken() async => _auth.currentUser?.getIdToken();

  @override
  Future<void> signOut() async {
    _verificationId = null;
    _phone = null;
    await _auth.signOut();
  }
}
