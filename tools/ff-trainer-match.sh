#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/trainer-match
export CI=true
{
echo "START $(date) TRAINER-MATCH"
[ -f ff-trainer-match.zip ] && unzip -o -q ff-trainer-match.zip && echo "UNZIP:$?"
grep '^version:' pubspec.yaml
~/flutter/bin/dart format lib/app/trainer_app.dart > phase2-shots/trainer-match/format.log 2>&1; echo "FORMAT:$?"; tail -2 phase2-shots/trainer-match/format.log
~/flutter/bin/flutter analyze > phase2-shots/trainer-match/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/trainer-match/analyze.log)"; grep 'error •' phase2-shots/trainer-match/analyze.log | head -40; tail -1 phase2-shots/trainer-match/analyze.log
~/flutter/bin/flutter test --timeout 120s > phase2-shots/trainer-match/test.log 2>&1; echo "TEST:$?"; tail -8 phase2-shots/trainer-match/test.log
if ! xcrun simctl list devices booted | grep -q Booted; then UDID=$(xcrun simctl list devices available | grep -E "iPhone 17 \(" | head -1 | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/'); [ -n "$UDID" ] && xcrun simctl boot "$UDID"; sleep 8; fi
~/flutter/bin/flutter build ios --simulator --debug -t lib/main_user.dart > phase2-shots/trainer-match/build.log 2>&1; echo "BUILD:$?"; tail -5 phase2-shots/trainer-match/build.log
xcrun simctl terminate booted com.welness 2>/dev/null; xcrun simctl install booted build/ios/iphonesimulator/Runner.app; echo "INSTALL:$?"
for spec in 08-trainer-home:trainer-home:trainer:16 09-bookings:trainer-bookings:trainer:16 10-clients:trainer-clients:trainer:16 11-plans:trainer-plans:trainer:16 12-templates:final-templates:trainer:16 13-profile:trainer-profile:trainer:16 14-kyc:final-kyc:trainer:16 15-share:final-share:trainer:16 16-schedule:final-schedule:trainer:16 17-client-diet:trainer-client-diet:trainer:16 18-client-workout:trainer-client-workout:trainer:16 19-slots:trainer-slots:trainer:16 20-showcase:trainer-showcase:trainer:16 21-earnings:trainer-earnings:trainer:16; do
 name=$(echo "$spec"|cut -d: -f1); screen=$(echo "$spec"|cut -d: -f2); role=$(echo "$spec"|cut -d: -f3); wait_s=$(echo "$spec"|cut -d: -f4)
 xcrun simctl terminate booted com.welness 2>/dev/null; sleep 1
 container=$(xcrun simctl get_app_container booted com.welness data); mkdir -p "$container/Documents" "$container/tmp"
 printf "%s\n%s\n" "$screen" "$role" > "$container/Documents/ff_harness.txt"
 printf "%s\n%s\n" "$screen" "$role" > "$container/tmp/ff_harness.txt"
 xcrun simctl launch booted com.welness >/dev/null 2>&1; sleep "$wait_s"
 xcrun simctl io booted screenshot "phase2-shots/trainer-match/$name.png" >/dev/null 2>&1; echo "SHOT $name:$? $(stat -f%z phase2-shots/trainer-match/$name.png 2>/dev/null)"
done
container=$(xcrun simctl get_app_container booted com.welness data); rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
python3 - <<'PY'
try:
    from PIL import Image
    import glob
    files=sorted(glob.glob('phase2-shots/trainer-match/*.png'))
    thumbs=[]
    for f in files:
        im=Image.open(f).convert('RGB'); im.thumbnail((300,650)); thumbs.append((f,im.copy()))
    cols=4; rows=(len(thumbs)+cols-1)//cols
    sheet=Image.new('RGB',(cols*310,rows*670),(10,10,10))
    for i,(f,im) in enumerate(thumbs):
        sheet.paste(im,((i%cols)*310+5,(i//cols)*670+5))
    sheet.save('phase2-shots/trainer-match/contact-sheet.jpg',quality=85)
    print('CONTACT',len(thumbs))
except Exception as e:
    print('CONTACT_FAIL',e)
PY
zip -q -r phase2-shots/trainer-match/sync-back.zip lib/app/trainer_app.dart phase2-shots/trainer-match/*.png phase2-shots/trainer-match/*.jpg phase2-shots/trainer-match/*.log && echo "SYNCBACK:$(stat -f%z phase2-shots/trainer-match/sync-back.zip)"
echo "DONE $(date)"
} > phase2-shots/trainer-match/run.log 2>&1
cat phase2-shots/trainer-match/run.log
