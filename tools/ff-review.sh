#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/pending
export CI=true
{
echo "START $(date) REVIEW"
~/flutter/bin/flutter analyze > phase2-shots/pending/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/pending/analyze.log)"; tail -1 phase2-shots/pending/analyze.log
~/flutter/bin/flutter test --timeout 90s -r expanded > phase2-shots/pending/test.log 2>&1; echo "TEST:$?"; tail -4 phase2-shots/pending/test.log
for spec in coach-about:user trainer-workout-builder:trainer trainer-slots:trainer coach-offline-slots:user meal-photo:user; do
  screen=${spec%%:*}; role=${spec##*:}
  ~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart --dart-define=FF_SCREEN=$screen --dart-define=FF_ROLE=$role > phase2-shots/pending/build-$screen.log 2>&1; echo "BUILD $screen:$?"
  xcrun simctl terminate booted com.welness 2>/dev/null
  xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL $screen:$?"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; echo "LAUNCH $screen:$?"
  sleep 22
  xcrun simctl io booted screenshot phase2-shots/pending/$screen.png >/dev/null 2>&1; echo "SHOT $screen:$? $(stat -f%z phase2-shots/pending/$screen.png)"
done
echo "DONE $(date)"
} > phase2-shots/pending/review.log 2>&1
cat phase2-shots/pending/review.log
