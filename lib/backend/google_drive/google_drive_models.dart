import 'dart:convert';
import 'dart:typed_data';
import 'package:candlebook/core/utilities/chart_media_compressor.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';

enum GoogleDriveErrorKind {
  notConfigured,
  canceled,
  authExpired,
  quotaExceeded,
  network,
  apiError,
  corruptData,
}

class GoogleDriveException implements Exception {
  const GoogleDriveException(
    this.kind,
    this.message, {
    this.statusCode,
  });

  final GoogleDriveErrorKind kind;
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class GoogleDriveAccountInfo {
  const GoogleDriveAccountInfo({
    required this.email,
    required this.displayName,
    this.avatarUrl,
  });

  final String email;
  final String displayName;
  final String? avatarUrl;
}

enum RestoreConflictStrategy {
  /// Never modify or overwrite existing entries on the same date.
  skipExisting,

  /// Keep local content intact and store differing backup data as a review conflict.
  preserveLocalMarkConflict,
}

class DriveBackupSummary {
  const DriveBackupSummary({
    required this.backedUpEntries,
    required this.uploadedImages,
    required this.completedAt,
    this.rootFolderName = 'Candlebook',
  });

  final int backedUpEntries;
  final int uploadedImages;
  final DateTime completedAt;
  final String rootFolderName;
}

class DriveRestoreSummary {
  const DriveRestoreSummary({
    required this.restoredEntries,
    required this.restoredImages,
    required this.skippedExisting,
    required this.markedForReview,
  });

  final int restoredEntries;
  final int restoredImages;
  final int skippedExisting;
  final int markedForReview;
}

class BackupHistoryItem {
  const BackupHistoryItem({
    required this.timestamp,
    required this.kind,
    required this.summary,
    this.isError = false,
  });

  final DateTime timestamp;
  final String kind; // 'backup' | 'restore' | 'auto' | 'error'
  final String summary;
  final bool isError;

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toUtc().toIso8601String(),
        'kind': kind,
        'summary': summary,
        'isError': isError,
      };

  static BackupHistoryItem? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final ts = DateTime.tryParse((raw['timestamp'] as String?) ?? '')?.toUtc();
    final summary = (raw['summary'] as String?) ?? '';
    if (ts == null || summary.isEmpty) return null;
    return BackupHistoryItem(
      timestamp: ts,
      kind: (raw['kind'] as String?) ?? 'backup',
      summary: summary,
      isError: (raw['isError'] as bool?) ?? false,
    );
  }
}

class ParsedEntryBackup {
  const ParsedEntryBackup({
    required this.entryDateKey,
    required this.title,
    required this.contentJson,
    required this.plainText,
    required this.mood,
    required this.showMarginLine,
    required this.createdAt,
    required this.updatedAt,
    required this.tags,
    required this.images,
    this.tagIds = const [],
    this.contentHash,
    this.isLegacyJson = false,
  });

  final String entryDateKey;
  final String title;
  final String contentJson;
  final String plainText;
  final String? mood;
  final bool showMarginLine;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<BackedUpTag> tags;
  final List<BackedUpImageMeta> images;
  final List<String> tagIds;
  final String? contentHash;
  final bool isLegacyJson;
}

class BackedUpTag {
  const BackedUpTag({
    required this.id,
    required this.name,
    required this.colorHex,
  });

  final String id;
  final String name;
  final String colorHex;
}

class BackedUpImageMeta {
  const BackedUpImageMeta({
    required this.id,
    required this.driveFileName,
    required this.originalFilename,
    required this.width,
    required this.height,
    required this.displayWidth,
    this.inlineBase64,
  });

  final String id;
  final String driveFileName;
  final String? originalFilename;
  final int width;
  final int height;
  final double? displayWidth;
  final String? inlineBase64;
}

/// Versioned structured serialization for Candlebook Google Drive backups
/// and local JSON archive exports.
class CandlebookBackupCodec {
  CandlebookBackupCodec._();

  static const int formatVersion = 1;
  static const String entrySchema = 'candlebook.entry.v1';
  static const String archiveSchema = 'candlebook.archive.v1';

