import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/authentication/auth_screen.dart';
import 'package:candlebook/features/calendar/monthly_calendar_screen.dart';
import 'package:candlebook/features/calendar/yearly_calendar_screen.dart';
import 'package:candlebook/features/entries/entries_screen.dart';
import 'package:candlebook/features/gallery/gallery_screen.dart';
import 'package:candlebook/features/home/app_shell.dart';
import 'package:candlebook/features/home/mobile_journal_home_screen.dart';
import 'package:candlebook/features/insights/insights_screen.dart';
import 'package:candlebook/features/journal_editor/journal_editor_screen.dart';
import 'package:candlebook/features/settings/settings_screen.dart';
import 'package:candlebook/features/splash/splash_screen.dart';
import 'package:candlebook/features/tags/tags_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/auth',
        builder: (context, state) => AuthScreen(
          initialMode: state.uri.queryParameters['mode'],
        ),
      ),
      GoRoute(
        path: '/editor/:dateKey',
        builder: (context, state) {
          final dateKey = state.pathParameters['dateKey']!;
          return JournalEditorScreen(dateKey: dateKey);
        },
      ),
      GoRoute(
        path: '/calendar/month/:year/:month',
        builder: (context, state) {
          final todayIst = JournalDateUtils.todayIst();
          final year = int.tryParse(state.pathParameters['year'] ?? '') ??
              todayIst.year;
          final month = int.tryParse(state.pathParameters['month'] ?? '') ??
              todayIst.month;
          return MonthlyCalendarScreen(
            initialYear: year,
            initialMonth: month,
            showBackToYearly: true,
          );
        },
      ),
      ShellRoute(
        builder: (context, state, child) {
          return AppShell(
            currentLocation: state.uri.path,
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: '/journal',
            builder: (context, state) => const MobileJournalHomeScreen(),
          ),
          GoRoute(
            path: '/calendar',
            builder: (context, state) {
              final width = MediaQuery.sizeOf(context).width;
              final isWebsite = kIsWeb || width >= AppConstants.desktopBreakpoint;
              if (isWebsite) {
                return const MonthlyCalendarScreen();
              }
              return const YearlyCalendarScreen();
            },
          ),
          GoRoute(
            path: '/entries',
            builder: (context, state) => EntriesScreen(
              initialTagId: state.uri.queryParameters['tag'],
            ),
          ),
          GoRoute(
            path: '/gallery',
            builder: (context, state) => const GalleryScreen(),
          ),
          GoRoute(
            path: '/tags',
            builder: (context, state) => const TagsScreen(),
          ),
          GoRoute(
            path: '/insights',
            builder: (context, state) => const InsightsScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
        ],
      ),
    ],
  );
});
