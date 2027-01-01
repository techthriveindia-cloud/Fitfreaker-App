#!/bin/zsh
cd ~/Documents/Fitfreaker-App
CI=true ~/flutter/bin/flutter analyze > analyze-phase2.log 2>&1; echo ANALYZE:$? >> analyze-phase2.log
CI=true ~/flutter/bin/flutter test > test-phase2.log 2>&1; echo TEST_DONE:$? >> test-phase2.log
echo CHECK_DONE > check.log
