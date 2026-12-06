import 'package:material_ui/material_ui.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:candlebook/app.dart';
import 'package:candlebook/backend/supabase/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
