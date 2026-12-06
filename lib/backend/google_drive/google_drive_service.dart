import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:candlebook/backend/google_drive/google_drive_auth_client.dart';
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/core/utilities/chart_media_compressor.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';

class _DriveFileRef {
  const _DriveFileRef({
    required this.id,
    required this.name,
    required this.mimeType,
  });

  final String id;
  final String name;
  final String mimeType;
}

/// Optional user-controlled Google Drive backup, restore, and archive service.
/// Stores structured JSON + cropped PNG screenshots in `Candlebook/<Year>/<YYYY-MM>/`
/// using least-privilege `drive.file` scope.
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

  final GoogleDriveAuthGateway _auth;
  final http.Client _http;
  final _uuid = const Uuid();

  Future<GoogleDriveAccountInfo> connect() => _auth.connectInteractive();

  Future<void> disconnect() => _auth.disconnect();

  // --------------------------------------------------------------------------
  // Backup to Google Drive
  // --------------------------------------------------------------------------

  Future<DriveBackupSummary> backupEntries({
    required JournalRepository repo,
    required String userId,
    List<JournalEntry>? subset,
    bool interactiveAuthIfNeeded = false,
    void Function(int completed, int total)? onProgress,
  }) async {
    final token = await _auth.obtainAccessToken(
      interactive: interactiveAuthIfNeeded,
    );

    final allTags = await repo.getAllTags(userId);
    final tagById = {for (final t in allTags) t.id: t};
    final activeEntries =
        (subset ?? await repo.getAllEntries(userId)).where((e) => !e.isDeleted).toList();
    final totalCount = activeEntries.length;
    onProgress?.call(0, totalCount);

    final rootId = await _findOrCreateFolder(
      token: token,
      name: _rootFolderName,
    );

    final yearFolderCache = <String, String>{};
    final monthFolderCache = <String, String>{};
    final dateFolderCache = <String, String>{};
    final imagesFolderCache = <String, String>{};

    var uploadedEntryCount = 0;
    var uploadedImageCount = 0;

    for (final entry in activeEntries) {
      final year = entry.entryDateKey.substring(0, 4);
      final month = entry.entryDateKey.substring(0, 7);

      final yearId = yearFolderCache[year] ??= await _findOrCreateFolder(
        token: token,
        name: year,
        parentId: rootId,
      );
      final monthId = monthFolderCache[month] ??= await _findOrCreateFolder(
        token: token,
        name: month,
        parentId: yearId,
      );
      final dateId = dateFolderCache[entry.entryDateKey] ??=
          await _findOrCreateFolder(
        token: token,
        name: entry.entryDateKey,
        parentId: monthId,
      );

      final resolvedTags = entry.tagIds
          .map((id) => tagById[id])
          .whereType<JournalTag>()
          .toList();

      final entryImages = await repo.getImagesForEntry(entry.id);
      final hydratedImages = <JournalImageRecord>[];
      if (entryImages.isNotEmpty) {
        final imagesFolderId = imagesFolderCache[entry.entryDateKey] ??=
            await _findOrCreateFolder(
          token: token,
          name: 'images',
          parentId: dateId,
        );

        for (final img in entryImages) {
          final bytes = await repo.resolveImageBytes(img);
          if (bytes == null || bytes.isEmpty) {
            hydratedImages.add(img);
            continue;
          }
          final fmt = ChartMediaCompressor.detectImageFormat(bytes);
          await _upsertMultipartFile(
            token: token,
            name: '${img.id}.${fmt.extension}',
            parentId: imagesFolderId,
            mimeType: fmt.mimeType,
            bytes: bytes,
          );
          hydratedImages.add(img.copyWith(localBytes: bytes));
          uploadedImageCount++;
        }
      }

      final jsonContent = CandlebookBackupCodec.encodeSingleEntry(
        entry: entry,
        resolvedTags: resolvedTags,
        images: hydratedImages.isEmpty ? entryImages : hydratedImages,
      );

      await _upsertMultipartFile(
        token: token,
        name: '${entry.entryDateKey}.candlebook.v1.json',
        parentId: dateId,
        mimeType: 'application/json',
        bytes: Uint8List.fromList(utf8.encode(jsonContent)),
      );
      uploadedEntryCount++;
      onProgress?.call(uploadedEntryCount, totalCount);
    }

    final completedAt = DateTime.now().toUtc();
    final manifestJson = const JsonEncoder.withIndent('  ').convert({
      'formatVersion': CandlebookBackupCodec.formatVersion,
      'app': 'candlebook',
      'lastBackupAt': completedAt.toIso8601String(),
      'backedUpEntryCount': uploadedEntryCount,
      'uploadedImageCount': uploadedImageCount,
    });

    await _upsertMultipartFile(
      token: token,
      name: 'candlebook-manifest.v1.json',
      parentId: rootId,
      mimeType: 'application/json',
      bytes: Uint8List.fromList(utf8.encode(manifestJson)),
    );

    return DriveBackupSummary(
      backedUpEntries: uploadedEntryCount,
      uploadedImages: uploadedImageCount,
      completedAt: completedAt,
    );
  }

  // --------------------------------------------------------------------------
  // Non-Destructive Restore from Google Drive
  // --------------------------------------------------------------------------

  Future<DriveRestoreSummary> restoreFromDrive({
    required JournalRepository repo,
    required String userId,
    RestoreConflictStrategy strategy = RestoreConflictStrategy.skipExisting,
    bool updateIfRemoteNewer = false,
    bool interactiveAuthIfNeeded = true,
  }) async {
    final token = await _auth.obtainAccessToken(
      interactive: interactiveAuthIfNeeded,
    );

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

    var restoredEntries = 0;
    var restoredImages = 0;
    var skippedExisting = 0;
    var markedForReview = 0;

    final remoteImageMap = <String, _DriveFileRef>{};
    final rootImagesFolder = await _findChildByName(
      token: token,
      name: 'images',
      parentId: rootFolder.id,
      mimeType: _folderMimeType,
    );
    if (rootImagesFolder != null) {
      final rootImages = await _listChildren(
        token: token,
        parentId: rootImagesFolder.id,
      );
      for (final rf in rootImages) {
        remoteImageMap[rf.name] = rf;
      }
    }

    final parsedByDate = <String, ParsedEntryBackup>{};

    final yearFolders = await _listChildren(
      token: token,
      parentId: rootFolder.id,
      mimeTypeFilter: _folderMimeType,
    );

    for (final yearFolder in yearFolders) {
      final monthFolders = await _listChildren(
        token: token,
        parentId: yearFolder.id,
        mimeTypeFilter: _folderMimeType,
      );

      for (final monthFolder in monthFolders) {
        final children = await _listChildren(
          token: token,
          parentId: monthFolder.id,
        );

        final monthImagesFolder = children
            .where(
              (c) => c.mimeType == _folderMimeType && c.name == 'images',
            )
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

        // Date-wise subfolders: Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>/
        final dateFolders = children.where(
          (c) =>
              c.mimeType == _folderMimeType &&
              RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(c.name),
        );
        for (final dateFolder in dateFolders) {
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
              remoteImageMap[rf.name] = rf;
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
            final existingParsed = parsedByDate[parsed.entryDateKey];
            if (existingParsed == null ||
                parsed.updatedAt.isAfter(existingParsed.updatedAt)) {
              parsedByDate[parsed.entryDateKey] = parsed;
            }
          }
        }

        // Legacy flat month files: Candlebook/<YYYY>/<YYYY-MM>/<YYYY-MM-DD>.candlebook.v1.json
        for (final file in children.where(
          (c) =>
              c.mimeType != _folderMimeType &&
              c.name.endsWith('.candlebook.v1.json'),
        )) {
          final rawJson =
              await _downloadTextFile(token: token, fileId: file.id);
          final parsed = CandlebookBackupCodec.parseSingleEntry(rawJson);
          final existingParsed = parsedByDate[parsed.entryDateKey];
          if (existingParsed == null ||
              parsed.updatedAt.isAfter(existingParsed.updatedAt)) {
            parsedByDate[parsed.entryDateKey] = parsed;
          }
        }
      }
    }

    for (final parsed in parsedByDate.values) {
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

      // Always hydrate missing screenshots for this date entry before skipping.
      for (final imgMeta in parsed.images) {
        final existingImg = await repo.getImageById(imgMeta.id);
        Uint8List? bytes = existingImg?.localBytes;
        if (bytes == null || bytes.isEmpty) {
          final remoteRef = remoteImageMap[imgMeta.driveFileName] ??
              remoteImageMap['${imgMeta.id}.webp'] ??
              remoteImageMap['${imgMeta.id}.png'] ??
              remoteImageMap['${imgMeta.id}.jpg'];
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
              uploadStatus: ImageUploadStatus.uploaded,
              createdAt: parsed.createdAt,
            ),
          );
          restoredImages++;
        }
      }

      if (existing != null) {
        final isIdentical = existing.title.trim() == parsed.title.trim() &&
            existing.plainText.trim() == parsed.plainText.trim() &&
            existing.contentJson == parsed.contentJson;

        if (isIdentical) {
          skippedExisting++;
          continue;
        }

        if (updateIfRemoteNewer &&
            existing.syncStatus == EntrySyncStatus.synced &&
            parsed.updatedAt.isAfter(existing.updatedAt)) {
          await repo.upsertRestoredEntry(
            existing.copyWith(
              title: parsed.title,
              contentJson: parsed.contentJson,
              plainText: parsed.plainText,
              mood: parsed.mood,
              showMarginLine: parsed.showMarginLine,
              tagIds: resolvedTagIds.isEmpty ? existing.tagIds : resolvedTagIds,
              updatedAt: parsed.updatedAt,
              syncStatus: EntrySyncStatus.synced,
            ),
          );
          restoredEntries++;
          continue;
        }

        if (strategy == RestoreConflictStrategy.skipExisting) {
          skippedExisting++;
          continue;
        }

        // Preserve local entry intact and surface the Drive version via conflict banner.
        final conflictPayload = jsonEncode({
          'title': parsed.title,
          'contentJson': parsed.contentJson,
          'plainText': parsed.plainText,
          'mood': parsed.mood,
          'updatedAt': parsed.updatedAt.toUtc().toIso8601String(),
        });
        await repo.upsertRestoredEntry(
          existing.copyWith(
            syncStatus: EntrySyncStatus.conflict,
            conflictPayloadJson: conflictPayload,
          ),
        );
        markedForReview++;
        continue;
      }

      await repo.upsertRestoredEntry(
        JournalEntry(
          id: targetEntryId,
          userId: userId,
          entryDateKey: parsed.entryDateKey,
          title: parsed.title,
          contentJson: parsed.contentJson,
          plainText: parsed.plainText,
          mood: parsed.mood,
          showMarginLine: parsed.showMarginLine,
          tagIds: resolvedTagIds,
          createdAt: parsed.createdAt,
          updatedAt: parsed.updatedAt,
          baseUpdatedAt: parsed.updatedAt,
          syncStatus: EntrySyncStatus.synced,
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
      final images = await repo.getImagesForEntry(entry.id);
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
    required String jsonText,
    RestoreConflictStrategy strategy = RestoreConflictStrategy.skipExisting,
  }) async {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (_) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Selected export file is not valid JSON.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Invalid Candlebook backup archive structure.',
      );
    }

    final rawEntries = decoded['entries'] is List
        ? (decoded['entries'] as List)
        : (decoded['schema'] == CandlebookBackupCodec.entrySchema
            ? [decoded]
            : null);

    if (rawEntries == null) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Backup file does not contain Candlebook entries.',
      );
    }

    var restoredEntries = 0;
    var restoredImages = 0;
    var skippedExisting = 0;
    var markedForReview = 0;

    for (final rawItem in rawEntries) {
      if (rawItem is! Map<String, dynamic>) continue;
      final parsed = CandlebookBackupCodec.parseSingleEntry(jsonEncode(rawItem));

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
      if (existing != null) {
        final isIdentical = existing.title.trim() == parsed.title.trim() &&
            existing.plainText.trim() == parsed.plainText.trim() &&
            existing.contentJson == parsed.contentJson;
        if (isIdentical || strategy == RestoreConflictStrategy.skipExisting) {
          skippedExisting++;
          continue;
        }
        final conflictPayload = jsonEncode({
          'title': parsed.title,
          'contentJson': parsed.contentJson,
          'plainText': parsed.plainText,
          'mood': parsed.mood,
          'updatedAt': parsed.updatedAt.toUtc().toIso8601String(),
        });
        await repo.upsertRestoredEntry(
          existing.copyWith(
            syncStatus: EntrySyncStatus.conflict,
            conflictPayloadJson: conflictPayload,
          ),
        );
        markedForReview++;
        continue;
      }

      final targetEntryId = _uuid.v4();
      for (final imgMeta in parsed.images) {
        if (imgMeta.inlineBase64 == null) continue;
        final bytes = base64Decode(imgMeta.inlineBase64!);
        await repo.upsertRestoredImage(
          JournalImageRecord(
            id: imgMeta.id,
            userId: userId,
            entryId: targetEntryId,
            storagePath: '$userId/$targetEntryId/${imgMeta.id}.png',
            localBytes: bytes,
            originalFilename: imgMeta.originalFilename ?? 'chart_crop.png',
            width: imgMeta.width,
            height: imgMeta.height,
            displayWidth: imgMeta.displayWidth,
            uploadStatus: ImageUploadStatus.pendingUpload,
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
          contentJson: parsed.contentJson,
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
  // Google Drive REST v3 Primitives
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
        Uri.parse('$_driveFilesEndpoint?fields=id,name,mimeType'),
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
    final escapedName = name.replaceAll("'", r"\'");
    final parentClause =
        parentId != null ? " and '$parentId' in parents" : " and 'root' in parents";
    final mimeClause = mimeType != null ? " and mimeType = '$mimeType'" : '';
    final q = "name = '$escapedName' and trashed = false$parentClause$mimeClause";

    final uri = Uri.parse(_driveFilesEndpoint).replace(
      queryParameters: {
        'q': q,
        'spaces': 'drive',
        'fields': 'files(id,name,mimeType)',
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
    return _DriveFileRef(
      id: first['id'] as String,
      name: first['name'] as String,
      mimeType: (first['mimeType'] as String?) ?? '',
    );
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
          'fields': 'nextPageToken,files(id,name,mimeType)',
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
            ),
          );
        }
      }
      pageToken = decoded['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);

    return refs;
  }

  Future<void> _upsertMultipartFile({
    required String token,
    required String name,
    required String parentId,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final existing = await _findChildByName(
      token: token,
      name: name,
      parentId: parentId,
    );

    final metadata = <String, dynamic>{
      'name': name,
      'mimeType': mimeType,
      if (existing == null) 'parents': [parentId],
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

    if (existing != null) {
      await _send(
        () => _http.patch(
          Uri.parse('$_driveUploadEndpoint/${existing.id}?uploadType=multipart'),
          headers: headers,
          body: bodyBytes,
        ),
      );
    } else {
      await _send(
        () => _http.post(
          Uri.parse('$_driveUploadEndpoint?uploadType=multipart'),
          headers: headers,
          body: bodyBytes,
        ),
      );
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
