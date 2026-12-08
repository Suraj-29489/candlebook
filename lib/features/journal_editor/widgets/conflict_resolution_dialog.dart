import 'package:material_ui/material_ui.dart';
import 'package:candlebook/backend/repositories/sync_conflict_helper.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

enum ConflictChoice {
  keepLocal,
  keepRemote,
  mergeBoth,
}

/// Non-destructive conflict resolution dialog shown only when two devices
/// independently wrote distinct, non-empty content to the same journal page.
class ConflictResolutionDialog extends StatelessWidget {
  const ConflictResolutionDialog({
    super.key,
    required this.localEntry,
    required this.remoteVersion,
  });

  final JournalEntry localEntry;
  final ConflictRemoteVersion remoteVersion;

  static Future<ConflictChoice?> show(
    BuildContext context, {
    required JournalEntry localEntry,
    required ConflictRemoteVersion remoteVersion,
  }) {
    return showDialog<ConflictChoice>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ConflictResolutionDialog(
        localEntry: localEntry,
        remoteVersion: remoteVersion,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localStats = SyncConflictHelper.inspectContent(
      title: localEntry.title,
      contentJson: localEntry.contentJson,
      plainText: localEntry.plainText,
    );
    final remoteStats = SyncConflictHelper.inspectContent(
      title: remoteVersion.title,
      contentJson: remoteVersion.contentJson,
      plainText: remoteVersion.plainText,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: NotebookPageCard(
          padding: const EdgeInsets.all(22),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.terracottaAlert,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Resolve Conflict for ${JournalDateUtils.formatShortDate(localEntry.entryDate)}',
                        style: AppTheme.serifStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Both this device and Google Drive have different non-empty edits. Choose which version to keep or merge both without losing any notes or charts.',
                  style: AppTheme.sansStyle(
                    fontSize: 13.5,
                    color: AppColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 16),
                _VersionBox(
                  label: 'This Device (Local)',
                  timestampText: JournalDateUtils.formatIstDateTime(
                    localEntry.updatedAt,
                  ),
                  title: localEntry.displayTitle,
                  wordCount: localStats.wordCount,
                  imageCount: localStats.imageCount,
                  excerpt: localStats.previewSnippet,
                ),
                const SizedBox(height: 12),
                _VersionBox(
                  label: 'Cloud Version (Google Drive)',
                  timestampText: JournalDateUtils.formatIstDateTime(
                    remoteVersion.updatedAt,
                  ),
                  title: remoteVersion.title.trim().isNotEmpty
                      ? remoteVersion.title
                      : JournalDateUtils.formatShortDate(localEntry.entryDate),
                  wordCount: remoteStats.wordCount,
                  imageCount: remoteStats.imageCount,
                  excerpt: remoteStats.previewSnippet,
                ),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton(
                      onPressed: () =>
                          Navigator.of(context).pop(ConflictChoice.keepRemote),
                      child: const Text('Keep Cloud Version'),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          Navigator.of(context).pop(ConflictChoice.keepLocal),
                      child: const Text('Keep This Device'),
                    ),
                    FilledButton.icon(
                      onPressed: () =>
                          Navigator.of(context).pop(ConflictChoice.mergeBoth),
                      icon: const Icon(Icons.merge_rounded, size: 18),
                      label: const Text('Merge Both'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VersionBox extends StatelessWidget {
  const _VersionBox({
    required this.label,
    required this.timestampText,
    required this.title,
    required this.wordCount,
    required this.imageCount,
    required this.excerpt,
  });

  final String label;
  final String timestampText;
  final String title;
  final int wordCount;
  final int imageCount;
  final String excerpt;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warmCream,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.subtleBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: AppTheme.sansStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.deepBrown,
                ),
              ),
              const Spacer(),
              Text(
                timestampText,
                style: AppTheme.sansStyle(
                  fontSize: 11.5,
                  color: AppColors.mutedInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppTheme.serifStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.notebookWhite,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.subtleBorder),
                ),
                child: Text(
                  '$wordCount words • $imageCount img${imageCount == 1 ? '' : 's'}',
                  style: AppTheme.sansStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.mutedInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            excerpt,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.sansStyle(fontSize: 13, color: AppColors.textBrown),
          ),
        ],
      ),
    );
  }
}
