import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Writing & reflection insights (number of entries, consistency, monthly
/// cadence, most-used tags, and activity over time). Deliberately excludes
/// trading P&L analytics or broker metrics.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries =
        ref.watch(journalEntriesProvider).value ?? const <JournalEntry>[];
    final tags = ref.watch(journalTagsProvider).value ?? const <JournalTag>[];
    final tagById = {for (final t in tags) t.id: t};

    final totalEntries = entries.length;
    final todayIst = JournalDateUtils.todayIst();
    final activeDaysThisMonth = _countActiveDaysInMonth(entries, todayIst);
    final streak = _calculateWritingStreak(entries);
    final totalWords = entries.fold<int>(
      0,
      (sum, e) =>
          sum +
          e.plainText
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .length,
    );

    final monthlyBuckets = _lastSixMonthsCounts(entries);
    final topTags = _topTags(entries, tagById);
    final moodCounts = _moodFrequency(entries);

    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 880;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: PaperBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isWide ? 28 : 16,
              20,
              isWide ? 28 : 16,
              28,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Writing Insights',
                  style: AppTheme.serifStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Your journaling habit, monthly consistency, and recurring themes',
                  style: AppTheme.sansStyle(
                    fontSize: 13,
                    color: AppColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 18),

                // Summary Metric Cards
                LayoutBuilder(
                  builder: (context, constraints) {
                    final cardWidth = isWide
                        ? (constraints.maxWidth - 36) / 4
                        : (constraints.maxWidth - 12) / 2;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _StatCard(
                          width: cardWidth,
                          label: 'Total Entries',
                          value: '$totalEntries',
                          subtitle: 'Journal pages written',
                          icon: Icons.menu_book_rounded,
                        ),
                        _StatCard(
                          width: cardWidth,
                          label: 'Writing Streak',
                          value: '$streak ${streak == 1 ? 'day' : 'days'}',
                          subtitle: 'Consecutive days',
                          icon: Icons.local_fire_department_outlined,
                        ),
                        _StatCard(
                          width: cardWidth,
                          label: 'This Month',
                          value: '$activeDaysThisMonth',
                          subtitle: 'Days documented',
                          icon: Icons.calendar_today_rounded,
                        ),
                        _StatCard(
                          width: cardWidth,
                          label: 'Words Written',
                          value: '$totalWords',
                          subtitle: 'Across all pages',
                          icon: Icons.edit_outlined,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),

                // Entries by Month Chart + Activity Over Time
                NotebookPageCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Entries by Month',
                        style: AppTheme.serifStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Last 6 months of journaling activity',
                        style: AppTheme.sansStyle(
                          fontSize: 12.5,
                          color: AppColors.mutedInk,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _MonthlyBars(buckets: monthlyBuckets),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Tags + Mindset Themes
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _TopTagsCard(topTags: topTags)),
                      const SizedBox(width: 16),
                      Expanded(child: _MindsetCard(moodCounts: moodCounts)),
                    ],
                  )
                else ...[
                  _TopTagsCard(topTags: topTags),
                  const SizedBox(height: 16),
                  _MindsetCard(moodCounts: moodCounts),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  int _countActiveDaysInMonth(List<JournalEntry> entries, DateTime month) {
    return entries
        .where((e) =>
            e.entryDate.year == month.year && e.entryDate.month == month.month)
        .map((e) => e.entryDateKey)
        .toSet()
        .length;
  }

  int _calculateWritingStreak(List<JournalEntry> entries) {
    if (entries.isEmpty) return 0;
    final keys = entries.map((e) => e.entryDateKey).toSet();
    var cursor = JournalDateUtils.todayIst();
    if (!keys.contains(JournalDateUtils.toDateKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var count = 0;
    while (keys.contains(JournalDateUtils.toDateKey(cursor))) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  List<_MonthCount> _lastSixMonthsCounts(List<JournalEntry> entries) {
    final now = JournalDateUtils.todayIst();
    final counts = <String, int>{};
    for (final e in entries) {
      final key = JournalDateUtils.toMonthKey(e.entryDate);
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final result = <_MonthCount>[];
    for (var i = 5; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i, 1);
      final key = JournalDateUtils.toMonthKey(m);
      result.add(
        _MonthCount(
          label: JournalDateUtils.monthName(m.month).substring(0, 3),
          count: counts[key] ?? 0,
        ),
      );
    }
    return result;
  }

  List<_TagStat> _topTags(
    List<JournalEntry> entries,
    Map<String, JournalTag> tagById,
  ) {
    final counts = <String, int>{};
    for (final e in entries) {
      for (final id in e.tagIds) {
        if (tagById.containsKey(id)) {
          counts[id] = (counts[id] ?? 0) + 1;
        }
      }
    }
    final list = counts.entries
        .map((e) => _TagStat(tag: tagById[e.key]!, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return list.take(6).toList();
  }

  List<MapEntry<String, int>> _moodFrequency(List<JournalEntry> entries) {
    final counts = <String, int>{};
    for (final e in entries) {
      final m = e.mood;
      if (m != null && m.trim().isNotEmpty) {
        counts[m] = (counts[m] ?? 0) + 1;
      }
    }
    final list = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.width,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.icon,
  });

  final double width;
  final String label;
  final String value;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: NotebookPageCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: AppColors.deepBrown),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    style: AppTheme.sansStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mutedInk,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: AppTheme.serifStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.darkEspresso,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: AppTheme.sansStyle(
                fontSize: 11.5,
                color: AppColors.mutedInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthCount {
  const _MonthCount({required this.label, required this.count});
  final String label;
  final int count;
}

class _MonthlyBars extends StatelessWidget {
  const _MonthlyBars({required this.buckets});

  final List<_MonthCount> buckets;

  @override
  Widget build(BuildContext context) {
    final maxCount = math.max(
      1,
      buckets.fold<int>(0, (m, b) => math.max(m, b.count)),
    );
    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: buckets.map((b) {
          final ratio = b.count / maxCount;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    '${b.count}',
                    style: AppTheme.sansStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.deepBrown,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: math.max(0.08, ratio),
                        widthFactor: 0.65,
                        child: Container(
                          decoration: BoxDecoration(
                            color: b.count > 0
                                ? AppColors.deepBrown
                                : AppColors.paperBeige,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    b.label,
                    style: AppTheme.sansStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.mutedInk,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _TagStat {
  const _TagStat({required this.tag, required this.count});
  final JournalTag tag;
  final int count;
}

class _TopTagsCard extends StatelessWidget {
  const _TopTagsCard({required this.topTags});

  final List<_TagStat> topTags;

  @override
  Widget build(BuildContext context) {
    return NotebookPageCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Most Used Tags',
            style: AppTheme.serifStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          if (topTags.isEmpty)
            Text(
              'Tag your journal entries to discover recurring themes.',
              style: AppTheme.sansStyle(
                fontSize: 13,
                color: AppColors.mutedInk,
              ),
            )
          else
            ...topTags.map((stat) {
              final color = AppColors.fromHex(stat.tag.colorHex);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        stat.tag.name,
                        style: AppTheme.sansStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${stat.count} ${stat.count == 1 ? 'page' : 'pages'}',
                      style: AppTheme.sansStyle(
                        fontSize: 12.5,
                        color: AppColors.mutedInk,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _MindsetCard extends StatelessWidget {
  const _MindsetCard({required this.moodCounts});

  final List<MapEntry<String, int>> moodCounts;

  @override
  Widget build(BuildContext context) {
    return NotebookPageCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reflection Markers',
            style: AppTheme.serifStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          if (moodCounts.isEmpty)
            Text(
              'Optional mindset markers from your entries will appear here.',
              style: AppTheme.sansStyle(
                fontSize: 13,
                color: AppColors.mutedInk,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: moodCounts
                  .map(
                    (e) => Chip(
                      label: Text('${e.key} (${e.value})'),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }
}
