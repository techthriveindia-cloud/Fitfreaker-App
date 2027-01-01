#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
export CI=true
{
echo "START $(date) TF9"
~/flutter/bin/flutter build ipa --release -t lib/main_user.dart --build-name=1.1.0 --build-number=9 --export-method app-store --dart-define=FF_AI_VISION_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/meal-vision --dart-define=FF_MEDICAL_REPORT_URL=https://xzmsbvtwnpmferdkmnbs.supabase.co/functions/v1/medical-report --dart-define=FF_SUPABASE_ANON_KEY=sb_publishable_9sTWJQixlZtMmaUDWlj37Q_F9kYoocu
echo "BUILD_IPA:$?"
ls -lh build/ios/ipa/*.ipa
echo "DONE $(date)"
} > build-ipa9.log 2>&1
cat build-ipa9.log
