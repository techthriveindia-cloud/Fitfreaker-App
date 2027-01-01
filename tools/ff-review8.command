#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/review8
export CI=true
{
echo "START $(date) REVIEW8"
[ -f ff-review8.zip ] && unzip -o -q ff-review8.zip && echo "UNZIP:$?"
~/flutter/bin/dart format lib/app/user_app.dart lib/app/trainer_app.dart lib/app/common.dart lib/app/phase2.dart lib/core/theme.dart lib/features/nutrition/ai_nutrition.dart test/ai_nutrition_test.dart > phase2-shots/review8/format.log 2>&1; echo "FORMAT:$?"
~/flutter/bin/flutter analyze > phase2-shots/review8/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/review8/analyze.log)"; grep 'error •' phase2-shots/review8/analyze.log | head -40; tail -1 phase2-shots/review8/analyze.log
~/flutter/bin/flutter test --timeout 120s > phase2-shots/review8/test.log 2>&1; echo "TEST:$?"; tail -8 phase2-shots/review8/test.log
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/review8/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/review8/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
shot() {
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
  printf "%s\n%s\n" "$2" "$3" > "$container/Documents/ff_harness.txt"
  printf "%s\n%s\n" "$2" "$3" > "$container/tmp/ff_harness.txt"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep 10
  xcrun simctl io booted screenshot "phase2-shots/review8/$1.png" >/dev/null 2>&1; echo "SHOT $1:$? $(stat -f%z phase2-shots/review8/$1.png 2>/dev/null)"
}
shot 01-home home user
shot 02-coach coach user
shot 03-workout workout user
shot 04-diet diet user
shot 05-health health user
shot 06-medication medication user
shot 07-trainer-profile trainer-profile trainer
shot 08-trainer-home trainer-home trainer
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q -r phase2-shots/review8/sync-back.zip lib/app/user_app.dart lib/app/trainer_app.dart lib/app/common.dart lib/app/phase2.dart lib/core/theme.dart lib/features/nutrition/ai_nutrition.dart phase2-shots/review8/*.png phase2-shots/review8/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/review8/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/review8/run.log 2>&1
cat phase2-shots/review8/run.log
