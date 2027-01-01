#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
unzip -o -q ff-review20-sync.zip tools/ff-review20-check.sh tools/ff-review20-shots.sh tools/ff-native20.py
bash tools/ff-review20-check.sh
bash tools/ff-review20-shots.sh
echo "ALL_DONE $(date)" >> phase2-shots/review20/shots.log
