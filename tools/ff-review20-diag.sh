#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/review20
export CI=true
{
echo "START $(date) DIAG"
unzip -o -q ff-review20-sync.zip && echo "UNZIP:$?"
~/flutter/bin/flutter pub get >/dev/null 2>&1; echo "PUBGET:$?"
~/flutter/bin/dart format lib test >/dev/null 2>&1; echo "FORMAT:$?"
~/flutter/bin/flutter analyze > phase2-shots/review20/analyze.log 2>&1; echo "ANALYZE errors=$(grep -c 'error •' phase2-shots/review20/analyze.log) warnings=$(grep -c 'warning •' phase2-shots/review20/analyze.log) infos=$(grep -c 'info •' phase2-shots/review20/analyze.log)"
~/flutter/bin/flutter test --timeout 120s > phase2-shots/review20/test.log 2>&1; echo "TEST:$?"; tail -3 phase2-shots/review20/test.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/review20/build-diag.log 2>&1; echo "BUILD:$?"; tail -2 phase2-shots/review20/build-diag.log
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in login:user coach-packages:user gym-map:user; do
  screen=${spec%%:*}; role=${spec##*:}
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  xcrun simctl spawn booted defaults write com.welness flutter.ff_screen "$screen"
  xcrun simctl spawn booted defaults write com.welness ff_screen "$screen"
  xcrun simctl spawn booted defaults write com.welness flutter.ff_role "$role"
  xcrun simctl spawn booted defaults write com.welness ff_role "$role"
  container=$(xcrun simctl get_app_container booted com.welness data)
  mkdir -p "$container/Documents"
  printf "%s\n%s\n" "$screen" "$role" > "$container/Documents/ff_harness.txt"
  mkdir -p "$container/tmp"; printf "%s\n%s\n" "$screen" "$role" > "$container/tmp/ff_harness.txt"
  echo "CONTAINER $container"; ls -l "$container/Documents/ff_harness.txt"; cat "$container/Documents/ff_harness.txt"
  echo "DEFAULTS $(xcrun simctl spawn booted defaults read com.welness flutter.ff_screen)"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; echo "LAUNCH $screen:$?"
  sleep 16
  xcrun simctl io booted screenshot "phase2-shots/review20/diag-$screen.png" >/dev/null 2>&1
  echo "SHOT diag-$screen $(stat -f%z phase2-shots/review20/diag-$screen.png)"
done
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
xcrun simctl spawn booted log show --last 5m --predicate 'process == "Runner"' 2>/dev/null | grep -E "FF_HARNESS|FF_PUSH" | tail -10
echo "DONE $(date)"
} > phase2-shots/review20/diag.log 2>&1
cat phase2-shots/review20/diag.log
