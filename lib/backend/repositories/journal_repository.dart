import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:uuid/uuid.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/sync_conflict_helper.dart';
import 'package:candlebook/backend/supabase/supabase_service.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/core/utilities/network_status_service.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';

class SyncSummary {
  const SyncSummary({
    required this.pushedEntries,
    required this.pulledEntries,
    required this.uploadedImages,
    required this.conflictsFound,
    this.errorMessage,
  });

  final int pushedEntries;
  final int pulledEntries;
  final int uploadedImages;
  final int conflictsFound;
  final String? errorMessage;

  bool get hasErrors => errorMessage != null;
}

/// Offline-first repository backed by Drift SQLite with Supabase bi-directional sync,
/// image upload queuing, and non-destructive conflict preservation.
class JournalRepository {
  JournalRepository({
    required LocalJournalStore localStore,
    SupabaseService? supabase,
    this.connectivity,
  })  : _local = localStore,
        _supabase = supabase ?? SupabaseService.instance;

  final LocalJournalStore _local;
  final SupabaseService _supabase;
  final Connectivity? connectivity;
  final _uuid = const Uuid();

  bool _isSyncing = false;
  StreamSubscription<bool>? _connectivitySub;
  void Function()? onSyncActivityChanged;
  Future<void> Function(JournalEntry savedEntry)? onEntrySaved;
  Future<void> Function()? onSettingsSynced;
  Future<void> Function()? onConnectivityRestored;
  Future<Uint8List?> Function(String imageId)? onResolveRemoteImage;

  /// Non-secret user settings synchronized between Website and Android.
  static const Set<String> syncableSettingKeys = {
    'default_margin_line',
    'theme_paper_tone',
    'writing_font_size',
    'writing_font_family',
    'auto_save_enabled',
    'gdrive_connected_email',
    'gdrive_connected_name',
    'gdrive_auto_backup',
    'gdrive_last_backup_at',
    'gdrive_last_status',
    'gdrive_backup_history',
  };

  bool get isSyncing => _isSyncing;

  void startConnectivityListener(String Function() getActiveUserId) {
    _connectivitySub?.cancel();
    _connectivitySub = NetworkStatusService.instance.watchOnlineStatus().listen(
      (hasNetwork) {
        if (hasNetwork) {
          unawaited(syncAll(getActiveUserId()));
          if (onConnectivityRestored != null) {
            unawaited(onConnectivityRestored!());
          }
        }
      },
      onError: (_) {},
      cancelOnError: false,
    );
  }

  void dispose() {
    _connectivitySub?.cancel();
  }

  // --------------------------------------------------------------------------
  // Streams & Local Queries
  // --------------------------------------------------------------------------

  Stream<List<JournalEntry>> watchEntries(String userId) =>
      _local.watchEntries(userId);

  Stream<List<JournalTag>> watchTags(String userId) =>
      _local.watchTags(userId);

  Stream<List<JournalImageRecord>> watchImages(String userId) =>
      _local.watchImages(userId);

  Future<JournalEntry?> getEntryByDate(String userId, DateTime date) {
    return _local.getEntryByDateKey(userId, JournalDateUtils.toDateKey(date));
  }

  Future<JournalEntry?> getEntryById(String entryId) =>
      _local.getEntryById(entryId);

  Future<List<JournalImageRecord>> getAllImages(String userId) =>
      _local.getAllImages(userId);

  Future<List<JournalImageRecord>> getImagesForEntry(String entryId) =>
      _local.getImagesForEntry(entryId);

  Future<JournalImageRecord?> getImageById(String imageId) =>
      _local.getImageById(imageId);

  Future<List<JournalEntry>> getAllEntries(String userId) =>
      _local.getAllEntries(userId);

  Future<List<JournalTag>> getAllTags(String userId) =>
      _local.getAllTags(userId);

Future<JournalEntry> upsertRestoredEntry(JournalEntry entry) async {
    final existingImgs = await _local.getImagesForEntry(entry.id);
    final healed = NotebookDocumentCodec.healToInFlowDocument(
      entry.contentJson,
      extraImages: existingImgs,
    );
    final sanitized = entry.copyWith(
      contentJson: healed.contentJson,
      plainText: entry.plainText.trim().isNotEmpty
          ? entry.plainText
          : healed.plainText,
    );
    final saved = await _local.upsertEntry(sanitized);
    await hydrateInlineImagesForEntry(saved);
    return saved;
  }

