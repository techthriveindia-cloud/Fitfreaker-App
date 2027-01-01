# Release checklist — test package
- [ ] flutter analyze && flutter test && integration_test on real Android + iPhone
- [ ] Crash/pen test: cross-account, price tamper, thread spoof, fake upload, trainer self-approval
- [ ] Firebase OTP real device (+91 only), resend/rate-limit, billing alert, reCAPTCHA defence on
- [ ] Supabase RLS pen-test, storage signed URLs, realtime chat/notifications
- [ ] Cashfree test-mode order+webhook+refund (only after KYC for live)
- [ ] Version/build bump, release notes, screenshots (real logo, Free on iOS & Android)
- [ ] Android: signed AAB -> Play internal testing track (com.welness)
- [ ] iOS: archive -> TestFlight internal (needs Mac/Xcode/signing, v1.1 build slot)
- [ ] Privacy labels, data safety, account deletion, support@fitfreaker.com monitored
- [ ] Invite testers, feedback form, crash dashboard watched daily
CI: .github/workflows/build.yml (analyze/test + Android AAB on tag; iOS job needs macos runner + signing secrets)
