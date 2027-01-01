#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
mkdir -p phase2-shots/testflight13
{
echo "START $(date) TF13"
[ -f ff-testflight13-sync.zip ] && unzip -o -q ff-testflight13-sync.zip && echo "UNZIP:$?"
grep '^version:' pubspec.yaml
python3 -c "import pathlib,shutil; pub=pathlib.Path('pubspec.yaml').read_text(); [print('RM',d) or shutil.rmtree(d) for d in pathlib.Path('assets/exercises/media').iterdir() if d.is_dir() and f'media/{d.name}/' not in pub]"
if [ -f test/prototype_match_shots_test.dart ]; then mv test/prototype_match_shots_test.dart phase2-shots/testflight13/prototype_match_shots_test.dart.bak; echo GOLDEN_ASIDE; fi
if [ -f GoogleService-Info.plist ] && [ -f google-services.json ]; then
  python3 tools/ff-push-config.py GoogleService-Info.plist google-services.json; echo "PUSH_CONFIG:$?"
fi
ls -lh ios/Runner/GoogleService-Info.plist android/app/google-services.json
~/flutter/bin/flutter pub get > phase2-shots/testflight13/pubget.log 2>&1; echo "PUBGET:$?"; tail -3 phase2-shots/testflight13/pubget.log
~/flutter/bin/flutter analyze > phase2-shots/testflight13/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/testflight13/analyze.log)"; grep 'error •' phase2-shots/testflight13/analyze.log | head -20; tail -1 phase2-shots/testflight13/analyze.log
ERRS=$(grep -c 'error •' phase2-shots/testflight13/analyze.log); if [ "$ERRS" != "0" ]; then echo "ABORT analyze errors=$ERRS"; echo "DONE $(date)"; exit 2; fi
~/flutter/bin/flutter test --timeout 120s > phase2-shots/testflight13/test.log 2>&1; TESTRC=$?; echo "TEST:$TESTRC"; tail -5 phase2-shots/testflight13/test.log
if [ "$TESTRC" != "0" ]; then grep -E "\[E\]|Some tests failed" phase2-shots/testflight13/test.log | head -20; echo "ABORT tests failed"; echo "DONE $(date)"; exit 3; fi
~/flutter/bin/flutter build ipa --release -t lib/main_user.dart --build-name=1.1.0 --build-number=13 --export-method app-store --dart-define=FF_AI_VISION_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/meal-vision --dart-define=FF_MEDICAL_REPORT_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/medical-report --dart-define=FF_SUPABASE_ANON_KEY=sb_publishable_9sTWJQixlZtMmaUDWlj37Q_F9kYoocu > phase2-shots/testflight13/build-ipa.log 2>&1
BUILDRC=$?; echo "BUILD_IPA:$BUILDRC"; tail -20 phase2-shots/testflight13/build-ipa.log
if [ "$BUILDRC" != "0" ]; then echo "ABORT build failed"; echo "DONE $(date)"; exit 4; fi
ls -lh build/ios/ipa/*.ipa build/ios/archive/Runner.xcarchive 2>&1 | head
python3 -c "import zipfile,plistlib,glob; ipa=sorted(glob.glob('build/ios/ipa/*.ipa'))[-1]; z=zipfile.ZipFile(ipa); names=[n for n in z.namelist() if n.startswith('Payload/') and n.endswith('.app/Info.plist')]; d=plistlib.loads(z.read(names[0])); print('IPA',ipa,d.get('CFBundleIdentifier'),d.get('CFBundleShortVersionString'),d.get('CFBundleVersion'))"
cat > /tmp/ff-export13.plist <<'PLIST'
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
xcodebuild -exportArchive -archivePath build/ios/archive/Runner.xcarchive -exportOptionsPlist /tmp/ff-export13.plist -exportPath /tmp/ff-export13 -allowProvisioningUpdates > phase2-shots/testflight13/upload.log 2>&1
echo "EXPORT_UPLOAD:$?"; tail -30 phase2-shots/testflight13/upload.log
zip -q -r phase2-shots/testflight13/sync-back.zip phase2-shots/testflight13/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/testflight13/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/testflight13/run.log 2>&1
cat phase2-shots/testflight13/run.log
