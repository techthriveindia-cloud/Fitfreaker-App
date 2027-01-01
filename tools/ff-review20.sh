#!/bin/bash
# Review bugs 1-21 batch 1: sync, native config, pub get, format,
# analyze, test. No TestFlight. Logs: phase2-shots/review20/
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/review20
export CI=true
{
echo "START $(date) REVIEW20-BATCH1"
unzip -o -q ff-review20-sync.zip && echo "UNZIP:$?"
python3 tools/ff-native20.py; echo "NATIVE:$?"
~/flutter/bin/flutter --version 2>&1 | head -2
~/flutter/bin/flutter pub get > phase2-shots/review20/pubget.log 2>&1; echo "PUBGET:$?"; tail -3 phase2-shots/review20/pubget.log
~/flutter/bin/dart format lib test > phase2-shots/review20/format.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/review20/format.log
~/flutter/bin/flutter analyze > phase2-shots/review20/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/review20/analyze.log) warnings=$(grep -c 'warning •' phase2-shots/review20/analyze.log) infos=$(grep -c 'info •' phase2-shots/review20/analyze.log)"; grep 'error •' phase2-shots/review20/analyze.log | head -40; tail -1 phase2-shots/review20/analyze.log
~/flutter/bin/flutter test --timeout 120s -r expanded > phase2-shots/review20/test.log 2>&1; echo "TEST:$?"; tail -5 phase2-shots/review20/test.log
grep -E "\[E\]|Some tests failed" phase2-shots/review20/test.log | head -30
# sync-back: formatted lib/test + native files for VM source of truth
zip -q -r phase2-shots/review20/sync-back.zip lib test pubspec.yaml pubspec.lock \
  ios/Runner/Info.plist ios/Runner/AppDelegate.swift \
  ios/Runner/Runner.entitlements ios/Runner.xcodeproj/project.pbxproj \
  android/app/src/main/AndroidManifest.xml android/app/build.gradle.kts \
  && echo "SYNCBACK:$(stat -f%z phase2-shots/review20/sync-back.zip)"
xcrun simctl list devices booted 2>&1 | head -5
echo "DONE $(date)"
} > phase2-shots/review20/batch1.log 2>&1
cat phase2-shots/review20/batch1.log
