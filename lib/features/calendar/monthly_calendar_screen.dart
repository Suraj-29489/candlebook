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
import 'package:candlebook/shared/widgets/paper_background.dart';
import 'package:candlebook/shared/widgets/sync_status_badge.dart';

/// Monthly Calendar Dashboard (Website default landing view after splash,
/// and Mobile drill-down screen from Yearly Calendar).
class MonthlyCalendarScreen extends ConsumerStatefulWidget {
  const MonthlyCalendarScreen({
    super.key,
    this.initialYear,
    this.initialMonth,
    this.showBackToYearly = false,
  });

  final int? initialYear;
  final int? initialMonth;
  final bool showBackToYearly;

  @override
  ConsumerState<MonthlyCalendarScreen> createState() =>
      _MonthlyCalendarScreenState();
}

class _MonthlyCalendarScreenState extends ConsumerState<MonthlyCalendarScreen> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialYear != null && widget.initialMonth != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(focusedMonthProvider.notifier).setMonth(
              DateTime(widget.initialYear!, widget.initialMonth!, 1),
            );
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openEditorForDate(DateTime date) {
    ref.read(selectedDateProvider.notifier).selectDate(date);
    final key = JournalDateUtils.toDateKey(date);
    context.push('/editor/$key');
  }

  @override
  Widget build(BuildContext context) {
    final focusedMonth = ref.watch(focusedMonthProvider);
    final selectedDate = ref.watch(selectedDateProvider);
    final user = ref.watch(activeUserProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final syncState = ref.watch(syncControllerProvider);
    final driveState = ref.watch(googleDriveBackupProvider);
    final isOnline = ref.watch(onlineStatusProvider);
    final entries = ref.watch(journalEntriesProvider).value ?? const <JournalEntry>[];

    final byDateKey = <String, JournalEntry>{
      for (final e in entries) e.entryDateKey: e,
    };

    final filteredRecent = entries.where((e) {
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return e.title.toLowerCase().contains(q) ||
          e.plainText.toLowerCase().contains(q) ||
          e.entryDateKey.contains(q);
    }).take(8).toList();

    final selectedKey = JournalDateUtils.toDateKey(selectedDate);
    final selectedEntry = byDateKey[selectedKey];
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 980;

    final syncBadgeState = (syncState.isSyncing || driveState.isBackingUp)
        ? SyncIndicatorState.syncing
        : ((user.isLocalOnly || !isOnline)
            ? SyncIndicatorState.offlineDraft
            : SyncIndicatorState.synced);

    return Scaffold(
      backgroundColor: prefs.paperThemeTone.canvasColor,
      appBar: widget.showBackToYearly
          ? AppBar(
              title: Text(JournalDateUtils.formatMonthYear(focusedMonth)),
            )
          : null,
      body: PaperBackground(
        backgroundColor: prefs.paperThemeTone.canvasColor,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isWide ? 28 : 16,
              widget.showBackToYearly ? 12 : 20,
              isWide ? 28 : 16,
              28,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.showBackToYearly) ...[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppConstants.productName,
                            style: AppTheme.serifStyle(
                              fontSize: isWide ? 30 : 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            JournalDateUtils.formatReadableDate(
                              JournalDateUtils.todayIst(),
                            ),
                            style: AppTheme.sansStyle(
                              fontSize: 13.5,
                              color: AppColors.mutedInk,
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SyncStatusBadge(
                            state: syncBadgeState,
                            onTap: user.isLocalOnly
                                ? () => context.push('/auth')
                                : () => ref
                                    .read(syncControllerProvider.notifier)
                                    .syncNow(interactive: true),
                          ),
                          FilledButton.icon(
                            onPressed: () => _openEditorForDate(
                              JournalDateUtils.todayIst(),
                            ),
                            icon: const Icon(Icons.edit_note_rounded, size: 20),
                            label: const Text("Write Today's Journal"),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 7,
                        child: Column(
                          children: [
                            MonthlyCalendarGrid(
                              focusedMonth: focusedMonth,
                              selectedDate: selectedDate,
                              entriesByDateKey: byDateKey,
                              onPreviousMonth: () => ref
                                  .read(focusedMonthProvider.notifier)
                                  .previousMonth(),
                              onNextMonth: () => ref
                                  .read(focusedMonthProvider.notifier)
                                  .nextMonth(),
                              onSelectDate: _openEditorForDate,
                            ),
                            const SizedBox(height: 16),
                            _SelectedDatePreviewCard(
                              selectedDate: selectedDate,
                              entry: selectedEntry,
                              onOpen: () => _openEditorForDate(selectedDate),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 22),
                      Expanded(
                        flex: 4,
                        child: _RecentEntriesPanel(
                          searchCtrl: _searchCtrl,
                          onSearchChanged: (v) =>
                              setState(() => _searchQuery = v),
                          entries: filteredRecent,
                          onOpenEntry: (e) => _openEditorForDate(e.entryDate),
                          onSeeAll: () => context.go('/entries'),
                        ),
                      ),
                    ],
                  )
                else ...[
                  MonthlyCalendarGrid(
                    focusedMonth: focusedMonth,
                    selectedDate: selectedDate,
                    entriesByDateKey: byDateKey,
                    onPreviousMonth: () =>
                        ref.read(focusedMonthProvider.notifier).previousMonth(),
                    onNextMonth: () =>
                        ref.read(focusedMonthProvider.notifier).nextMonth(),
                    onSelectDate: _openEditorForDate,
                    compact: true,
                  ),
                  const SizedBox(height: 16),
                  _SelectedDatePreviewCard(
                    selectedDate: selectedDate,
                    entry: selectedEntry,
                    onOpen: () => _openEditorForDate(selectedDate),
                  ),
                  if (!widget.showBackToYearly) ...[
                    const SizedBox(height: 18),
                    _RecentEntriesPanel(
                      searchCtrl: _searchCtrl,
                      onSearchChanged: (v) => setState(() => _searchQuery = v),
                      entries: filteredRecent,
                      onOpenEntry: (e) => _openEditorForDate(e.entryDate),
                      onSeeAll: () => context.go('/entries'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedDatePreviewCard extends StatelessWidget {
  const _SelectedDatePreviewCard({
    required this.selectedDate,
    required this.entry,
    required this.onOpen,
  });

  final DateTime selectedDate;
  final JournalEntry? entry;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return NotebookPageCard(
      padding: const EdgeInsets.all(18),
      onTap: onOpen,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.paperBeige,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.menu_book_rounded, color: AppColors.deepBrown),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  JournalDateUtils.formatReadableDate(selectedDate),
                  style: AppTheme.sansStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  entry != null ? entry!.displayTitle : 'Blank page ready to write',
                  style: AppTheme.serifStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (entry != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    entry!.excerpt,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.sansStyle(
                      fontSize: 13,
                      color: AppColors.mutedInk,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: onOpen,
            child: Text(entry != null ? 'Open' : 'Write'),
          ),
        ],
      ),
    );
  }
}

class _RecentEntriesPanel extends StatelessWidget {
  const _RecentEntriesPanel({
    required this.searchCtrl,
    required this.onSearchChanged,
    required this.entries,
    required this.onOpenEntry,
    required this.onSeeAll,
  });

  final TextEditingController searchCtrl;
  final ValueChanged<String> onSearchChanged;
  final List<JournalEntry> entries;
  final ValueChanged<JournalEntry> onOpenEntry;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return NotebookPageCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent Entries',
                  style: AppTheme.serifStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: onSeeAll,
                child: const Text('All entries'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: searchCtrl,
            onChanged: onSearchChanged,
            decoration: const InputDecoration(
              hintText: 'Search pages…',
              prefixIcon: Icon(Icons.search_rounded, size: 20),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(
                children: [
                  const Icon(
                    Icons.auto_stories_outlined,
                    size: 34,
                    color: AppColors.faintInk,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Your notebook awaits',
                    style: AppTheme.serifStyle(
                      fontSize: 17,
                      color: AppColors.mutedInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Click any calendar date or Write Today\'s Journal to start.',
                    textAlign: TextAlign.center,
                    style: AppTheme.sansStyle(
                      fontSize: 12.5,
                      color: AppColors.mutedInk,
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: entries.length,
              separatorBuilder: (_, _) => const Divider(height: 18),
              itemBuilder: (context, index) {
                final entry = entries[index];
                return InkWell(
                  onTap: () => onOpenEntry(entry),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              JournalDateUtils.formatShortDate(entry.entryDate),
                              style: AppTheme.sansStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.mutedInk,
                              ),
                            ),
                            if (entry.mood != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.paperBeige.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  entry.mood!,
                                  style: AppTheme.sansStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.deepBrown,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          entry.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.serifStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          entry.excerpt,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.sansStyle(
                            fontSize: 12.5,
                            color: AppColors.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
