import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/calendar/widgets/monthly_calendar_grid.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/app_brand_icon.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';
import 'package:candlebook/shared/widgets/sync_status_badge.dart';

/// Mobile first screen after the splash animation:
/// App branding, monthly calendar preview, recent entries, and Write Today's Journal CTA.
class MobileJournalHomeScreen extends ConsumerWidget {
  const MobileJournalHomeScreen({super.key});

  void _openEditor(BuildContext context, WidgetRef ref, DateTime date) {
    ref.read(selectedDateProvider.notifier).selectDate(date);
    context.push('/editor/${JournalDateUtils.toDateKey(date)}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(activeUserProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final focusedMonth = ref.watch(focusedMonthProvider);
    final selectedDate = ref.watch(selectedDateProvider);
    final syncState = ref.watch(syncControllerProvider);
    final driveState = ref.watch(googleDriveBackupProvider);
    final isOnline = ref.watch(onlineStatusProvider);
    final entries = ref.watch(journalEntriesProvider).value ?? const <JournalEntry>[];

    final entriesByDateKey = {for (final e in entries) e.entryDateKey: e};
    final recentEntries = entries.take(5).toList();
    final todayIst = JournalDateUtils.todayIst();
    final todayKey = JournalDateUtils.toDateKey(todayIst);
    final hasToday = entriesByDateKey.containsKey(todayKey);

    final badgeState = (syncState.isSyncing || driveState.isBackingUp)
        ? SyncIndicatorState.syncing
        : ((user.isLocalOnly || !isOnline)
            ? SyncIndicatorState.offlineDraft
            : SyncIndicatorState.synced);

    return Scaffold(
      backgroundColor: prefs.paperThemeTone.canvasColor,
      body: PaperBackground(
        backgroundColor: prefs.paperThemeTone.canvasColor,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
            children: [
              // Branding Header
              Row(
                children: [
                  const AppBrandIcon(size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppConstants.productName,
                          style: AppTheme.serifStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBrown,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          JournalDateUtils.formatReadableDate(todayIst),
                          style: AppTheme.sansStyle(
                            fontSize: 12.5,
                            color: AppColors.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SyncStatusBadge(
                    state: badgeState,
                    onTap: user.isLocalOnly
                        ? () => context.push('/auth')
                        : () => ref
                            .read(syncControllerProvider.notifier)
                            .syncNow(interactive: true),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Hero "Write Today's Journal" Card
              NotebookPageCard(
                color: AppColors.deepBrown,
                borderColor: AppColors.darkEspresso,
                padding: const EdgeInsets.all(20),
                onTap: () => _openEditor(context, ref, todayIst),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hasToday
                                ? "Continue Today's Page"
                                : "Write Today's Journal",
                            style: AppTheme.serifStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              color: AppColors.notebookWhite,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            hasToday
                                ? entriesByDateKey[todayKey]!.displayTitle
                                : 'Capture setups, emotions, mistakes, and calm lessons.',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.sansStyle(
                              fontSize: 13,
                              color: AppColors.warmCream.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: AppColors.warmCream,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.edit_note_rounded,
                        color: AppColors.deepBrown,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Monthly Calendar Preview
              MonthlyCalendarGrid(
                focusedMonth: focusedMonth,
                selectedDate: selectedDate,
                entriesByDateKey: entriesByDateKey,
                onPreviousMonth: () =>
                    ref.read(focusedMonthProvider.notifier).previousMonth(),
                onNextMonth: () =>
                    ref.read(focusedMonthProvider.notifier).nextMonth(),
                onSelectDate: (d) => _openEditor(context, ref, d),
                onHeaderTap: () => context.go('/calendar'),
                compact: true,
              ),
              const SizedBox(height: 20),

              // Recent Entries
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Recent Journal Entries',
                      style: AppTheme.serifStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/entries'),
                    child: const Text('View all'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (recentEntries.isEmpty)
                NotebookPageCard(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.book_outlined,
                        size: 34,
                        color: AppColors.faintInk,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No journal pages yet',
                        style: AppTheme.serifStyle(
                          fontSize: 17,
                          color: AppColors.mutedInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tap Write Today\'s Journal or choose any date above.',
                        textAlign: TextAlign.center,
                        style: AppTheme.sansStyle(
                          fontSize: 13,
                          color: AppColors.mutedInk,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...recentEntries.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: NotebookPageCard(
                      padding: const EdgeInsets.all(16),
                      onTap: () => _openEditor(context, ref, entry.entryDate),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                JournalDateUtils.formatShortDate(entry.entryDate),
                                style: AppTheme.sansStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.mutedInk,
                                ),
                              ),
                              const Spacer(),
                              if (entry.mood != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppColors.paperBeige.withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    entry.mood!,
                                    style: AppTheme.sansStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.deepBrown,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            entry.displayTitle,
                            style: AppTheme.serifStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            entry.excerpt,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.sansStyle(
                              fontSize: 13,
                              color: AppColors.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
