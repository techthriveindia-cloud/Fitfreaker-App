#!/usr/bin/env python3
"""Apply FitFreaker native config (review bugs 10/21) on the Mac project.
Idempotent. Preserves signing team/bundle; only adds keys/settings."""
import plistlib, re, sys
from pathlib import Path

root = Path.home() / "Documents/Fitfreaker-App"
log = []
def note(s): log.append(s); print(s)

# ---- iOS Info.plist ----
p = root / "ios/Runner/Info.plist"
d = plistlib.loads(p.read_bytes())
d["NSLocationWhenInUseUsageDescription"] = (
    "FitFreaker uses your location to place your gym on the map so "
    "offline trainers can visit it.")
modes = d.get("UIBackgroundModes", [])
for m in ("remote-notification", "fetch"):
    if m not in modes: modes.append(m)
d["UIBackgroundModes"] = modes
d["FirebaseAppDelegateProxyEnabled"] = True
p.write_bytes(plistlib.dumps(d, sort_keys=True))
note(f"Info.plist: location + UIBackgroundModes={modes} + Firebase proxy")

# ---- iOS entitlements (development in file; distribution profile
# carries aps-environment=production for TestFlight/App Store) ----
e = root / "ios/Runner/Runner.entitlements"
ent = {}
if e.exists():
    try: ent = plistlib.loads(e.read_bytes())
    except Exception: ent = {}
ent.setdefault("aps-environment", "development")
e.write_bytes(plistlib.dumps(ent, sort_keys=True))
note(f"Runner.entitlements: {ent}")

# ---- project.pbxproj: entitlements setting + file ref + capabilities ----
pbx = root / "ios/Runner.xcodeproj/project.pbxproj"
s = pbx.read_text()
assert "DEVELOPMENT_TEAM = UK37489899" in s and "com.welness" in s
if "CODE_SIGN_ENTITLEMENTS" not in s:
    s = s.replace("\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.welness;\n",
                  "\t\t\t\tCODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n"
                  "\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.welness;\n")
    note("pbxproj: CODE_SIGN_ENTITLEMENTS added to Runner configs")
if "Runner.entitlements */" not in s:
    s = s.replace(
        "\t\t97C147021CF9000F007C117D /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; };\n",
        "\t\t97C147021CF9000F007C117D /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; };\n"
        "\t\tFF20ENTITLEMENTS000001 /* Runner.entitlements */ = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = Runner.entitlements; sourceTree = \"<group>\"; };\n")
    s = s.replace("\t\t\t\t97C147021CF9000F007C117D /* Info.plist */,\n",
                  "\t\t\t\t97C147021CF9000F007C117D /* Info.plist */,\n"
                  "\t\t\t\tFF20ENTITLEMENTS000001 /* Runner.entitlements */,\n")
    note("pbxproj: Runner.entitlements file reference + group child")
if "com.apple.Push" not in s:
    s, n = re.subn(
        r"(\t+LastSwiftMigration = 1100;\n)(\t+)\};",
        r"\1\2\tSystemCapabilities = {\n"
        r"\2\t\tcom.apple.BackgroundModes = {\n"
        r"\2\t\t\tenabled = 1;\n"
        r"\2\t\t};\n"
        r"\2\t\tcom.apple.Push = {\n"
        r"\2\t\t\tenabled = 1;\n"
        r"\2\t\t};\n"
        r"\2\t};\n"
        r"\2};",
        s, count=1)
    assert n == 1 and "com.apple.Push" in s, "capability insert failed"
    note("pbxproj: SystemCapabilities Push + BackgroundModes")
assert s.count("DEVELOPMENT_TEAM = UK37489899") == 3, "team changed!"
pbx.write_text(s)

# ---- AppDelegate merge (keep implicit-engine registrant) ----
ad = root / "ios/Runner/AppDelegate.swift"
t = ad.read_text()
if "UserNotifications" not in t:
    t = t.replace("import Flutter\nimport UIKit\n",
                  "import Flutter\nimport UIKit\nimport UserNotifications\n")
if "UNUserNotificationCenter" not in t:
    t = t.replace(
        "  ) -> Bool {\n    return super.application",
        "  ) -> Bool {\n"
        "    // flutter_local_notifications foreground presentation + tap routing.\n"
        "    if #available(iOS 10.0, *) {\n"
        "      UNUserNotificationCenter.current().delegate = self\n"
        "    }\n"
        "    // APNs registration for FCM remote push (permission prompt is\n"
        "    // requested from Dart at the first signed-in moment).\n"
        "    application.registerForRemoteNotifications()\n"
        "    return super.application")
ad.write_text(t)
note("AppDelegate.swift: UN delegate + registerForRemoteNotifications")
assert "GeneratedPluginRegistrant.register" in t

# ---- AndroidManifest ----
am = root / "android/app/src/main/AndroidManifest.xml"
m = am.read_text()
perms = ["ACCESS_FINE_LOCATION", "ACCESS_COARSE_LOCATION",
         "POST_NOTIFICATIONS", "VIBRATE", "RECEIVE_BOOT_COMPLETED",
         "SCHEDULE_EXACT_ALARM"]
add = "".join(f'    <uses-permission android:name="android.permission.{x}"/>\n'
              for x in perms if x not in m)
if add:
    m = re.sub(r'(<manifest[^>]*>\n)', r'\1' + add, m, count=1)
    note(f"AndroidManifest: permissions +{add.count('uses-permission')}")
if "ScheduledNotificationReceiver" not in m:
    block = """        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"
            android:exported="false"/>
        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver"
            android:exported="false"/>
        <meta-data
            android:name="com.google.firebase.messaging.default_notification_channel_id"
            android:value="fitfreaker_general"/>
        <meta-data
            android:name="com.google.firebase.messaging.default_notification_icon"
            android:resource="@mipmap/ic_launcher"/>
"""
    m = m.replace("    </application>", block + "    </application>")
    note("AndroidManifest: scheduled-notification receivers + FCM meta")
if "FLUTTER_NOTIFICATION_CLICK" not in m:
    m = m.replace(
        """            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>""",
        """            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
            <intent-filter>
                <action android:name="FLUTTER_NOTIFICATION_CLICK"/>
                <category android:name="android.intent.category.DEFAULT"/>
            </intent-filter>""")
    note("AndroidManifest: FLUTTER_NOTIFICATION_CLICK intent-filter")
am.write_text(m)

# ---- android/app/build.gradle.kts ----
g = root / "android/app/build.gradle.kts"
gt = g.read_text()
assert 'applicationId = "com.welness"' in gt
gt = gt.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = 37")
if "isCoreLibraryDesugaringEnabled" not in gt:
    gt = gt.replace("    compileOptions {\n",
                    "    compileOptions {\n"
                    "        isCoreLibraryDesugaringEnabled = true\n")
if "multiDexEnabled" not in gt:
    gt = gt.replace("    defaultConfig {\n",
                    "    defaultConfig {\n        multiDexEnabled = true\n")
if "desugar_jdk_libs" not in gt:
    gt += ('\ndependencies {\n'
           '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n'
           '}\n')
# Java 17 / JVM 17 already in template; verify, don't duplicate.
assert "JavaVersion.VERSION_17" in gt and "JVM_17" in gt
g.write_text(gt)
note("build.gradle.kts: compileSdk 37, desugaring, multiDex (Java17 already)")
note("NATIVE20_OK")
