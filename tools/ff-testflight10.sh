#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
mkdir -p phase2-shots/testflight10
{
echo "START $(date) TF10"
[ -f ff-testflight10-sync.zip ] && unzip -o -q ff-testflight10-sync.zip && echo "UNZIP:$?"
grep '^version:' pubspec.yaml
if [ -f GoogleService-Info.plist ] && [ -f google-services.json ]; then
  python3 tools/ff-push-config.py GoogleService-Info.plist google-services.json; echo "PUSH_CONFIG:$?"
fi
ls -lh ios/Runner/GoogleService-Info.plist android/app/google-services.json
~/flutter/bin/flutter pub get > phase2-shots/testflight10/pubget.log 2>&1; echo "PUBGET:$?"; tail -3 phase2-shots/testflight10/pubget.log
~/flutter/bin/flutter analyze > phase2-shots/testflight10/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/testflight10/analyze.log)"; grep 'error •' phase2-shots/testflight10/analyze.log | head -20; tail -1 phase2-shots/testflight10/analyze.log
~/flutter/bin/flutter test --timeout 120s > phase2-shots/testflight10/test.log 2>&1; echo "TEST:$?"; tail -5 phase2-shots/testflight10/test.log
~/flutter/bin/flutter build ipa --release -t lib/main_user.dart --build-name=1.1.0 --build-number=10 --export-method app-store --dart-define=FF_AI_VISION_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/meal-vision --dart-define=FF_MEDICAL_REPORT_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/medical-report --dart-define=FF_SUPABASE_ANON_KEY=sb_publishable_9sTWJQixlZtMmaUDWlj37Q_F9kYoocu > phase2-shots/testflight10/build-ipa.log 2>&1
echo "BUILD_IPA:$?"; tail -20 phase2-shots/testflight10/build-ipa.log
ls -lh build/ios/ipa/*.ipa build/ios/archive/Runner.xcarchive 2>&1 | head
cat > /tmp/ff-export10.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>UK37489899</string>
<key>signingStyle</key><string>automatic</string>
<key>uploadSymbols</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath build/ios/archive/Runner.xcarchive -exportOptionsPlist /tmp/ff-export10.plist -exportPath /tmp/ff-export10 -allowProvisioningUpdates > phase2-shots/testflight10/upload.log 2>&1
echo "EXPORT_UPLOAD:$?"; tail -30 phase2-shots/testflight10/upload.log
echo "DONE $(date)"
} > phase2-shots/testflight10/run.log 2>&1
cat phase2-shots/testflight10/run.log
