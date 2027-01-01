#!/bin/bash
# The real ios/ project lives on Mahesh's Mac and is not yet in git.
# For CI review builds (analyze/test/simulator screenshots only, no
# signing), generate a throwaway iOS project with the same bundle id
# com.welness so the simulator harness works. If ios/ is committed
# later, this script is a no-op and the real project is used.
set -euo pipefail
cd "$(dirname "$0")/../.."

if [ -d ios/Runner.xcodeproj ]; then
  echo "ios/ present, using committed project"
  exit 0
fi

echo "ios/ absent, generating CI-only iOS project (bundle com.welness)"
tmp="$(mktemp -d)"
flutter create --platforms=ios --org com --project-name welness "$tmp/welness" >/dev/null
cp -R "$tmp/welness/ios" ./ios
rm -rf "$tmp"

# Display name + permission strings the app needs at runtime.
plist=ios/Runner/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName FitFreaker" "$plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string FitFreaker" "$plist"
add_plist() { /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$plist" 2>/dev/null || true; }
add_plist NSCameraUsageDescription "FitFreaker uses the camera for meal photos and medical reports."
add_plist NSPhotoLibraryUsageDescription "FitFreaker uses your photos for meal logs, reports and profile pictures."
add_plist NSLocationWhenInUseUsageDescription "FitFreaker uses your location to place your gym on the map so offline trainers can visit it."
add_plist NSMicrophoneUsageDescription "FitFreaker uses the microphone for trainer voice calls."

# Firebase / modern plugins need a recent deployment target.
sed -i '' "s/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*/IPHONEOS_DEPLOYMENT_TARGET = 15.5/g" \
  ios/Runner.xcodeproj/project.pbxproj || true
if [ -f ios/Podfile ]; then
  sed -i '' "s/^# platform :ios, .*/platform :ios, '15.5'/" ios/Podfile || true
  sed -i '' "s/^platform :ios, .*/platform :ios, '15.5'/" ios/Podfile || true
fi
echo "CI iOS project ready"
