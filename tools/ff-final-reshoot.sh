#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/final-parity/trainer
export CI=true
{
echo "START $(date) FINAL-RESHOOT"
[ -f ff-final-reshoot.zip ] && unzip -o -q ff-final-reshoot.zip && echo "UNZIP:$?"
~/flutter/bin/dart format lib/app/trainer_app.dart > phase2-shots/final-parity/format2.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/final-parity/format2.log
~/flutter/bin/flutter analyze > phase2-shots/final-parity/analyze2.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/final-parity/analyze2.log)"; grep 'error •' phase2-shots/final-parity/analyze2.log | head -20; tail -1 phase2-shots/final-parity/analyze2.log
~/flutter/bin/flutter test --timeout 120s test/screen_audit_test.dart test/trainer_review_bugs_test.dart test/pending_screens_test.dart > phase2-shots/final-parity/test2.log 2>&1; echo "TEST:$?"; tail -4 phase2-shots/final-parity/test2.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/final-parity/build2.log 2>&1; echo "BUILD:$?"; tail -3 phase2-shots/final-parity/build2.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in 13-profile:trainer-profile 19-slots:trainer-slots 20-showcase:trainer-showcase 21-earnings:trainer-earnings; do
 name=$(echo "$spec"|cut -d: -f1); screen=$(echo "$spec"|cut -d: -f2)
 xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
 container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
 printf "%s\ntrainer\n" "$screen" > "$container/Documents/ff_harness.txt"
 printf "%s\ntrainer\n" "$screen" > "$container/tmp/ff_harness.txt"
 xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep 16
 xcrun simctl io booted screenshot "phase2-shots/final-parity/trainer/$name.png" >/dev/null 2>&1; echo "SHOT $name:$? $(stat -f%z phase2-shots/final-parity/trainer/$name.png 2>/dev/null)"
done
cp phase2-shots/final-parity/trainer/13-profile.png phase2-shots/final-parity/trainer/19-slots.png phase2-shots/final-parity/trainer/20-showcase.png phase2-shots/final-parity/trainer/21-earnings.png phase2-shots/trainer-match/
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q phase2-shots/final-parity/sync-back2.zip lib/app/trainer_app.dart phase2-shots/final-parity/trainer/13-profile.png phase2-shots/final-parity/trainer/19-slots.png phase2-shots/final-parity/trainer/20-showcase.png phase2-shots/final-parity/trainer/21-earnings.png phase2-shots/final-parity/format2.log phase2-shots/final-parity/analyze2.log phase2-shots/final-parity/test2.log phase2-shots/final-parity/build2.log && echo "SYNCBACK2:$(stat -f%z phase2-shots/final-parity/sync-back2.zip)"
echo "DONE $(date)"
} > phase2-shots/final-parity/run2.log 2>&1
cat phase2-shots/final-parity/run2.log
