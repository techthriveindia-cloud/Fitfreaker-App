#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/final
{
echo "START $(date)"
export CI=true
~/flutter/bin/flutter analyze > phase2-shots/analyze-final.log 2>&1; echo "ANALYZE:$?"; grep -c "error •" phase2-shots/analyze-final.log; tail -1 phase2-shots/analyze-final.log
~/flutter/bin/flutter test > phase2-shots/test-final.log 2>&1; echo "TEST:$?"; tail -1 phase2-shots/test-final.log
for spec in login:user home:user coach:user workout:user diet:user progress:user chat:user trainer-home:trainer trainer-bookings:trainer trainer-clients:trainer trainer-plans:trainer trainer-profile:trainer; do
  screen=${spec%%:*}; role=${spec##*:}
  ~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart --dart-define=FF_SCREEN=$screen --dart-define=FF_ROLE=$role > phase2-shots/final/build-$screen.log 2>&1; echo "BUILD $screen:$?"
  xcrun simctl terminate booted com.welness 2>/dev/null
  xcrun simctl install booted build/ios/iphonesimulator/Runner.app >/dev/null 2>&1; echo "INSTALL $screen:$?"
  xcrun simctl launch booted com.welness >/dev/null 2>&1
  sleep 6
  xcrun simctl io booted screenshot phase2-shots/final/$screen.png >/dev/null 2>&1; echo "SHOT $screen:$?"
done
# normal build restore
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/final/build-normal.log 2>&1; echo "BUILD normal:$?"
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app >/dev/null 2>&1; echo "INSTALL normal:$?"
xcrun simctl launch booted com.welness; echo "LAUNCH normal:$?"
ls phase2-shots/tour3 | wc -l; ls phase2-shots/tour2 2>/dev/null | wc -l
echo "DONE $(date)"
} > phase2-shots/final.log 2>&1
cat phase2-shots/final.log
