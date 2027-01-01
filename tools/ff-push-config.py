#!/usr/bin/env python3
"""Install/validate Firebase push config on the Mac FitFreaker project.

Looks for GoogleService-Info.plist / google-services.json in, in order:
  argv paths, project root, ios/Runner, android/app, ~/Downloads.
Validates project mamba-e9d0a + bundle/package com.welness before copying.
Adds the iOS plist to Runner resources and applies the Android Google
Services plugin only when google-services.json exists. Idempotent.
Never prints API keys/tokens. Exit 2 = a config file is still missing.
"""
import json, plistlib, shutil, sys
from pathlib import Path

ROOT = Path.home() / "Documents/Fitfreaker-App"
PROJECT = "mamba-e9d0a"
BUNDLE = "com.welness"

def find(name, argv):
    cands = [Path(a).expanduser() for a in argv if Path(a).name == name]
    cands += [ROOT / name, ROOT / "ios/Runner" / name,
              ROOT / "android/app" / name, Path.home() / "Downloads" / name]
    # Browser downloads may suffix duplicates: GoogleService-Info (1).plist
    dl = Path.home() / "Downloads"
    if dl.is_dir():
        stem, suffix = Path(name).stem, Path(name).suffix
        cands += sorted(dl.glob(f"{stem}*{suffix}"),
                        key=lambda p: p.stat().st_mtime, reverse=True)
    for c in cands:
        if c.is_file():
            return c
    return None

def install_ios(src):
    d = plistlib.loads(src.read_bytes())
    assert d.get("PROJECT_ID") == PROJECT, f"iOS PROJECT_ID={d.get('PROJECT_ID')}"
    assert d.get("BUNDLE_ID") == BUNDLE, f"iOS BUNDLE_ID={d.get('BUNDLE_ID')}"
    dst = ROOT / "ios/Runner/GoogleService-Info.plist"
    if src.resolve() != dst.resolve():
        shutil.copyfile(src, dst)
    pbx = ROOT / "ios/Runner.xcodeproj/project.pbxproj"
    s = pbx.read_text()
    assert "DEVELOPMENT_TEAM = UK37489899" in s and BUNDLE in s
    if "GoogleService-Info.plist" not in s:
        s = s.replace(
            "/* Begin PBXBuildFile section */\n",
            "/* Begin PBXBuildFile section */\n"
            "\t\tFFPUSHGOOGLESVC000001 /* GoogleService-Info.plist in Resources */ = "
            "{isa = PBXBuildFile; fileRef = FFPUSHGOOGLESVC000002 /* GoogleService-Info.plist */; };\n", 1)
        s = s.replace(
            "/* Begin PBXFileReference section */\n",
            "/* Begin PBXFileReference section */\n"
            "\t\tFFPUSHGOOGLESVC000002 /* GoogleService-Info.plist */ = "
            "{isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = text.plist.xml; "
            "path = \"GoogleService-Info.plist\"; sourceTree = \"<group>\"; };\n", 1)
        s = s.replace("\t\t\t\t97C147021CF9000F007C117D /* Info.plist */,\n",
                      "\t\t\t\t97C147021CF9000F007C117D /* Info.plist */,\n"
                      "\t\t\t\tFFPUSHGOOGLESVC000002 /* GoogleService-Info.plist */,\n", 1)
        # Runner Resources phase only (the one listing Main.storyboard).
        s = s.replace("\t\t\t\t97C146FC1CF9000F007C117D /* Main.storyboard in Resources */,\n",
                      "\t\t\t\t97C146FC1CF9000F007C117D /* Main.storyboard in Resources */,\n"
                      "\t\t\t\tFFPUSHGOOGLESVC000001 /* GoogleService-Info.plist in Resources */,\n", 1)
        assert s.count("GoogleService-Info.plist") >= 4, "pbxproj insert failed"
        pbx.write_text(s)
    print(f"IOS_OK {dst} project={PROJECT} bundle={BUNDLE} inRunnerResources=yes")

def install_android(src):
    d = json.loads(src.read_text())
    assert d.get("project_info", {}).get("project_id") == PROJECT, \
        f"Android project_id={d.get('project_info', {}).get('project_id')}"
    pkgs = [c.get("client_info", {}).get("android_client_info", {}).get("package_name")
            for c in d.get("client", [])]
    assert BUNDLE in pkgs, f"Android packages={pkgs}"
    dst = ROOT / "android/app/google-services.json"
    if src.resolve() != dst.resolve():
        shutil.copyfile(src, dst)
    settings = ROOT / "android/settings.gradle.kts"
    st = settings.read_text()
    if "com.google.gms.google-services" not in st:
        st = st.replace('    id("org.jetbrains.kotlin.android") version "2.4.20" apply false\n',
                        '    id("org.jetbrains.kotlin.android") version "2.4.20" apply false\n'
                        '    id("com.google.gms.google-services") version "4.4.2" apply false\n')
        assert "com.google.gms.google-services" in st
        settings.write_text(st)
    app = ROOT / "android/app/build.gradle.kts"
    gt = app.read_text()
    assert f'applicationId = "{BUNDLE}"' in gt
    if "com.google.gms.google-services" not in gt:
        gt = gt.replace('    id("dev.flutter.flutter-gradle-plugin")\n}\n',
                        '    id("dev.flutter.flutter-gradle-plugin")\n}\n\n'
                        '// FCM: apply only when the Firebase config is present,\n'
                        '// so builds without it still succeed (local push only).\n'
                        'if (file("google-services.json").exists()) {\n'
                        '    apply(plugin = "com.google.gms.google-services")\n'
                        '}\n', 1)
        assert "com.google.gms.google-services" in gt
        app.write_text(gt)
    print(f"ANDROID_OK {dst} project={PROJECT} package={BUNDLE} plugin=conditional")

def main():
    missing = []
    ios = find("GoogleService-Info.plist", sys.argv[1:])
    if ios: install_ios(ios)
    else: missing.append("GoogleService-Info.plist (Firebase iOS app com.welness)")
    android = find("google-services.json", sys.argv[1:])
    if android: install_android(android)
    else: missing.append("google-services.json (Firebase Android app com.welness)")
    if missing:
        print("MISSING: " + "; ".join(missing))
        return 2
    print("PUSH_CONFIG_OK")
    return 0

if __name__ == "__main__":
    sys.exit(main())
