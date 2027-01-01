#!/bin/zsh
cd ~/Documents/Fitfreaker-App || exit 1
mkdir -p phase2-shots/tour
for i in {1..120}; do
  ts=$(date +%H%M%S)
  xcrun simctl io booted screenshot phase2-shots/tour/t-$ts.png >/dev/null 2>&1
  sips -s format jpeg -s formatOptions 65 --resampleWidth 540 phase2-shots/tour/t-$ts.png --out phase2-shots/tour/t-$ts.jpg >/dev/null 2>&1
  rm -f phase2-shots/tour/t-$ts.png
  sleep 10
done
echo TOUR_LOOP_DONE > phase2-shots/tour/done.log
