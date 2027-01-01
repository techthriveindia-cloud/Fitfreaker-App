#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
unzip -o -q ff-testflight14-sync.zip
bash tools/ff-build14-review.sh