  /// Self-heals all entries for [userId]:
  /// 1. Converts any legacy floating `canvasImages` / broken image embeds into
  ///    locked in-flow block nodes without deleting any image.
  /// 2. Re-anchors any orphaned images stored for the entry back at the end
  ///    of its document body.
  /// 3. Automatically resolves any false conflicts where one side is blank/empty
  ///    (e.g., an empty local draft vs a populated cloud entry) or where content matches.
  Future<int> autoHealEntriesAndConflicts(String userId) async {
    final entries = await _local.getAllEntries(userId);
    final allImages = await _local.getAllImages(userId);
    final imagesByEntry = <String, List<JournalImageRecord>>{};
    for (final img in allImages) {
      if (img.deletedAt != null) continue;
      imagesByEntry.putIfAbsent(img.entryId, () => <JournalImageRecord>[]).add(img);
    }

    var healedCount = 0;
    for (final entry in entries) {
      final entryImgs = imagesByEntry[entry.id] ?? const <JournalImageRecord>[];
      var working = entry;
      var updatedNeeded = false;

      // Evaluate conflict BEFORE appending orphaned gallery images to local draft,
      // so an empty local page with synced gallery images still adopts full cloud notes.
      if (working.hasConflict) {
        final remote = working.remoteConflictVersion;
        if (remote == null) {
          working = working.copyWith(
            clearConflict: true,
            syncStatus: EntrySyncStatus.synced,
          );
          updatedNeeded = true;
        } else {
          final remoteHealed = NotebookDocumentCodec.healToInFlowDocument(
            remote.contentJson,
            extraImages: entryImgs,
          );
          final outcome = SyncConflictHelper.evaluateMerge(
            entryDateKey: working.entryDateKey,
            localTitle: working.title,
            localContentJson: working.contentJson,
            localPlainText: working.plainText,
            localMood: working.mood,
            localMargin: working.showMarginLine,
            localUpdatedAt: working.updatedAt,
            localBaseUpdatedAt: working.baseUpdatedAt,
            localHasPendingEdits: working.syncStatus == EntrySyncStatus.pendingUpsert ||
                working.syncStatus == EntrySyncStatus.conflict,
            remoteTitle: remote.title,
            remoteContentJson: remoteHealed.contentJson,
            remotePlainText: remote.plainText.trim().isNotEmpty
                ? remote.plainText
                : remoteHealed.plainText,
            remoteMood: remote.mood,
            remoteMargin: remote.showMarginLine,
            remoteUpdatedAt: remote.updatedAt,
            flagDivergentWhenBothNonEmpty: true,
          );

          if (outcome == SyncMergeOutcome.adoptRemote) {
            working = working.copyWith(
              title: remote.title,
              contentJson: remoteHealed.contentJson,
              plainText: remote.plainText.trim().isNotEmpty
                  ? remote.plainText
                  : remoteHealed.plainText,
              mood: remote.mood,
              clearMood: remote.mood == null,
              showMarginLine: remote.showMarginLine,
              tagIds: remote.tagIds.isNotEmpty ? remote.tagIds : working.tagIds,
              updatedAt: remote.updatedAt,
              baseUpdatedAt: remote.updatedAt,
              clearConflict: true,
              syncStatus: EntrySyncStatus.synced,
            );
            updatedNeeded = true;
          } else if (outcome == SyncMergeOutcome.keepLocal) {
            working = working.copyWith(
              clearConflict: true,
              baseUpdatedAt: remote.updatedAt,
              syncStatus: EntrySyncStatus.pendingUpsert,
            );
            updatedNeeded = true;
          } else if (outcome == SyncMergeOutcome.identical) {
            working = working.copyWith(
              clearConflict: true,
              baseUpdatedAt: remote.updatedAt,
              syncStatus: EntrySyncStatus.synced,
            );
            updatedNeeded = true;
          }
        }
      }

      final healedDoc = NotebookDocumentCodec.healToInFlowDocument(
        working.contentJson,
        extraImages: entryImgs,
      );
      if (healedDoc.changed) {
        working = working.copyWith(
          contentJson: healedDoc.contentJson,
          plainText: working.plainText.trim().isNotEmpty
              ? working.plainText
              : healedDoc.plainText,
        );
        updatedNeeded = true;
      }

      if (updatedNeeded) {
        final saved = await _local.upsertEntry(working);
        await hydrateInlineImagesForEntry(saved);
        healedCount++;
      }
    }
    return healedCount;
  }

