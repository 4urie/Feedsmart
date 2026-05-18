import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/feed_smart_app.dart';
import 'core/supabase_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseConfig.initialize();

  runApp(
    // ProviderScope is required at the root for Riverpod to function.
    const ProviderScope(
      child: FeedSmartApp(),
    ),
  );
}
