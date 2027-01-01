#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
{
echo "START $(date)"
[ -f ff-final-sync.zip ] && unzip -o -q ff-final-sync.zip && echo "UNZIP:$?"
~/flutter/bin/dart format lib/app/trainer_app.dart lib/app/user_app.dart test/health_review_bugs_test.dart >/dev/null 2>&1; echo "FORMAT:$?"
~/flutter/bin/flutter analyze > phase2-shots/final-sync/analyze2.log 2>&1; echo "ANALYZE errors=$(grep -c 'error •' phase2-shots/final-sync/analyze2.log)"; grep 'error •' phase2-shots/final-sync/analyze2.log | head -20; tail -1 phase2-shots/final-sync/analyze2.log
~/flutter/bin/flutter test --timeout 120s > phase2-shots/final-sync/test2.log 2>&1; echo "TEST:$?"; tail -6 phase2-shots/final-sync/test2.log
zip -q -r phase2-shots/final-sync/sync-back2.zip lib test pubspec.yaml phase2-shots/final-sync/*.log && echo "SYNCBACK2:$(stat -f%z phase2-shots/final-sync/sync-back2.zip)"
echo "DONE $(date)"
} > phase2-shots/final-sync/run2.log 2>&1
cat phase2-shots/final-sync/run2.log
