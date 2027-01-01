#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
~/flutter/bin/flutter test > test-phase2.log 2>&1; echo TEST_DONE:$? >> test-phase2.log
xcrun simctl list devices booted > sim-booted.log 2>&1
SIM=$(xcrun simctl list devices booted | grep -Eo '[0-9A-F-]{36}' | head -1)
echo "SIM=$SIM" >> sim-booted.log
mkdir -p phase2-shots
for spec in login:user home:user coach:user workout:user diet:user health:user trainer-home:trainer trainer-bookings:trainer trainer-clients:trainer trainer-plans:trainer trainer-profile:trainer; do
  screen=${spec%%:*}; role=${spec##*:}
  echo "BUILD $screen $role" >> phase2-shots/run.log
  ~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart --dart-define=FF_SCREEN=$screen --dart-define=FF_ROLE=$role > phase2-shots/build-$screen.log 2>&1
  echo "BUILD_DONE $screen:$?" >> phase2-shots/run.log
  xcrun simctl terminate booted com.welness 2>/dev/null
  xcrun simctl install booted build/ios/iphonesimulator/Runner.app >> phase2-shots/run.log 2>&1
  xcrun simctl launch booted com.welness >> phase2-shots/run.log 2>&1
  sleep 15
  xcrun simctl io booted screenshot phase2-shots/$screen.png >> phase2-shots/run.log 2>&1
done
echo ALL_DONE >> phase2-shots/run.log
