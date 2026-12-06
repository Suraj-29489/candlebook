import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Custom tag management: create, rename, recolor, delete, and filter entries.
class TagsScreen extends ConsumerStatefulWidget {
  const TagsScreen({super.key});

  @override
  ConsumerState<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends ConsumerState<TagsScreen> {
  final _nameCtrl = TextEditingController();
  String _selectedColor = AppConstants.tagColorHexes.first;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _createTag() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final user = ref.read(activeUserProvider);
    await ref.read(journalRepositoryProvider).createOrGetTag(
          userId: user.id,
          name: name,
          colorHex: _selectedColor,
        );
    _nameCtrl.clear();
  }

  Future<void> _renameTagDialog(JournalTag tag) async {
    final ctrl = TextEditingController(text: tag.name);
    var colorHex = tag.colorHex;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Edit Tag'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Tag name'),
              ),
              const SizedBox(height: 14),
              Text(
                'Ink Color',
                style: AppTheme.sansStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.mutedInk,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: AppConstants.tagColorHexes.map((hex) {
                  final c = AppColors.fromHex(hex);
                  final selected = hex == colorHex;
                  return InkWell(
                    onTap: () => setModalState(() => colorHex = hex),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected
                              ? AppColors.darkEspresso
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && ctrl.text.trim().isNotEmpty) {
      await ref
          .read(journalRepositoryProvider)
          .renameTag(tag, ctrl.text.trim(), colorHex: colorHex);
    }
    ctrl.dispose();
  }

  Future<void> _deleteTagConfirm(JournalTag tag) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Tag?'),
        content: Text(
          'Remove "${tag.name}" from your tag library? Journal entries will remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.terracottaAlert,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(journalRepositoryProvider).deleteTag(tag);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(journalTagsProvider).value ?? const <JournalTag>[];
    final entries =
        ref.watch(journalEntriesProvider).value ?? const <JournalEntry>[];

    final usageCounts = <String, int>{};
    for (final e in entries) {
      for (final id in e.tagIds) {
        usageCounts[id] = (usageCounts[id] ?? 0) + 1;
      }
    }

    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 820;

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
                Text(
                  'Tags',
                  style: AppTheme.serifStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Organize observations, setups, and mindset themes across your diary',
                  style: AppTheme.sansStyle(
                    fontSize: 13,
                    color: AppColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 16),

                // Create Tag Card
                NotebookPageCard(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: isWide ? 300 : double.infinity,
                        child: TextField(
                          controller: _nameCtrl,
                          onSubmitted: (_) => _createTag(),
                          decoration: const InputDecoration(
                            hintText: 'New tag name (e.g., Patience, Opening Range)…',
                            isDense: true,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: AppConstants.tagColorHexes.map((hex) {
                          final c = AppColors.fromHex(hex);
                          final sel = hex == _selectedColor;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InkWell(
                              onTap: () => setState(() => _selectedColor = hex),
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: c,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: sel
                                        ? AppColors.darkEspresso
                                        : Colors.transparent,
                                    width: 2.5,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      FilledButton.icon(
                        onPressed: _createTag,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Create Tag'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                Expanded(
                  child: tags.isEmpty
                      ? Center(
                          child: NotebookPageCard(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.label_outline_rounded,
                                  size: 38,
                                  color: AppColors.faintInk,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No custom tags yet',
                                  style: AppTheme.serifStyle(
                                    fontSize: 19,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: tags.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final tag = tags[idx];
                            final count = usageCounts[tag.id] ?? 0;
                            final color = AppColors.fromHex(tag.colorHex);
                            return NotebookPageCard(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 14),
                              onTap: () => context.go('/entries?tag=${tag.id}'),
                              child: Row(
                                children: [
                                  Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tag.name,
                                          style: AppTheme.serifStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '$count ${count == 1 ? 'entry' : 'entries'}',
                                          style: AppTheme.sansStyle(
                                            fontSize: 12,
                                            color: AppColors.mutedInk,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Rename / Recolor',
                                    onPressed: () => _renameTagDialog(tag),
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 19),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete Tag',
                                    onPressed: () => _deleteTagConfirm(tag),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 19,
                                      color: AppColors.terracottaAlert,
                                    ),
                                  ),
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
