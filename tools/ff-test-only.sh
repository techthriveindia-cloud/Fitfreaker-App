#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
{
echo "START $(date)"
~/flutter/bin/flutter analyze > phase2-shots/pending/analyze.log 2>&1; echo "ANALYZE:$? errors=$(grep -c 'error •' phase2-shots/pending/analyze.log)"; tail -1 phase2-shots/pending/analyze.log
~/flutter/bin/flutter test --timeout 90s -r expanded > phase2-shots/pending/test.log 2>&1; echo "TEST:$?"; tail -4 phase2-shots/pending/test.log
echo "DONE $(date)"
} > phase2-shots/pending/test-only.log 2>&1
cat phase2-shots/pending/test-only.log
