#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/lite
export CI=true
{
echo "START $(date) LITE"
unzip -o -q ff-lite-sync.zip && echo "UNZIP:$?"
~/flutter/bin/dart format lib test > phase2-shots/lite/format.log 2>&1; echo "FORMAT:$?"; tail -1 phase2-shots/lite/format.log
~/flutter/bin/flutter analyze > phase2-shots/lite/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/lite/analyze.log)"; grep 'error •' phase2-shots/lite/analyze.log | head -20; tail -1 phase2-shots/lite/analyze.log
~/flutter/bin/flutter test --timeout 120s -r expanded > phase2-shots/lite/test.log 2>&1; echo "TEST:$?"; tail -5 phase2-shots/lite/test.log
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/lite/build.log 2>&1; echo "BUILD:$?"; tail -3 phase2-shots/lite/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in 01-login:login:user:14 02-home:home:user:16 03-coach:coach-packages:user:16 04-diet:diet:user:16 05-health:health-compare:user:16 06-trainer-plans:trainer-plans:trainer:16; do
 name=$(echo "$spec"|cut -d: -f1); screen=$(echo "$spec"|cut -d: -f2); role=$(echo "$spec"|cut -d: -f3); wait_s=$(echo "$spec"|cut -d: -f4)
 xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
 container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
 printf "%s\n%s\n" "$screen" "$role" > "$container/Documents/ff_harness.txt"
 printf "%s\n%s\n" "$screen" "$role" > "$container/tmp/ff_harness.txt"
 xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep "$wait_s"
 xcrun simctl io booted screenshot "phase2-shots/lite/$name.png" >/dev/null 2>&1; echo "SHOT $name:$? $(stat -f%z phase2-shots/lite/$name.png 2>/dev/null)"
done
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q -r phase2-shots/lite/sync-back.zip lib test phase2-shots/lite/*.png phase2-shots/lite/analyze.log phase2-shots/lite/test.log && echo "SYNCBACK:$(stat -f%z phase2-shots/lite/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/lite/run.log 2>&1
cat phase2-shots/lite/run.log
