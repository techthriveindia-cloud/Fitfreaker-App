#!/bin/bash
cd ~/Documents/Fitfreaker-App || exit 1
cat > /tmp/ff-export.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>UK37489899</string>
<key>signingStyle</key><string>automatic</string>
<key>uploadSymbols</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
{
echo "START $(date) UPLOAD9"
xcodebuild -exportArchive -archivePath build/ios/archive/Runner.xcarchive -exportOptionsPlist /tmp/ff-export.plist -exportPath /tmp/ff-export9 -allowProvisioningUpdates
echo "EXPORT_UPLOAD:$?"
echo "DONE $(date)"
} > upload-ipa9.log 2>&1
cat upload-ipa9.log
