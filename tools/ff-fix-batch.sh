#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/pending
export CI=true
{
echo "START $(date) FIXBATCH"
~/flutter/bin/flutter analyze > phase2-shots/pending/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/pending/analyze.log)"; tail -1 phase2-shots/pending/analyze.log
~/flutter/bin/flutter test --timeout 90s -r expanded > phase2-shots/pending/test.log 2>&1; echo "TEST:$?"; tail -5 phase2-shots/pending/test.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/pending/build-fast.log 2>&1; echo "BUILD:$?"; tail -2 phase2-shots/pending/build-fast.log
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in trainer-diet-builder:trainer trainer-client-diet:trainer trainer-workout-builder:trainer trainer-slots:trainer coach-about:user coach-offline-slots:user health-reports:user meal-photo:user; do
  screen=${spec%%:*}; role=${spec##*:}
  xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
  xcrun simctl spawn booted defaults write com.welness flutter.ff_screen "$screen"
  xcrun simctl spawn booted defaults write com.welness flutter.ff_role "$role"
  xcrun simctl launch booted com.welness >/dev/null 2>&1; echo "LAUNCH $screen:$?"
  sleep 22
  xcrun simctl io booted screenshot phase2-shots/pending/$screen.png >/dev/null 2>&1; echo "SHOT $screen:$? $(stat -f%z phase2-shots/pending/$screen.png)"
done
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl spawn booted defaults delete com.welness flutter.ff_screen 2>/dev/null
xcrun simctl spawn booted defaults delete com.welness flutter.ff_role 2>/dev/null
echo "DONE $(date)"
} > phase2-shots/pending/fix-batch.log 2>&1
cat phase2-shots/pending/fix-batch.log
