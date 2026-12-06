import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Shared editorial monthly calendar card with neutral entry indicators,
/// highlighted selected date, and previous/next month controls.
class MonthlyCalendarGrid extends StatelessWidget {
  const MonthlyCalendarGrid({
    super.key,
    required this.focusedMonth,
    required this.selectedDate,
    required this.entriesByDateKey,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onSelectDate,
    this.onHeaderTap,
    this.compact = false,
  });

  final DateTime focusedMonth;
  final DateTime selectedDate;
  final Map<String, JournalEntry> entriesByDateKey;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final ValueChanged<DateTime> onSelectDate;
  final VoidCallback? onHeaderTap;
  final bool compact;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final firstDay = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final daysInMonth = DateTime(focusedMonth.year, focusedMonth.month + 1, 0).day;
    final leadingEmpty = (firstDay.weekday - 1) % 7;
    final totalCells = ((leadingEmpty + daysInMonth + 6) ~/ 7) * 7;
    final today = JournalDateUtils.dateOnly(DateTime.now());

    return NotebookPageCard(
      padding: EdgeInsets.all(compact ? 14 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onHeaderTap,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            JournalDateUtils.formatMonthYear(focusedMonth),
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.serifStyle(
                              fontSize: compact ? 18 : 24,
                              fontWeight: FontWeight.w700,
                              color: AppColors.darkEspresso,
                            ),
                          ),
                        ),
                        if (onHeaderTap != null) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.calendar_view_month_rounded,
                            size: 18,
                            color: AppColors.mutedInk,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Previous month',
                onPressed: onPreviousMonth,
                icon: const Icon(Icons.chevron_left_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.warmCream,
                  foregroundColor: AppColors.deepBrown,
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Next month',
                onPressed: onNextMonth,
                icon: const Icon(Icons.chevron_right_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.warmCream,
                  foregroundColor: AppColors.deepBrown,
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 10 : 16),
          Row(
            children: _weekdays
                .map(
                  (d) => Expanded(
                    child: Center(
                      child: Text(
                        d,
                        style: AppTheme.sansStyle(
                          fontSize: compact ? 11.5 : 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.mutedInk,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: totalCells,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: compact ? 4 : 8,
              crossAxisSpacing: compact ? 4 : 8,
              childAspectRatio: compact ? 1.05 : 1.15,
            ),
            itemBuilder: (context, index) {
              final dayNumber = index - leadingEmpty + 1;
              if (dayNumber < 1 || dayNumber > daysInMonth) {
                return const SizedBox.shrink();
              }

              final date = DateTime(focusedMonth.year, focusedMonth.month, dayNumber);
              final key = JournalDateUtils.toDateKey(date);
              final entry = entriesByDateKey[key];
              final hasEntry = entry != null &&
                  (entry.plainText.trim().isNotEmpty ||
                      entry.title.trim().isNotEmpty ||
                      entry.contentJson.contains('image'));
              final isSelected = JournalDateUtils.isSameDay(date, selectedDate);
              final isToday = JournalDateUtils.isSameDay(date, today);

              return _CalendarDayCell(
                day: dayNumber,
                hasEntry: hasEntry,
                hasConflict: entry?.hasConflict ?? false,
                isSelected: isSelected,
                isToday: isToday,
                compact: compact,
                entryMood: entry?.mood,
                onTap: () => onSelectDate(date),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CalendarDayCell extends StatelessWidget {
  const _CalendarDayCell({
    required this.day,
    required this.hasEntry,
    required this.hasConflict,
    required this.isSelected,
    required this.isToday,
    required this.compact,
    required this.onTap,
    this.entryMood,
  });

  final int day;
  final bool hasEntry;
  final bool hasConflict;
  final bool isSelected;
  final bool isToday;
  final bool compact;
  final String? entryMood;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = isSelected
        ? AppColors.deepBrown
        : (hasEntry
            ? AppColors.paperBeige.withValues(alpha: 0.72)
            : AppColors.warmCream.withValues(alpha: 0.45));

    final borderColor = isSelected
        ? AppColors.deepBrown
        : (isToday
            ? AppColors.deepBrown.withValues(alpha: 0.85)
            : (hasEntry ? AppColors.subtleBorder : AppColors.warmDivider));

    final textColor = isSelected
        ? AppColors.notebookWhite
        : (hasEntry ? AppColors.darkEspresso : AppColors.textBrown);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(compact ? 10 : 12),
            border: Border.all(
              color: borderColor,
              width: isToday && !isSelected ? 1.6 : 1.0,
            ),
          ),
          padding: EdgeInsets.all(compact ? 3 : 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$day',
                style: AppTheme.sansStyle(
                  fontSize: compact ? 13 : 14.5,
                  fontWeight:
                      isSelected || isToday || hasEntry ? FontWeight.w700 : FontWeight.w500,
                  color: textColor,
                ),
              ),
              SizedBox(height: compact ? 2 : 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (hasEntry)
                    Container(
                      width: compact ? 5 : 6,
                      height: compact ? 5 : 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasConflict
                            ? AppColors.terracottaAlert
                            : (isSelected
                                ? AppColors.warmCream
                                : AppColors.deepBrown),
                      ),
                    )
                  else
                    SizedBox(height: compact ? 5 : 6),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
