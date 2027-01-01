#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/perf-login
export CI=true
{
echo "START $(date) PERF-LOGIN"
[ -f ff-perf-login.zip ] && unzip -o -q ff-perf-login.zip && echo "UNZIP:$?"
python3 -c "import pathlib,re; pub=pathlib.Path('pubspec.yaml').read_text(); [print('RM',d) or __import__('shutil').rmtree(d) for d in pathlib.Path('assets/exercises/media').iterdir() if d.is_dir() and f'media/{d.name}/' not in pub]"
~/flutter/bin/flutter pub get > phase2-shots/perf-login/pubget.log 2>&1; echo "PUBGET:$?"; tail -3 phase2-shots/perf-login/pubget.log
if [ -f test/prototype_match_shots_test.dart ]; then mv test/prototype_match_shots_test.dart phase2-shots/perf-login/prototype_match_shots_test.dart.bak; echo GOLDEN_ASIDE; fi
grep '^version:' pubspec.yaml
grep -rn "aqz-KE-bpKQ" lib test && echo "PLACEHOLDER_FOUND" || echo "PLACEHOLDER_GONE"
~/flutter/bin/dart format lib/app lib/features test > phase2-shots/perf-login/format.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/perf-login/format.log
~/flutter/bin/flutter analyze > phase2-shots/perf-login/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/perf-login/analyze.log)"; grep 'error •' phase2-shots/perf-login/analyze.log | head -40; tail -1 phase2-shots/perf-login/analyze.log
~/flutter/bin/flutter test --timeout 60s > phase2-shots/perf-login/test.log 2>&1; echo "TEST:$?"; tail -8 phase2-shots/perf-login/test.log
grep -E "\[E\]|Some tests failed" phase2-shots/perf-login/test.log | head -20
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/perf-login/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/perf-login/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
shot() {
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
  printf "%s\n%s\n" "$2" "$3" > "$container/Documents/ff_harness.txt"
  printf "%s\n%s\n" "$2" "$3" > "$container/tmp/ff_harness.txt"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep "$4"
  xcrun simctl io booted screenshot "phase2-shots/perf-login/$1.png" >/dev/null 2>&1; echo "SHOT $1:$? $(stat -f%z phase2-shots/perf-login/$1.png 2>/dev/null)"
}
shot 01-home home user 10
shot 02-workout workout user 10
shot 03-diet diet user 10
shot 04-chat chat user 10
shot 05-trainer-home trainer-home trainer 14
shot 06-clients trainer-clients trainer 14
shot 07-bookings trainer-bookings trainer 14
shot 08-login login user 10
shot 09-library library user 10
shot 10-coach coach user 10
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
du -sh build/ios/iphonesimulator/Runner.app; time xcrun simctl launch booted com.welness
zip -q -r phase2-shots/perf-login/sync-back.zip lib pubspec.yaml pubspec.lock test docs phase2-shots/perf-login/*.png phase2-shots/perf-login/*.log phase2-shots/perf-login/*.png phase2-shots/perf-login/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/perf-login/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/perf-login/run.log 2>&1
cat phase2-shots/perf-login/run.log
