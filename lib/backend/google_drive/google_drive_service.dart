import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:candlebook/backend/google_drive/drive_txt_codec.dart';
import 'package:candlebook/backend/google_drive/google_drive_auth_client.dart';
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/backend/repositories/sync_conflict_helper.dart';
import 'package:candlebook/core/utilities/chart_media_compressor.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';

class _DriveFileRef {
  const _DriveFileRef({
    required this.id,
    required this.name,
    required this.mimeType,
    this.modifiedTime,
  });

  final String id;
  final String name;
  final String mimeType;
  final String? modifiedTime;
}

class _DriveDateIndexEntry {
  _DriveDateIndexEntry({
    this.txtFileId,
    this.modifiedTime,
    this.contentHash,
    this.migratedFromLegacy = false,
    Map<String, _DriveFileRef>? imageFiles,
  }) : imageFiles = imageFiles ?? <String, _DriveFileRef>{};

  String? txtFileId;
  String? modifiedTime;
  String? contentHash;
  bool migratedFromLegacy;
  final Map<String, _DriveFileRef> imageFiles;

  Map<String, dynamic> toJson() => {
        if (txtFileId != null) 'txtFileId': txtFileId,
        if (modifiedTime != null) 'modifiedTime': modifiedTime,
        if (contentHash != null) 'contentHash': contentHash,
        'migratedFromLegacy': migratedFromLegacy,
        'imageFiles': {
          for (final e in imageFiles.entries)
            e.key: {
              'id': e.value.id,
              'name': e.value.name,
              if (e.value.modifiedTime != null)
                'modifiedTime': e.value.modifiedTime,
            },
        },
      };

  static _DriveDateIndexEntry fromJson(Map<String, dynamic> map) {
    final rawImgs = map['imageFiles'];
    final imgs = <String, _DriveFileRef>{};
    if (rawImgs is Map) {
      rawImgs.forEach((k, v) {
        if (v is Map && v['id'] is String && v['name'] is String) {
          imgs[k.toString()] = _DriveFileRef(
            id: v['id'] as String,
            name: v['name'] as String,
            mimeType: 'image/webp',
            modifiedTime: v['modifiedTime'] as String?,
          );
        }
      });
    }
    return _DriveDateIndexEntry(
      txtFileId: map['txtFileId'] as String?,
      modifiedTime: map['modifiedTime'] as String?,
      contentHash: map['contentHash'] as String?,
      migratedFromLegacy: map['migratedFromLegacy'] == true,
      imageFiles: imgs,
    );
  }
}

/// Optional user-controlled Google Drive backup, incremental sync, and archive
/// service.
///
/// Primary V2 Layout (fast incremental `.txt` + `.webp`):
///   `Candlebook/entries/YYYY-MM-DD/entry.txt`
///   `Candlebook/entries/YYYY-MM-DD/images/<id>.webp`
///   `Candlebook/candlebook-index.v2.json`
///
/// Legacy V1 Compatibility (non-destructive reader & auto-migrator):
///   `Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>/<YYYY-MM-DD>.candlebook.v1.json`
///   `Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>.candlebook.v1.json`
/// Legacy files are read seamlessly and migrated cleanly into V2 without ever
/// deleting existing legacy backups.
class GoogleDriveService {
  GoogleDriveService({
    GoogleDriveAuthGateway? authGateway,
    http.Client? httpClient,
  })  : _auth = authGateway ?? GoogleSignInDriveAuthGateway(),
        _http = httpClient ?? http.Client();

  static const String _driveFilesEndpoint =
      'https://www.googleapis.com/drive/v3/files';
  static const String _driveUploadEndpoint =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const String _folderMimeType = 'application/vnd.google-apps.folder';
  static const String _rootFolderName = 'Candlebook';
  static const String _entriesFolderName = 'entries';
  static const String _entryTxtFilename = 'entry.txt';
  static const String _indexV2Filename = 'candlebook-index.v2.json';
  static const String _legacyManifestFilename = 'candlebook-manifest.v1.json';
  static const String _localIndexPrefPrefix = 'gdrive_index_cache_v2_';

  final GoogleDriveAuthGateway _auth;
  final http.Client _http;
  final _uuid = const Uuid();

  String? _cachedRootId;
  String? _cachedEntriesId;
  final Map<String, String> _cachedDateFolderIds = {};
  final Map<String, String> _cachedDateImagesFolderIds = {};
  final Map<String, _DriveFileRef> _cachedFileByParentAndName = {};
  final Map<String, _DriveDateIndexEntry> _indexByDate = {};
  final Set<String> _deletedEntryIdsCache = {};
  final Set<String> _deletedImageIdsCache = {};
  bool _indexLoadedFromDrive = false;

  Future<GoogleDriveAccountInfo> connect() => _auth.connectInteractive();

