import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/perf.dart';
import 'core/config.dart';

/// Trainer App entrypoint. See main_user.dart for testing-build notes.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Perf bootstrap only (docs/PERFORMANCE.md): marks + image-cache
  // limits. No Firebase/Supabase init here (see notes above); heavy
  // services start after first frame from the app shell.
  FFPerf.start();
  ffConfigureImageCache();
  runApp(const FitFreakerApp(flavor: AppFlavor.trainer));
}
