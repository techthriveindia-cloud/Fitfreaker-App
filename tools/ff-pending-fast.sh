#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/pending
{
echo "START $(date) FAST"
export CI=true
~/flutter/bin/flutter analyze > phase2-shots/pending/analyze.log 2>&1; echo "ANALYZE:$?"; grep -c "error •" phase2-shots/pending/analyze.log; tail -1 phase2-shots/pending/analyze.log
~/flutter/bin/flutter test > phase2-shots/pending/test.log 2>&1; echo "TEST:$?"; tail -3 phase2-shots/pending/test.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/pending/build-fast.log 2>&1; echo "BUILD:$?"; tail -2 phase2-shots/pending/build-fast.log
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in trainer-client-diet:trainer trainer-client-workout:trainer trainer-workout-builder:trainer trainer-diet-builder:trainer trainer-slots:trainer trainer-showcase:trainer trainer-earnings:trainer coach-about:user coach-results:user coach-reviews:user coach-packages:user coach-offline-slots:user video-call:user account:user help:user crop:user health-compare:user health-reports:user own-diet:user meal-photo:user; do
  screen=${spec%%:*}; role=${spec##*:}
  xcrun simctl terminate booted com.welness 2>/dev/null
  SIMCTL_CHILD_FF_SCREEN=$screen SIMCTL_CHILD_FF_ROLE=$role xcrun simctl launch booted com.welness >/dev/null 2>&1; echo "LAUNCH $screen:$?"
  sleep 12
  xcrun simctl io booted screenshot phase2-shots/pending/$screen.png >/dev/null 2>&1; echo "SHOT $screen:$?"
done
echo "DONE $(date)"
} > phase2-shots/pending-fast.log 2>&1
cat phase2-shots/pending-fast.log
