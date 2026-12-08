import 'dart:convert';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';

class EntryContentStats {
  const EntryContentStats({
    required this.trimmedTitle,
    required this.trimmedBody,
    required this.wordCount,
    required this.imageIds,
  });

  final String trimmedTitle;
  final String trimmedBody;
  final int wordCount;
  final List<String> imageIds;

  int get imageCount => imageIds.length;
  bool get isEmpty =>
      trimmedTitle.isEmpty && trimmedBody.isEmpty && imageIds.isEmpty;
  bool get isNonEmpty => !isEmpty;

  String get previewSnippet {
    if (trimmedBody.isNotEmpty) {
      return trimmedBody.length > 220
          ? '${trimmedBody.substring(0, 220)}…'
          : trimmedBody;
    }
    if (trimmedTitle.isNotEmpty) return trimmedTitle;
    if (imageIds.isNotEmpty) {
      return '${imageIds.length} chart screenshot${imageIds.length == 1 ? '' : 's'} attached';
    }
    return 'Blank notebook page';
  }
}

enum SyncMergeOutcome {
  identical,
  adoptRemote,
  keepLocal,
  conflict,
}

class SyncConflictHelper {
  SyncConflictHelper._();

  static EntryContentStats inspectContent({
    required String title,
    required String contentJson,
    required String plainText,
    Iterable<String> extraImageIds = const [],
  }) {
    final decoded = NotebookDocumentCodec.decode(contentJson);
    final deltaPlain = NotebookDocumentCodec.deltaOpsToPlainText(decoded.deltaOps);
    final effectiveBody =
        plainText.trim().isNotEmpty ? plainText.trim() : deltaPlain.trim();

    final seen = <String>{};
    final imageIds = <String>[];
    for (final id in NotebookDocumentCodec.extractAllImageIds(contentJson)) {
      if (id.isNotEmpty && seen.add(id)) imageIds.add(id);
    }
    for (final id in extraImageIds) {
      if (id.isNotEmpty && seen.add(id)) imageIds.add(id);
    }

    final words = effectiveBody.isEmpty
        ? 0
        : effectiveBody
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .length;

    return EntryContentStats(
      trimmedTitle: title.trim(),
      trimmedBody: effectiveBody,
      wordCount: words,
      imageIds: imageIds,
    );
  }

  /// Computes a deterministic cross-platform 64-bit FNV-1a hex content hash
  /// independent of userId prefixes in `storagePath` or legacy `canvasImages` wrappers.
  static String computeContentHash({
    required String entryDateKey,
    required String title,
    required String contentJson,
    required String plainText,
    String? mood,
    bool showMarginLine = true,
  }) {
    final healed = NotebookDocumentCodec.healToInFlowDocument(contentJson);
    final canonicalOps = <dynamic>[];
    for (final rawOp in healed.deltaOps) {
      if (rawOp is! Map) continue;
      final ins = rawOp['insert'];
      if (ins is String) {
        canonicalOps.add({
          't': ins,
          if (rawOp['attributes'] != null) 'a': rawOp['attributes'],
        });
      } else if (ins is Map) {
        final imgs = NotebookDocumentCodec.extractInlineImages([rawOp]);
        if (imgs.isNotEmpty) {
          final im = imgs.first;
          canonicalOps.add({
            'img': im.imageId,
            'p': im.sizePreset ??
                NotebookDocumentCodec.sizePresetFromWidth(im.displayWidth),
          });
        } else if (ins.containsKey('candlebook_divider') ||
            (ins['custom'] is String &&
                (ins['custom'] as String).contains('candlebook_divider'))) {
          canonicalOps.add({'div': 1});
        }
      }
    }

    final payload = jsonEncode({
      'd': entryDateKey,
      'title': title.trim(),
      'body': plainText.trim().isNotEmpty
          ? plainText.trim()
          : healed.plainText.trim(),
      'ops': canonicalOps,
      'mood': (mood ?? '').trim(),
      'margin': showMarginLine,
    });

    return _fnv64Hex(payload);
  }

  static String _fnv64Hex(String input) {
    final bytes = utf8.encode(input);
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    final len = bytes.length;
    for (var i = 0; i < len; i++) {
      h1 = ((h1 ^ bytes[i]) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ bytes[len - 1 - i]) * 0x01000193) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  /// Smart non-destructive conflict evaluator:
  /// - Never flags a conflict if one side is blank/empty (even with a mood or timestamp).
  /// - Never flags a conflict if canonical contentHash matches.
  /// - Only returns [SyncMergeOutcome.conflict] when BOTH sides contain distinct,
  ///   non-empty content that genuinely diverged.
  static SyncMergeOutcome evaluateMerge({
    required String entryDateKey,
    required String localTitle,
    required String localContentJson,
    required String localPlainText,
    String? localMood,
    bool localMargin = true,
    required DateTime localUpdatedAt,
    DateTime? localBaseUpdatedAt,
    required bool localHasPendingEdits,
    required String remoteTitle,
    required String remoteContentJson,
    required String remotePlainText,
    String? remoteMood,
    bool remoteMargin = true,
    required DateTime remoteUpdatedAt,
    bool flagDivergentWhenBothNonEmpty = false,
  }) {
    final localStats = inspectContent(
      title: localTitle,
      contentJson: localContentJson,
      plainText: localPlainText,
    );
    final remoteStats = inspectContent(
      title: remoteTitle,
      contentJson: remoteContentJson,
      plainText: remotePlainText,
    );

    if (localStats.isEmpty && remoteStats.isEmpty) {
      return remoteUpdatedAt.isAfter(localUpdatedAt)
          ? SyncMergeOutcome.adoptRemote
          : SyncMergeOutcome.identical;
    }

    if (localStats.isEmpty && remoteStats.isNonEmpty) {
      return SyncMergeOutcome.adoptRemote;
    }

    if (localStats.isNonEmpty && remoteStats.isEmpty) {
      return SyncMergeOutcome.keepLocal;
    }

    final localHash = computeContentHash(
      entryDateKey: entryDateKey,
      title: localTitle,
      contentJson: localContentJson,
      plainText: localPlainText,
      mood: localMood,
      showMarginLine: localMargin,
    );
    final remoteHash = computeContentHash(
      entryDateKey: entryDateKey,
      title: remoteTitle,
      contentJson: remoteContentJson,
      plainText: remotePlainText,
      mood: remoteMood,
      showMarginLine: remoteMargin,
    );

    if (localHash == remoteHash) {
      return SyncMergeOutcome.identical;
    }

    if (flagDivergentWhenBothNonEmpty) {
      return SyncMergeOutcome.conflict;
    }

    if (!localHasPendingEdits) {
      if (remoteUpdatedAt.difference(localUpdatedAt).inMilliseconds > 1000) {
        return SyncMergeOutcome.adoptRemote;
      }
      final localImgs = localStats.imageIds.toSet();
      final remoteHasExtra = remoteStats.imageIds.any((id) => !localImgs.contains(id));
      if (remoteHasExtra) {
        return SyncMergeOutcome.adoptRemote;
      }
      return SyncMergeOutcome.identical;
    }

    final remoteMovedForward = localBaseUpdatedAt == null
        ? true
        : remoteUpdatedAt.difference(localBaseUpdatedAt).inMilliseconds > 1000;

    if (remoteMovedForward) {
      return SyncMergeOutcome.conflict;
    }

    return SyncMergeOutcome.keepLocal;
  }
}
