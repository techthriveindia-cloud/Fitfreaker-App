#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
~/flutter/bin/flutter run -d C8A82755-F1BC-4232-BAE4-2C1195691C39 -t lib/main_user.dart --dart-define=FF_SCREEN=home --dart-define=FF_ROLE=user > run-home.log 2>&1 &
PID=$!
sleep 180
xcrun simctl io booted screenshot phase2-shots/home2.png
kill $PID 2>/dev/null
sleep 2
echo RUN_DONE >> run-home.log
