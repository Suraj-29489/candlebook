import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/app_preferences_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/app_brand_icon.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';
import 'package:candlebook/shared/widgets/sync_status_badge.dart';
import 'package:candlebook/shared/widgets/user_avatar.dart';

/// Unified Settings experience for Android and Website:
/// 1. Profile (Google account, sign-in status, sign out)
/// 2. Cloud Storage (Google Drive connection, auto backup, manual backup, restore, progress, history)
/// 3. Preferences (Paper Theme, Notebook preferences, Writing preferences)
/// 4. About (Candlebook version, Privacy information)
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int? _offlineStorageBytes;
  bool _isCompactingStorage = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshStorageBytes());
  }

  Future<void> _refreshStorageBytes() async {
    final user = ref.read(activeUserProvider);
    final bytes = await ref
        .read(journalRepositoryProvider)
        .getOfflineStorageBytes(user.id);
    if (mounted) {
      setState(() => _offlineStorageBytes = bytes);
    }
  }

  Future<void> _compactStorageNow() async {
    if (_isCompactingStorage) return;
    setState(() => _isCompactingStorage = true);
    try {
      final user = ref.read(activeUserProvider);
      final bytes = await ref
          .read(journalRepositoryProvider)
          .compactOfflineStorage(user.id);
      if (!mounted) return;
      setState(() {
        _offlineStorageBytes = bytes;
        _isCompactingStorage = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Phone storage compacted (${_formatByteCount(bytes)} in compressed offline cache).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCompactingStorage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Compact failed: $e')),
      );
    }
  }

  String _formatByteCount(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<void> _editDisplayName() async {
    final user = ref.read(activeUserProvider);
    final ctrl = TextEditingController(text: user.displayName);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Profile Name'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Display Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null && saved.trim().isNotEmpty) {
      await ref.read(activeUserProvider.notifier).updateDisplayName(saved);
    }
  }

  Future<void> _connectDrive() async {
    try {
      final info =
          await ref.read(googleDriveBackupProvider.notifier).connectDrive();
      if (!mounted || info == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Connected Google Drive (${info.email})')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _disconnectDrive() async {
    await ref.read(googleDriveBackupProvider.notifier).disconnectDrive();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Google Drive disconnected.')),
    );
  }

  Future<void> _backupNow() async {
    try {
      final summary =
          await ref.read(googleDriveBackupProvider.notifier).backupAllNow();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backed up ${summary.backedUpEntries} entry page(s) and ${summary.uploadedImages} image(s) to Candlebook/.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _restoreFromDrive() async {
    final strategy = await showDialog<RestoreConflictStrategy>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore from Google Drive'),
        content: const Text(
          'Existing local entries on the same date will never be overwritten silently. Choose how to handle dates that already exist locally:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx)
                .pop(RestoreConflictStrategy.preserveLocalMarkConflict),
            child: const Text('Flag Differences for Review'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(RestoreConflictStrategy.skipExisting),
            child: const Text('Skip Existing Dates'),
          ),
        ],
      ),
    );
    if (strategy == null) return;

    try {
      final summary = await ref
          .read(googleDriveBackupProvider.notifier)
          .restoreFromDrive(strategy: strategy);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${summary.restoredEntries} entry page(s) and ${summary.restoredImages} image(s). Kept ${summary.skippedExisting} existing, flagged ${summary.markedForReview} for review.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _exportArchive() async {
    try {
      final bytes =
          await ref.read(googleDriveBackupProvider.notifier).buildExportBytes();
      final dateKey = JournalDateUtils.toDateKey(JournalDateUtils.todayIst());
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'Export ${AppConstants.journalPageTitle} Archive',
        fileName: 'candlebook-backup-$dateKey.v1.json',
        bytes: bytes,
        mimeType: 'application/json',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedUri != null
                ? 'Exported journal backup ($savedUri).'
                : 'Backup export downloaded / saved.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

  Future<void> _importArchive() async {
    try {
      final picked = await FilePicker.pickFile(
        dialogTitle: 'Import Candlebook JSON Backup',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      final summary = await ref
          .read(googleDriveBackupProvider.notifier)
          .importArchiveBytes(bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${summary.restoredEntries} entry page(s) and ${summary.restoredImages} image(s) (${summary.skippedExisting} existing skipped).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Import failed: $e')),
      );
    }
  }

  String _formatTimestamp(DateTime dt) {
    return JournalDateUtils.formatIstDateTime(dt);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(activeUserProvider);
    final syncState = ref.watch(syncControllerProvider);
    final driveState = ref.watch(googleDriveBackupProvider);
    final isOnline = ref.watch(onlineStatusProvider);
    final bgSettings = ref.watch(backgroundSettingsProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 820;

    final badgeState = syncState.isSyncing
        ? SyncIndicatorState.syncing
        : (user.isLocalOnly
            ? SyncIndicatorState.offlineDraft
            : (syncState.lastSummary?.hasErrors == true
                ? SyncIndicatorState.error
                : SyncIndicatorState.synced));

    return Scaffold(
      backgroundColor: prefs.paperThemeTone.canvasColor,
      body: PaperBackground(
        backgroundColor: prefs.paperThemeTone.canvasColor,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              isWide ? 28 : 16,
              20,
              isWide ? 28 : 16,
              28,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const AppBrandIcon(size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Settings',
                                style: AppTheme.serifStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${AppConstants.productName} account, cloud backup, and writing preferences',
                                style: AppTheme.sansStyle(
                                  fontSize: 13,
                                  color: AppColors.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // 1. PROFILE (Google Account, Sign-in Status, Sign Out)
                    NotebookPageCard(
                      color: prefs.paperThemeTone.pageColor,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Profile',
                            style: AppTheme.serifStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              UserAvatar(
                                avatarUrl:
                                    user.isLocalOnly ? null : user.avatarUrl,
                                displayName: user.displayName,
                                fallbackInitial: user.displayName.isNotEmpty
                                    ? user.displayName[0]
                                    : 'C',
                                radius: 26,
                                fontSize: 22,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.displayName,
                                      style: AppTheme.serifStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      user.isLocalOnly
                                          ? 'Offline local notebook (not signed in)'
                                          : user.email,
                                      style: AppTheme.sansStyle(
                                        fontSize: 13,
                                        color: AppColors.mutedInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!user.isLocalOnly) ...[
                                IconButton(
                                  tooltip: 'Manual clock sync with Drive',
                                  onPressed: syncState.isSyncing
                                      ? null
                                      : () async {
                                          final summary = await ref
                                              .read(syncControllerProvider
                                                  .notifier)
                                              .syncNow(interactive: true);
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                summary.hasErrors
                                                    ? 'Sync error: ${summary.errorMessage}'
                                                    : 'Synced (${summary.pulledEntries} pulled, ${summary.pushedEntries} backed up, ${summary.uploadedImages} images)',
                                              ),
                                            ),
                                          );
                                        },
                                  icon: syncState.isSyncing
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.deepBrown,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.history_toggle_off_rounded,
                                        ),
                                ),
                                IconButton(
                                  tooltip: 'Edit name',
                                  onPressed: _editDisplayName,
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SyncStatusBadge(
                                state: badgeState,
                                detailText: user.isLocalOnly
                                    ? 'Signed out (local)'
                                    : (driveState.isConnected
                                        ? 'Google & Drive synced'
                                        : 'Google signed in'),
                              ),
                              if (user.isLocalOnly)
                                FilledButton.icon(
                                  onPressed: () => context.push('/auth'),
                                  icon: const Icon(Icons.login_rounded, size: 18),
                                  label: const Text('Sign In with Google'),
                                )
                              else ...[
                                FilledButton.icon(
                                  onPressed: syncState.isSyncing
                                      ? null
                                      : () async {
                                          final summary = await ref
                                              .read(syncControllerProvider
                                                  .notifier)
                                              .syncNow(interactive: true);
                                          if (!context.mounted) return;
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                summary.hasErrors
                                                    ? 'Sync error: ${summary.errorMessage}'
                                                    : 'Synced (${summary.pulledEntries} pulled, ${summary.pushedEntries} backed up, ${summary.uploadedImages} images)',
                                              ),
                                            ),
                                          );
                                        },
                                  icon: const Icon(
                                    Icons.history_toggle_off_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    syncState.isSyncing
                                        ? 'Syncing…'
                                        : 'Sync Now',
                                  ),
                                ),
                                OutlinedButton(
                                  onPressed: () => ref
                                      .read(activeUserProvider.notifier)
                                      .signOut(),
                                  child: const Text('Sign Out'),
                                ),
                              ],
                            ],
                          ),
                          if (syncState.lastSyncedAt != null) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  size: 14,
                                  color: AppColors.mutedInk,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Last synchronized: ${_formatTimestamp(syncState.lastSyncedAt!)}',
                                  style: AppTheme.sansStyle(
                                    fontSize: 12,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.warmCream,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.subtleBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  driveState.isConnected
                                      ? 'Compressed offline SQLite storage + Google Drive cloud backup are active. Journal pages (GZIP) and chart images are compacted locally on your phone.'
                                      : 'Compressed offline SQLite storage is active on this phone (GZIP pages + compact images). Connect Google Drive below to store and sync your notebook in the cloud.',
                                  style: AppTheme.sansStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textBrown,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      _offlineStorageBytes == null
                                          ? 'Calculating phone storage…'
                                          : 'Offline storage used: ${_formatByteCount(_offlineStorageBytes!)}',
                                      style: AppTheme.sansStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.mutedInk,
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: _isCompactingStorage
                                          ? null
                                          : _compactStorageNow,
                                      icon: const Icon(
                                        Icons.compress_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        _isCompactingStorage
                                            ? 'Compacting…'
                                            : 'Compact Storage',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 2. CLOUD STORAGE — GOOGLE DRIVE
                    NotebookPageCard(
                      color: prefs.paperThemeTone.pageColor,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.add_to_drive_rounded,
                                color: AppColors.deepBrown,
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Cloud Storage — Google Drive',
                                  style: AppTheme.serifStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: (driveState.isConnected
                                          ? AppColors.sageInk
                                          : AppColors.mutedInk)
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: (driveState.isConnected
                                            ? AppColors.sageInk
                                            : AppColors.mutedInk)
                                        .withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  driveState.isConnected
                                      ? (isOnline ? 'Connected · Online' : 'Connected · Offline')
                                      : 'Not connected',
                                  style: AppTheme.sansStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: driveState.isConnected
                                        ? AppColors.sageInk
                                        : AppColors.mutedInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            driveState.isConnected
                                ? 'Connected Google account: ${driveState.accountEmail ?? 'Active'}'
                                : 'Personal backup stored in Candlebook/<Year>/<YYYY-MM>/ using least-privilege drive.file access.',
                            style: AppTheme.sansStyle(
                              fontSize: 13,
                              color: AppColors.mutedInk,
                            ),
                          ),
                          if (driveState.lastBackupAt != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Last successful backup: ${_formatTimestamp(driveState.lastBackupAt!)}',
                              style: AppTheme.sansStyle(
                                fontSize: 12,
                                color: AppColors.textBrown,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (driveState.pendingQueueCount > 0) ...[
                            const SizedBox(height: 6),
                            Text(
                              '${driveState.pendingQueueCount} entry page(s) queued to retry when online.',
                              style: AppTheme.sansStyle(
                                fontSize: 12,
                                color: AppColors.amberSync,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (driveState.isBackingUp) ...[
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: driveState.progressTotal > 0
                                  ? (driveState.progressCompleted /
                                          driveState.progressTotal)
                                      .clamp(0.0, 1.0)
                                  : null,
                              color: AppColors.deepBrown,
                              backgroundColor: AppColors.paperBeige,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              driveState.progressTotal > 0
                                  ? 'Backing up ${driveState.progressCompleted} of ${driveState.progressTotal} entry page(s)…'
                                  : 'Preparing Google Drive backup…',
                              style: AppTheme.sansStyle(
                                fontSize: 12,
                                color: AppColors.mutedInk,
                              ),
                            ),
                          ],
                          if (driveState.lastStatusMessage != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              driveState.lastStatusMessage!,
                              style: AppTheme.sansStyle(
                                fontSize: 12,
                                color: AppColors.mutedInk,
                              ),
                            ),
                          ],
                          if (driveState.lastError != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.terracottaAlert
                                    .withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.terracottaAlert
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                driveState.lastError!,
                                style: AppTheme.sansStyle(
                                  fontSize: 12.5,
                                  color: AppColors.terracottaAlert,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              if (!driveState.isConnected)
                                FilledButton.icon(
                                  onPressed: driveState.isConnecting
                                      ? null
                                      : _connectDrive,
                                  icon: driveState.isConnecting
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: AppColors.notebookWhite,
                                          ),
                                        )
                                      : const Icon(Icons.link_rounded, size: 18),
                                  label: Text(
                                    driveState.isConnecting
                                        ? 'Connecting…'
                                        : 'Connect Google Drive',
                                  ),
                                )
                              else ...[
                                FilledButton.icon(
                                  onPressed: driveState.isBackingUp ||
                                          driveState.isRestoring
                                      ? null
                                      : _backupNow,
                                  icon: const Icon(Icons.backup_outlined,
                                      size: 18),
                                  label: Text(
                                    driveState.isBackingUp
                                        ? 'Backing up…'
                                        : 'Manual Backup',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: driveState.isBackingUp ||
                                          driveState.isRestoring
                                      ? null
                                      : _restoreFromDrive,
                                  icon: const Icon(Icons.restore_page_outlined,
                                      size: 18),
                                  label: Text(
                                    driveState.isRestoring
                                        ? 'Restoring…'
                                        : 'Restore Backup',
                                  ),
                                ),
                                OutlinedButton(
                                  onPressed: driveState.isBackingUp ||
                                          driveState.isRestoring
                                      ? null
                                      : _disconnectDrive,
                                  child: const Text('Disconnect Drive'),
                                ),
                                if ((driveState.lastError ?? '')
                                    .toLowerCase()
                                    .contains('re-authorization') ||
                                    (driveState.lastError ?? '')
                                        .toLowerCase()
                                        .contains('expired'))
                                  OutlinedButton.icon(
                                    onPressed: driveState.isConnecting
                                        ? null
                                        : _connectDrive,
                                    icon: const Icon(Icons.refresh_rounded,
                                        size: 18),
                                    label: const Text('Reconnect Drive'),
                                  ),
                              ],
                            ],
                          ),
                          const Divider(height: 22),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Automatic backup'),
                            subtitle: const Text(
                              'Automatically upload saved pages & cropped screenshots to Google Drive (queues offline & retries safely)',
                            ),
                            value: driveState.autoBackupOnSave,
                            activeThumbColor: AppColors.deepBrown,
                            onChanged: driveState.isConnected
                                ? (v) => ref
                                    .read(googleDriveBackupProvider.notifier)
                                    .setAutoBackup(v)
                                : null,
                          ),
                          if (driveState.history.isNotEmpty) ...[
                            const Divider(height: 18),
                            Text(
                              'Backup History',
                              style: AppTheme.sansStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.darkEspresso,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ...driveState.history.take(5).map(
                                  (item) => Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          item.isError
                                              ? Icons.error_outline_rounded
                                              : (item.kind == 'restore'
                                                  ? Icons.restore_rounded
                                                  : Icons.cloud_done_outlined),
                                          size: 15,
                                          color: item.isError
                                              ? AppColors.terracottaAlert
                                              : AppColors.sageInk,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${_formatTimestamp(item.timestamp)} — ${item.summary}',
                                            style: AppTheme.sansStyle(
                                              fontSize: 12,
                                              color: AppColors.mutedInk,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                          ],
                          const Divider(height: 18),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _exportArchive,
                                icon: const Icon(Icons.download_outlined,
                                    size: 18),
                                label: const Text('Export JSON Archive'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _importArchive,
                                icon: const Icon(Icons.upload_file_outlined,
                                    size: 18),
                                label: const Text('Import JSON Archive'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 3. PREFERENCES (Theme, Notebook Preferences, Writing Preferences)
                    NotebookPageCard(
                      color: prefs.paperThemeTone.pageColor,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Preferences',
                            style: AppTheme.serifStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Paper Theme',
                            style: AppTheme.sansStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.darkEspresso,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: PaperThemeTone.values.map((tone) {
                              final selected = prefs.paperThemeTone == tone;
                              return ChoiceChip(
                                label: Text(tone.label),
                                selected: selected,
                                avatar: Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: tone.canvasColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.deepBrown,
                                    ),
                                  ),
                                ),
                                onSelected: (_) => ref
                                    .read(appPreferencesProvider.notifier)
                                    .setPaperThemeTone(tone),
                              );
                            }).toList(),
                          ),
                          const Divider(height: 24),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Left margin rule on new pages'),
                            subtitle: const Text(
                              'Display the classic vertical red notebook margin line by default',
                            ),
                            value: prefs.defaultMarginLine,
                            activeThumbColor: AppColors.deepBrown,
                            onChanged: (v) => ref
                                .read(appPreferencesProvider.notifier)
                                .setDefaultMarginLine(v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Auto-save while writing'),
                            subtitle: const Text(
                              'Automatically save drafts locally and queue cloud sync',
                            ),
                            value: prefs.autoSaveEnabled,
                            activeThumbColor: AppColors.deepBrown,
                            onChanged: (v) => ref
                                .read(appPreferencesProvider.notifier)
                                .setAutoSaveEnabled(v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Daily IST journal reminders'),
                            subtitle: const Text(
                              '8:00 AM IST greeting & 10:00 PM IST missing-entry reminder',
                            ),
                            value: bgSettings.notificationsEnabled,
                            activeThumbColor: AppColors.deepBrown,
                            onChanged: (v) => ref
                                .read(backgroundSettingsProvider.notifier)
                                .setNotificationsEnabled(v),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Background Google Drive sync'),
                            subtitle: const Text(
                              'Flush pending entries and pull latest IST notes via WorkManager',
                            ),
                            value: bgSettings.backgroundSyncEnabled,
                            activeThumbColor: AppColors.deepBrown,
                            onChanged: (v) => ref
                                .read(backgroundSettingsProvider.notifier)
                                .setBackgroundSyncEnabled(v),
                          ),
                          const Divider(height: 20),
                          Text(
                            'Writing Typography',
                            style: AppTheme.sansStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.darkEspresso,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SegmentedButton<WritingFontFamily>(
                                segments: WritingFontFamily.values
                                    .map(
                                      (f) => ButtonSegment(
                                        value: f,
                                        label: Text(f.label),
                                      ),
                                    )
                                    .toList(),
                                selected: {prefs.writingFontFamily},
                                onSelectionChanged: (val) => ref
                                    .read(appPreferencesProvider.notifier)
                                    .setWritingFontFamily(val.first),
                              ),
                              DropdownButton<double>(
                                value: prefs.writingFontSize,
                                underline: const SizedBox.shrink(),
                                items: const [14.0, 15.0, 16.0, 17.0, 18.0]
                                    .map(
                                      (s) => DropdownMenuItem(
                                        value: s,
                                        child: Text('${s.round()} pt'),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    ref
                                        .read(appPreferencesProvider.notifier)
                                        .setWritingFontSize(v);
                                  }
                                },
                              ),
                            ],
                          ),
                          const Divider(height: 22),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.label_outline_rounded),
                            title: const Text('Manage Tags'),
                            subtitle: const Text(
                              'Create, rename, recolor, or remove custom journal tags',
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/tags'),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.list_alt_rounded),
                            title: const Text('All Journal Entries'),
                            subtitle: const Text(
                              'Browse, search, and filter all past entries',
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/entries'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // 4. ABOUT (Version & Privacy Information)
                    NotebookPageCard(
                      color: prefs.paperThemeTone.pageColor,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'About ${AppConstants.productName}',
                            style: AppTheme.serifStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Version ${AppConstants.appVersion} — ${AppConstants.journalPageTitle}',
                            style: AppTheme.sansStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.darkEspresso,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Candlebook stores your journal locally first in SQLite, synchronizes entries and shared preferences when signed in, and uses least-privilege drive.file access for optional user-controlled backups in your own Google Drive. OAuth tokens are never stored in plaintext.',
                            style: AppTheme.sansStyle(
                              fontSize: 12.5,
                              height: 1.5,
                              color: AppColors.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
