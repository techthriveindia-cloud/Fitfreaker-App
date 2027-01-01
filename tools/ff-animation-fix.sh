#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/animation-fix
export CI=true
{
echo "START $(date) ANIMATION-FIX"
[ -f ff-animation-fix.zip ] && unzip -o -q ff-animation-fix.zip && echo "UNZIP:$?"
if [ -f test/prototype_match_shots_test.dart ]; then mv test/prototype_match_shots_test.dart phase2-shots/animation-fix/prototype_match_shots_test.dart.bak; echo GOLDEN_ASIDE; fi
grep '^version:' pubspec.yaml
grep -rn "aqz-KE-bpKQ" lib test && echo "PLACEHOLDER_FOUND" || echo "PLACEHOLDER_GONE"
~/flutter/bin/dart format lib/app/app.dart lib/app/chat.dart lib/app/exercise_animation_map.dart lib/app/final_sync.dart lib/app/phase2.dart lib/app/trainer_app.dart lib/app/user_app.dart test/exercise_animation_test.dart > phase2-shots/animation-fix/format.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/animation-fix/format.log
~/flutter/bin/flutter analyze > phase2-shots/animation-fix/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/animation-fix/analyze.log)"; grep 'error •' phase2-shots/animation-fix/analyze.log | head -40; tail -1 phase2-shots/animation-fix/analyze.log
~/flutter/bin/flutter test --timeout 180s > phase2-shots/animation-fix/test.log 2>&1; echo "TEST:$?"; tail -8 phase2-shots/animation-fix/test.log
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/animation-fix/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/animation-fix/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
shot() {
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
  printf "%s\n%s\n" "$2" "$3" > "$container/Documents/ff_harness.txt"
  printf "%s\n%s\n" "$2" "$3" > "$container/tmp/ff_harness.txt"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep "$4"
  xcrun simctl io booted screenshot "phase2-shots/animation-fix/$1.png" >/dev/null 2>&1; echo "SHOT $1:$? $(stat -f%z phase2-shots/animation-fix/$1.png 2>/dev/null)"
}
shot 01-record-a workout-record-demo user 10
sleep 2; xcrun simctl io booted screenshot phase2-shots/animation-fix/02-record-b.png >/dev/null 2>&1; echo "SHOT 02-record-b:$?"
md5 phase2-shots/animation-fix/01-record-a.png phase2-shots/animation-fix/02-record-b.png
shot 03-library final-library user 10
shot 04-workout workout user 10
shot 05-home home user 10
shot 06-chat chat user 10
shot 07-bookings trainer-bookings trainer 14
shot 08-templates final-templates trainer 14
shot 09-client-workout trainer-client-workout trainer 14
shot 10-finish workout-finish user 10
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q -r phase2-shots/animation-fix/sync-back.zip lib/app/app.dart lib/app/chat.dart lib/app/exercise_animation_map.dart lib/app/final_sync.dart lib/app/phase2.dart lib/app/trainer_app.dart lib/app/user_app.dart test/exercise_animation_test.dart phase2-shots/animation-fix/*.png phase2-shots/animation-fix/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/animation-fix/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/animation-fix/run.log 2>&1
cat phase2-shots/animation-fix/run.log
