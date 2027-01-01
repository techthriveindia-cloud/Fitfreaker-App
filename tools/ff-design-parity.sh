#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/design-parity
export CI=true
{
echo "START $(date) DESIGN-PARITY"
unzip -o -q ff-design-sync.zip && echo "UNZIP:$?"
~/flutter/bin/dart format lib/core/theme.dart lib/app/coach.dart lib/app/chat.dart lib/app/auth_flow.dart lib/app/trainer_app.dart lib/app/user_app.dart lib/app/phase2.dart test/design_parity_test.dart
~/flutter/bin/flutter analyze > phase2-shots/design-parity/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/design-parity/analyze.log)"; grep 'error •' phase2-shots/design-parity/analyze.log | head -20; tail -1 phase2-shots/design-parity/analyze.log
~/flutter/bin/flutter test --timeout 120s -r expanded > phase2-shots/design-parity/test.log 2>&1; echo "TEST:$?"; tail -5 phase2-shots/design-parity/test.log
xcrun simctl list devices booted | head -4
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/design-parity/build.log 2>&1; echo "BUILD:$?"; tail -3 phase2-shots/design-parity/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
xcrun simctl launch booted com.welness; sleep 20
xcrun simctl io booted screenshot phase2-shots/design-parity/login-52.png >/dev/null 2>&1; echo "SHOT:$? $(stat -f%z phase2-shots/design-parity/login-52.png 2>/dev/null)"
zip -q -r phase2-shots/design-parity/sync-back.zip lib test docs/PROTOTYPE_NATIVE_DESIGN_PARITY.md phase2-shots/design-parity/login-52.png phase2-shots/design-parity/analyze.log phase2-shots/design-parity/test.log && echo "SYNCBACK:$(stat -f%z phase2-shots/design-parity/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/design-parity/run.log 2>&1
cat phase2-shots/design-parity/run.log