  /// Extracts inline rich-text image embeds (`data:image/...` or
  /// `candlebook://image/...`) into `LocalJournalImages` so Gallery and Google
  /// Drive backup/sync track them identically to cropped canvas screenshots.
  Future<void> hydrateInlineImagesForEntry(JournalEntry entry) async {
    if (entry.isDeleted) return;
    final decoded = NotebookDocumentCodec.decode(entry.contentJson);
    final inlineImages = NotebookDocumentCodec.extractInlineImages(
      decoded.deltaOps,
    );
    if (inlineImages.isEmpty) return;

    final isOffline = entry.userId == 'local-guest';
    for (final im in inlineImages) {
      if (im.bytes == null || im.bytes!.isEmpty) continue;
      final existing = await _local.getImageById(im.imageId);
      if (existing != null &&
          existing.deletedAt == null &&
          existing.localBytes != null &&
          existing.localBytes!.isNotEmpty) {
        if (existing.entryId != entry.id || existing.userId != entry.userId) {
          await _local.upsertImage(
            existing.copyWith(userId: entry.userId, entryId: entry.id),
          );
        }
        continue;
      }

      await _local.upsertImage(
        JournalImageRecord(
          id: im.imageId,
          userId: entry.userId,
          entryId: entry.id,
          storagePath: '${entry.userId}/${entry.id}/${im.imageId}.${im.extension}',
          localBytes: im.bytes,
          originalFilename: 'inline_chart.${im.extension}',
          width: existing?.width ?? 0,
          height: existing?.height ?? 0,
          displayWidth: existing?.displayWidth ?? 420.0,
          uploadStatus: isOffline
              ? ImageUploadStatus.uploaded
              : ImageUploadStatus.pendingUpload,
          createdAt: existing?.createdAt ?? entry.createdAt,
        ),
      );
    }
  }

  Future<void> hydrateMissingInlineImages(String userId) async {
    final entries = await _local.getAllEntries(userId);
    for (final e in entries) {
      await hydrateInlineImagesForEntry(e);
    }
  }

  Future<void> upsertRestoredImage(JournalImageRecord image) =>
      _local.upsertImage(image);

  Future<void> migrateGuestDataToUser(String userId) =>
      _local.migrateGuestDataToUser(userId);

  Future<int> getOfflineStorageBytes(String userId) =>
      _local.getOfflineStorageBytes(userId);

  Future<int> compactOfflineStorage(String userId) =>
      _local.compactOfflineStorage(userId);

  // --------------------------------------------------------------------------
  // Entry Operations (Local-first + optional immediate background sync)
  // --------------------------------------------------------------------------

  Future<JournalEntry> saveEntry({
    String? id,
    required String userId,
    required DateTime entryDate,
    required String title,
    required String contentJson,
    required String plainText,
    String? mood,
    bool showMarginLine = true,
    List<String> tagIds = const [],
    bool triggerSync = true,
  }) async {
    final dateKey = JournalDateUtils.toDateKey(entryDate);
    final existing = id != null
        ? await _local.getEntryById(id)
        : await _local.getEntryByDateKey(userId, dateKey);

    final healedDoc = NotebookDocumentCodec.healToInFlowDocument(contentJson);
    final effectivePlain = plainText.trim().isNotEmpty
        ? plainText
        : healedDoc.plainText;

    final now = DateTime.now().toUtc();
    final isOfflineUser = userId == 'local-guest';
    final canSyncSupabase = !isOfflineUser && _supabase.isAvailable;

    final nextEntry = JournalEntry(
      id: existing?.id ?? id ?? _uuid.v4(),
      userId: userId,
      entryDateKey: dateKey,
      title: title,
      contentJson: healedDoc.contentJson,
      plainText: effectivePlain,
      mood: mood,
      showMarginLine: showMarginLine,
      tagIds: tagIds,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      baseUpdatedAt: existing?.baseUpdatedAt,
      syncStatus: existing?.hasConflict == true
          ? EntrySyncStatus.conflict
          : (isOfflineUser
              ? EntrySyncStatus.synced
              : EntrySyncStatus.pendingUpsert),
      conflictPayloadJson: existing?.conflictPayloadJson,
      deletedAt: null,
    );

    final saved = await _local.upsertEntry(nextEntry);
    await hydrateInlineImagesForEntry(saved);
    if (triggerSync && canSyncSupabase && !saved.hasConflict) {
      unawaited(syncAll(userId));
    }
    if (triggerSync && onEntrySaved != null && !isOfflineUser && !saved.hasConflict) {
      unawaited(onEntrySaved!(saved));
    }
    return saved;
  }

