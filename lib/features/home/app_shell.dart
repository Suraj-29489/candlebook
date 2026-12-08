import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/app_brand_icon.dart';
import 'package:candlebook/shared/widgets/user_avatar.dart';

/// Responsive navigation shell:
/// - Website (and desktop widths): Left editorial sidebar with Calendar,
///   Entries, Gallery, Tags, Insights, Settings, plus Write Today's Journal & Profile.
/// - Mobile (Android/iOS or narrow mobile view): 5-tab Bottom Navigation with
///   Journal, Calendar, Insights, Gallery, Profile.
class AppShell extends ConsumerWidget {
  const AppShell({
    super.key,
    required this.currentLocation,
    required this.child,
  });

  final String currentLocation;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final useWebsiteShell = kIsWeb || width >= AppConstants.desktopBreakpoint;

    if (useWebsiteShell && width >= 760) {
      return _WebsiteDesktopShell(
        currentLocation: currentLocation,
        child: child,
      );
    }

    if (kIsWeb && width < 760) {
      return _WebsiteMobileBrowserShell(
        currentLocation: currentLocation,
        child: child,
      );
    }

    return _MobileBottomNavShell(
      currentLocation: currentLocation,
      child: child,
    );
  }
}

class _WebsiteDesktopShell extends ConsumerWidget {
  const _WebsiteDesktopShell({
    required this.currentLocation,
    required this.child,
  });

  final String currentLocation;
  final Widget child;

  static const _items = [
    _NavItem('/calendar', 'Calendar', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
    _NavItem('/entries', 'Entries', Icons.menu_book_outlined, Icons.menu_book_rounded),
    _NavItem('/gallery', 'Gallery', Icons.photo_library_outlined, Icons.photo_library_rounded),
    _NavItem('/tags', 'Tags', Icons.label_outline_rounded, Icons.label_rounded),
    _NavItem('/insights', 'Insights', Icons.insights_outlined, Icons.insights_rounded),
    _NavItem('/settings', 'Settings', Icons.settings_outlined, Icons.settings_rounded),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(activeUserProvider);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: Row(
        children: [
          Container(
            width: 244,
            decoration: const BoxDecoration(
              border: Border(
                right: BorderSide(color: AppColors.subtleBorder, width: 1),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.parchmentShadow,
                  blurRadius: 12,
                  offset: Offset(2, 0),
                ),
              ],
            ),
            child: Material(
              color: AppColors.notebookWhite,
              child: SafeArea(
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 20, 18, 14),
                    child: Row(
                      children: [
                        const AppBrandIcon(size: 40),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppConstants.productName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.serifStyle(
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.deepBrown,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                AppConstants.tagline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.handwritingStyle(
                                  fontSize: 15.5,
                                  color: AppColors.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: FilledButton.icon(
                      onPressed: () {
                        final key = JournalDateUtils.toDateKey(
                          JournalDateUtils.todayIst(),
                        );
                        context.push('/editor/$key');
                      },
                      icon: const Icon(Icons.edit_note_rounded, size: 19),
                      label: const Text("Write Today's Journal"),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: _items.map((item) {
                        final selected = currentLocation.startsWith(item.path);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            selected: selected,
                            selectedTileColor:
                                AppColors.paperBeige.withValues(alpha: 0.72),
                            leading: Icon(
                              selected ? item.selectedIcon : item.icon,
                              color: selected
                                  ? AppColors.deepBrown
                                  : AppColors.mutedInk,
                            ),
                            title: Text(
                              item.label,
                              style: AppTheme.sansStyle(
                                fontSize: 14.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? AppColors.darkEspresso
                                    : AppColors.textBrown,
                              ),
                            ),
                            onTap: () => context.go(item.path),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const Divider(height: 1),
                  InkWell(
                    onTap: () => context.go(user.isLocalOnly ? '/auth' : '/settings'),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          UserAvatar(
                            avatarUrl: user.isLocalOnly ? null : user.avatarUrl,
                            displayName: user.displayName,
                            fallbackInitial: user.isLocalOnly
                                ? 'L'
                                : (user.displayName.isNotEmpty
                                    ? user.displayName[0]
                                    : 'S'),
                            radius: 17,
                            fontSize: 14,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.sansStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  user.isLocalOnly ? 'Sign in to sync' : user.email,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.sansStyle(
                                    fontSize: 11,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _WebsiteMobileBrowserShell extends StatelessWidget {
  const _WebsiteMobileBrowserShell({
    required this.currentLocation,
    required this.child,
  });

  final String currentLocation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppBrandIcon(size: 28, showShadow: false),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                AppConstants.productName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: "Write Today's Journal",
            onPressed: () {
              final key = JournalDateUtils.toDateKey(
                JournalDateUtils.todayIst(),
              );
              context.push('/editor/$key');
            },
            icon: const Icon(Icons.edit_note_rounded),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: AppColors.notebookWhite,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    const AppBrandIcon(size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        AppConstants.productName,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.serifStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
              for (final item in _WebsiteDesktopShell._items)
                ListTile(
                  leading: Icon(item.icon),
                  title: Text(item.label),
                  selected: currentLocation.startsWith(item.path),
                  onTap: () {
                    Navigator.of(context).pop();
                    context.go(item.path);
                  },
                ),
            ],
          ),
        ),
      ),
      body: child,
    );
  }
}

class _MobileBottomNavShell extends StatelessWidget {
  const _MobileBottomNavShell({
    required this.currentLocation,
    required this.child,
  });

  final String currentLocation;
  final Widget child;

  static const _mobileDestinations = [
    _NavItem('/journal', 'Journal', Icons.auto_stories_outlined, Icons.auto_stories_rounded),
    _NavItem('/calendar', 'Calendar', Icons.calendar_month_outlined, Icons.calendar_month_rounded),
    _NavItem('/insights', 'Insights', Icons.insights_outlined, Icons.insights_rounded),
    _NavItem('/gallery', 'Gallery', Icons.photo_library_outlined, Icons.photo_library_rounded),
    _NavItem('/settings', 'Profile', Icons.person_outline_rounded, Icons.person_rounded),
  ];

  int _selectedIndex() {
    for (var i = 0; i < _mobileDestinations.length; i++) {
      if (currentLocation.startsWith(_mobileDestinations[i].path)) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final idx = _selectedIndex();
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: child,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.subtleBorder)),
        ),
        child: NavigationBar(
          selectedIndex: idx,
          onDestinationSelected: (i) => context.go(_mobileDestinations[i].path),
          destinations: _mobileDestinations
              .map(
                (d) => NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.path, this.label, this.icon, this.selectedIcon);

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
