import 'package:material_ui/material_ui.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:candlebook/app.dart';
import 'package:candlebook/backend/supabase/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final defaultOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    // Emit widget/layout errors to standard stdout so Android logcat captures them
    // even in release APK builds if a frame fails.
    // ignore: avoid_print
    print('[Candlebook FlutterError] ${details.exceptionAsString()}');
    if (details.stack != null) {
      // ignore: avoid_print
      print(details.stack);
    }
    defaultOnError?.call(details);
  };

  // Load .env if present; offline mode works cleanly even without .env.
  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}

  await SupabaseService.instance.initialize();

  runApp(
    const ProviderScope(
      child: TradingJournalApp(),
    ),
  );
}