  Future<void> deleteEntry(JournalEntry entry) async {
    final isOfflineOnly =
        entry.userId == 'local-guest' || !_supabase.isAvailable;
    await _local.softDeleteEntry(entry.id, isOfflineOnly: isOfflineOnly);
    if (!isOfflineOnly) {
      unawaited(syncAll(entry.userId));
    }
  }

  // --------------------------------------------------------------------------
  // Conflict Resolution (Never silently discard user content)
  // --------------------------------------------------------------------------

  Future<JournalEntry> resolveConflictKeepLocal(JournalEntry entry) async {
    final healed = NotebookDocumentCodec.healToInFlowDocument(entry.contentJson);
    final updated = entry.copyWith(
      contentJson: healed.contentJson,
      plainText: entry.plainText.trim().isNotEmpty
          ? entry.plainText
          : healed.plainText,
      clearConflict: true,
      baseUpdatedAt: entry.remoteConflictVersion?.updatedAt ?? entry.baseUpdatedAt,
      updatedAt: DateTime.now().toUtc(),
      syncStatus: entry.userId == 'local-guest'
          ? EntrySyncStatus.synced
          : EntrySyncStatus.pendingUpsert,
    );
    final saved = await _local.upsertEntry(updated);
    await hydrateInlineImagesForEntry(saved);
    if (entry.userId != 'local-guest' && _supabase.isAvailable) {
      unawaited(syncAll(entry.userId));
    }
    if (onEntrySaved != null && entry.userId != 'local-guest') {
      unawaited(onEntrySaved!(saved));
    }
    return saved;
  }

  Future<JournalEntry> resolveConflictKeepRemote(JournalEntry entry) async {
    final remote = entry.remoteConflictVersion;
    if (remote == null) return resolveConflictKeepLocal(entry);
    final existingImgs = await _local.getImagesForEntry(entry.id);
    final healed = NotebookDocumentCodec.healToInFlowDocument(
      remote.contentJson,
      extraImages: existingImgs,
    );
    final updated = entry.copyWith(
      title: remote.title,
      contentJson: healed.contentJson,
      plainText: remote.plainText.trim().isNotEmpty
          ? remote.plainText
          : healed.plainText,
      mood: remote.mood,
      clearMood: remote.mood == null,
      showMarginLine: remote.showMarginLine,
      tagIds: remote.tagIds.isNotEmpty ? remote.tagIds : entry.tagIds,
      updatedAt: remote.updatedAt,
      baseUpdatedAt: remote.updatedAt,
      clearConflict: true,
      syncStatus: EntrySyncStatus.synced,
    );
    final saved = await _local.upsertEntry(updated);
    await hydrateInlineImagesForEntry(saved);
    return saved;
  }

  Future<JournalEntry> resolveConflictMergeBoth(JournalEntry entry) async {
    final remote = entry.remoteConflictVersion;
    if (remote == null) return resolveConflictKeepLocal(entry);

    final mergedDoc = NotebookDocumentCodec.mergeDocuments(
      localJson: entry.contentJson,
      remoteJson: remote.contentJson,
    );
    final existingImgs = await _local.getImagesForEntry(entry.id);
    final healed = NotebookDocumentCodec.healToInFlowDocument(
      mergedDoc.contentJson,
      extraImages: existingImgs,
    );

    final mergedTitle = entry.title.trim().isNotEmpty
        ? entry.title
        : remote.title;
    final mergedTags = <String>{...entry.tagIds, ...remote.tagIds}.toList();

    final updated = entry.copyWith(
      title: mergedTitle,
      contentJson: healed.contentJson,
      plainText: healed.plainText,
      mood: entry.mood ?? remote.mood,
      tagIds: mergedTags,
      baseUpdatedAt: remote.updatedAt,
      updatedAt: DateTime.now().toUtc(),
      clearConflict: true,
      syncStatus: entry.userId == 'local-guest'
          ? EntrySyncStatus.synced
          : EntrySyncStatus.pendingUpsert,
    );
    final saved = await _local.upsertEntry(updated);
    await hydrateInlineImagesForEntry(saved);
    if (entry.userId != 'local-guest' && _supabase.isAvailable) {
      unawaited(syncAll(entry.userId));
    }
    if (onEntrySaved != null && entry.userId != 'local-guest') {
      unawaited(onEntrySaved!(saved));
    }
    return saved;
  }

  // --------------------------------------------------------------------------
  // Tags
  // --------------------------------------------------------------------------

