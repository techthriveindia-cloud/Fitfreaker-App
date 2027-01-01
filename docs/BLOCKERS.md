# Blockers to a real TestFlight / Play test package

## P0 — must clear before external testers
1. **Build machine/signing**: macOS+Xcode for iOS; Android keystore for AAB. Neither on this VM.
   Existing IDs: iOS bundle / Android package `com.welness`, App Store id 6808577353 (v1.1 saved, no build).
   Decide: update existing app (same bundle) vs new listing. Updating existing is recommended.
2. **Firebase config files**: `google-services.json` (Android) + `GoogleService-Info.plist` (iOS)
   from project mamba-e9d0a, APNs key for iOS OTP/push, SHA-1/256 for Android. reCAPTCHA SMS defence
   enable failed in console — retry / Firebase support. Blaze billing alerts (10 free SMS/day, then ~₹6.50).
3. **Supabase RLS**: apply `../fitfreaker/central-db/02_rls_policies.sql` (+ storage/realtime 04/05),
   expand 15-table core toward full schema as features land, pen-test cross-account access.
   Bridge Firebase UID -> Supabase account row server-side (Edge Function verifies Firebase ID token,
   mints Supabase JWT / upserts account with server-bound role). Never trust client role/phone.
4. **Cashfree KYC**: MOA + AOA upload + VCIP video; then test-mode keys, webhook (server-side only),
   order creation in Edge Function, signature verification, refunds/commission rules decided.
   Until then payments stay flagged off / test-only. No real charges.
5. **Privacy/store**: privacy policy + terms URLs (support@fitfreaker.com created), account deletion,
   data-safety / App Privacy labels, health disclaimer, trainer verification standards.

## P1
- FCM/APNs push (locked-phone), maps/geospatial for offline gym search, private storage signed URLs,
  AI meal-photo provider + cost/consent, crash reporting (Crashlytics/Sentry), analytics.
- Open PRD decisions: pricing/commission/payout/tax/refund/cancellation/no-show, slot-hold expiry.

## Explicitly not done / not claimed
- No .ipa/.aab produced, nothing uploaded to TestFlight/Play, no dummy data cleared in prototype
  (that edit runs separately), Cashfree not activated, Firebase OTP not yet wired end-to-end in a device build.
