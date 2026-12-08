import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/storage_compression.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';

/// Local-first SQLite store backed by Drift.
/// Handles entries, tags, inline images, preferences, and conflict preservation.
class LocalJournalStore {
  LocalJournalStore(this._db);

  final AppDatabase _db;

  // --------------------------------------------------------------------------
  // Entries
  // --------------------------------------------------------------------------

  Stream<List<JournalEntry>> watchEntries(String userId) {
    final query = (_db.select(_db.localJournalEntries)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.entryDateKey)]))
        .watch();

    return query.asyncMap((rows) => _hydrateEntries(rows, userId));
  }

  Future<List<JournalEntry>> getAllEntries(
    String userId, {
    bool includeDeleted = false,
  }) async {
    final stmt = _db.select(_db.localJournalEntries)
      ..where((t) => includeDeleted
          ? t.userId.equals(userId)
          : (t.userId.equals(userId) & t.deletedAt.isNull()))
      ..orderBy([(t) => OrderingTerm.desc(t.entryDateKey)]);
    final rows = await stmt.get();
    return _hydrateEntries(rows, userId);
  }

  Future<JournalEntry?> getEntryById(String id) async {
    final row = await (_db.select(_db.localJournalEntries)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return null;
    final tagIds = await _getTagIdsForEntry(row.id);
    return _mapEntry(row, tagIds);
  }

  Future<JournalEntry?> getEntryByDateKey(String userId, String dateKey) async {
    final rows = await (_db.select(_db.localJournalEntries)
          ..where((t) =>
              t.userId.equals(userId) &
              t.entryDateKey.equals(dateKey) &
              t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
          ..limit(1))
        .get();
    if (rows.isEmpty) return null;
    final tagIds = await _getTagIdsForEntry(rows.first.id);
    return _mapEntry(rows.first, tagIds);
  }

  /// Inserts or updates an entry while enforcing one active entry per (userId, entryDateKey).
  Future<JournalEntry> upsertEntry(JournalEntry entry) async {
    return _db.transaction(() async {
      // Prevent duplicate active entries for the same calendar date.
      final existingByDate = await (_db.select(_db.localJournalEntries)
            ..where((t) =>
                t.userId.equals(entry.userId) &
                t.entryDateKey.equals(entry.entryDateKey) &
                t.deletedAt.isNull() &
                t.id.equals(entry.id).not()))
          .get();

      final effectiveEntry = existingByDate.isNotEmpty
          ? entry.copyWith(id: existingByDate.first.id)
          : entry;

      await _db.into(_db.localJournalEntries).insertOnConflictUpdate(
            LocalJournalEntriesCompanion(
              id: Value(effectiveEntry.id),
              userId: Value(effectiveEntry.userId),
              entryDateKey: Value(effectiveEntry.entryDateKey),
              title: Value(effectiveEntry.title),
              contentJson: Value(
                StorageCompression.compressIfSmaller(effectiveEntry.contentJson),
              ),
              plainText: Value(effectiveEntry.plainText),
              mood: Value(effectiveEntry.mood),
              showMarginLine: Value(effectiveEntry.showMarginLine),
              createdAt: Value(effectiveEntry.createdAt.toUtc()),
              updatedAt: Value(effectiveEntry.updatedAt.toUtc()),
              baseUpdatedAt: Value(effectiveEntry.baseUpdatedAt?.toUtc()),
              syncStatus: Value(effectiveEntry.syncStatus.name),
              conflictPayloadJson: Value(
                effectiveEntry.conflictPayloadJson == null
                    ? null
                    : StorageCompression.compressIfSmaller(
                        effectiveEntry.conflictPayloadJson!,
                      ),
              ),
              deletedAt: Value(effectiveEntry.deletedAt?.toUtc()),
            ),
          );

      await _replaceEntryTags(
        entryId: effectiveEntry.id,
        userId: effectiveEntry.userId,
        tagIds: effectiveEntry.tagIds,
      );

      return effectiveEntry;
    });
  }

  Future<void> softDeleteEntry(String entryId, {required bool isOfflineOnly}) async {
    final now = DateTime.now().toUtc();
    await (_db.update(_db.localJournalEntries)..where((t) => t.id.equals(entryId)))
        .write(
      LocalJournalEntriesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        syncStatus: Value(
          isOfflineOnly
              ? EntrySyncStatus.synced.name
              : EntrySyncStatus.pendingDelete.name,
        ),
      ),
    );
  }

  Future<void> migrateGuestDataToUser(String newUserId) async {
    if (newUserId == 'local-guest') return;
    await _db.transaction(() async {
      // 1. Migrate tags without creating duplicate tag names.
      final guestTags = await getAllTags('local-guest', includeDeleted: true);
      final userTags = await getAllTags(newUserId, includeDeleted: true);
      final userTagByLower = <String, JournalTag>{
        for (final t in userTags.where((t) => t.deletedAt == null))
          t.name.toLowerCase(): t,
      };
      final tagIdRemap = <String, String>{};

      for (final gTag in guestTags) {
        final existing = userTagByLower[gTag.name.toLowerCase()];
        if (existing != null && gTag.deletedAt == null) {
          tagIdRemap[gTag.id] = existing.id;
          await (_db.delete(_db.localJournalTags)
                ..where((t) => t.id.equals(gTag.id)))
              .go();
        } else {
          await (_db.update(_db.localJournalTags)
                ..where((t) => t.id.equals(gTag.id)))
              .write(
            LocalJournalTagsCompanion(
              userId: Value(newUserId),
              syncStatus: Value(EntrySyncStatus.pendingUpsert.name),
            ),
          );
        }
      }

      // 2. Migrate guest entries without creating duplicate entries on the same date.
      final guestEntries =
          await getAllEntries('local-guest', includeDeleted: true);
      for (final gEntry in guestEntries) {
        if (gEntry.isDeleted) {
          await (_db.delete(_db.localJournalEntries)
                ..where((t) => t.id.equals(gEntry.id)))
              .go();
          continue;
        }

        final remappedTags = gEntry.tagIds
            .map((id) => tagIdRemap[id] ?? id)
            .toSet()
            .toList();

        final existingUserEntry =
            await getEntryByDateKey(newUserId, gEntry.entryDateKey);
        if (existingUserEntry == null) {
          await (_db.update(_db.localJournalEntries)
                ..where((t) => t.id.equals(gEntry.id)))
              .write(
            LocalJournalEntriesCompanion(
              userId: Value(newUserId),
              syncStatus: Value(EntrySyncStatus.pendingUpsert.name),
            ),
          );
          await _replaceEntryTags(
            entryId: gEntry.id,
            userId: newUserId,
            tagIds: remappedTags,
          );
          await (_db.update(_db.localJournalImages)
                ..where((t) => t.entryId.equals(gEntry.id)))
              .write(
            LocalJournalImagesCompanion(
              userId: Value(newUserId),
              uploadStatus: Value(ImageUploadStatus.pendingUpload.name),
            ),
          );
        } else {
          final isIdentical =
              existingUserEntry.title.trim() == gEntry.title.trim() &&
                  existingUserEntry.plainText.trim() ==
                      gEntry.plainText.trim() &&
                  existingUserEntry.contentJson == gEntry.contentJson;

          if (!isIdentical &&
              (gEntry.plainText.trim().isNotEmpty ||
                  gEntry.title.trim().isNotEmpty)) {
            final conflictPayload = ConflictRemoteVersion(
              title: gEntry.title,
              contentJson: gEntry.contentJson,
              plainText: gEntry.plainText,
              updatedAt: gEntry.updatedAt,
              mood: gEntry.mood,
            );
            await upsertEntry(
              existingUserEntry.copyWith(
                syncStatus: EntrySyncStatus.conflict,
                conflictPayloadJson: jsonEncode(conflictPayload.toJson()),
              ),
            );
          }
          await (_db.delete(_db.localEntryTags)
                ..where((t) => t.entryId.equals(gEntry.id)))
              .go();
          await (_db.delete(_db.localJournalEntries)
                ..where((t) => t.id.equals(gEntry.id)))
              .go();
        }
      }

      // Migrate any leftover guest images.
      await (_db.update(_db.localJournalImages)
            ..where((t) => t.userId.equals('local-guest')))
          .write(
        LocalJournalImagesCompanion(
          userId: Value(newUserId),
          uploadStatus: Value(ImageUploadStatus.pendingUpload.name),
        ),
      );
    });
  }

  // --------------------------------------------------------------------------
  // Tags
  // --------------------------------------------------------------------------

  Stream<List<JournalTag>> watchTags(String userId) {
    return (_db.select(_db.localJournalTags)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch()
        .map((rows) => rows.map(_mapTag).toList());
  }

  Future<List<JournalTag>> getAllTags(
    String userId, {
    bool includeDeleted = false,
  }) async {
    final stmt = _db.select(_db.localJournalTags)
      ..where((t) => includeDeleted
          ? t.userId.equals(userId)
          : (t.userId.equals(userId) & t.deletedAt.isNull()))
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    final rows = await stmt.get();
    return rows.map(_mapTag).toList();
  }

  Future<void> upsertTag(JournalTag tag) async {
    await _db.into(_db.localJournalTags).insertOnConflictUpdate(
          LocalJournalTagsCompanion(
            id: Value(tag.id),
            userId: Value(tag.userId),
            name: Value(tag.name),
            colorHex: Value(tag.colorHex),
            createdAt: Value(tag.createdAt.toUtc()),
            updatedAt: Value(tag.updatedAt.toUtc()),
            syncStatus: Value(tag.syncStatus.name),
            deletedAt: Value(tag.deletedAt?.toUtc()),
          ),
        );
  }

  Future<void> softDeleteTag(String tagId, {required bool isOfflineOnly}) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.delete(_db.localEntryTags)..where((t) => t.tagId.equals(tagId)))
          .go();
      await (_db.update(_db.localJournalTags)..where((t) => t.id.equals(tagId)))
          .write(
        LocalJournalTagsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          syncStatus: Value(
            isOfflineOnly
                ? EntrySyncStatus.synced.name
                : EntrySyncStatus.pendingDelete.name,
          ),
        ),
      );
    });
  }

  // --------------------------------------------------------------------------
  // Images
  // --------------------------------------------------------------------------

  Stream<List<JournalImageRecord>> watchImages(String userId) {
    return (_db.select(_db.localJournalImages)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch()
        .map((rows) => rows.map(_mapImage).toList());
  }

  Future<List<JournalImageRecord>> getAllImages(String userId) async {
    final rows = await (_db.select(_db.localJournalImages)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapImage).toList();
  }

  Future<List<JournalImageRecord>> getImagesForEntry(String entryId) async {
    final rows = await (_db.select(_db.localJournalImages)
          ..where((t) => t.entryId.equals(entryId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_mapImage).toList();
  }

  Future<JournalImageRecord?> getImageById(String imageId) async {
    final row = await (_db.select(_db.localJournalImages)
          ..where((t) => t.id.equals(imageId)))
        .getSingleOrNull();
    return row == null ? null : _mapImage(row);
  }

  Future<List<JournalImageRecord>> getPendingUploadImages(String userId) async {
    final rows = await (_db.select(_db.localJournalImages)
          ..where((t) =>
              t.userId.equals(userId) &
              t.deletedAt.isNull() &
              t.uploadStatus.equals(ImageUploadStatus.uploaded.name).not()))
        .get();
    return rows.map(_mapImage).toList();
  }

  Future<void> upsertImage(JournalImageRecord image) async {
    await _db.into(_db.localJournalImages).insertOnConflictUpdate(
          LocalJournalImagesCompanion(
            id: Value(image.id),
            userId: Value(image.userId),
            entryId: Value(image.entryId),
            storagePath: Value(image.storagePath),
            localBytes: Value(image.localBytes),
            originalFilename: Value(image.originalFilename),
            width: Value(image.width),
            height: Value(image.height),
            displayWidth: Value(image.displayWidth),
            uploadStatus: Value(image.uploadStatus.name),
            lastError: Value(image.lastError),
            createdAt: Value(image.createdAt.toUtc()),
            deletedAt: Value(image.deletedAt?.toUtc()),
          ),
        );
  }

  Future<void> softDeleteImage(String imageId) async {
    await (_db.update(_db.localJournalImages)..where((t) => t.id.equals(imageId)))
        .write(
      LocalJournalImagesCompanion(
        deletedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  // --------------------------------------------------------------------------
  // Preferences
  // --------------------------------------------------------------------------

  Future<String?> getPreference(String key) async {
    final row = await (_db.select(_db.localAppPreferences)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setPreference(String key, String value) async {
    await _db.into(_db.localAppPreferences).insertOnConflictUpdate(
          LocalAppPreferencesCompanion(
            key: Value(key),
            value: Value(value),
          ),
        );
  }

  Future<Map<String, String>> getAllPreferences() async {
    final rows = await _db.select(_db.localAppPreferences).get();
    return {for (final r in rows) r.key: r.value};
  }

  /// Estimates total payload size stored offline in SQLite (entries + images).
  Future<int> getOfflineStorageBytes(String userId) async {
    final entryRows = await (_db.select(_db.localJournalEntries)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull()))
        .get();
    final imgRows = await (_db.select(_db.localJournalImages)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull()))
        .get();

    var total = 0;
    for (final row in entryRows) {
      total += row.title.length +
          row.contentJson.length +
          row.plainText.length +
          (row.conflictPayloadJson?.length ?? 0);
    }
    for (final img in imgRows) {
      total += img.localBytes?.length ?? 0;
    }
    return total;
  }

  /// Compresses any legacy uncompressed rows, removes orphaned deleted blobs,
  /// and runs SQLite VACUUM to reclaim space on phone storage.
  Future<int> compactOfflineStorage(String userId) async {
    await _db.transaction(() async {
      final rows = await (_db.select(_db.localJournalEntries)
            ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull()))
          .get();

      for (final row in rows) {
        final compactContent = StorageCompression.compressIfSmaller(row.contentJson);
        final compactConflict = row.conflictPayloadJson == null
            ? null
            : StorageCompression.compressIfSmaller(row.conflictPayloadJson!);
        if (compactContent != row.contentJson ||
            compactConflict != row.conflictPayloadJson) {
          await (_db.update(_db.localJournalEntries)
                ..where((t) => t.id.equals(row.id)))
              .write(
            LocalJournalEntriesCompanion(
              contentJson: Value(compactContent),
              conflictPayloadJson: Value(compactConflict),
            ),
          );
        }
      }

      // Remove already soft-deleted images/entries when synced or guest offline
      await (_db.delete(_db.localJournalImages)
            ..where((t) => t.userId.equals(userId) & t.deletedAt.isNotNull()))
          .go();
      await (_db.delete(_db.localJournalEntries)
            ..where((t) =>
                t.userId.equals(userId) &
                t.deletedAt.isNotNull() &
                t.syncStatus.equals(EntrySyncStatus.synced.name)))
          .go();
    });

    try {
      await _db.customStatement('VACUUM');
    } catch (_) {
      // Ignore if running on restricted/web engine
    }
    return getOfflineStorageBytes(userId);
  }

  // --------------------------------------------------------------------------
  // Helpers
  // --------------------------------------------------------------------------

  Future<List<JournalEntry>> _hydrateEntries(
    List<LocalJournalEntry> rows,
    String userId,
  ) async {
    if (rows.isEmpty) return const [];
    final allLinks = await (_db.select(_db.localEntryTags)
          ..where((t) => t.userId.equals(userId)))
        .get();
    final map = <String, List<String>>{};
    for (final link in allLinks) {
      map.putIfAbsent(link.entryId, () => []).add(link.tagId);
    }
    return rows
        .map((row) => _mapEntry(row, map[row.id] ?? const []))
        .toList(growable: false);
  }

  Future<List<String>> _getTagIdsForEntry(String entryId) async {
    final links = await (_db.select(_db.localEntryTags)
          ..where((t) => t.entryId.equals(entryId)))
        .get();
    return links.map((l) => l.tagId).toList(growable: false);
  }

  Future<void> _replaceEntryTags({
    required String entryId,
    required String userId,
    required List<String> tagIds,
  }) async {
    await (_db.delete(_db.localEntryTags)
          ..where((t) => t.entryId.equals(entryId)))
        .go();
    if (tagIds.isEmpty) return;
    final now = DateTime.now().toUtc();
    await _db.batch((batch) {
      for (final tagId in tagIds.toSet()) {
        batch.insert(
          _db.localEntryTags,
          LocalEntryTagsCompanion(
            entryId: Value(entryId),
            tagId: Value(tagId),
            userId: Value(userId),
            createdAt: Value(now),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }

  JournalEntry _mapEntry(LocalJournalEntry row, List<String> tagIds) {
    return JournalEntry(
      id: row.id,
      userId: row.userId,
      entryDateKey: row.entryDateKey,
      title: row.title,
      contentJson: StorageCompression.decompressIfNeeded(row.contentJson),
      plainText: row.plainText,
      mood: row.mood,
      showMarginLine: row.showMarginLine,
      tagIds: tagIds,
      createdAt: row.createdAt.toUtc(),
      updatedAt: row.updatedAt.toUtc(),
      baseUpdatedAt: row.baseUpdatedAt?.toUtc(),
      syncStatus: EntrySyncStatus.fromName(row.syncStatus),
      conflictPayloadJson: row.conflictPayloadJson == null
          ? null
          : StorageCompression.decompressIfNeeded(row.conflictPayloadJson!),
      deletedAt: row.deletedAt?.toUtc(),
    );
  }

  JournalTag _mapTag(LocalJournalTag row) {
    return JournalTag(
      id: row.id,
      userId: row.userId,
      name: row.name,
      colorHex: row.colorHex,
      createdAt: row.createdAt.toUtc(),
      updatedAt: row.updatedAt.toUtc(),
      syncStatus: EntrySyncStatus.fromName(row.syncStatus),
      deletedAt: row.deletedAt?.toUtc(),
    );
  }

  JournalImageRecord _mapImage(LocalJournalImage row) {
    return JournalImageRecord(
      id: row.id,
      userId: row.userId,
      entryId: row.entryId,
      storagePath: row.storagePath,
      localBytes: row.localBytes == null ? null : Uint8List.fromList(row.localBytes!),
      originalFilename: row.originalFilename,
      width: row.width,
      height: row.height,
      displayWidth: row.displayWidth,
      uploadStatus: ImageUploadStatus.fromName(row.uploadStatus),
      lastError: row.lastError,
      createdAt: row.createdAt.toUtc(),
      deletedAt: row.deletedAt?.toUtc(),
    );
  }
}
