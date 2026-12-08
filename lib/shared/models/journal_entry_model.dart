import 'dart:convert';
import 'package:candlebook/core/utilities/date_utils.dart';

enum EntrySyncStatus {
  synced,
  pendingUpsert,
  pendingDelete,
  conflict;

  static EntrySyncStatus fromName(String? raw) {
    return EntrySyncStatus.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => EntrySyncStatus.pendingUpsert,
    );
  }
}

class ConflictRemoteVersion {
  const ConflictRemoteVersion({
    required this.title,
    required this.contentJson,
    required this.plainText,
    required this.updatedAt,
    this.mood,
    this.showMarginLine = true,
    this.tagIds = const [],
  });

  final String title;
  final String contentJson;
  final String plainText;
  final DateTime updatedAt;
  final String? mood;
  final bool showMarginLine;
  final List<String> tagIds;

  Map<String, dynamic> toJson() => {
        'title': title,
        'content_json': contentJson,
        'contentJson': contentJson,
        'plain_text': plainText,
        'plainText': plainText,
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'mood': mood,
        'show_margin_line': showMarginLine,
        'showMarginLine': showMarginLine,
        'tag_ids': tagIds,
        'tagIds': tagIds,
      };

  /// Parses conflict payloads safely regardless of whether they were saved in
  /// snake_case (Supabase/JournalRepository) or camelCase (GoogleDriveService/Web).
  factory ConflictRemoteVersion.fromJson(Map<String, dynamic> map) {
    final rawContent = map['content_json'] ?? map['contentJson'];
    final contentJson = (rawContent is String && rawContent.trim().isNotEmpty)
        ? rawContent
        : (rawContent != null
            ? jsonEncode(rawContent)
            : jsonEncode(const [
                {'insert': '\n'}
              ]));
    final rawPlain = map['plain_text'] ?? map['plainText'];
    final rawUpdated = map['updated_at'] ?? map['updatedAt'];
    final rawMargin = map['show_margin_line'] ?? map['showMarginLine'];
    final rawTags = map['tag_ids'] ?? map['tagIds'];

    return ConflictRemoteVersion(
      title: (map['title'] as String?) ?? '',
      contentJson: contentJson,
      plainText: (rawPlain as String?) ?? '',
      updatedAt: DateTime.tryParse((rawUpdated as String?) ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      mood: map['mood'] as String?,
      showMarginLine: rawMargin is bool ? rawMargin : true,
      tagIds: rawTags is List
          ? rawTags.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
          : const [],
    );
  }
}

class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.userId,
    required this.entryDateKey,
    required this.title,
    required this.contentJson,
    required this.plainText,
    this.mood,
    this.showMarginLine = true,
    this.tagIds = const [],
    required this.createdAt,
    required this.updatedAt,
    this.baseUpdatedAt,
    this.syncStatus = EntrySyncStatus.pendingUpsert,
    this.conflictPayloadJson,
    this.deletedAt,
  });

  final String id;
  final String userId;
  final String entryDateKey;
  final String title;
  final String contentJson;
  final String plainText;
  final String? mood;
  final bool showMarginLine;
  final List<String> tagIds;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? baseUpdatedAt;
  final EntrySyncStatus syncStatus;
  final String? conflictPayloadJson;
  final DateTime? deletedAt;

  DateTime get entryDate => JournalDateUtils.fromDateKey(entryDateKey);
  bool get hasConflict =>
      syncStatus == EntrySyncStatus.conflict && conflictPayloadJson != null;
  bool get isDeleted => deletedAt != null;

  ConflictRemoteVersion? get remoteConflictVersion {
    if (conflictPayloadJson == null || conflictPayloadJson!.isEmpty) return null;
    try {
      final decoded = jsonDecode(conflictPayloadJson!);
      if (decoded is Map<String, dynamic>) {
        return ConflictRemoteVersion.fromJson(decoded);
      }
      if (decoded is Map) {
        return ConflictRemoteVersion.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {}
    return null;
  }

  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    final firstLine = plainText.split('\n').map((e) => e.trim()).firstWhere(
          (e) => e.isNotEmpty,
          orElse: () => '',
        );
    if (firstLine.isNotEmpty) {
      return firstLine.length > 54
          ? '${firstLine.substring(0, 54)}…'
          : firstLine;
    }
    return JournalDateUtils.formatShortDate(entryDate);
  }

  String get excerpt {
    final clean = plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) {
      if (contentJson.contains('candlebook_image') ||
          contentJson.contains('"image"') ||
          contentJson.contains('candlebook://image/')) {
        return 'Chart screenshot attached';
      }
      return 'Blank notebook page';
    }
    return clean.length > 140 ? '${clean.substring(0, 140)}…' : clean;
  }

  JournalEntry copyWith({
    String? id,
    String? userId,
    String? entryDateKey,
    String? title,
    String? contentJson,
    String? plainText,
    String? mood,
    bool clearMood = false,
    bool? showMarginLine,
    List<String>? tagIds,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? baseUpdatedAt,
    bool clearBaseUpdatedAt = false,
    EntrySyncStatus? syncStatus,
    String? conflictPayloadJson,
    bool clearConflict = false,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return JournalEntry(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      entryDateKey: entryDateKey ?? this.entryDateKey,
      title: title ?? this.title,
      contentJson: contentJson ?? this.contentJson,
      plainText: plainText ?? this.plainText,
      mood: clearMood ? null : (mood ?? this.mood),
      showMarginLine: showMarginLine ?? this.showMarginLine,
      tagIds: tagIds ?? this.tagIds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      baseUpdatedAt:
          clearBaseUpdatedAt ? null : (baseUpdatedAt ?? this.baseUpdatedAt),
      syncStatus: syncStatus ?? this.syncStatus,
      conflictPayloadJson: clearConflict
          ? null
          : (conflictPayloadJson ?? this.conflictPayloadJson),
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }
}
