import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/perf.dart';
import 'core/config.dart';

/// User App entrypoint.
/// Testing build: dummy OTP + shared local data (labelled in UI).
/// Firebase Phone Auth (+91) and Supabase central DB connect at launch
/// once config files / RLS policies are in place — see docs/BLOCKERS.md.
/// Do not initialise Firebase/Supabase here until their config exists,
/// otherwise the app crashes on launch.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Perf bootstrap only (docs/PERFORMANCE.md): marks + image-cache
  // limits. No Firebase/Supabase init here (see notes above); heavy
  // services start after first frame from the app shell.
  FFPerf.start();
  ffConfigureImageCache();
  runApp(const FitFreakerApp(flavor: AppFlavor.user));
}
