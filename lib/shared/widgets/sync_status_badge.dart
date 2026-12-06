import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';

enum SyncIndicatorState {
  idle,
  saving,
  syncing,
  synced,
  offlineDraft,
  conflict,
  error,
}

class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({
    super.key,
    required this.state,
    this.detailText,
    this.onTap,
    this.compact = false,
  });

  final SyncIndicatorState state;
  final String? detailText;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (icon, label, color) = switch (state) {
      SyncIndicatorState.idle => (
          Icons.bookmark_border_rounded,
          detailText ?? 'Ready',
          AppColors.mutedInk,
        ),
      SyncIndicatorState.saving => (
          Icons.edit_note_rounded,
          detailText ?? 'Saving draft…',
          AppColors.amberSync,
        ),
      SyncIndicatorState.syncing => (
          Icons.sync_rounded,
          detailText ?? 'Syncing…',
          AppColors.amberSync,
        ),
      SyncIndicatorState.synced => (
          Icons.cloud_done_outlined,
          detailText ?? 'Saved & synced',
          AppColors.sageInk,
        ),
      SyncIndicatorState.offlineDraft => (
          Icons.cloud_off_rounded,
          detailText ?? 'Saved offline',
          AppColors.mutedInk,
        ),
      SyncIndicatorState.conflict => (
          Icons.warning_amber_rounded,
          detailText ?? 'Sync conflict',
          AppColors.terracottaAlert,
        ),
      SyncIndicatorState.error => (
          Icons.error_outline_rounded,
          detailText ?? 'Sync retry needed',
          AppColors.terracottaAlert,
        ),
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 11,
          vertical: compact ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 13 : 15, color: color),
            SizedBox(width: compact ? 4 : 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sansStyle(
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