  Future<JournalTag> createOrGetTag({
    required String userId,
    required String name,
    String? colorHex,
  }) async {
    final trimmed = name.trim();
    final existing = await _local.getAllTags(userId);
    for (final t in existing) {
      if (t.name.toLowerCase() == trimmed.toLowerCase()) {
        return t;
      }
    }

    final now = DateTime.now().toUtc();
    final paletteIndex = existing.length % AppConstants.tagColorHexes.length;
    final tag = JournalTag(
      id: _uuid.v4(),
      userId: userId,
      name: trimmed,
      colorHex: colorHex ?? AppConstants.tagColorHexes[paletteIndex],
      createdAt: now,
      updatedAt: now,
      syncStatus: (userId == 'local-guest' || !_supabase.isAvailable)
          ? EntrySyncStatus.synced
          : EntrySyncStatus.pendingUpsert,
    );
    await _local.upsertTag(tag);
    if (userId != 'local-guest' && _supabase.isAvailable) {
      unawaited(syncAll(userId));
    }
    return tag;
  }

  Future<void> renameTag(JournalTag tag, String newName, {String? colorHex}) async {
    final updated = tag.copyWith(
      name: newName.trim(),
      colorHex: colorHex ?? tag.colorHex,
      updatedAt: DateTime.now().toUtc(),
      syncStatus: (tag.userId == 'local-guest' || !_supabase.isAvailable)
          ? EntrySyncStatus.synced
          : EntrySyncStatus.pendingUpsert,
    );
    await _local.upsertTag(updated);
    if (tag.userId != 'local-guest' && _supabase.isAvailable) {
      unawaited(syncAll(tag.userId));
    }
  }

  Future<void> deleteTag(JournalTag tag) async {
    final isOfflineOnly =
        tag.userId == 'local-guest' || !_supabase.isAvailable;
    await _local.softDeleteTag(tag.id, isOfflineOnly: isOfflineOnly);
    if (!isOfflineOnly) {
      unawaited(syncAll(tag.userId));
    }
  }

  // --------------------------------------------------------------------------
  // Images (Local queue + Supabase Storage upload + Retry)
  // --------------------------------------------------------------------------

  Future<JournalImageRecord> saveCroppedImage({
    required String userId,
    required String entryId,
    required Uint8List pngBytes,
    required int width,
    required int height,
    String? originalFilename,
    double? displayWidth,
  }) async {
    final imageId = _uuid.v4();
    final storagePath = '$userId/$entryId/$imageId.png';
    final record = JournalImageRecord(
      id: imageId,
      userId: userId,
      entryId: entryId,
      storagePath: storagePath,
      localBytes: pngBytes,
      originalFilename: originalFilename ?? 'chart_crop.png',
      width: width,
      height: height,
      displayWidth: displayWidth,
      uploadStatus: ImageUploadStatus.pendingUpload,
      createdAt: DateTime.now().toUtc(),
    );

    await _local.upsertImage(record);

    if (userId != 'local-guest' && _supabase.isAvailable) {
      return uploadSingleImage(record);
    }
    return record;
  }

  Future<JournalImageRecord> uploadSingleImage(JournalImageRecord image) async {
    if (image.userId == 'local-guest' ||
        !_supabase.isAvailable ||
        image.localBytes == null) {
      return image;
    }
    try {
      await _supabase.uploadImage(image: image, bytes: image.localBytes!);
      final uploaded = image.copyWith(
        uploadStatus: ImageUploadStatus.uploaded,
        clearError: true,
      );
      await _local.upsertImage(uploaded);
      return uploaded;
    } catch (e) {
      final failed = image.copyWith(
        uploadStatus: ImageUploadStatus.failed,
        lastError: e.toString(),
      );
      await _local.upsertImage(failed);
      return failed;
    }
  }

  Future<void> updateImageDisplayWidth(String imageId, double displayWidth) async {
    final existing = await _local.getImageById(imageId);
    if (existing == null) return;
    await _local.upsertImage(existing.copyWith(displayWidth: displayWidth));
  }

  Future<void> deleteImage(String imageId) async {
    final existing = await _local.getImageById(imageId);
    if (existing == null) return;
    await _local.softDeleteImage(imageId);
    if (existing.userId != 'local-guest' && _supabase.isAvailable) {
      unawaited(_supabase.deleteRemoteImage(existing));
    }
  }

  Future<Uint8List?> resolveImageBytes(JournalImageRecord image) async {
    if (image.localBytes != null && image.localBytes!.isNotEmpty) {
      return image.localBytes;
    }
    if (image.storagePath.isNotEmpty && _supabase.isAvailable) {
      final bytes = await _supabase.downloadImageBytes(image.storagePath);
      if (bytes != null) {
        await _local.upsertImage(image.copyWith(localBytes: bytes));
        return bytes;
      }
    }
    if (onResolveRemoteImage != null) {
      final bytes = await onResolveRemoteImage!(image.id);
      if (bytes != null && bytes.isNotEmpty) {
        await _local.upsertImage(
          image.copyWith(
            localBytes: bytes,
            uploadStatus: ImageUploadStatus.uploaded,
          ),
        );
        return bytes;
      }
    }
    return null;
  }

