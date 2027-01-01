#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
mkdir -p phase2-shots
rm -f phase2-shots/e2e-done.log
echo "START $(date)" > phase2-shots/run.log
~/flutter/bin/flutter pub get > phase2-shots/pubget.log 2>&1; echo "PUBGET:$?" >> phase2-shots/run.log
~/flutter/bin/flutter analyze > phase2-shots/analyze.log 2>&1; echo "ANALYZE:$?" >> phase2-shots/run.log
~/flutter/bin/flutter test > phase2-shots/test.log 2>&1; echo "TEST:$?" >> phase2-shots/run.log
xcrun simctl list devices booted > phase2-shots/sim-booted.log 2>&1
if ! grep -q "(Booted)" phase2-shots/sim-booted.log; then
  xcrun simctl boot C8A82755-F1BC-4232-BAE4-2C1195691C39 >> phase2-shots/run.log 2>&1
  sleep 20
fi
open -a Simulator
xcrun simctl list devices booted >> phase2-shots/sim-booted.log 2>&1
for spec in workout:user diet:user trainer-bookings:trainer health:user home:user; do
  screen=${spec%%:*}; role=${spec##*:}
  echo "BUILD $screen $role $(date)" >> phase2-shots/run.log
  ~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart --dart-define=FF_SCREEN=$screen --dart-define=FF_ROLE=$role > phase2-shots/build-$screen.log 2>&1
  echo "BUILD_DONE $screen:$?" >> phase2-shots/run.log
  xcrun simctl terminate booted com.welness 2>/dev/null
  xcrun simctl install booted build/ios/iphonesimulator/Runner.app >> phase2-shots/run.log 2>&1; echo "INSTALL $screen:$?" >> phase2-shots/run.log
  xcrun simctl launch booted com.welness >> phase2-shots/run.log 2>&1; echo "LAUNCH $screen:$?" >> phase2-shots/run.log
  sleep 15
  xcrun simctl io booted screenshot phase2-shots/$screen.png >> phase2-shots/run.log 2>&1; echo "SHOT $screen:$?" >> phase2-shots/run.log
done
echo "ALL_DONE $(date)" >> phase2-shots/run.log
echo ALL_DONE > phase2-shots/e2e-done.log
