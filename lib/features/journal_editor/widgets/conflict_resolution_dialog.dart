import 'package:material_ui/material_ui.dart';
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

/// Non-destructive conflict resolution dialog shown when two devices modify
/// the same journal page independently.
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
                        'Two Versions Found for ${JournalDateUtils.formatShortDate(localEntry.entryDate)}',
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
                  'This journal page was edited on another device while this device had unsynced changes. Both versions have been preserved safely.',
                  style: AppTheme.sansStyle(
                    fontSize: 13.5,
                    color: AppColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 16),
                _VersionBox(
                  label: 'This Device (Local)',
                  timestamp: localEntry.updatedAt.toLocal(),
                  title: localEntry.displayTitle,
                  excerpt: localEntry.excerpt,
                ),
                const SizedBox(height: 12),
                _VersionBox(
                  label: 'Other Device (Cloud)',
                  timestamp: remoteVersion.updatedAt.toLocal(),
                  title: remoteVersion.title.trim().isNotEmpty
                      ? remoteVersion.title
                      : JournalDateUtils.formatShortDate(localEntry.entryDate),
                  excerpt: remoteVersion.plainText.trim().isNotEmpty
                      ? remoteVersion.plainText.trim()
                      : 'Blank page',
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
                      child: const Text('Use Other Device'),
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
                      label: const Text('Combine Both Versions'),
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
    required this.timestamp,
    required this.title,
    required this.excerpt,
  });

  final String label;
  final DateTime timestamp;
  final String title;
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
                '${JournalDateUtils.formatShortDate(timestamp)} • ${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}',
                style: AppTheme.sansStyle(
                  fontSize: 11.5,
                  color: AppColors.mutedInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: AppTheme.serifStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            excerpt,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.sansStyle(fontSize: 13, color: AppColors.textBrown),
          ),
        ],
      ),
    );
  }
}
