import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/routing/app_router.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

class TradingJournalApp extends ConsumerWidget {
  const TradingJournalApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    ref.listen<bool>(passwordRecoveryPendingProvider, (previous, next) {
      if (next && previous != true) {
        router.go('/auth?mode=reset');
      }
    });

    return MaterialApp.router(
      title: AppConstants.productName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      routerConfig: router,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('en'),
      ],
    );
  }
}
