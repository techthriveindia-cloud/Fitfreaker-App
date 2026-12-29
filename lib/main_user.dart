import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'app/app.dart';
import 'core/config.dart';
import 'core/supabase_client.dart';
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(); // config files per flavor, see docs/BLOCKERS.md
  await initSupabase();
  runApp(const FitFreakerApp(flavor: AppFlavor.user));
}