  static String encodeSingleEntry({
    required JournalEntry entry,
    required List<JournalTag> resolvedTags,
    required List<JournalImageRecord> images,
    bool embedImageBytes = false,
  }) {
    final map = entryToJsonMap(
      entry: entry,
      resolvedTags: resolvedTags,
      images: images,
      embedImageBytes: embedImageBytes,
    );
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  static Map<String, dynamic> entryToJsonMap({
    required JournalEntry entry,
    required List<JournalTag> resolvedTags,
    required List<JournalImageRecord> images,
    bool embedImageBytes = false,
  }) {
    dynamic decodedContent;
    try {
      decodedContent = jsonDecode(entry.contentJson);
    } catch (_) {
      decodedContent = entry.contentJson;
    }

    return {
      'formatVersion': formatVersion,
      'schemaVersion': formatVersion,
      'app': 'candlebook',
      'schema': entrySchema,
      'dateKey': entry.entryDateKey,
      'backedUpAt': DateTime.now().toUtc().toIso8601String(),
      'entry': {
        'id': entry.id,
        'entryDateKey': entry.entryDateKey,
        'title': entry.title,
        'contentDocument': decodedContent,
        'contentJson': entry.contentJson,
        'plainText': entry.plainText,
        'mood': entry.mood,
        'showMarginLine': entry.showMarginLine,
        'createdAt': entry.createdAt.toUtc().toIso8601String(),
        'updatedAt': entry.updatedAt.toUtc().toIso8601String(),
      },
      'tags': resolvedTags
          .map(
            (t) => {
              'id': t.id,
              'name': t.name,
              'colorHex': t.colorHex,
            },
          )
          .toList(),
      'images': images.map((img) {
        final fmt = img.localBytes != null
            ? ChartMediaCompressor.detectImageFormat(img.localBytes!)
            : (mimeType: 'image/webp', extension: 'webp');
        return {
          'id': img.id,
          'driveFileName': '${img.id}.${fmt.extension}',
          'originalFilename':
              img.originalFilename ?? 'chart_crop.${fmt.extension}',
          'width': img.width,
          'height': img.height,
          'displayWidth': img.displayWidth,
          if (embedImageBytes && img.localBytes != null)
            'base64Png': base64Encode(img.localBytes!),
        };
      }).toList(),
    };
  }

  static ParsedEntryBackup parseSingleEntry(String jsonText) {
    final dynamic rootDynamic;
    try {
      rootDynamic = jsonDecode(jsonText);
    } catch (_) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Backup file contains invalid JSON.',
      );
    }
    if (rootDynamic is! Map<String, dynamic>) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Backup file is not a valid Candlebook entry object.',
      );
    }

    final version = rootDynamic['formatVersion'] ?? rootDynamic['schemaVersion'];
    if (version is! int || version > formatVersion) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Unsupported backup format version.',
      );
    }

    final entryMap = rootDynamic['entry'];
    if (entryMap is! Map<String, dynamic>) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Backup entry metadata is missing.',
      );
    }

    final dateKey = ((entryMap['entryDateKey'] as String?) ??
            (rootDynamic['dateKey'] as String?) ??
            '')
        .trim();
    if (dateKey.length != 10) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.corruptData,
        'Backup entry has an invalid date key.',
      );
    }

    String contentJson;
    if (entryMap['contentJson'] is String &&
        (entryMap['contentJson'] as String).trim().isNotEmpty) {
      contentJson = entryMap['contentJson'] as String;
    } else if (entryMap['contentDocument'] != null) {
      contentJson = jsonEncode(entryMap['contentDocument']);
    } else {
      contentJson = jsonEncode([
        {'insert': '${entryMap['plainText'] ?? ''}\n'}
      ]);
    }

    final rawTags = (rootDynamic['tags'] as List?) ?? const [];
    final tags = <BackedUpTag>[];
    for (final rawTag in rawTags) {
      if (rawTag is Map<String, dynamic>) {
        final name = (rawTag['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;
        tags.add(
          BackedUpTag(
            id: (rawTag['id'] as String?) ?? name.toLowerCase(),
            name: name,
            colorHex: (rawTag['colorHex'] as String?) ?? '#704628',
          ),
        );
      }
    }

    final rawImages = (rootDynamic['images'] as List?) ?? const [];
    final images = <BackedUpImageMeta>[];
    for (final rawImg in rawImages) {
      if (rawImg is Map<String, dynamic>) {
        final id = (rawImg['id'] as String?)?.trim() ?? '';
        if (id.isEmpty) continue;
        images.add(
          BackedUpImageMeta(
            id: id,
            driveFileName: (rawImg['driveFileName'] as String?) ?? '$id.png',
            originalFilename: rawImg['originalFilename'] as String?,
            width: (rawImg['width'] as num?)?.toInt() ?? 0,
            height: (rawImg['height'] as num?)?.toInt() ?? 0,
            displayWidth: (rawImg['displayWidth'] as num?)?.toDouble(),
            inlineBase64: rawImg['base64Png'] as String?,
          ),
        );
      }
    }

    final seenImageIds = images.map((im) => im.id).toSet();
    final decodedDoc = NotebookDocumentCodec.decode(contentJson);
    for (final ci in decodedDoc.canvasImages) {
      if (seenImageIds.add(ci.imageId)) {
        images.add(
          BackedUpImageMeta(
            id: ci.imageId,
            driveFileName: '${ci.imageId}.png',
            originalFilename: 'chart_crop.png',
            width: ci.width.round(),
            height: ci.height.round(),
            displayWidth: ci.width,
          ),
        );
      }
    }
    for (final ii in NotebookDocumentCodec.extractInlineImages(decodedDoc.deltaOps)) {
      if (seenImageIds.add(ii.imageId)) {
        images.add(
          BackedUpImageMeta(
            id: ii.imageId,
            driveFileName: '${ii.imageId}.${ii.extension}',
            originalFilename: 'inline_chart.${ii.extension}',
            width: 0,
            height: 0,
            displayWidth: 420.0,
          ),
        );
      }
    }

    final rawTagIds = (entryMap['tagIds'] as List?) ?? const [];
    final tagIds = rawTagIds.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();

    final now = DateTime.now().toUtc();
    return ParsedEntryBackup(
      entryDateKey: dateKey,
      title: (entryMap['title'] as String?) ?? '',
      contentJson: contentJson,
      plainText: (entryMap['plainText'] as String?) ?? '',
      mood: entryMap['mood'] as String?,
      showMarginLine: (entryMap['showMarginLine'] as bool?) ?? true,
      createdAt: DateTime.tryParse(
            (entryMap['createdAt'] as String?) ?? '',
          )?.toUtc() ??
          now,
      updatedAt: DateTime.tryParse(
            (entryMap['updatedAt'] as String?) ?? '',
          )?.toUtc() ??
          now,
      tags: tags,
      images: images,
      tagIds: tagIds,
      isLegacyJson: true,
    );
  }

  static Uint8List encodeArchiveExport({
    required List<Map<String, dynamic>> entryPayloads,
  }) {
    final payload = {
      'formatVersion': formatVersion,
      'app': 'candlebook',
      'schema': archiveSchema,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'entryCount': entryPayloads.length,
      'entries': entryPayloads,
    };
    return Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(payload)),
    );
  }
}
