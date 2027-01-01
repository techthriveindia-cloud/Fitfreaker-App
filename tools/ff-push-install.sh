#!/bin/bash
# Firebase push config install + simulator verify. No TestFlight.
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/push-config
export CI=true
{
echo "START $(date) PUSH-INSTALL"
ls -l GoogleService-Info.plist google-services.json tools/ff-push-config.py
python3 tools/ff-push-config.py GoogleService-Info.plist google-services.json; echo "PUSHCONFIG:$?"
ls -l ios/Runner/GoogleService-Info.plist android/app/google-services.json
echo "pbxproj_plist_refs=$(grep -c GoogleService-Info.plist ios/Runner.xcodeproj/project.pbxproj)"
echo "android_plugin_refs=$(grep -c com.google.gms.google-services android/settings.gradle.kts android/app/build.gradle.kts | tr '\n' ' ')"
~/flutter/bin/flutter pub get > phase2-shots/push-config/pubget.log 2>&1; echo "PUBGET:$?"; tail -3 phase2-shots/push-config/pubget.log
~/flutter/bin/flutter analyze > phase2-shots/push-config/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/push-config/analyze.log) warnings=$(grep -c 'warning •' phase2-shots/push-config/analyze.log) infos=$(grep -c 'info •' phase2-shots/push-config/analyze.log)"; grep 'error •' phase2-shots/push-config/analyze.log | head -20; tail -1 phase2-shots/push-config/analyze.log
~/flutter/bin/flutter test --timeout 120s -r expanded > phase2-shots/push-config/test.log 2>&1; echo "TEST:$?"; tail -5 phase2-shots/push-config/test.log
xcrun simctl list devices booted | head -4
# Boot a simulator if none booted
if ! xcrun simctl list devices booted | grep -q Booted; then
  UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/')
  echo "BOOT_UDID=$UDID"
  [ -n "$UDID" ] && xcrun simctl boot "$UDID"
  sleep 8
fi
xcrun simctl list devices booted | head -4
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/push-config/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/push-config/build.log
# Verify plist bundled in app
ls -l build/ios/iphonesimulator/Runner.app/GoogleService-Info.plist 2>&1
xcrun simctl terminate booted com.welness 2>/dev/null
xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
container=$(xcrun simctl get_app_container booted com.welness data)
mkdir -p "$container/Documents" "$container/tmp"
printf "home\nuser\n" > "$container/Documents/ff_harness.txt"
printf "home\nuser\n" > "$container/tmp/ff_harness.txt"
xcrun simctl spawn booted defaults write com.welness flutter.ff_screen home
xcrun simctl spawn booted defaults write com.welness ff_screen home
xcrun simctl spawn booted defaults write com.welness flutter.ff_role user
xcrun simctl spawn booted defaults write com.welness ff_role user
xcrun simctl launch booted com.welness; echo "LAUNCH:$?"
sleep 25
xcrun simctl io booted screenshot phase2-shots/push-config/home-push.png >/dev/null 2>&1; echo "SHOT:$? $(stat -f%z phase2-shots/push-config/home-push.png 2>/dev/null)"
xcrun simctl spawn booted log show --last 10m --predicate 'process == "Runner"' 2>/dev/null | grep -E "FF_PUSH|FF_HARNESS|Firebase|FCM|APNs" | tail -30 > phase2-shots/push-config/push-log.txt
echo "PUSHLOG lines=$(wc -l < phase2-shots/push-config/push-log.txt)"
cat phase2-shots/push-config/push-log.txt
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
zip -q -r phase2-shots/push-config/push-sync.zip phase2-shots/push-config/push-log.txt phase2-shots/push-config/home-push.png \
  ios/Runner.xcodeproj/project.pbxproj android/settings.gradle.kts android/app/build.gradle.kts \
  && echo "PUSHZIP:$(stat -f%z phase2-shots/push-config/push-sync.zip)"
echo "DONE $(date)"
} > phase2-shots/push-config/install.log 2>&1
cat phase2-shots/push-config/install.log
