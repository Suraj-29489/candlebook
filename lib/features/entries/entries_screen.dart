import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

enum _EntrySortOrder { newestFirst, oldestFirst }

/// Journal Entries browser with full-text search, date filter, tag filter,
/// and newest/oldest sorting.
class EntriesScreen extends ConsumerStatefulWidget {
  const EntriesScreen({
    super.key,
    this.initialTagId,
  });

  final String? initialTagId;

  @override
  ConsumerState<EntriesScreen> createState() => _EntriesScreenState();
}

class _EntriesScreenState extends ConsumerState<EntriesScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  String? _selectedTagId;
  DateTime? _filterMonth;
  _EntrySortOrder _sortOrder = _EntrySortOrder.newestFirst;

  @override
  void initState() {
    super.initState();
    _selectedTagId = widget.initialTagId;
  }

  @override
  void didUpdateWidget(covariant EntriesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTagId != widget.initialTagId &&
        widget.initialTagId != null) {
      _selectedTagId = widget.initialTagId;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickMonthFilter() async {
    final now = JournalDateUtils.todayIst();
    final picked = await showDatePicker(
      context: context,
      initialDate: _filterMonth ?? now,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 2),
      helpText: 'Filter by Month & Year (any day in target month)',
    );
    if (picked != null) {
      setState(() => _filterMonth = DateTime(picked.year, picked.month, 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries =
        ref.watch(journalEntriesProvider).value ?? const <JournalEntry>[];
    final tags = ref.watch(journalTagsProvider).value ?? const <JournalTag>[];
    final tagById = {for (final t in tags) t.id: t};

    final filtered = entries.where((e) {
      if (_selectedTagId != null && !e.tagIds.contains(_selectedTagId)) {
        return false;
      }
      if (_filterMonth != null) {
        final d = e.entryDate;
        if (d.year != _filterMonth!.year || d.month != _filterMonth!.month) {
          return false;
        }
      }
      if (_query.trim().isNotEmpty) {
        final q = _query.trim().toLowerCase();
        if (!e.title.toLowerCase().contains(q) &&
            !e.plainText.toLowerCase().contains(q) &&
            !e.entryDateKey.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    filtered.sort((a, b) => _sortOrder == _EntrySortOrder.newestFirst
        ? b.entryDateKey.compareTo(a.entryDateKey)
        : a.entryDateKey.compareTo(b.entryDateKey));

    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: PaperBackground(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              isWide ? 28 : 16,
              20,
              isWide ? 28 : 16,
              24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                          'Journal Entries',
                          style: AppTheme.serifStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${filtered.length} ${filtered.length == 1 ? 'page' : 'pages'} recorded',
                          style: AppTheme.sansStyle(
                            fontSize: 13,
                            color: AppColors.mutedInk,
                          ),
                        ),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: () {
                        final today = JournalDateUtils.toDateKey(
                          JournalDateUtils.todayIst(),
                        );
                        context.push('/editor/$today');
                      },
                      icon: const Icon(Icons.edit_note_rounded, size: 19),
                      label: const Text("Write Today's Journal"),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Search & Filters Card
                NotebookPageCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: isWide ? 340 : double.infinity,
                            child: TextField(
                              controller: _searchCtrl,
                              onChanged: (v) => setState(() => _query = v),
                              decoration: InputDecoration(
                                hintText: 'Search by title, notes, or YYYY-MM-DD…',
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: _query.isNotEmpty
                                    ? IconButton(
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() => _query = '');
                                        },
                                        icon: const Icon(Icons.clear_rounded),
                                      )
                                    : null,
                                isDense: true,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _pickMonthFilter,
                            icon: const Icon(Icons.date_range_rounded, size: 18),
                            label: Text(
                              _filterMonth == null
                                  ? 'All Dates'
                                  : JournalDateUtils.formatMonthYear(
                                      _filterMonth!),
                            ),
                          ),
                          if (_filterMonth != null)
                            IconButton(
                              tooltip: 'Clear date filter',
                              onPressed: () =>
                                  setState(() => _filterMonth = null),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          SegmentedButton<_EntrySortOrder>(
                            segments: const [
                              ButtonSegment(
                                value: _EntrySortOrder.newestFirst,
                                label: Text('Newest'),
                              ),
                              ButtonSegment(
                                value: _EntrySortOrder.oldestFirst,
                                label: Text('Oldest'),
                              ),
                            ],
                            selected: {_sortOrder},
                            onSelectionChanged: (val) =>
                                setState(() => _sortOrder = val.first),
                          ),
                        ],
                      ),
                      if (tags.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: const Text('All Tags'),
                                  selected: _selectedTagId == null,
                                  onSelected: (_) =>
                                      setState(() => _selectedTagId = null),
                                ),
                              ),
                              ...tags.map(
                                (tag) => Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(tag.name),
                                    selected: _selectedTagId == tag.id,
                                    onSelected: (sel) => setState(
                                      () => _selectedTagId = sel ? tag.id : null,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Entries List
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: NotebookPageCard(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.menu_book_outlined,
                                  size: 38,
                                  color: AppColors.faintInk,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No matching journal entries',
                                  style: AppTheme.serifStyle(
                                    fontSize: 19,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Try clearing filters or start writing a new page.',
                                  style: AppTheme.sansStyle(
                                    fontSize: 13,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final entry = filtered[index];
                            final entryTags = entry.tagIds
                                .map((id) => tagById[id])
                                .whereType<JournalTag>()
                                .toList();
                            return NotebookPageCard(
                              padding: const EdgeInsets.all(18),
                              onTap: () =>
                                  context.push('/editor/${entry.entryDateKey}'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        JournalDateUtils.formatReadableDate(
                                            entry.entryDate),
                                        style: AppTheme.sansStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.mutedInk,
                                        ),
                                      ),
                                      const Spacer(),
                                      if (entry.hasConflict)
                                        const Padding(
                                          padding: EdgeInsets.only(right: 8),
                                          child: Icon(
                                            Icons.warning_amber_rounded,
                                            size: 18,
                                            color: AppColors.terracottaAlert,
                                          ),
                                        ),
                                      if (entry.mood != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: AppColors.paperBeige
                                                .withValues(alpha: 0.7),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            entry.mood!,
                                            style: AppTheme.sansStyle(
                                              fontSize: 11.5,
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
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    entry.excerpt,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.sansStyle(
                                      fontSize: 13.5,
                                      color: AppColors.mutedInk,
                                    ),
                                  ),
                                  if (entryTags.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: entryTags.map((t) {
                                        final c = AppColors.fromHex(t.colorHex);
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: c.withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                                color: c.withValues(alpha: 0.3)),
                                          ),
                                          child: Text(
                                            t.name,
                                            style: AppTheme.sansStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: c,
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
