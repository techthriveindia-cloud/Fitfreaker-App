#!/bin/bash
# Review20 screenshots: one simulator build, FF_SCREEN via defaults.
# No TestFlight. Output: phase2-shots/review20/*.png + shots.log
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/review20
export CI=true
{
echo "START $(date) REVIEW20-SHOTS"
unzip -o -q ff-review20-sync.zip && echo "UNZIP:$?"
python3 tools/ff-native20.py > phase2-shots/review20/native-shots.log 2>&1; echo "NATIVE:$?"
~/flutter/bin/flutter pub get > phase2-shots/review20/pubget-shots.log 2>&1; echo "PUBGET:$?"
~/flutter/bin/dart format lib test > phase2-shots/review20/format-shots.log 2>&1; echo "FORMAT:$?"; tail -1 phase2-shots/review20/format-shots.log
xcrun simctl list devices booted | head -4
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/review20/build-shots.log 2>&1; echo "BUILD:$?"; tail -3 phase2-shots/review20/build-shots.log
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
# name:screen:role:sleep
for spec in \
  01-login:login:user:14 \
  02-home-first:home:user:18 \
  03-coach-packages:coach-packages:user:16 \
  04-ask-doubts:coach-about:user:16 \
  05-gym-map:gym-map:user:26 \
  06-user-create-workout:user-create-workout:user:16 \
  07-health-overview:health-compare:user:16 \
  08-health-reports:health-reports:user:16 \
  09-health-detail:health-detail:user:16 \
  10-diet:diet:user:16 \
  11-medication:medication:user:16 \
  12-medication-add:medication-add:user:16 \
  13-workout-finish:workout-finish:user:16 \
  14-setup-checklist:home:user:16 \
  15-trainer-diet-monitor:trainer-client-diet:trainer:16 \
  16-trainer-diet-meals:trainer-client-diet-meals:trainer:16 \
  17-trainer-workout-day:trainer-client-workout-day:trainer:16 \
  18-trainer-plans:trainer-plans:trainer:16 \
  19-youtube-preview:workout-record-demo:user:26 \
  ; do
  name=$(echo "$spec" | cut -d: -f1); screen=$(echo "$spec" | cut -d: -f2)
  role=$(echo "$spec" | cut -d: -f3); wait_s=$(echo "$spec" | cut -d: -f4)
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  xcrun simctl spawn booted defaults write com.welness flutter.ff_screen "$screen"
  xcrun simctl spawn booted defaults write com.welness ff_screen "$screen"
  xcrun simctl spawn booted defaults write com.welness flutter.ff_role "$role"
  xcrun simctl spawn booted defaults write com.welness ff_role "$role"
  container=$(xcrun simctl get_app_container booted com.welness data)
  mkdir -p "$container/Documents"
  printf "%s\n%s\n" "$screen" "$role" > "$container/Documents/ff_harness.txt"
  mkdir -p "$container/tmp"; printf "%s\n%s\n" "$screen" "$role" > "$container/tmp/ff_harness.txt"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; echo "LAUNCH $name:$?"
  sleep "$wait_s"
  xcrun simctl io booted screenshot "phase2-shots/review20/$name.png" >/dev/null 2>&1
  echo "SHOT $name:$? $(stat -f%z "phase2-shots/review20/$name.png" 2>/dev/null)"
done
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
# Push verification: FF_PUSH debugPrint lines from the simulator log.
xcrun simctl spawn booted log show --last 20m --predicate 'process == "Runner"' 2>/dev/null | grep -E "FF_PUSH|FF_HARNESS" | tail -20 > phase2-shots/review20/push-log.txt
echo "PUSHLOG lines=$(wc -l < phase2-shots/review20/push-log.txt)"
cat phase2-shots/review20/push-log.txt
zip -q -r phase2-shots/review20/shots.zip phase2-shots/review20/*.png \
  phase2-shots/review20/push-log.txt lib test pubspec.yaml pubspec.lock \
  ios/Runner/Info.plist ios/Runner/AppDelegate.swift \
  ios/Runner/Runner.entitlements ios/Runner.xcodeproj/project.pbxproj \
  android/app/src/main/AndroidManifest.xml android/app/build.gradle.kts \
  && echo "SHOTSZIP:$(stat -f%z phase2-shots/review20/shots.zip)"
echo "DONE $(date)"
} > phase2-shots/review20/shots.log 2>&1
cat phase2-shots/review20/shots.log