  // --------------------------------------------------------------------------
  // Preferences & Shared Settings Sync
  // --------------------------------------------------------------------------

  Future<String?> getPreference(String key) => _local.getPreference(key);

  Future<void> setPreference(String key, String value) =>
      _local.setPreference(key, value);

  Future<void> setSyncablePreference(
    String key,
    String value, {
    String? activeUserId,
  }) async {
    await _local.setPreference(key, value);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await _local.setPreference('settings_updated_at', nowIso);

    if (activeUserId != null &&
        activeUserId != 'local-guest' &&
        _supabase.isAvailable &&
        _supabase.currentUser != null) {
      final settings = await getSyncableSettings();
      unawaited(
        _supabase.upsertUserSettings(userId: activeUserId, settings: settings),
      );
    }
  }

  Future<Map<String, String>> getSyncableSettings() async {
    final all = await _local.getAllPreferences();
    final filtered = <String, String>{};
    for (final key in syncableSettingKeys) {
      final val = all[key];
      if (val != null) {
        filtered[key] = val;
      }
    }
    final ts = all['settings_updated_at'];
    if (ts != null) {
      filtered['settings_updated_at'] = ts;
    }
    return filtered;
  }

  Future<void> _syncUserSettings(String userId) async {
    final localSettings = await getSyncableSettings();
    final localTs = DateTime.tryParse(
          localSettings['settings_updated_at'] ?? '',
        )?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    final remote = await _supabase.fetchUserSettings(userId);
    if (remote == null) {
      if (localSettings.isNotEmpty) {
        await _supabase.upsertUserSettings(
          userId: userId,
          settings: localSettings,
        );
      }
      return;
    }

    final remoteTs = DateTime.tryParse(
          remote.settings['settings_updated_at'] ?? '',
        )?.toUtc() ??
        remote.updatedAt;

    if (remoteTs.isAfter(localTs)) {
      for (final entry in remote.settings.entries) {
        if (syncableSettingKeys.contains(entry.key) ||
            entry.key == 'settings_updated_at') {
          await _local.setPreference(entry.key, entry.value);
        }
      }
      await _local.setPreference(
        'settings_updated_at',
        remoteTs.toIso8601String(),
      );
      if (onSettingsSynced != null) {
        await onSettingsSynced!();
      }
    } else if (localTs.isAfter(remoteTs) && localSettings.isNotEmpty) {
      await _supabase.upsertUserSettings(
        userId: userId,
        settings: localSettings,
      );
    }
  }

  // --------------------------------------------------------------------------
  // Full Bi-Directional Synchronization Engine
  // --------------------------------------------------------------------------

