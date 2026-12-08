import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Mobile Yearly Calendar overview: displays all 12 months with entry indicators
/// and lets users tap a month to inspect its Monthly Calendar.
class YearlyCalendarScreen extends ConsumerStatefulWidget {
  const YearlyCalendarScreen({super.key});

  @override
  ConsumerState<YearlyCalendarScreen> createState() =>
      _YearlyCalendarScreenState();
}

class _YearlyCalendarScreenState extends ConsumerState<YearlyCalendarScreen> {
  late int _selectedYear;

  @override
  void initState() {
    super.initState();
    _selectedYear = ref.read(focusedMonthProvider).year;
  }

  @override
  Widget build(BuildContext context) {
    final entriesAsync = ref.watch(journalEntriesProvider);
    final entries = entriesAsync.value ?? const <JournalEntry>[];

    final entriesByMonth = <int, Set<int>>{};
    for (final e in entries) {
      final d = e.entryDate;
      if (d.year == _selectedYear &&
          (e.plainText.trim().isNotEmpty ||
              e.title.trim().isNotEmpty ||
              e.contentJson.contains('image'))) {
        entriesByMonth.putIfAbsent(d.month, () => <int>{}).add(d.day);
      }
    }

    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 900 ? 4 : (width >= 600 ? 3 : 2);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: PaperBackground(
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Calendar',
                              style: AppTheme.serifStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Select a month to revisit or write a journal page',
                              style: AppTheme.sansStyle(
                                fontSize: 13,
                                color: AppColors.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      NotebookPageCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        borderRadius: 14,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Previous year',
                              onPressed: () =>
                                  setState(() => _selectedYear--),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Text(
                              '$_selectedYear',
                              style: AppTheme.serifStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Next year',
                              onPressed: () =>
                                  setState(() => _selectedYear++),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    childAspectRatio: 0.92,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final month = index + 1;
                      final activeDays = entriesByMonth[month] ?? const <int>{};
                      return _MiniMonthCard(
                        year: _selectedYear,
                        month: month,
                        activeDays: activeDays,
                        onTap: () {
                          ref
                              .read(focusedMonthProvider.notifier)
                              .setMonth(DateTime(_selectedYear, month, 1));
                          context.push('/calendar/month/$_selectedYear/$month');
                        },
                      );
                    },
                    childCount: 12,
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

class _MiniMonthCard extends StatelessWidget {
  const _MiniMonthCard({
    required this.year,
    required this.month,
    required this.activeDays,
    required this.onTap,
  });

  final int year;
  final int month;
  final Set<int> activeDays;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = JournalDateUtils.todayIst();
    final isCurrentMonth = now.year == year && now.month == month;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekdayOffset = (DateTime(year, month, 1).weekday - 1) % 7;

    return NotebookPageCard(
      padding: const EdgeInsets.all(14),
      borderColor:
          isCurrentMonth ? AppColors.deepBrown : AppColors.subtleBorder,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  JournalDateUtils.monthName(month),
                  style: AppTheme.serifStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.darkEspresso,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (activeDays.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.paperBeige,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${activeDays.length}',
                    style: AppTheme.sansStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.deepBrown,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              itemCount: firstWeekdayOffset + daysInMonth,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 3,
                crossAxisSpacing: 3,
              ),
              itemBuilder: (context, idx) {
                if (idx < firstWeekdayOffset) {
                  return const SizedBox.shrink();
                }
                final day = idx - firstWeekdayOffset + 1;
                final hasEntry = activeDays.contains(day);
                return Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hasEntry
                        ? AppColors.deepBrown
                        : AppColors.warmCream,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$day',
                    style: AppTheme.sansStyle(
                      fontSize: 9,
                      fontWeight:
                          hasEntry ? FontWeight.w700 : FontWeight.w400,
                      color: hasEntry
                          ? AppColors.notebookWhite
                          : AppColors.mutedInk,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
