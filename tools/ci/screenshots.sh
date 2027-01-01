#!/bin/bash
# Build once for the iOS simulator, then screenshot each harness screen
# in review order: Login -> Home -> Coach -> Workout -> Diet -> Health
# -> Trainer. Screens use the debug harness file (ff_harness.txt),
# same mechanism as tools/ff-build14-review.sh on Mahesh's Mac.
set -euo pipefail
cd "$(dirname "$0")/../.."
export CI=true
out=review-screenshots
mkdir -p "$out/client" "$out/trainer"

flutter build ios --simulator --debug -t lib/main_user.dart

# Pick the newest available iPhone simulator.
udid="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
cands=[]
for runtime, devs in d.items():
    if "iOS" not in runtime: continue
    for dev in devs:
        if dev.get("isAvailable") and dev["name"].startswith("iPhone"):
            cands.append((runtime, dev["name"], dev["udid"]))
cands.sort(reverse=True)
print(cands[0][2] if cands else "")
')"
if [ -z "$udid" ]; then echo "No iPhone simulator available"; exit 1; fi
echo "Simulator: $udid"
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b || true
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app

shot() { # name screen role wait dir
  xcrun simctl terminate "$udid" com.welness 2>/dev/null || true
  sleep 1
  container="$(xcrun simctl get_app_container "$udid" com.welness data)"
  mkdir -p "$container/Documents" "$container/tmp"
  printf "%s\n%s\n" "$2" "$3" > "$container/Documents/ff_harness.txt"
  printf "%s\n%s\n" "$2" "$3" > "$container/tmp/ff_harness.txt"
  xcrun simctl launch "$udid" com.welness >/dev/null
  sleep "$4"
  xcrun simctl io "$udid" screenshot "$5/$1.png" >/dev/null
  echo "SHOT $5/$1.png $(stat -f%z "$5/$1.png")"
}

# Client, in Mahesh's review order.
for spec in \
  00-login:login 01-home:home 02-coach:coach 03-packages:coach-packages \
  04-workout:workout 05-library:final-library 06-diet:diet 07-health:health \
  08-coach-about:coach-about 09-coach-slots:coach-offline-slots \
  10-record:workout-record-demo 11-meal-photo:meal-photo 12-account:account \
  13-chat:chat 14-gym-map:gym-map 15-medication:medication 16-help:help \
  17-health-compare:health-compare; do
  shot "${spec%%:*}" "${spec##*:}" user 8 "$out/client"
done

# Trainer.
for spec in \
  01-trainer-home:trainer-home 02-bookings:trainer-bookings \
  03-clients:trainer-clients 04-plans:trainer-plans \
  05-templates:final-templates 06-profile:trainer-profile \
  07-kyc:final-kyc 08-share:final-share 09-schedule:final-schedule \
  10-client-diet:trainer-client-diet 11-client-workout:trainer-client-workout \
  12-slots:trainer-slots 13-showcase:trainer-showcase 14-earnings:trainer-earnings; do
  shot "${spec%%:*}" "${spec##*:}" trainer 12 "$out/trainer"
done

container="$(xcrun simctl get_app_container "$udid" com.welness data)"
rm -f "$container/Documents/ff_harness.txt" "$container/tmp/ff_harness.txt"
ls -la "$out/client" "$out/trainer"
