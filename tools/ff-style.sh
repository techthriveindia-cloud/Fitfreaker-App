#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/tour3
{
echo "START $(date)"
export CI=true
~/flutter/bin/flutter pub get > phase2-shots/pubget-style.log 2>&1; echo "PUBGET:$?"
~/flutter/bin/flutter analyze > phase2-shots/analyze-style.log 2>&1; echo "ANALYZE:$?"; tail -3 phase2-shots/analyze-style.log
~/flutter/bin/flutter test > phase2-shots/test-style.log 2>&1; echo "TEST:$?"; tail -3 phase2-shots/test-style.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/build-style.log 2>&1; echo "BUILD:$?"
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
xcrun simctl launch booted com.welness; echo "LAUNCH:$?"
sleep 4
xcrun simctl io booted screenshot phase2-shots/style-home.png; echo "SHOT:$?"
nohup bash -c 'for i in $(seq 1 300); do xcrun simctl io booted screenshot --type=jpeg ~/Documents/Fitfreaker-App/phase2-shots/tour3/t-$(date +%H%M%S).jpg >/dev/null 2>&1; sleep 8; done' >/dev/null 2>&1 &
echo "TOUR_PID:$!"
echo "DONE $(date)"
} > phase2-shots/style.log 2>&1
cat phase2-shots/style.log