  /// Fetches the Google account display name/email/avatar silently if an active
  /// `drive.file` token is already available (no interactive sign-in UI).
  Future<GoogleDriveAccountInfo?> fetchAccountInfoSilent() async {
    try {
      final token = await _auth.obtainAccessToken(interactive: false);
      final res = await _http.get(
        Uri.parse(
          'https://www.googleapis.com/drive/v3/about?fields=user(displayName,emailAddress,photoLink)',
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final user = decoded['user'] as Map<String, dynamic>?;
        final email = (user?['emailAddress'] as String?)?.trim() ?? '';
        final name = (user?['displayName'] as String?)?.trim() ?? '';
        var photo = (user?['photoLink'] as String?)?.trim() ?? '';
        if (photo.startsWith('//')) photo = 'https:$photo';
        if (email.isNotEmpty || photo.isNotEmpty) {
          return GoogleDriveAccountInfo(
            email: email,
            displayName: name.isNotEmpty ? name : email,
            avatarUrl: photo.isEmpty ? null : photo,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> disconnect() async {
    _clearCaches();
    await _auth.disconnect();
  }

  void _clearCaches() {
    _cachedRootId = null;
    _cachedEntriesId = null;
    _cachedDateFolderIds.clear();
    _cachedDateImagesFolderIds.clear();
    _cachedFileByParentAndName.clear();
    _indexByDate.clear();
    _deletedEntryIdsCache.clear();
    _deletedImageIdsCache.clear();
    _indexLoadedFromDrive = false;
  }

  ParsedEntryBackup _preferRicherParsedBackup(
    ParsedEntryBackup? existing,
    ParsedEntryBackup incoming,
  ) {
    if (existing == null) return incoming;
    final unionImages = <String, BackedUpImageMeta>{
      for (final m in existing.images) m.id: m,
      for (final m in incoming.images) m.id: m,
    }.values.toList();

    final existingEmpty = existing.plainText.trim().isEmpty &&
        existing.title.trim().isEmpty;
    final incomingEmpty = incoming.plainText.trim().isEmpty &&
        incoming.title.trim().isEmpty;

    final pickIncoming = (existingEmpty && !incomingEmpty) ||
        (!(!existingEmpty && incomingEmpty) &&
            incoming.updatedAt.isAfter(existing.updatedAt));
    final winner = pickIncoming ? incoming : existing;
    return ParsedEntryBackup(
      entryDateKey: winner.entryDateKey,
      title: winner.title,
      contentJson: winner.contentJson,
      plainText: winner.plainText,
      mood: winner.mood,
      showMarginLine: winner.showMarginLine,
      createdAt: winner.createdAt,
      updatedAt: winner.updatedAt,
      tags: winner.tags.isNotEmpty ? winner.tags : existing.tags,
      tagIds: winner.tagIds.isNotEmpty ? winner.tagIds : existing.tagIds,
      contentHash: winner.contentHash,
      images: unionImages,
      isLegacyJson: winner.isLegacyJson,
    );
  }

  // --------------------------------------------------------------------------
  // Bounded Parallel Execution Helper
  // --------------------------------------------------------------------------

  Future<List<R>> _runBounded<T, R>(
    Iterable<T> items, {
    int concurrency = 4,
    required Future<R> Function(T item) task,
  }) async {
    final list = items.toList();
    if (list.isEmpty) return <R>[];
    final results = List<R?>.filled(list.length, null);
    var nextIdx = 0;

    Future<void> worker() async {
      while (true) {
        final i = nextIdx;
        if (i >= list.length) return;
        nextIdx++;
        results[i] = await task(list[i]);
      }
    }

    final workerCount = list.length < concurrency ? list.length : concurrency;
    await Future.wait(List.generate(workerCount, (_) => worker()));
    return results.cast<R>();
  }

  // --------------------------------------------------------------------------
  // Fast Incremental Backup to Google Drive (`entries/YYYY-MM-DD/entry.txt` + `.webp`)
  // --------------------------------------------------------------------------

  Future<DriveBackupSummary> backupEntries({
    required JournalRepository repo,
    required String userId,
    List<JournalEntry>? subset,
    bool interactiveAuthIfNeeded = false,
    bool forceUploadUnchanged = false,
    void Function(int completed, int total)? onProgress,
  }) async {
    final token = await _auth.obtainAccessToken(
      interactive: interactiveAuthIfNeeded,
    );

    await repo.hydrateMissingInlineImages(userId);
    final allTags = await repo.getAllTags(userId);
    final allEntries = await repo.getAllEntries(userId);
    final activeEntries = (subset ?? allEntries)
        .where((e) => !e.isDeleted)
        .toList();
    final totalCount = activeEntries.length;
    onProgress?.call(0, totalCount);

    final rootId = _cachedRootId ??= await _findOrCreateFolder(
      token: token,
      name: _rootFolderName,
    );
    final entriesId = _cachedEntriesId ??= await _findOrCreateFolder(
      token: token,
      name: _entriesFolderName,
      parentId: rootId,
    );

    if (!_indexLoadedFromDrive) {
      await _loadIndexFromDriveOrCache(
        token: token,
        rootId: rootId,
        repo: repo,
        userId: userId,
      );
    }

    // Warm date folder cache in one API call so single/batch pushes stay instant.
    if (_cachedDateFolderIds.isEmpty) {
      final existingDateFolders = await _listChildren(
        token: token,
        parentId: entriesId,
        mimeTypeFilter: _folderMimeType,
      );
      for (final f in existingDateFolders) {
        if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(f.name)) {
          _cachedDateFolderIds[f.name] = f.id;
        }
      }
    }

    var completedCount = 0;
    var uploadedEntryCount = 0;
    var uploadedImageCount = 0;
    final deletedImageIds = <String>{..._deletedImageIdsCache};

    // Keep entries from modifying shared index concurrently cleanly
    await _runBounded(
      activeEntries,
      concurrency: subset != null && subset.length <= 2 ? 2 : 4,
      task: (entry) async {
        final existingImgs = await repo.getImagesForEntry(entry.id);
        final healedDoc = NotebookDocumentCodec.healToInFlowDocument(
          entry.contentJson,
          extraImages: existingImgs,
          deletedImageIds: deletedImageIds,
        );
        final healedEntry = healedDoc.changed
            ? entry.copyWith(
                contentJson: healedDoc.contentJson,
                plainText: entry.plainText.trim().isNotEmpty
                    ? entry.plainText
                    : healedDoc.plainText,
              )
            : entry;

        if (healedDoc.changed) {
          await repo.upsertRestoredEntry(healedEntry);
        }

        final entryHash = SyncConflictHelper.computeContentHash(
          entryDateKey: healedEntry.entryDateKey,
          title: healedEntry.title,
          contentJson: healedEntry.contentJson,
          plainText: healedEntry.plainText,
          mood: healedEntry.mood,
          showMarginLine: healedEntry.showMarginLine,
        );

        final entryImages = await _collectEntryImages(
          repo: repo,
          userId: userId,
          entry: healedEntry,
        );

        final idxEntry = _indexByDate.putIfAbsent(
          healedEntry.entryDateKey,
          () => _DriveDateIndexEntry(),
        );

        // Incremental skip when backing up everything and nothing changed on Drive
        final allImagesPresentOnDrive = entryImages.every((im) {
          final remoteImg = idxEntry.imageFiles[im.id];
          return remoteImg != null &&
              (remoteImg.name.toLowerCase().endsWith('.webp') ||
                  im.uploadStatus == ImageUploadStatus.uploaded);
        });
        if (subset == null &&
            !forceUploadUnchanged &&
            idxEntry.txtFileId != null &&
            idxEntry.contentHash == entryHash &&
            allImagesPresentOnDrive) {
          completedCount++;
          onProgress?.call(completedCount, totalCount);
          return;
        }

        final dateFolderId = _cachedDateFolderIds[healedEntry.entryDateKey] ??=
            await _findOrCreateFolder(
          token: token,
          name: healedEntry.entryDateKey,
          parentId: entriesId,
        );

        final hydratedRefs = <DriveTxtImageRef>[];
        if (entryImages.isNotEmpty) {
          final imagesFolderId =
              _cachedDateImagesFolderIds[healedEntry.entryDateKey] ??=
                  await _findOrCreateFolder(
            token: token,
            name: 'images',
            parentId: dateFolderId,
          );

          // Ensure existing remote image list for this date is warm before skipping
          if (idxEntry.imageFiles.isEmpty) {
            final existingRemoteImgs = await _listChildren(
              token: token,
              parentId: imagesFolderId,
            );
            for (final rf in existingRemoteImgs) {
              final dot = rf.name.lastIndexOf('.');
              if (dot > 0) {
                idxEntry.imageFiles[rf.name.substring(0, dot)] = rf;
              }
              _cachedFileByParentAndName['$imagesFolderId/${rf.name}'] = rf;
            }
          }

          await _runBounded(
            entryImages,
            concurrency: 4,
            task: (img) async {
              final existingRemote = idxEntry.imageFiles[img.id];
              final rawBytes = await repo.resolveImageBytes(img);
              if (rawBytes == null || rawBytes.isEmpty) return;

              final webpBytes = await ChartMediaCompressor.compressChartScreenshot(
                rawBytes,
                maxDimension: ChartMediaCompressor.defaultMaxDimension,
                quality: ChartMediaCompressor.defaultWebpQuality,
                skipIfAlreadyCompactWebp: true,
              );
              final fmt = ChartMediaCompressor.detectImageFormat(webpBytes);
              final driveFileName = '${img.id}.${fmt.extension}';

              final alreadyRemoteMatch = existingRemote != null &&
                  existingRemote.name == driveFileName &&
                  (ChartMediaCompressor.isWebp(webpBytes) ||
                      img.uploadStatus == ImageUploadStatus.uploaded) &&
                  !forceUploadUnchanged;

              if (!alreadyRemoteMatch) {
                final uploadedRef = await _upsertMultipartFile(
                  token: token,
                  name: driveFileName,
                  parentId: imagesFolderId,
                  mimeType: fmt.mimeType,
                  bytes: webpBytes,
                  knownFileId: existingRemote?.id,
                );
                idxEntry.imageFiles[img.id] = uploadedRef;
                uploadedImageCount++;
              }

              final dims = ChartMediaCompressor.detectImageDimensions(webpBytes);
              final uploadedImg = img.copyWith(
                entryId: healedEntry.id,
                storagePath: '$userId/${healedEntry.id}/${img.id}.${fmt.extension}',
                localBytes: webpBytes,
                width: dims?.width ?? img.width,
                height: dims?.height ?? img.height,
                uploadStatus: ImageUploadStatus.uploaded,
                clearError: true,
              );
              await repo.upsertRestoredImage(uploadedImg);
              final w = uploadedImg.displayWidth ?? 360.0;
              hydratedRefs.add(
                DriveTxtImageRef(
                  id: uploadedImg.id,
                  path: 'images/${uploadedImg.id}.${fmt.extension}',
                  preset: NotebookDocumentCodec.sizePresetFromWidth(w),
                  width: w,
                ),
              );
            },
          );
        }

        final txtContent = DriveTxtCodec.serializeEntry(
          healedEntry,
          extraImages: hydratedRefs,
        );
        final txtRef = await _upsertMultipartFile(
          token: token,
          name: _entryTxtFilename,
          parentId: dateFolderId,
          mimeType: 'text/plain; charset=utf-8',
          bytes: Uint8List.fromList(utf8.encode(txtContent)),
          knownFileId: idxEntry.txtFileId,
        );

        idxEntry.txtFileId = txtRef.id;
        idxEntry.modifiedTime = txtRef.modifiedTime;
        idxEntry.contentHash = entryHash;

        // Mark local synced baseline cleanly
        if (healedEntry.syncStatus == EntrySyncStatus.pendingUpsert) {
          await repo.upsertRestoredEntry(
            healedEntry.copyWith(
              baseUpdatedAt: healedEntry.updatedAt,
              syncStatus: EntrySyncStatus.synced,
              clearConflict: true,
            ),
          );
        }

        uploadedEntryCount++;
        completedCount++;
        onProgress?.call(completedCount, totalCount);
      },
    );

    final completedAt = DateTime.now().toUtc();
    await _saveIndexToDriveAndCache(
      token: token,
      rootId: rootId,
      repo: repo,
      userId: userId,
      tags: allTags,
      deletedEntryIds: _deletedEntryIdsCache.toList(),
      deletedImageIds: _deletedImageIdsCache.toList(),
      completedAt: completedAt,
    );

    return DriveBackupSummary(
      backedUpEntries: uploadedEntryCount,
      uploadedImages: uploadedImageCount,
      completedAt: completedAt,
    );
  }

  // --------------------------------------------------------------------------
  // Non-Destructive Incremental Restore + Legacy Auto-Migrator
  // --------------------------------------------------------------------------

  Future<DriveRestoreSummary> restoreFromDrive({
    required JournalRepository repo,
    required String userId,
    RestoreConflictStrategy strategy = RestoreConflictStrategy.skipExisting,
    bool updateIfRemoteNewer = false,
    bool interactiveAuthIfNeeded = true,
    bool autoMigrateLegacy = true,
  }) async {
    final token = await _auth.obtainAccessToken(
      interactive: interactiveAuthIfNeeded,
    );

    // Clear stale local-v1 conflicts first (empty vs content, etc.)
    await repo.autoHealEntriesAndConflicts(userId);

    final rootFolder = await _findChildByName(
      token: token,
      name: _rootFolderName,
      mimeType: _folderMimeType,
    );
    if (rootFolder == null) {
      return const DriveRestoreSummary(
        restoredEntries: 0,
        restoredImages: 0,
        skippedExisting: 0,
        markedForReview: 0,
      );
    }
    _cachedRootId = rootFolder.id;

    var restoredEntries = 0;
    var restoredImages = 0;
    var skippedExisting = 0;
    var markedForReview = 0;

    final deletedImageIds = <String>{};
    final deletedEntryIds = <String>{};
    final remoteTags = <BackedUpTag>[];

    // Load cached local index first, then inspect root children in one pass
    await _loadLocalIndexPref(repo: repo, userId: userId);
    final rootChildren = await _listChildren(
      token: token,
      parentId: rootFolder.id,
    );

    _DriveFileRef? indexV2File;
    _DriveFileRef? manifestV1File;
    _DriveFileRef? entriesFolder;
    _DriveFileRef? legacyImagesFolder;
    final legacyYearFolders = <_DriveFileRef>[];

    for (final child in rootChildren) {
      _cachedFileByParentAndName['${rootFolder.id}/${child.name}'] = child;
      if (child.mimeType == _folderMimeType) {
        if (child.name == _entriesFolderName) {
          entriesFolder = child;
          _cachedEntriesId = child.id;
        } else if (child.name == 'images') {
          legacyImagesFolder = child;
        } else if (RegExp(r'^\d{4}$').hasMatch(child.name)) {
          legacyYearFolders.add(child);
        }
      } else if (child.name == _indexV2Filename) {
        indexV2File = child;
      } else if (child.name == _legacyManifestFilename) {
        manifestV1File = child;
      }
    }

    if (indexV2File != null) {
      try {
        final rawIdx = await _downloadTextFile(token: token, fileId: indexV2File.id);
        final decoded = jsonDecode(rawIdx);
        if (decoded is Map<String, dynamic>) {
          _mergeDecodedIndex(decoded, remoteTags, deletedEntryIds, deletedImageIds);
          _indexLoadedFromDrive = true;
        }
      } catch (_) {}
    }

    if (manifestV1File != null) {
      try {
        final rawManifest =
            await _downloadTextFile(token: token, fileId: manifestV1File.id);
        final decodedManifest = jsonDecode(rawManifest);
        if (decodedManifest is Map) {
          if (decodedManifest['deletedImageIds'] is List) {
            for (final id in decodedManifest['deletedImageIds'] as List) {
              deletedImageIds.add(id.toString());
            }
          }
          if (decodedManifest['deletedEntryIds'] is List) {
            for (final id in decodedManifest['deletedEntryIds'] as List) {
              deletedEntryIds.add(id.toString());
            }
          }
          if (decodedManifest['tags'] is List) {
            for (final rt in decodedManifest['tags'] as List) {
              if (rt is Map && rt['name'] is String) {
                remoteTags.add(
                  BackedUpTag(
                    id: (rt['id'] as String?) ?? rt['name'].toString(),
                    name: rt['name'] as String,
                    colorHex:
                        (rt['colorHex'] ?? rt['color'] ?? '#704628').toString(),
                  ),
                );
              }
            }
          }
        }
      } catch (_) {}
    }

    final remoteImageMap = <String, _DriveFileRef>{};
    final dateImageRefsByDate = <String, List<_DriveFileRef>>{};
    final v2DatesPresent = <String>{};
    final parsedByDate = <String, ParsedEntryBackup>{};
    final localEntries = await repo.getAllEntries(userId);
    final localByDate = {for (final e in localEntries) e.entryDateKey: e};
    final allLocalImages = await repo.getAllImages(userId);
    final localImageIdsWithBytes = <String>{
      for (final im in allLocalImages)
        if (im.deletedAt == null &&
            ((im.localBytes != null && im.localBytes!.isNotEmpty) ||
                im.storagePath.startsWith('disk:')))
          im.id,
    };

    if (legacyImagesFolder != null) {
      final rootImgs = await _listChildren(
        token: token,
        parentId: legacyImagesFolder.id,
      );
      for (final rf in rootImgs) {
        remoteImageMap[rf.name] = rf;
      }
    }

    // 1. Scan fast V2 structure: Candlebook/entries/YYYY-MM-DD/entry.txt + images/*.webp
    if (entriesFolder != null) {
      final dateFolders = await _listChildren(
        token: token,
        parentId: entriesFolder.id,
        mimeTypeFilter: _folderMimeType,
      );

      final v2Targets = dateFolders
          .where((df) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(df.name))
          .toList();

      for (final df in v2Targets) {
        _cachedDateFolderIds[df.name] = df.id;
      }

      await _runBounded(
        v2Targets,
        concurrency: 5,
        task: (dateFolder) async {
          final dateKey = dateFolder.name;
          final dateChildren = await _listChildren(
            token: token,
            parentId: dateFolder.id,
          );
          _DriveFileRef? txtFile;
          _DriveFileRef? imgSubfolder;

          for (final dc in dateChildren) {
            _cachedFileByParentAndName['${dateFolder.id}/${dc.name}'] = dc;
            if (dc.mimeType == _folderMimeType && dc.name == 'images') {
              imgSubfolder = dc;
              _cachedDateImagesFolderIds[dateKey] = dc.id;
            } else if (dc.mimeType != _folderMimeType &&
                dc.name == _entryTxtFilename) {
              txtFile = dc;
            } else if (dc.mimeType != _folderMimeType &&
                RegExp(r'\.(webp|png|jpe?g)$', caseSensitive: false)
                    .hasMatch(dc.name)) {
              remoteImageMap[dc.name] = dc;
              dateImageRefsByDate.putIfAbsent(dateKey, () => []).add(dc);
            }
          }

          if (imgSubfolder != null) {
            final imgFiles = await _listChildren(
              token: token,
              parentId: imgSubfolder.id,
            );
            final idxEntry = _indexByDate.putIfAbsent(
              dateKey,
              () => _DriveDateIndexEntry(),
            );
            for (final rf in imgFiles) {
              _cachedFileByParentAndName['${imgSubfolder.id}/${rf.name}'] = rf;
              remoteImageMap[rf.name] = rf;
              final dot = rf.name.lastIndexOf('.');
              if (dot > 0) {
                idxEntry.imageFiles[rf.name.substring(0, dot)] = rf;
              }
              if (RegExp(r'\.(webp|png|jpe?g)$', caseSensitive: false)
                  .hasMatch(rf.name)) {
                dateImageRefsByDate.putIfAbsent(dateKey, () => []).add(rf);
              }
            }
          }

          if (txtFile != null) {
            v2DatesPresent.add(dateKey);
            final idxEntry = _indexByDate.putIfAbsent(
              dateKey,
              () => _DriveDateIndexEntry(),
            );
            final localMatch = localByDate[dateKey];
            final sameModifiedTime = idxEntry.modifiedTime != null &&
                txtFile.modifiedTime != null &&
                idxEntry.modifiedTime == txtFile.modifiedTime;
            final localImageIds = localMatch != null
                ? NotebookDocumentCodec.extractAllImageIds(localMatch.contentJson)
                : const <String>[];
            final hasAllImagesLocally = localImageIds.every(
              (id) => localImageIdsWithBytes.contains(id) ||
                  deletedImageIds.contains(id),
            );
            final dateFolderHasMissingLocalImgs =
                (dateImageRefsByDate[dateKey] ?? const []).any((rf) {
              final dot = rf.name.lastIndexOf('.');
              if (dot <= 0) return false;
              final id = rf.name.substring(0, dot);
              return !deletedImageIds.contains(id) &&
                  !localImageIdsWithBytes.contains(id);
            });

            // Fast incremental skip if local matches unmodified Drive file
            final localMatchHash = localMatch == null
                ? null
                : SyncConflictHelper.computeContentHash(
                    entryDateKey: localMatch.entryDateKey,
                    title: localMatch.title,
                    contentJson: localMatch.contentJson,
                    plainText: localMatch.plainText,
                    mood: localMatch.mood,
                    showMarginLine: localMatch.showMarginLine,
                  );
            final hasLocalUnpushedEdits = localMatch != null &&
                (localMatch.syncStatus != EntrySyncStatus.synced ||
                    localMatch.baseUpdatedAt == null ||
                    localMatch.updatedAt.isAfter(localMatch.baseUpdatedAt!) ||
                    (idxEntry.contentHash != null &&
                        idxEntry.contentHash != localMatchHash));
            if (strategy == RestoreConflictStrategy.skipExisting &&
                sameModifiedTime &&
                localMatch != null &&
                !hasLocalUnpushedEdits &&
                !localMatch.hasConflict &&
                hasAllImagesLocally &&
                !dateFolderHasMissingLocalImgs) {
              skippedExisting++;
              return;
            }

            idxEntry.txtFileId = txtFile.id;
            idxEntry.modifiedTime = txtFile.modifiedTime;

            final rawTxt = await _downloadTextFile(
              token: token,
              fileId: txtFile.id,
            );
            final fallbackTs = txtFile.modifiedTime != null
                ? DateTime.tryParse(txtFile.modifiedTime!)?.toUtc()
                : null;
            final parsedTxt = DriveTxtCodec.parseEntry(
              rawTxt,
              fallbackDateKey: dateKey,
              fallbackModifiedUtc: fallbackTs,
            );
            if (parsedTxt != null) {
              idxEntry.contentHash = parsedTxt.contentHash;
              parsedByDate[parsedTxt.entryDateKey] = ParsedEntryBackup(
                entryDateKey: parsedTxt.entryDateKey,
                title: parsedTxt.title,
                contentJson: parsedTxt.contentJson,
                plainText: parsedTxt.plainText,
                mood: parsedTxt.mood,
                showMarginLine: parsedTxt.showMarginLine,
                createdAt: parsedTxt.createdAtUtc,
                updatedAt: parsedTxt.updatedAtUtc,
                tags: const [],
                tagIds: parsedTxt.tagIds,
                contentHash: parsedTxt.contentHash,
                images: parsedTxt.images
                    .map(
                      (im) => BackedUpImageMeta(
                        id: im.id,
                        driveFileName: '${im.id}.webp',
                        originalFilename: '${im.id}.webp',
                        width: 0,
                        height: 0,
                        displayWidth: im.width,
                      ),
                    )
                    .toList(),
              );
            }
          }
        },
      );
    }

    // 2. Non-destructive Legacy Reader: Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>/
    // Scans legacy year folders in parallel so existing Dec 4 / Dec 7 / Dec 8
    // backups are ALWAYS found and seamlessly migrated into V2.
    if (legacyYearFolders.isNotEmpty) {
      final monthFolders = <_DriveFileRef>[];
      await _runBounded(
        legacyYearFolders,
        concurrency: 4,
        task: (yf) async {
          final months = await _listChildren(
            token: token,
            parentId: yf.id,
            mimeTypeFilter: _folderMimeType,
          );
          monthFolders.addAll(months);
        },
      );

      await _runBounded(
        monthFolders,
        concurrency: 5,
        task: (monthFolder) async {
          final children = await _listChildren(
            token: token,
            parentId: monthFolder.id,
          );

          final monthImagesFolder = children
              .where((c) => c.mimeType == _folderMimeType && c.name == 'images')
              .firstOrNull;
          if (monthImagesFolder != null) {
            final remoteImageFiles = await _listChildren(
              token: token,
              parentId: monthImagesFolder.id,
            );
            for (final rf in remoteImageFiles) {
              remoteImageMap.putIfAbsent(rf.name, () => rf);
            }
          }

          final dateFolders = children.where(
            (c) =>
                c.mimeType == _folderMimeType &&
                RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(c.name),
          );

          for (final dateFolder in dateFolders) {
            final dateKey = dateFolder.name;
            // Skip downloading already-migrated unchanged legacy dates if V2 has real prose
            final idxEntry = _indexByDate[dateKey];
            final v2Parsed = parsedByDate[dateKey];
            final localExisting = localByDate[dateKey];
            final hasNonEmptyNonLegacy =
                (v2Parsed != null &&
                    (v2Parsed.plainText.trim().isNotEmpty ||
                        v2Parsed.title.trim().isNotEmpty)) ||
                (v2Parsed == null &&
                    localExisting != null &&
                    (localExisting.plainText.trim().isNotEmpty ||
                        localExisting.title.trim().isNotEmpty));
            if (v2DatesPresent.contains(dateKey) &&
                idxEntry?.migratedFromLegacy == true &&
                hasNonEmptyNonLegacy) {
              continue;
            }

            final dateChildren = await _listChildren(
              token: token,
              parentId: dateFolder.id,
            );
            final dateImagesFolder = dateChildren
                .where(
                  (c) => c.mimeType == _folderMimeType && c.name == 'images',
                )
                .firstOrNull;
            if (dateImagesFolder != null) {
              final dateImageFiles = await _listChildren(
                token: token,
                parentId: dateImagesFolder.id,
              );
              for (final rf in dateImageFiles) {
                remoteImageMap.putIfAbsent(rf.name, () => rf);
                if (RegExp(r'\.(webp|png|jpe?g)$', caseSensitive: false)
                    .hasMatch(rf.name)) {
                  dateImageRefsByDate
                      .putIfAbsent(dateKey, () => [])
                      .add(rf);
                }
              }
            }
            for (final dc in dateChildren) {
              if (dc.mimeType != _folderMimeType &&
                  RegExp(r'\.(webp|png|jpe?g)$', caseSensitive: false)
                      .hasMatch(dc.name)) {
                remoteImageMap.putIfAbsent(dc.name, () => dc);
                dateImageRefsByDate.putIfAbsent(dateKey, () => []).add(dc);
              }
            }

            for (final file in dateChildren.where(
              (c) =>
                  c.mimeType != _folderMimeType &&
                  c.name.endsWith('.candlebook.v1.json'),
            )) {
              final rawJson =
                  await _downloadTextFile(token: token, fileId: file.id);
              final parsed = CandlebookBackupCodec.parseSingleEntry(rawJson);
              parsedByDate[parsed.entryDateKey] = _preferRicherParsedBackup(
                parsedByDate[parsed.entryDateKey],
                parsed,
              );
            }
          }

          // Legacy flat month files: Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>.candlebook.v1.json
          for (final file in children.where(
            (c) =>
                c.mimeType != _folderMimeType &&
                c.name.endsWith('.candlebook.v1.json'),
          )) {
            final dateGuess = file.name.substring(0, 10);
            final v2Parsed = parsedByDate[dateGuess];
            final localExisting = localByDate[dateGuess];
            final hasNonEmptyNonLegacy =
                (v2Parsed != null &&
                    (v2Parsed.plainText.trim().isNotEmpty ||
                        v2Parsed.title.trim().isNotEmpty)) ||
                (v2Parsed == null &&
                    localExisting != null &&
                    (localExisting.plainText.trim().isNotEmpty ||
                        localExisting.title.trim().isNotEmpty));
            if (v2DatesPresent.contains(dateGuess) &&
                _indexByDate[dateGuess]?.migratedFromLegacy == true &&
                hasNonEmptyNonLegacy) {
              continue;
            }
            final rawJson =
                await _downloadTextFile(token: token, fileId: file.id);
            final parsed = CandlebookBackupCodec.parseSingleEntry(rawJson);
            parsedByDate[parsed.entryDateKey] = _preferRicherParsedBackup(
              parsedByDate[parsed.entryDateKey],
              parsed,
            );
          }
        },
      );
    }

    // Restore remote tags cleanly
    for (final tagMeta in remoteTags) {
      if (tagMeta.name.trim().isEmpty) continue;
      await repo.createOrGetTag(
        userId: userId,
        name: tagMeta.name,
        colorHex: tagMeta.colorHex,
      );
    }

    final datesNeedingV2Migration = <JournalEntry>[];

    // 3. Reconcile & heal every downloaded entry non-destructively
    for (final parsed in parsedByDate.values) {
      if (deletedEntryIds.contains(parsed.entryDateKey)) continue;

      final resolvedTagIds = <String>[...parsed.tagIds];
      for (final tagMeta in parsed.tags) {
        final localTag = await repo.createOrGetTag(
          userId: userId,
          name: tagMeta.name,
          colorHex: tagMeta.colorHex,
        );
        if (!resolvedTagIds.contains(localTag.id)) {
          resolvedTagIds.add(localTag.id);
        }
      }

      final existing = await repo.getEntryByDate(
        userId,
        JournalDateUtils.fromDateKey(parsed.entryDateKey),
      );
      final targetEntryId = existing?.id ?? _uuid.v4();

      // Merge explicit metadata + any orphaned image files found in Drive folder
      final combinedMeta = <String, BackedUpImageMeta>{
        for (final m in parsed.images) m.id: m,
      };
      for (final rf in dateImageRefsByDate[parsed.entryDateKey] ?? const []) {
        final dot = rf.name.lastIndexOf('.');
        if (dot <= 0) continue;
        final imgId = rf.name.substring(0, dot);
        if (deletedImageIds.contains(imgId)) continue;
        combinedMeta.putIfAbsent(
          imgId,
          () => BackedUpImageMeta(
            id: imgId,
            driveFileName: rf.name,
            originalFilename: rf.name,
            width: 0,
            height: 0,
            displayWidth: 360.0,
          ),
        );
      }

      // Download missing image binaries in parallel
      final restoredImageItems = <JournalImageRecord>[];
      await _runBounded(
        combinedMeta.values.where((m) => !deletedImageIds.contains(m.id)),
        concurrency: 4,
        task: (imgMeta) async {
          final existingImg = await repo.getImageById(imgMeta.id);
          Uint8List? bytes = existingImg != null
              ? await repo.resolveImageBytes(existingImg)
              : null;
          if (bytes == null || bytes.isEmpty) {
            final remoteRef = _resolveRemoteImageRef(remoteImageMap, imgMeta);
            if (remoteRef != null) {
              bytes = await _downloadBinaryFile(
                token: token,
                fileId: remoteRef.id,
              );
            } else if (imgMeta.inlineBase64 != null) {
              bytes = base64Decode(imgMeta.inlineBase64!);
            }
          }
          if (bytes != null && bytes.isNotEmpty) {
            final fmt = ChartMediaCompressor.detectImageFormat(bytes);
            final dims = ChartMediaCompressor.detectImageDimensions(bytes);
            final savedRec = JournalImageRecord(
              id: imgMeta.id,
              userId: userId,
              entryId: targetEntryId,
              storagePath:
                  '$userId/$targetEntryId/${imgMeta.id}.${fmt.extension}',
              localBytes: bytes,
              originalFilename:
                  imgMeta.originalFilename ?? 'chart_crop.${fmt.extension}',
              width: dims?.width ?? imgMeta.width,
              height: dims?.height ?? imgMeta.height,
              displayWidth: imgMeta.displayWidth ?? 360.0,
              uploadStatus: ImageUploadStatus.uploaded,
              createdAt: parsed.createdAt,
            );
            await repo.upsertRestoredImage(savedRec);
            restoredImageItems.add(savedRec);
            restoredImages++;
          }
        },
      );

      // Heal remote document so any legacy canvasImages or orphaned date images
      // are locked cleanly in-flow without ever deleting any screenshot.
      final healedRemote = NotebookDocumentCodec.healToInFlowDocument(
        parsed.contentJson,
        extraImages: restoredImageItems,
        deletedImageIds: deletedImageIds,
      );
      final remotePlain = parsed.plainText.trim().isNotEmpty
          ? parsed.plainText
          : healedRemote.plainText;

      final needsLegacyMigration = autoMigrateLegacy &&
          (!v2DatesPresent.contains(parsed.entryDateKey) ||
              restoredImageItems.any(
                (r) => !r.storagePath.toLowerCase().endsWith('.webp'),
              ));

      if (existing == null) {
        final saved = await repo.upsertRestoredEntry(
          JournalEntry(
            id: targetEntryId,
            userId: userId,
            entryDateKey: parsed.entryDateKey,
            title: parsed.title,
            contentJson: healedRemote.contentJson,
            plainText: remotePlain,
            mood: parsed.mood,
            showMarginLine: parsed.showMarginLine,
            tagIds: resolvedTagIds,
            createdAt: parsed.createdAt,
            updatedAt: parsed.updatedAt,
            baseUpdatedAt: parsed.updatedAt,
            syncStatus: EntrySyncStatus.synced,
          ),
        );
        if (needsLegacyMigration) datesNeedingV2Migration.add(saved);
        restoredEntries++;
        continue;
      }

      final existingImagesLocal = await repo.getImagesForEntry(existing.id);
      final healedLocal = NotebookDocumentCodec.healToInFlowDocument(
        existing.contentJson,
        extraImages: [...existingImagesLocal, ...restoredImageItems],
        deletedImageIds: deletedImageIds,
      );

      final idxEntryForDate = _indexByDate[existing.entryDateKey];
      final localHashNow = SyncConflictHelper.computeContentHash(
        entryDateKey: existing.entryDateKey,
        title: existing.title,
        contentJson: healedLocal.contentJson,
        plainText: existing.plainText.trim().isNotEmpty
            ? existing.plainText
            : healedLocal.plainText,
        mood: existing.mood,
        showMarginLine: existing.showMarginLine,
      );
      final localHasUnpushedEdits =
          existing.syncStatus == EntrySyncStatus.pendingUpsert ||
              existing.syncStatus == EntrySyncStatus.conflict ||
              existing.baseUpdatedAt == null ||
              existing.updatedAt.isAfter(existing.baseUpdatedAt!) ||
              (idxEntryForDate?.contentHash != null &&
                  idxEntryForDate!.contentHash != localHashNow);
      final outcome = SyncConflictHelper.evaluateMerge(
        entryDateKey: existing.entryDateKey,
        localTitle: existing.title,
        localContentJson: healedLocal.contentJson,
        localPlainText: existing.plainText.trim().isNotEmpty
            ? existing.plainText
            : healedLocal.plainText,
        localMood: existing.mood,
        localMargin: existing.showMarginLine,
        localUpdatedAt: existing.updatedAt,
        localBaseUpdatedAt: existing.baseUpdatedAt,
        localHasPendingEdits: localHasUnpushedEdits,
        remoteTitle: parsed.title,
        remoteContentJson: healedRemote.contentJson,
        remotePlainText: remotePlain,
        remoteMood: parsed.mood,
        remoteMargin: parsed.showMarginLine,
        remoteUpdatedAt: parsed.updatedAt,
        flagDivergentWhenBothNonEmpty:
            strategy == RestoreConflictStrategy.preserveLocalMarkConflict,
      );

      if (outcome == SyncMergeOutcome.identical) {
        if (healedLocal.changed || existing.hasConflict) {
          await repo.upsertRestoredEntry(
            existing.copyWith(
              contentJson: healedLocal.contentJson,
              plainText: existing.plainText.trim().isNotEmpty
                  ? existing.plainText
                  : healedLocal.plainText,
              tagIds: resolvedTagIds.isEmpty ? existing.tagIds : resolvedTagIds,
              baseUpdatedAt: parsed.updatedAt,
              clearConflict: true,
              syncStatus: EntrySyncStatus.synced,
            ),
          );
        }
        if (needsLegacyMigration) datesNeedingV2Migration.add(existing);
        skippedExisting++;
        continue;
      }

      if (outcome == SyncMergeOutcome.adoptRemote ||
          (outcome == SyncMergeOutcome.conflict &&
              updateIfRemoteNewer &&
              existing.syncStatus == EntrySyncStatus.synced &&
              parsed.updatedAt.isAfter(existing.updatedAt))) {
        final saved = await repo.upsertRestoredEntry(
          existing.copyWith(
            title: parsed.title,
            contentJson: healedRemote.contentJson,
            plainText: remotePlain,
            mood: parsed.mood,
            clearMood: parsed.mood == null,
            showMarginLine: parsed.showMarginLine,
            tagIds: resolvedTagIds.isEmpty ? existing.tagIds : resolvedTagIds,
            updatedAt: parsed.updatedAt,
            baseUpdatedAt: parsed.updatedAt,
            clearConflict: true,
            syncStatus: EntrySyncStatus.synced,
          ),
        );
        if (needsLegacyMigration) datesNeedingV2Migration.add(saved);
        restoredEntries++;
        continue;
      }

      if (outcome == SyncMergeOutcome.keepLocal) {
        if (healedLocal.changed || existing.hasConflict) {
          await repo.upsertRestoredEntry(
            existing.copyWith(
              contentJson: healedLocal.contentJson,
              clearConflict: true,
              baseUpdatedAt: parsed.updatedAt,
              syncStatus: EntrySyncStatus.pendingUpsert,
            ),
          );
        }
        skippedExisting++;
        continue;
      }

      // Genuine dual non-empty divergence: never silently overwrite either device.
      if (strategy == RestoreConflictStrategy.skipExisting) {
        skippedExisting++;
        continue;
      }

      final remoteConflict = ConflictRemoteVersion(
        title: parsed.title,
        contentJson: healedRemote.contentJson,
        plainText: remotePlain,
        updatedAt: parsed.updatedAt,
        mood: parsed.mood,
        showMarginLine: parsed.showMarginLine,
        tagIds: resolvedTagIds,
      );
      await repo.upsertRestoredEntry(
        existing.copyWith(
          syncStatus: EntrySyncStatus.conflict,
          conflictPayloadJson: jsonEncode(remoteConflict.toJson()),
        ),
      );
      markedForReview++;
    }

    // 4. Non-destructive background migration of legacy entries into V2 `.txt` + `.webp`
    if (autoMigrateLegacy && datesNeedingV2Migration.isNotEmpty) {
      try {
        await backupEntries(
          repo: repo,
          userId: userId,
          subset: datesNeedingV2Migration,
          interactiveAuthIfNeeded: false,
        );
        for (final m in datesNeedingV2Migration) {
          final idx = _indexByDate[m.entryDateKey];
          if (idx != null) idx.migratedFromLegacy = true;
        }
      } catch (_) {
        // Non-fatal: legacy files remain untouched and migration retries next sync.
      }
    }

    await _saveLocalIndexPref(repo: repo, userId: userId);

    return DriveRestoreSummary(
      restoredEntries: restoredEntries,
      restoredImages: restoredImages,
      skippedExisting: skippedExisting,
      markedForReview: markedForReview,
    );
  }

  // --------------------------------------------------------------------------
  // Index Manifest Helpers
  // --------------------------------------------------------------------------

  Future<void> _loadLocalIndexPref({
    required JournalRepository repo,
    required String userId,
  }) async {
    try {
      final raw = await repo.getPreference('$_localIndexPrefPrefix$userId');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final entries = decoded['entries'];
        if (entries is Map<String, dynamic>) {
          entries.forEach((k, v) {
            if (v is Map<String, dynamic>) {
              _indexByDate.putIfAbsent(k, () => _DriveDateIndexEntry.fromJson(v));
            }
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _saveLocalIndexPref({
    required JournalRepository repo,
    required String userId,
  }) async {
    try {
      final encoded = jsonEncode({
        'entries': {
          for (final e in _indexByDate.entries) e.key: e.value.toJson(),
        },
      });
      await repo.setPreference('$_localIndexPrefPrefix$userId', encoded);
    } catch (_) {}
  }

  Future<void> _loadIndexFromDriveOrCache({
    required String token,
    required String rootId,
    required JournalRepository repo,
    required String userId,
  }) async {
    await _loadLocalIndexPref(repo: repo, userId: userId);
    final idxFile = await _findChildByName(
      token: token,
      name: _indexV2Filename,
      parentId: rootId,
    );
    if (idxFile != null) {
      try {
        final raw = await _downloadTextFile(token: token, fileId: idxFile.id);
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _mergeDecodedIndex(decoded, [], {}, {});
        }
      } catch (_) {}
    }
    _indexLoadedFromDrive = true;
  }

  void _mergeDecodedIndex(
    Map<String, dynamic> decoded,
    List<BackedUpTag> remoteTags,
    Set<String> deletedEntryIds,
    Set<String> deletedImageIds,
  ) {
    final entries = decoded['entries'];
    if (entries is Map<String, dynamic>) {
      entries.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          _indexByDate[k] = _DriveDateIndexEntry.fromJson(v);
        }
      });
    }
    final delE = decoded['deletedEntryIds'];
    if (delE is List) {
      for (final x in delE) {
        final s = x.toString();
        deletedEntryIds.add(s);
        _deletedEntryIdsCache.add(s);
      }
    }
    final delI = decoded['deletedImageIds'];
    if (delI is List) {
      for (final x in delI) {
        final s = x.toString();
        deletedImageIds.add(s);
        _deletedImageIdsCache.add(s);
      }
    }
    final tags = decoded['tags'];
    if (tags is List) {
      for (final t in tags) {
        if (t is Map && t['name'] is String) {
          remoteTags.add(
            BackedUpTag(
              id: (t['id'] as String?) ?? t['name'].toString(),
              name: t['name'] as String,
              colorHex: (t['colorHex'] ?? '#704628').toString(),
            ),
          );
        }
      }
    }
  }

  Future<void> _saveIndexToDriveAndCache({
    required String token,
    required String rootId,
    required JournalRepository repo,
    required String userId,
    required List<JournalTag> tags,
    required List<String> deletedEntryIds,
    required List<String> deletedImageIds,
    required DateTime completedAt,
  }) async {
    final payload = jsonEncode({
      'formatVersion': 2,
      'app': 'candlebook',
      'lastSyncAtUtc': completedAt.toUtc().toIso8601String(),
      'lastSyncAtIst': JournalDateUtils.toIstIsoString(completedAt),
      'tags': tags
          .where((t) => t.deletedAt == null)
          .map((t) => {'id': t.id, 'name': t.name, 'colorHex': t.colorHex})
          .toList(),
      'deletedEntryIds': deletedEntryIds,
      'deletedImageIds': deletedImageIds,
      'entries': {
        for (final e in _indexByDate.entries) e.key: e.value.toJson(),
      },
    });
    final cachedFile =
        _cachedFileByParentAndName['$rootId/$_indexV2Filename'];
    await _upsertMultipartFile(
      token: token,
      name: _indexV2Filename,
      parentId: rootId,
      mimeType: 'application/json',
      bytes: Uint8List.fromList(utf8.encode(payload)),
      knownFileId: cachedFile?.id,
    );
    await _saveLocalIndexPref(repo: repo, userId: userId);
  }

  Future<List<JournalImageRecord>> _collectEntryImages({
    required JournalRepository repo,
    required String userId,
    required JournalEntry entry,
  }) async {
    final byEntryImages = await repo.getImagesForEntry(entry.id);
    final seenImgIds = byEntryImages.map((i) => i.id).toSet();
    final entryImages = <JournalImageRecord>[...byEntryImages];
    final decodedEntry = NotebookDocumentCodec.decode(entry.contentJson);
    for (final ci in decodedEntry.canvasImages) {
      if (seenImgIds.add(ci.imageId)) {
        final byId = await repo.getImageById(ci.imageId);
        if (byId != null && byId.deletedAt == null) entryImages.add(byId);
      }
    }
    for (final ii in NotebookDocumentCodec.extractInlineImages(
      decodedEntry.deltaOps,
    )) {
      if (seenImgIds.add(ii.imageId)) {
        final byId = await repo.getImageById(ii.imageId);
        if (byId != null && byId.deletedAt == null) {
          entryImages.add(byId);
        } else if (ii.bytes != null && ii.bytes!.isNotEmpty) {
          entryImages.add(
            JournalImageRecord(
              id: ii.imageId,
              userId: userId,
              entryId: entry.id,
              storagePath: '$userId/${entry.id}/${ii.imageId}.${ii.extension}',
              localBytes: ii.bytes,
              originalFilename: 'inline_chart.${ii.extension}',
              width: 0,
              height: 0,
              displayWidth: ii.displayWidth ?? 360.0,
              uploadStatus: ImageUploadStatus.pendingUpload,
              createdAt: entry.createdAt,
            ),
          );
        }
      }
    }
    return entryImages;
  }

  // --------------------------------------------------------------------------
  // Self-Contained JSON Archive Export & Import (Data Portability)
  // --------------------------------------------------------------------------

  Future<Uint8List> buildExportArchive({
    required JournalRepository repo,
    required String userId,
  }) async {
    final allTags = await repo.getAllTags(userId);
    final tagById = {for (final t in allTags) t.id: t};
    final entries = await repo.getAllEntries(userId);

    final payloads = <Map<String, dynamic>>[];
    for (final entry in entries) {
      if (entry.isDeleted) continue;
      final resolvedTags = entry.tagIds
          .map((id) => tagById[id])
          .whereType<JournalTag>()
          .toList();
      final images = await _collectEntryImages(
        repo: repo,
        userId: userId,
        entry: entry,
      );
      final hydratedImages = <JournalImageRecord>[];
      for (final img in images) {
        final bytes = await repo.resolveImageBytes(img);
        hydratedImages.add(
          bytes == null ? img : img.copyWith(localBytes: bytes),
        );
      }
      payloads.add(
        CandlebookBackupCodec.entryToJsonMap(
          entry: entry,
          resolvedTags: resolvedTags,
          images: hydratedImages,
          embedImageBytes: true,
        ),
      );
    }

    return CandlebookBackupCodec.encodeArchiveExport(entryPayloads: payloads);
  }

  Future<DriveRestoreSummary> importExportArchive({
    required JournalRepository repo,
    required String userId,
    required Uint8List jsonBytes,
    RestoreConflictStrategy strategy = RestoreConflictStrategy.skipExisting,
  }) async {
    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(jsonBytes));
    } catch (_) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Backup file is not valid JSON.',
      );
    }

    if (decoded is! Map<String, dynamic> ||
        decoded['schema'] != CandlebookBackupCodec.archiveSchema) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Unrecognized Candlebook backup archive format.',
      );
    }

    final rawEntries = (decoded['entries'] as List?) ?? const [];
    var restoredEntries = 0;
    var restoredImages = 0;
    var skippedExisting = 0;
    var markedForReview = 0;

    for (final raw in rawEntries) {
      if (raw is! Map<String, dynamic>) continue;
      final parsed = CandlebookBackupCodec.parseSingleEntry(jsonEncode(raw));
      final resolvedTagIds = <String>[];
      for (final tagMeta in parsed.tags) {
        final localTag = await repo.createOrGetTag(
          userId: userId,
          name: tagMeta.name,
          colorHex: tagMeta.colorHex,
        );
        resolvedTagIds.add(localTag.id);
      }

      final existing = await repo.getEntryByDate(
        userId,
        JournalDateUtils.fromDateKey(parsed.entryDateKey),
      );
      final targetEntryId = existing?.id ?? _uuid.v4();
      final healedDoc = NotebookDocumentCodec.healToInFlowDocument(
        parsed.contentJson,
      );

      if (existing != null) {
        final outcome = SyncConflictHelper.evaluateMerge(
          entryDateKey: existing.entryDateKey,
          localTitle: existing.title,
          localContentJson: existing.contentJson,
          localPlainText: existing.plainText,
          localMood: existing.mood,
          localMargin: existing.showMarginLine,
          localUpdatedAt: existing.updatedAt,
          localBaseUpdatedAt: existing.baseUpdatedAt,
          localHasPendingEdits: true,
          remoteTitle: parsed.title,
          remoteContentJson: healedDoc.contentJson,
          remotePlainText: parsed.plainText,
          remoteMood: parsed.mood,
          remoteMargin: parsed.showMarginLine,
          remoteUpdatedAt: parsed.updatedAt,
          flagDivergentWhenBothNonEmpty: true,
        );
        if (outcome == SyncMergeOutcome.identical ||
            outcome == SyncMergeOutcome.keepLocal ||
            (outcome == SyncMergeOutcome.conflict &&
                strategy == RestoreConflictStrategy.skipExisting)) {
          skippedExisting++;
          continue;
        }
        if (outcome == SyncMergeOutcome.conflict) {
          final conflictPayload = jsonEncode(
            ConflictRemoteVersion(
              title: parsed.title,
              contentJson: healedDoc.contentJson,
              plainText: parsed.plainText,
              updatedAt: parsed.updatedAt,
              mood: parsed.mood,
              showMarginLine: parsed.showMarginLine,
              tagIds: resolvedTagIds,
            ).toJson(),
          );
          await repo.upsertRestoredEntry(
            existing.copyWith(
              syncStatus: EntrySyncStatus.conflict,
              conflictPayloadJson: conflictPayload,
            ),
          );
          markedForReview++;
          continue;
        }
      }

      for (final imgMeta in parsed.images) {
        if (imgMeta.inlineBase64 == null) continue;
        final bytes = base64Decode(imgMeta.inlineBase64!);
        final fmt = ChartMediaCompressor.detectImageFormat(bytes);
        await repo.upsertRestoredImage(
          JournalImageRecord(
            id: imgMeta.id,
            userId: userId,
            entryId: targetEntryId,
            storagePath:
                '$userId/$targetEntryId/${imgMeta.id}.${fmt.extension}',
            localBytes: bytes,
            originalFilename:
                imgMeta.originalFilename ?? 'chart_crop.${fmt.extension}',
            width: imgMeta.width,
            height: imgMeta.height,
            displayWidth: imgMeta.displayWidth,
            uploadStatus: userId == 'local-guest'
                ? ImageUploadStatus.uploaded
                : ImageUploadStatus.pendingUpload,
            createdAt: parsed.createdAt,
          ),
        );
        restoredImages++;
      }

      await repo.upsertRestoredEntry(
        JournalEntry(
          id: targetEntryId,
          userId: userId,
          entryDateKey: parsed.entryDateKey,
          title: parsed.title,
          contentJson: healedDoc.contentJson,
          plainText: parsed.plainText,
          mood: parsed.mood,
          showMarginLine: parsed.showMarginLine,
          tagIds: resolvedTagIds,
          createdAt: parsed.createdAt,
          updatedAt: parsed.updatedAt,
          syncStatus: userId == 'local-guest'
              ? EntrySyncStatus.synced
              : EntrySyncStatus.pendingUpsert,
        ),
      );
      restoredEntries++;
    }

    return DriveRestoreSummary(
      restoredEntries: restoredEntries,
      restoredImages: restoredImages,
      skippedExisting: skippedExisting,
      markedForReview: markedForReview,
    );
  }

