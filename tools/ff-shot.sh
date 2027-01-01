#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl launch booted com.welness > shot.log 2>&1
sleep 20
xcrun simctl io booted screenshot phase2-shots/home2.png >> shot.log 2>&1
echo DONE >> shot.log
