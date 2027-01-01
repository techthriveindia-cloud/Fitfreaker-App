import '../../core/config.dart';

/// Cashfree: KYC pending (MOA/AOA + VCIP). Flagged OFF until activated.
/// Live flow must be: Edge Function creates order (secret server-side) ->
/// Cashfree checkout -> webhook verifies signature -> enrollment created server-side.
/// Client never sets price, never holds secret, never marks paid.
///
/// SECURITY (2027-01-01 audit): the prototype's test-mode enrollment
/// (coach flow writing paymentStatus 'paid' locally) is a local-store
/// limitation only. It must never be treated as proof of payment by
/// any server, payout or access decision.
class PaymentService {
  bool get enabled =>
      AppConfig.cashfreeEnabled &&
      const {'test', 'live'}.contains(AppConfig.cashfreeEnv);

  Future<void> enroll({
    required String trainerId,
    required String packageId,
  }) async {
    // IDs only: no amount/price parameter exists by design, so a
    // tampered client cannot set its own price through this API.
    final idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
    if (!idPattern.hasMatch(trainerId) || !idPattern.hasMatch(packageId)) {
      throw ArgumentError('Invalid trainer or package.');
    }
    if (!enabled) {
      throw StateError(
        'Payments not live yet (Cashfree KYC pending). Test build: no charge.',
      );
    }
    throw UnimplementedError(
      'Wire Cashfree test checkout after KYC + webhook endpoint',
    );
  }
}
