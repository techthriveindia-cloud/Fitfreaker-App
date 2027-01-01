// TEMPLATE — merge into ios/Runner/AppDelegate.swift on the Mac
// (ios/ is not in this repo). Keep the existing
// GeneratedPluginRegistrant.register(with: self) call and any
// existing code; add the imports, the UNUserNotificationCenter
// delegate assignment, and registerForRemoteNotifications().

import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications foreground presentation + tap routing.
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    GeneratedPluginRegistrant.register(with: self)
    // APNs registration for FCM remote push. The permission prompt
    // itself is requested from Dart at the first signed-in moment;
    // registering here only obtains the device token.
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
