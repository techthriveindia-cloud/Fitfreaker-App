#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
mkdir -p phase2-shots
rm -f phase2-shots/interactive-done.log
echo "START $(date)" > phase2-shots/interactive.log
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/build-interactive.log 2>&1
echo "BUILD:$?" >> phase2-shots/interactive.log
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl uninstall booted com.welness >> phase2-shots/interactive.log 2>&1; echo "UNINSTALL:$?" >> phase2-shots/interactive.log
xcrun simctl install booted build/ios/iphonesimulator/Runner.app >> phase2-shots/interactive.log 2>&1; echo "INSTALL:$?" >> phase2-shots/interactive.log
open -a Simulator
xcrun simctl launch booted com.welness >> phase2-shots/interactive.log 2>&1; echo "LAUNCH:$?" >> phase2-shots/interactive.log
sleep 15
xcrun simctl io booted screenshot phase2-shots/interactive-login.png >> phase2-shots/interactive.log 2>&1; echo "SHOT:$?" >> phase2-shots/interactive.log
echo "DONE $(date)" >> phase2-shots/interactive.log
echo DONE > phase2-shots/interactive-done.log
