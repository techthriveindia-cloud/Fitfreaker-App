#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/pending
export CI=true
{
echo "DIAG $(date)"
timeout 90 ~/flutter/bin/flutter test test/pending_screens_test.dart --plain-name 'coach profile tabs render' -r expanded > phase2-shots/pending/coach-one.log 2>&1; echo "COACH:$?"; tail -50 phase2-shots/pending/coach-one.log
xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
SIMCTL_CHILD_FF_SCREEN=trainer-diet-builder SIMCTL_CHILD_FF_ROLE=trainer timeout 25 xcrun simctl launch --console-pty booted com.welness > phase2-shots/pending/diet-console.log 2>&1; echo "LAUNCH:$?"; tail -80 phase2-shots/pending/diet-console.log
xcrun simctl io booted screenshot phase2-shots/pending/trainer-diet-builder-diag.png; echo "SHOT:$?"; ls -l phase2-shots/pending/trainer-diet-builder-diag.png
echo "DIAGDONE $(date)"
} > phase2-shots/pending/diag.log 2>&1
cat phase2-shots/pending/diag.log