  Future<SyncSummary> syncAll(String userId) async {
    if (_isSyncing ||
        userId == 'local-guest' ||
        !_supabase.isAvailable ||
        _supabase.currentUser == null) {
      return const SyncSummary(
        pushedEntries: 0,
        pulledEntries: 0,
        uploadedImages: 0,
        conflictsFound: 0,
      );
    }

    _isSyncing = true;
    onSyncActivityChanged?.call();

    var pushed = 0;
    var pulled = 0;
    var uploaded = 0;
    var conflicts = 0;

    try {
      // 1. Sync tags first so entry_tags foreign keys always resolve remotely.
      final localTags = await _local.getAllTags(userId, includeDeleted: true);
      for (final tag in localTags) {
        if (tag.syncStatus == EntrySyncStatus.pendingDelete) {
          await _supabase.deleteRemoteTag(tag.id);
          await _local.upsertTag(tag.copyWith(syncStatus: EntrySyncStatus.synced));
        } else if (tag.syncStatus == EntrySyncStatus.pendingUpsert &&
            tag.deletedAt == null) {
          await _supabase.upsertRemoteTag(tag);
          await _local.upsertTag(tag.copyWith(syncStatus: EntrySyncStatus.synced));
        }
      }

      final remoteTags = await _supabase.fetchRemoteTags(userId);
      for (final row in remoteTags) {
        final remoteTag = JournalTag(
          id: row['id'] as String,
          userId: row['user_id'] as String,
          name: (row['name'] as String?) ?? '',
          colorHex: (row['color'] as String?) ?? '#704628',
          createdAt: DateTime.tryParse((row['created_at'] as String?) ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
          updatedAt: DateTime.tryParse((row['updated_at'] as String?) ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
          syncStatus: EntrySyncStatus.synced,
        );
        await _local.upsertTag(remoteTag);
      }

      // 2. Push pending local entries with conflict detection.
      final localEntries =
          await _local.getAllEntries(userId, includeDeleted: true);
      for (final entry in localEntries) {
        if (entry.syncStatus == EntrySyncStatus.pendingDelete) {
          await _supabase.softDeleteRemoteEntry(entry.id);
          await _local.upsertEntry(entry.copyWith(syncStatus: EntrySyncStatus.synced));
          pushed++;
          continue;
        }

        if (entry.syncStatus != EntrySyncStatus.pendingUpsert) continue;

        final remoteRow = await _supabase.fetchRemoteEntryByIdOrDate(
          userId: userId,
          id: entry.id,
          entryDateKey: entry.entryDateKey,
        );

        if (remoteRow != null) {
          final remoteUpdated =
              DateTime.tryParse((remoteRow['updated_at'] as String?) ?? '')?.toUtc() ??
                  DateTime.now().toUtc();
          final remoteContentJson = remoteRow['content_json'] is String
              ? remoteRow['content_json'] as String
              : jsonEncode(remoteRow['content_json'] ?? [{'insert': '\n'}]);
          final remoteTitle = (remoteRow['title'] as String?) ?? '';
          final remotePlain = (remoteRow['plain_text'] as String?) ?? '';
          final remoteMood = remoteRow['mood'] as String?;
          final remoteMargin = (remoteRow['show_margin_line'] as bool?) ?? true;

          final outcome = SyncConflictHelper.evaluateMerge(
            entryDateKey: entry.entryDateKey,
            localTitle: entry.title,
            localContentJson: entry.contentJson,
            localPlainText: entry.plainText,
            localMood: entry.mood,
            localMargin: entry.showMarginLine,
            localUpdatedAt: entry.updatedAt,
            localBaseUpdatedAt: entry.baseUpdatedAt,
            localHasPendingEdits: true,
            remoteTitle: remoteTitle,
            remoteContentJson: remoteContentJson,
            remotePlainText: remotePlain,
            remoteMood: remoteMood,
            remoteMargin: remoteMargin,
            remoteUpdatedAt: remoteUpdated,
            flagDivergentWhenBothNonEmpty: entry.baseUpdatedAt == null &&
                remoteRow['id'] != entry.id,
          );

          if (outcome == SyncMergeOutcome.adoptRemote ||
              outcome == SyncMergeOutcome.identical) {
            final healedRemote =
                NotebookDocumentCodec.healToInFlowDocument(remoteContentJson);
            await _local.upsertEntry(
              entry.copyWith(
                title: remoteTitle,
                contentJson: healedRemote.contentJson,
                plainText: remotePlain.trim().isNotEmpty
                    ? remotePlain
                    : healedRemote.plainText,
                mood: remoteMood,
                clearMood: remoteMood == null,
                showMarginLine: remoteMargin,
                updatedAt: remoteUpdated,
                baseUpdatedAt: remoteUpdated,
                clearConflict: true,
                syncStatus: EntrySyncStatus.synced,
              ),
            );
            pulled++;
            continue;
          }

          if (outcome == SyncMergeOutcome.conflict) {
            final conflictPayload = ConflictRemoteVersion(
              title: remoteTitle,
              contentJson: remoteContentJson,
              plainText: remotePlain,
              updatedAt: remoteUpdated,
              mood: remoteMood,
              showMarginLine: remoteMargin,
            );
            await _local.upsertEntry(
              entry.copyWith(
                syncStatus: EntrySyncStatus.conflict,
                conflictPayloadJson: jsonEncode(conflictPayload.toJson()),
              ),
            );
            conflicts++;
            continue;
          }
        }

        final serverUpdatedAt = await _supabase.upsertRemoteEntry(entry);
        await _local.upsertEntry(
          entry.copyWith(
            baseUpdatedAt: serverUpdatedAt,
            updatedAt: serverUpdatedAt,
            syncStatus: EntrySyncStatus.synced,
            clearConflict: true,
          ),
        );
        pushed++;
      }

      // 3. Upload queued images before pulling entry embeds.
      final pendingImages = await _local.getPendingUploadImages(userId);
      for (final img in pendingImages) {
        final result = await uploadSingleImage(img);
        if (result.uploadStatus == ImageUploadStatus.uploaded) {
          uploaded++;
        }
      }

      // 4. Pull remote entries & images into local store.
      final remoteEntries = await _supabase.fetchRemoteEntries(userId);
      final localAfterPush =
          await _local.getAllEntries(userId, includeDeleted: true);
      final localById = {for (final e in localAfterPush) e.id: e};

      for (final row in remoteEntries) {
        final id = row['id'] as String;
        final deletedAt = row['deleted_at'] != null
            ? DateTime.tryParse(row['deleted_at'] as String)?.toUtc()
            : null;
        final remoteUpdated =
            DateTime.tryParse((row['updated_at'] as String?) ?? '')?.toUtc() ??
                DateTime.now().toUtc();
        final remoteContentJson = row['content_json'] is String
            ? row['content_json'] as String
            : jsonEncode(row['content_json'] ?? [{'insert': '\n'}]);
        final remoteTitle = (row['title'] as String?) ?? '';
        final remotePlain = (row['plain_text'] as String?) ?? '';
        final remoteMood = row['mood'] as String?;
        final remoteTagIds = (row['entry_tags'] as List?)
                ?.map((e) => (e as Map)['tag_id'] as String)
                .toList() ??
            const <String>[];

        final localMatch = localById[id];
        if (localMatch != null &&
            (localMatch.syncStatus == EntrySyncStatus.pendingUpsert ||
                localMatch.syncStatus == EntrySyncStatus.conflict)) {
          final outcome = SyncConflictHelper.evaluateMerge(
            entryDateKey: localMatch.entryDateKey,
            localTitle: localMatch.title,
            localContentJson: localMatch.contentJson,
            localPlainText: localMatch.plainText,
            localMood: localMatch.mood,
            localMargin: localMatch.showMarginLine,
            localUpdatedAt: localMatch.updatedAt,
            localBaseUpdatedAt: localMatch.baseUpdatedAt,
            localHasPendingEdits: true,
            remoteTitle: remoteTitle,
            remoteContentJson: remoteContentJson,
            remotePlainText: remotePlain,
            remoteMood: remoteMood,
            remoteMargin: (row['show_margin_line'] as bool?) ?? true,
            remoteUpdatedAt: remoteUpdated,
          );
          if (outcome != SyncMergeOutcome.adoptRemote &&
              outcome != SyncMergeOutcome.identical) {
            continue;
          }
        }

        final remoteEntry = JournalEntry(
          id: id,
          userId: userId,
          entryDateKey: (row['entry_date'] as String).substring(0, 10),
          title: remoteTitle,
          contentJson: remoteContentJson,
          plainText: remotePlain,
          mood: remoteMood,
          showMarginLine: (row['show_margin_line'] as bool?) ?? true,
          tagIds: remoteTagIds,
          createdAt: DateTime.tryParse((row['created_at'] as String?) ?? '')?.toUtc() ??
              remoteUpdated,
          updatedAt: remoteUpdated,
          baseUpdatedAt: remoteUpdated,
          syncStatus: EntrySyncStatus.synced,
          deletedAt: deletedAt,
        );
        await _local.upsertEntry(remoteEntry);
        pulled++;
      }

      final remoteImages = await _supabase.fetchRemoteImages(userId);
      for (final row in remoteImages) {
        final id = row['id'] as String;
        final existing = await _local.getImageById(id);
        await _local.upsertImage(
          JournalImageRecord(
            id: id,
            userId: userId,
            entryId: row['entry_id'] as String,
            storagePath: (row['storage_path'] as String?) ?? '',
            localBytes: existing?.localBytes,
            originalFilename: row['original_filename'] as String?,
            width: (row['width'] as int?) ?? 0,
            height: (row['height'] as int?) ?? 0,
            displayWidth: (row['display_width'] as num?)?.toDouble(),
            uploadStatus: ImageUploadStatus.uploaded,
            createdAt:
                DateTime.tryParse((row['created_at'] as String?) ?? '')?.toUtc() ??
                    DateTime.now().toUtc(),
          ),
        );
      }

      await _syncUserSettings(userId);

      return SyncSummary(
        pushedEntries: pushed,
        pulledEntries: pulled,
        uploadedImages: uploaded,
        conflictsFound: conflicts,
      );
    } catch (e) {
      await _syncUserSettings(userId);

      return SyncSummary(
        pushedEntries: pushed,
        pulledEntries: pulled,
        uploadedImages: uploaded,
        conflictsFound: conflicts,
        errorMessage: e.toString(),
      );
    } finally {
      _isSyncing = false;
      onSyncActivityChanged?.call();
    }
  }
}