  // --------------------------------------------------------------------------
  // Google Drive REST v3 Primitives (with 404 retry & metadata caching)
  // --------------------------------------------------------------------------

  Future<String> _findOrCreateFolder({
    required String token,
    required String name,
    String? parentId,
  }) async {
    final existing = await _findChildByName(
      token: token,
      name: name,
      parentId: parentId,
      mimeType: _folderMimeType,
    );
    if (existing != null) return existing.id;

    final body = jsonEncode({
      'name': name,
      'mimeType': _folderMimeType,
      if (parentId != null) 'parents': [parentId],
    });

    final res = await _send(
      () => _http.post(
        Uri.parse('$_driveFilesEndpoint?fields=id,name,mimeType,modifiedTime'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: body,
      ),
    );
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final id = decoded['id'] as String?;
    if (id == null || id.isEmpty) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.apiError,
        'Google Drive did not return a folder ID.',
      );
    }
    return id;
  }

  Future<_DriveFileRef?> _findChildByName({
    required String token,
    required String name,
    String? parentId,
    String? mimeType,
  }) async {
    final cacheKey = '${parentId ?? 'root'}/$name';
    final cached = _cachedFileByParentAndName[cacheKey];
    if (cached != null) return cached;

    final escapedName = name.replaceAll("'", r"\'");
    final parentClause =
        parentId != null ? " and '$parentId' in parents" : " and 'root' in parents";
    final mimeClause = mimeType != null ? " and mimeType = '$mimeType'" : '';
    final q = "name = '$escapedName' and trashed = false$parentClause$mimeClause";

    final uri = Uri.parse(_driveFilesEndpoint).replace(
      queryParameters: {
        'q': q,
        'spaces': 'drive',
        'fields': 'files(id,name,mimeType,modifiedTime)',
        'pageSize': '1',
      },
    );

    final res = await _send(
      () => _http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final files = (decoded['files'] as List?) ?? const [];
    if (files.isEmpty) return null;
    final first = files.first as Map<String, dynamic>;
    final ref = _DriveFileRef(
      id: first['id'] as String,
      name: first['name'] as String,
      mimeType: (first['mimeType'] as String?) ?? '',
      modifiedTime: first['modifiedTime'] as String?,
    );
    _cachedFileByParentAndName[cacheKey] = ref;
    return ref;
  }

  Future<List<_DriveFileRef>> _listChildren({
    required String token,
    required String parentId,
    String? mimeTypeFilter,
  }) async {
    final mimeClause =
        mimeTypeFilter != null ? " and mimeType = '$mimeTypeFilter'" : '';
    final q = "'$parentId' in parents and trashed = false$mimeClause";
    final refs = <_DriveFileRef>[];
    String? pageToken;

    do {
      final uri = Uri.parse(_driveFilesEndpoint).replace(
        queryParameters: {
          'q': q,
          'spaces': 'drive',
          'fields': 'nextPageToken,files(id,name,mimeType,modifiedTime)',
          'pageSize': '200',
          'pageToken': ?pageToken,
        },
      );
      final res = await _send(
        () => _http.get(
          uri,
          headers: {'Authorization': 'Bearer $token'},
        ),
      );
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final files = (decoded['files'] as List?) ?? const [];
      for (final raw in files) {
        if (raw is Map<String, dynamic>) {
          refs.add(
            _DriveFileRef(
              id: raw['id'] as String,
              name: raw['name'] as String,
              mimeType: (raw['mimeType'] as String?) ?? '',
              modifiedTime: raw['modifiedTime'] as String?,
            ),
          );
        }
      }
      pageToken = decoded['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);

    return refs;
  }

  Future<_DriveFileRef> _upsertMultipartFile({
    required String token,
    required String name,
    required String parentId,
    required String mimeType,
    required Uint8List bytes,
    String? knownFileId,
  }) async {
    var targetFileId = knownFileId;
    if (targetFileId == null) {
      final existing = await _findChildByName(
        token: token,
        name: name,
        parentId: parentId,
      );
      targetFileId = existing?.id;
    }

    Future<_DriveFileRef> uploadWithId(String? patchId) async {
      final metadata = <String, dynamic>{
        'name': name,
        'mimeType': mimeType,
        if (patchId == null) 'parents': [parentId],
      };

      const boundary = 'candlebook_drive_boundary_7f9a21';
      final builder = BytesBuilder()
        ..add(utf8.encode('--$boundary\r\n'))
        ..add(utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'))
        ..add(utf8.encode(jsonEncode(metadata)))
        ..add(utf8.encode('\r\n--$boundary\r\n'))
        ..add(utf8.encode('Content-Type: $mimeType\r\n\r\n'))
        ..add(bytes)
        ..add(utf8.encode('\r\n--$boundary--\r\n'));
      final bodyBytes = builder.takeBytes();

      final headers = {
        'Authorization': 'Bearer $token',
        'Content-Type': 'multipart/related; boundary=$boundary',
      };

      final http.Response res;
      if (patchId != null) {
        res = await _send(
          () => _http.patch(
            Uri.parse(
              '$_driveUploadEndpoint/$patchId?uploadType=multipart&fields=id,name,mimeType,modifiedTime',
            ),
            headers: headers,
            body: bodyBytes,
          ),
        );
      } else {
        res = await _send(
          () => _http.post(
            Uri.parse(
              '$_driveUploadEndpoint?uploadType=multipart&fields=id,name,mimeType,modifiedTime',
            ),
            headers: headers,
            body: bodyBytes,
          ),
        );
      }

      if (res.body.isNotEmpty) {
        try {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic> && decoded['id'] is String) {
            final ref = _DriveFileRef(
              id: decoded['id'] as String,
              name: (decoded['name'] as String?) ?? name,
              mimeType: (decoded['mimeType'] as String?) ?? mimeType,
              modifiedTime: decoded['modifiedTime'] as String?,
            );
            _cachedFileByParentAndName['$parentId/$name'] = ref;
            return ref;
          }
        } catch (_) {}
      }
      return _DriveFileRef(
        id: patchId ?? '',
        name: name,
        mimeType: mimeType,
      );
    }

    try {
      return await uploadWithId(targetFileId);
    } on GoogleDriveException catch (e) {
      if (targetFileId != null && e.statusCode == 404) {
        _cachedFileByParentAndName.remove('$parentId/$name');
        return uploadWithId(null);
      }
      rethrow;
    }
  }

  Future<String> _downloadTextFile({
    required String token,
    required String fileId,
  }) async {
    final bytes = await _downloadBinaryFile(token: token, fileId: fileId);
    return utf8.decode(bytes);
  }

  Future<Uint8List> _downloadBinaryFile({
    required String token,
    required String fileId,
  }) async {
    final res = await _send(
      () => _http.get(
        Uri.parse('$_driveFilesEndpoint/$fileId?alt=media'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    return res.bodyBytes;
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response res;
    try {
      res = await request();
    } catch (e) {
      throw GoogleDriveException(
        GoogleDriveErrorKind.network,
        'Network error reaching Google Drive: $e',
      );
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      return res;
    }

    if (res.statusCode == 401) {
      await _auth.invalidateToken();
      throw const GoogleDriveException(
        GoogleDriveErrorKind.authExpired,
        'Google Drive authorization expired or was revoked. Reconnect Drive to continue.',
        statusCode: 401,
      );
    }

    if (res.statusCode == 403 || res.statusCode == 507) {
      final lower = res.body.toLowerCase();
      if (lower.contains('storagequotaexceeded') ||
          lower.contains('quota')) {
        throw GoogleDriveException(
          GoogleDriveErrorKind.quotaExceeded,
          'Google Drive storage quota or API limit reached. Free up space in Drive and retry.',
          statusCode: res.statusCode,
        );
      }
    }

    throw GoogleDriveException(
      GoogleDriveErrorKind.apiError,
      'Google Drive request failed (${res.statusCode}): ${_extractApiMessage(res.body)}',
      statusCode: res.statusCode,
    );
  }

  Future<Uint8List?> downloadImageById({
    required String imageId,
    bool interactiveAuthIfNeeded = false,
  }) async {
    try {
      final token = await _auth.obtainAccessToken(
        interactive: interactiveAuthIfNeeded,
      );
      for (final idx in _indexByDate.values) {
        final cached = idx.imageFiles[imageId];
        if (cached != null) {
          return await _downloadBinaryFile(token: token, fileId: cached.id);
        }
      }
      final escaped = '$imageId.'.replaceAll("'", r"\'");
      final q = "name contains '$escaped' and trashed = false";
      final uri = Uri.parse(_driveFilesEndpoint).replace(
        queryParameters: {
          'q': q,
          'spaces': 'drive',
          'fields': 'files(id,name,mimeType)',
          'pageSize': '5',
        },
      );
      final res = await _send(
        () => _http.get(
          uri,
          headers: {'Authorization': 'Bearer $token'},
        ),
      );
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final files = (decoded['files'] as List?) ?? const [];
      for (final raw in files) {
        if (raw is Map<String, dynamic>) {
          final name = (raw['name'] as String?) ?? '';
          if (name.startsWith('$imageId.') &&
              RegExp(r'\.(webp|png|jpe?g)$', caseSensitive: false)
                  .hasMatch(name)) {
            return await _downloadBinaryFile(
              token: token,
              fileId: raw['id'] as String,
            );
          }
        }
      }
    } catch (_) {}
    return null;
  }

  _DriveFileRef? _resolveRemoteImageRef(
    Map<String, _DriveFileRef> remoteImageMap,
    BackedUpImageMeta imgMeta,
  ) {
    final direct = remoteImageMap[imgMeta.driveFileName] ??
        remoteImageMap['${imgMeta.id}.webp'] ??
        remoteImageMap['${imgMeta.id}.png'] ??
        remoteImageMap['${imgMeta.id}.jpg'] ??
        remoteImageMap['${imgMeta.id}.jpeg'];
    if (direct != null) return direct;
    final prefix = '${imgMeta.id}.';
    for (final entry in remoteImageMap.entries) {
      if (entry.key.startsWith(prefix)) return entry.value;
    }
    return null;
  }

  String _extractApiMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return err['message'] as String;
        }
      }
    } catch (_) {}
    return body.length > 160 ? body.substring(0, 160) : body;
  }
}
