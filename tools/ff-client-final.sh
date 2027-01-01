#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/client-parity
{
echo "START $(date) CLIENT-FINAL"
~/flutter/bin/dart format lib/app/final_sync.dart lib/app/user_app.dart test/batch_e_integration_test.dart
~/flutter/bin/flutter analyze > phase2-shots/client-parity/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/client-parity/analyze.log)"; tail -1 phase2-shots/client-parity/analyze.log
~/flutter/bin/flutter test test/design_parity_test.dart test/batch_e_integration_test.dart test/screen_audit_test.dart > phase2-shots/client-parity/test-targeted.log 2>&1; echo "TEST:$?"; tail -6 phase2-shots/client-parity/test-targeted.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/client-parity/build.log 2>&1; echo "BUILD:$?"; tail -3 phase2-shots/client-parity/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in 01-home:home:user 06-diet:diet:user; do
 name=$(echo "$spec"|cut -d: -f1); screen=$(echo "$spec"|cut -d: -f2); role=$(echo "$spec"|cut -d: -f3)
 xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
 container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
 printf "%s\n%s\n" "$screen" "$role" > "$container/Documents/ff_harness.txt"
 printf "%s\n%s\n" "$screen" "$role" > "$container/tmp/ff_harness.txt"
 xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep 10
 xcrun simctl io booted screenshot "phase2-shots/client-parity/$name.png" >/dev/null 2>&1; echo "SHOT $name:$? $(stat -f%z phase2-shots/client-parity/$name.png 2>/dev/null)"
done
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q phase2-shots/client-parity/sync-back2.zip lib/app/final_sync.dart lib/app/user_app.dart test/batch_e_integration_test.dart phase2-shots/client-parity/01-home.png phase2-shots/client-parity/06-diet.png phase2-shots/client-parity/analyze.log phase2-shots/client-parity/test-targeted.log phase2-shots/client-parity/build.log && echo "SYNCBACK2:$(stat -f%z phase2-shots/client-parity/sync-back2.zip)"
echo "DONE $(date)"
} > phase2-shots/client-parity/final.log 2>&1
cat phase2-shots/client-parity/final.log
