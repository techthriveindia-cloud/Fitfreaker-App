#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/client-parity
export CI=true
{
echo "START $(date) CLIENT-PARITY"
[ -f ff-client-parity.zip ] && unzip -o -q ff-client-parity.zip && echo "UNZIP:$?"
~/flutter/bin/dart format lib/app/app.dart test/batch_e_integration_test.dart lib/core/theme.dart lib/app/common.dart lib/app/final_sync.dart lib/app/user_app.dart lib/app/coach.dart lib/app/chat.dart lib/app/phase2.dart test/design_parity_test.dart > phase2-shots/client-parity/format.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/client-parity/format.log
~/flutter/bin/flutter pub get > phase2-shots/client-parity/pubget.log 2>&1; echo "PUBGET:$?"
~/flutter/bin/flutter analyze > phase2-shots/client-parity/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/client-parity/analyze.log)"; grep 'error •' phase2-shots/client-parity/analyze.log | head -40; tail -1 phase2-shots/client-parity/analyze.log
~/flutter/bin/flutter test --timeout 120s > phase2-shots/client-parity/test.log 2>&1; echo "TEST:$?"; tail -8 phase2-shots/client-parity/test.log
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/client-parity/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/client-parity/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in 01-home:home:user 02-coach:coach:user 03-packages:coach-packages:user 04-workout:workout:user 05-library:final-library:user 06-diet:diet:user 07-health:health:user 08-coach-about:coach-about:user 09-coach-slots:coach-offline-slots:user 10-record:workout-record-demo:user 11-meal-photo:meal-photo:user 12-account:account:user 13-chat:chat:user 14-gym-map:gym-map:user 15-medication:medication:user 16-help:help:user 17-health-compare:health-compare:user; do
 name=$(echo "$spec"|cut -d: -f1); screen=$(echo "$spec"|cut -d: -f2); role=$(echo "$spec"|cut -d: -f3)
 xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
 container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
 printf "%s\n%s\n" "$screen" "$role" > "$container/Documents/ff_harness.txt"
 printf "%s\n%s\n" "$screen" "$role" > "$container/tmp/ff_harness.txt"
 xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep 10
 xcrun simctl io booted screenshot "phase2-shots/client-parity/$name.png" >/dev/null 2>&1; echo "SHOT $name:$? $(stat -f%z phase2-shots/client-parity/$name.png 2>/dev/null)"
done
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
python3 - <<'PY'
try:
    from PIL import Image
    import glob
    files=sorted(glob.glob('phase2-shots/client-parity/*.png'))
    thumbs=[]
    for f in files:
        im=Image.open(f).convert('RGB'); im.thumbnail((300,650)); thumbs.append(im.copy())
    cols=4; rows=(len(thumbs)+cols-1)//cols
    sheet=Image.new('RGB',(cols*310,rows*670),(10,10,10))
    for i,im in enumerate(thumbs): sheet.paste(im,((i%cols)*310+5,(i//cols)*670+5))
    sheet.save('phase2-shots/client-parity/contact-sheet.jpg',quality=85)
    print('CONTACT',len(thumbs))
except Exception as e: print('CONTACT_FAIL',e)
PY
zip -q -r phase2-shots/client-parity/sync-back.zip lib/app/app.dart test/batch_e_integration_test.dart lib/core/theme.dart lib/app/common.dart lib/app/final_sync.dart lib/app/user_app.dart lib/app/coach.dart lib/app/chat.dart lib/app/phase2.dart test/design_parity_test.dart assets/brand/muscle-front.jpg assets/brand/muscle-back.jpg phase2-shots/client-parity/*.png phase2-shots/client-parity/*.jpg phase2-shots/client-parity/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/client-parity/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/client-parity/run.log 2>&1
cat phase2-shots/client-parity/run.log
