import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/routing/app_router.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/android_background_bridge.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

class CandlebookApp extends ConsumerStatefulWidget {
  const CandlebookApp({super.key});

  @override
  ConsumerState<CandlebookApp> createState() => _CandlebookAppState();
}

class _CandlebookAppState extends ConsumerState<CandlebookApp> {
  bool _initializedBg = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootstrapServices());
    });
  }

  Future<void> _bootstrapServices() async {
    if (_initializedBg) return;
    _initializedBg = true;

    final user = ref.read(activeUserProvider);
    final bgSettings = ref.read(backgroundSettingsProvider);
    await AndroidBackgroundBridge.instance.configure(
      userId: user.id,
      notificationsEnabled: bgSettings.notificationsEnabled,
      backgroundSyncEnabled: bgSettings.backgroundSyncEnabled,
    );

    AndroidBackgroundBridge.instance.setRouteListener((route) {
      if (mounted) {
        ref.read(appRouterProvider).go(route);
      }
    });

    final initialRoute =
        await AndroidBackgroundBridge.instance.getInitialNotificationRoute();
    if (initialRoute != null && initialRoute.isNotEmpty && mounted) {
      ref.read(appRouterProvider).go(initialRoute);
    }

    if (bgSettings.notificationsEnabled) {
      await AndroidBackgroundBridge.instance.requestNotificationPermission();
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);

    // Eagerly initialize online detection, sync engine, and Google Drive auto-sync
    // at startup so Save triggers instant cloud sync from any screen without waiting
    // for Settings to be opened first.
    ref.watch(onlineStatusProvider);
    ref.watch(syncControllerProvider);
    ref.watch(googleDriveBackupProvider);
    ref.watch(backgroundSettingsProvider);

    ref.listen<String>(
      activeUserProvider.select((u) => u.id),
      (prev, next) {
        unawaited(
          AndroidBackgroundBridge.instance.configure(userId: next),
        );
      },
    );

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
