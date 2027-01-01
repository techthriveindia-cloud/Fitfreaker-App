#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
mkdir -p phase2-shots/tour2
rm -f phase2-shots/resume-done.log
echo "START $(date)" > phase2-shots/resume.log
~/flutter/bin/flutter analyze > phase2-shots/analyze2.log 2>&1; echo "ANALYZE:$?" >> phase2-shots/resume.log
tail -1 phase2-shots/analyze2.log >> phase2-shots/resume.log
~/flutter/bin/flutter test > phase2-shots/test2.log 2>&1; echo "TEST:$?" >> phase2-shots/resume.log
tail -1 phase2-shots/test2.log >> phase2-shots/resume.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/build-resume.log 2>&1; echo "BUILD:$?" >> phase2-shots/resume.log
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl uninstall booted com.welness >> phase2-shots/resume.log 2>&1; echo "UNINSTALL:$?" >> phase2-shots/resume.log
xcrun simctl install booted build/ios/iphonesimulator/Runner.app >> phase2-shots/resume.log 2>&1; echo "INSTALL:$?" >> phase2-shots/resume.log
open -a Simulator
xcrun simctl launch booted com.welness >> phase2-shots/resume.log 2>&1; echo "LAUNCH:$?" >> phase2-shots/resume.log
sleep 12
xcrun simctl io booted screenshot phase2-shots/resume-login.png >> phase2-shots/resume.log 2>&1; echo "SHOT:$?" >> phase2-shots/resume.log
# background tour capture every 8s for ~40 min
nohup zsh -c 'cd ~/Documents/Fitfreaker-App; for i in {1..300}; do ts=$(date +%H%M%S); xcrun simctl io booted screenshot phase2-shots/tour2/t-$ts.png >/dev/null 2>&1; sips -s format jpeg -s formatOptions 65 --resampleWidth 540 phase2-shots/tour2/t-$ts.png --out phase2-shots/tour2/t-$ts.jpg >/dev/null 2>&1; rm -f phase2-shots/tour2/t-$ts.png; sleep 8; done; echo done > phase2-shots/tour2/done.log' > phase2-shots/tour2/loop.log 2>&1 &
echo "TOUR_PID:$!" >> phase2-shots/resume.log
echo "DONE $(date)" >> phase2-shots/resume.log
echo DONE > phase2-shots/resume-done.log
