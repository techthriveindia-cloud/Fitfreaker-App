#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/pending
{
echo "START $(date)"
export CI=true
~/flutter/bin/flutter analyze > phase2-shots/pending/analyze.log 2>&1; echo "ANALYZE:$?"; grep -c "error •" phase2-shots/pending/analyze.log; tail -1 phase2-shots/pending/analyze.log
~/flutter/bin/flutter test > phase2-shots/pending/test.log 2>&1; echo "TEST:$?"; tail -3 phase2-shots/pending/test.log
for spec in trainer-client-diet:trainer trainer-client-workout:trainer trainer-workout-builder:trainer trainer-diet-builder:trainer trainer-slots:trainer trainer-showcase:trainer trainer-earnings:trainer coach-about:user coach-results:user coach-reviews:user coach-packages:user coach-offline-slots:user video-call:user account:user help:user crop:user health-compare:user health-reports:user own-diet:user meal-photo:user; do
  screen=${spec%%:*}; role=${spec##*:}
  ~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart --dart-define=FF_SCREEN=$screen --dart-define=FF_ROLE=$role > phase2-shots/pending/build-$screen.log 2>&1; echo "BUILD $screen:$?"
  xcrun simctl terminate booted com.welness 2>/dev/null
  xcrun simctl install booted build/ios/iphonesimulator/Runner.app >/dev/null 2>&1; echo "INSTALL $screen:$?"
  xcrun simctl launch booted com.welness >/dev/null 2>&1
  sleep 5
  xcrun simctl io booted screenshot phase2-shots/pending/$screen.png >/dev/null 2>&1; echo "SHOT $screen:$?"
done
# normal build restore + tour capture for interactive taps (meal photo/offline/slots/crop/help)
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/pending/build-normal.log 2>&1; echo "BUILD normal:$?"
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app >/dev/null 2>&1; echo "INSTALL normal:$?"
open -a Simulator
xcrun simctl launch booted com.welness; echo "LAUNCH normal:$?"
mkdir -p phase2-shots/pending/tour
nohup bash -c 'cd ~/Documents/Fitfreaker-App; for i in $(seq 1 200); do ts=$(date +%H%M%S); xcrun simctl io booted screenshot phase2-shots/pending/tour/t-$ts.png >/dev/null 2>&1; sips -s format jpeg -s formatOptions 60 --resampleWidth 540 phase2-shots/pending/tour/t-$ts.png --out phase2-shots/pending/tour/t-$ts.jpg >/dev/null 2>&1; rm -f phase2-shots/pending/tour/t-$ts.png; sleep 6; done' > phase2-shots/pending/tour/loop.log 2>&1 &
echo "TOUR_PID:$!"
echo "DONE $(date)"
} > phase2-shots/pending.log 2>&1
cat phase2-shots/pending.log
