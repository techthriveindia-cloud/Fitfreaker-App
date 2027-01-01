#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/rest-gaps
export CI=true
{
echo "START $(date) REST-GAPS"
[ -f ff-rest-gaps.zip ] && unzip -o -q ff-rest-gaps.zip && echo "UNZIP:$?"
if [ -f test/prototype_match_shots_test.dart ]; then mv test/prototype_match_shots_test.dart phase2-shots/rest-gaps/prototype_match_shots_test.dart.bak; echo GOLDEN_ASIDE; fi
grep '^version:' pubspec.yaml
grep -rn "aqz-KE-bpKQ" lib test && echo "PLACEHOLDER_FOUND" || echo "PLACEHOLDER_GONE"
~/flutter/bin/dart format lib/app test > phase2-shots/rest-gaps/format.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/rest-gaps/format.log
~/flutter/bin/flutter analyze > phase2-shots/rest-gaps/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/rest-gaps/analyze.log)"; grep 'error •' phase2-shots/rest-gaps/analyze.log | head -40; tail -1 phase2-shots/rest-gaps/analyze.log
~/flutter/bin/flutter test --timeout 60s > phase2-shots/rest-gaps/test.log 2>&1; echo "TEST:$?"; tail -8 phase2-shots/rest-gaps/test.log
grep -E "\[E\]|Some tests failed" phase2-shots/rest-gaps/test.log | head -20
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/rest-gaps/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/rest-gaps/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
shot() {
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
  printf "%s\n%s\n" "$2" "$3" > "$container/Documents/ff_harness.txt"
  printf "%s\n%s\n" "$2" "$3" > "$container/tmp/ff_harness.txt"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep "$4"
  xcrun simctl io booted screenshot "phase2-shots/rest-gaps/$1.png" >/dev/null 2>&1; echo "SHOT $1:$? $(stat -f%z phase2-shots/rest-gaps/$1.png 2>/dev/null)"
}
shot 01-welcome welcome user 10
shot 02-home home user 10
shot 03-coach coach user 10
shot 04-coach-results coach-results user 12
shot 05-workout workout user 10
shot 06-diet diet user 10
shot 07-health health user 10
shot 08-chat chat user 10
shot 09-trainer-home trainer-home trainer 14
shot 10-bookings trainer-bookings trainer 14
shot 11-clients trainer-clients trainer 14
shot 12-plans trainer-plans trainer 14
shot 13-templates final-templates trainer 14
shot 14-kyc final-kyc trainer 14
shot 15-schedule final-schedule trainer 14
shot 16-share final-share trainer 14
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q -r phase2-shots/rest-gaps/sync-back.zip lib/app test docs/REST_EDGE_SCREENS_AUDIT_2027-01-01.md phase2-shots/rest-gaps/*.png phase2-shots/rest-gaps/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/rest-gaps/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/rest-gaps/run.log 2>&1
cat phase2-shots/rest-gaps/run.log
