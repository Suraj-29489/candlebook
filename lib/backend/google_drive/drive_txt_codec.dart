import 'dart:convert';
import 'package:candlebook/backend/repositories/sync_conflict_helper.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';

class DriveTxtImageRef {
  const DriveTxtImageRef({
    required this.id,
    required this.path,
    required this.preset,
    required this.width,
  });

  final String id;
  final String path;
  final String preset;
  final double width;
}

class ParsedDriveTxtEntry {
  const ParsedDriveTxtEntry({
    required this.entryId,
    required this.entryDateKey,
    required this.title,
    required this.mood,
    required this.showMarginLine,
    required this.tagIds,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    required this.updatedAtIst,
    required this.contentHash,
    required this.contentJson,
    required this.plainText,
    required this.images,
  });

  final String entryId;
  final String entryDateKey;
  final String title;
  final String? mood;
  final bool showMarginLine;
  final List<String> tagIds;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final String updatedAtIst;
  final String contentHash;
  final String contentJson;
  final String plainText;
  final List<DriveTxtImageRef> images;
}

/// Human-readable UTF-8 `.txt` serializer/parser for Google Drive storage:
/// `Candlebook/entries/YYYY-MM-DD/entry.txt`
///
/// Format:
/// - Clean YAML frontmatter header (title, date, mood, tags, IST timestamps,
///   contentHash, image list)
/// - Plain/Markdown journal body with inline `![Chart Screenshot](images/<id>.webp)`
///   anchors in exact document order.
/// - Optional compact `delta_b64` line inside frontmatter only when rich
///   Quill formatting (colors/highlights/underline/custom align) is used,
///   so formatted notes round-trip losslessly while keeping files lightweight.
class DriveTxtCodec {
  DriveTxtCodec._();

  static String serializeEntry(
    JournalEntry entry, {
    List<DriveTxtImageRef> extraImages = const [],
  }) {
    final healed = NotebookDocumentCodec.healToInFlowDocument(entry.contentJson);
    final inlineImgs = NotebookDocumentCodec.extractInlineImages(healed.deltaOps);

    final imageRefs = <DriveTxtImageRef>[];
    final seenImgIds = <String>{};
    for (final im in inlineImgs) {
      if (seenImgIds.add(im.imageId)) {
        final preset =
            im.sizePreset ?? NotebookDocumentCodec.sizePresetFromWidth(im.displayWidth);
        final width = im.displayWidth ??
            NotebookDocumentCodec.widthForSizePreset(preset);
        imageRefs.add(
          DriveTxtImageRef(
            id: im.imageId,
            path: 'images/${im.imageId}.webp',
            preset: preset,
            width: width,
          ),
        );
      }
    }
    for (final extra in extraImages) {
      if (extra.id.isNotEmpty && seenImgIds.add(extra.id)) {
        imageRefs.add(extra);
      }
    }

    final markdownBody = _deltaOpsToMarkdown(healed.deltaOps);
    final plainText = entry.plainText.trim().isNotEmpty
        ? entry.plainText
        : healed.plainText;

    final contentHash = SyncConflictHelper.computeContentHash(
      entryDateKey: entry.entryDateKey,
      title: entry.title,
      contentJson: healed.contentJson,
      plainText: plainText,
      mood: entry.mood,
      showMarginLine: entry.showMarginLine,
    );

    final needsRichDelta = _hasRichAttributesOutsideBasicMarkdown(healed.deltaOps);
    final richDeltaB64 = needsRichDelta
        ? base64Encode(utf8.encode(healed.contentJson))
        : null;

    final buf = StringBuffer()
      ..writeln('---')
      ..writeln('format: candlebook-txt-v2')
      ..writeln('id: ${jsonEncode(entry.id)}')
      ..writeln('date: ${entry.entryDateKey}')
      ..writeln('title: ${jsonEncode(entry.title)}')
      ..writeln('mood: ${entry.mood == null ? 'null' : jsonEncode(entry.mood)}')
      ..writeln('margin_line: ${entry.showMarginLine}')
      ..writeln('tags: ${jsonEncode(entry.tagIds)}')
      ..writeln('created_at: ${entry.createdAt.toUtc().toIso8601String()}')
      ..writeln('created_at_ist: ${JournalDateUtils.toIstIsoString(entry.createdAt)}')
      ..writeln('updated_at: ${entry.updatedAt.toUtc().toIso8601String()}')
      ..writeln('updated_at_ist: ${JournalDateUtils.toIstIsoString(entry.updatedAt)}')
      ..writeln('content_hash: $contentHash');

    if (imageRefs.isEmpty) {
      buf.writeln('images: []');
    } else {
      buf.writeln('images:');
      for (final ref in imageRefs) {
        buf.writeln(
          '  - id: ${ref.id} | path: ${ref.path} | preset: ${ref.preset} | width: ${ref.width.round()}',
        );
      }
    }
    if (richDeltaB64 != null) {
      buf.writeln('delta_b64: $richDeltaB64');
    }
    buf.writeln('---');
    if (markdownBody.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln(markdownBody);
    }

    return buf.toString();
  }

  static ParsedDriveTxtEntry? parseEntry(
    String rawTxt, {
    String? fallbackDateKey,
    DateTime? fallbackModifiedUtc,
  }) {
    final normalized = rawTxt.replaceAll('\r\n', '\n');
    String frontmatter = '';
    String body = normalized;

    if (normalized.startsWith('---\n')) {
      final endIdx = normalized.indexOf('\n---\n', 4);
      if (endIdx > 0) {
        frontmatter = normalized.substring(4, endIdx);
        body = normalized.substring(endIdx + 5).trimLeft();
      } else if (normalized.endsWith('\n---')) {
        frontmatter = normalized.substring(4, normalized.length - 4);
        body = '';
      }
    }

    final meta = <String, String>{};
    final imageRefs = <DriveTxtImageRef>[];
    var readingImagesList = false;

    for (final line in frontmatter.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (readingImagesList && trimmed.startsWith('- ')) {
        final parsedImg = _parseImageRefLine(trimmed.substring(2));
        if (parsedImg != null) imageRefs.add(parsedImg);
        continue;
      }
      readingImagesList = false;

      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final key = line.substring(0, colon).trim();
      final val = line.substring(colon + 1).trim();
      if (key == 'images') {
        if (val.isEmpty || val != '[]') {
          readingImagesList = val.isEmpty;
        }
        continue;
      }
      meta[key] = val;
    }

    String decodeScalar(String? raw, [String fallback = '']) {
      if (raw == null || raw == 'null') return fallback;
      if (raw.startsWith('"') && raw.endsWith('"')) {
        try {
          final v = jsonDecode(raw);
          if (v is String) return v;
        } catch (_) {}
      }
      return raw;
    }

    final entryDateKey = decodeScalar(meta['date'], fallbackDateKey ?? '')
        .trim();
    if (entryDateKey.isEmpty) return null;

    final entryId = decodeScalar(meta['id'], 'gdrive-$entryDateKey').trim();
    final title = decodeScalar(meta['title']);
    final moodRaw = meta['mood'];
    final mood = (moodRaw == null || moodRaw == 'null' || moodRaw.isEmpty)
        ? null
        : decodeScalar(moodRaw);
    final showMarginLine = meta['margin_line'] != 'false';

    var tagIds = const <String>[];
    if (meta['tags'] != null) {
      try {
        final decodedTags = jsonDecode(meta['tags']!);
        if (decodedTags is List) {
          tagIds = decodedTags.map((e) => e.toString()).toList();
        }
      } catch (_) {}
    }

    final nowUtc = fallbackModifiedUtc ?? DateTime.now().toUtc();
    final createdAtUtc =
        DateTime.tryParse(decodeScalar(meta['created_at']))?.toUtc() ??
            DateTime.tryParse(decodeScalar(meta['created_at_ist']))?.toUtc() ??
            nowUtc;
    final updatedAtUtc =
        DateTime.tryParse(decodeScalar(meta['updated_at']))?.toUtc() ??
            DateTime.tryParse(decodeScalar(meta['updated_at_ist']))?.toUtc() ??
            nowUtc;
    final updatedAtIst = decodeScalar(
      meta['updated_at_ist'],
      JournalDateUtils.toIstIsoString(updatedAtUtc),
    );

    final imageRefMap = {for (final r in imageRefs) r.id: r};

    List<dynamic>? deltaOps;
    final deltaB64 = meta['delta_b64'];
    if (deltaB64 != null && deltaB64.isNotEmpty) {
      try {
        final decodedStr = utf8.decode(base64Decode(deltaB64));
        final parsed = jsonDecode(decodedStr);
        if (parsed is List) {
          deltaOps = NotebookDocumentCodec.sanitizeDeltaOps(parsed);
        }
      } catch (_) {}
    }

    // Also parse markdown body and compare against decoded delta plainText;
    // if user edited the .txt externally or delta_b64 was absent, prefer markdown ops.
    final mdOps = _markdownToDeltaOps(
      body,
      imageRefMap: imageRefMap,
      entryDateKey: entryDateKey,
    );
    final mdPlain = NotebookDocumentCodec.deltaOpsToPlainText(mdOps);
    final deltaPlain = deltaOps != null
        ? NotebookDocumentCodec.deltaOpsToPlainText(deltaOps)
        : '';

    final useMd = deltaOps == null ||
        (mdPlain.trim().isNotEmpty &&
            deltaPlain.trim().isNotEmpty &&
            mdPlain.trim() != deltaPlain.trim());
    final finalOps = useMd ? mdOps : deltaOps;

    final healed = NotebookDocumentCodec.healToInFlowDocument(
      jsonEncode(finalOps),
    );
    final contentHash = (meta['content_hash'] ?? '').isNotEmpty
        ? meta['content_hash']!
        : SyncConflictHelper.computeContentHash(
            entryDateKey: entryDateKey,
            title: title,
            contentJson: healed.contentJson,
            plainText: healed.plainText,
            mood: mood,
            showMarginLine: showMarginLine,
          );

    return ParsedDriveTxtEntry(
      entryId: entryId,
      entryDateKey: entryDateKey,
      title: title,
      mood: mood,
      showMarginLine: showMarginLine,
      tagIds: tagIds,
      createdAtUtc: createdAtUtc,
      updatedAtUtc: updatedAtUtc,
      updatedAtIst: updatedAtIst,
      contentHash: contentHash,
      contentJson: healed.contentJson,
      plainText: healed.plainText,
      images: imageRefs,
    );
  }

  static DriveTxtImageRef? _parseImageRefLine(String line) {
    final parts = line.split('|');
    final map = <String, String>{};
    for (final part in parts) {
      final colon = part.indexOf(':');
      if (colon <= 0) continue;
      map[part.substring(0, colon).trim()] =
          part.substring(colon + 1).trim();
    }
    final id = map['id'] ?? '';
    if (id.isEmpty) return null;
    final path = map['path'] ?? 'images/$id.webp';
    final preset = (map['preset'] ?? 'M').toUpperCase();
    final width = double.tryParse(map['width'] ?? '') ??
        NotebookDocumentCodec.widthForSizePreset(preset);
    return DriveTxtImageRef(id: id, path: path, preset: preset, width: width);
  }

  static bool _hasRichAttributesOutsideBasicMarkdown(List<dynamic> ops) {
    for (final raw in ops) {
      if (raw is! Map) continue;
      final attrs = raw['attributes'];
      if (attrs is! Map) continue;
      for (final key in attrs.keys) {
        if (key == 'color' ||
            key == 'background' ||
            key == 'underline' ||
            key == 'align' ||
            key == 'size' ||
            key == 'font' ||
            key == 'script' ||
            key == 'link') {
          return true;
        }
      }
    }
    return false;
  }

  static String _deltaOpsToMarkdown(List<dynamic> ops) {
    // Group delta ops into lines separated by '\n' with block attrs on newline ops.
    final lines = <String>[];
    final currentLine = StringBuffer();
    var orderedCounter = 1;

    String wrapInline(String text, Map<dynamic, dynamic>? attrs) {
      if (text.isEmpty || attrs == null || attrs.isEmpty) return text;
      var out = text;
      if (attrs['code'] == true) out = '`$out`';
      if (attrs['bold'] == true) out = '**$out**';
      if (attrs['italic'] == true) out = '*$out*';
      if (attrs['strike'] == true) out = '~~$out~~';
      if (attrs['underline'] == true) out = '<u>$out</u>';
      return out;
    }

    void flushLine(Map<dynamic, dynamic>? blockAttrs) {
      final rawText = currentLine.toString();
      currentLine.clear();
      var prefix = '';
      if (blockAttrs != null) {
        final h = blockAttrs['header'];
        if (h is int && h >= 1 && h <= 6) {
          prefix = '${'#' * h} ';
        } else if (blockAttrs['blockquote'] == true) {
          prefix = '> ';
        } else if (blockAttrs['list'] == 'bullet') {
          prefix = '- ';
        } else if (blockAttrs['list'] == 'ordered') {
          prefix = '${orderedCounter++}. ';
        } else if (blockAttrs['list'] == 'checked') {
          prefix = '- [x] ';
        } else if (blockAttrs['list'] == 'unchecked') {
          prefix = '- [ ] ';
        }
        if (blockAttrs['list'] != 'ordered') {
          orderedCounter = 1;
        }
      } else {
        orderedCounter = 1;
      }
      lines.add('$prefix$rawText');
    }

    for (final rawOp in ops) {
      if (rawOp is! Map) continue;
      final ins = rawOp['insert'];
      final attrs = rawOp['attributes'] is Map
          ? rawOp['attributes'] as Map<dynamic, dynamic>
          : null;

      if (ins is String) {
        var idx = 0;
        while (idx < ins.length) {
          final nl = ins.indexOf('\n', idx);
          if (nl < 0) {
            currentLine.write(wrapInline(ins.substring(idx), attrs));
            break;
          }
          if (nl > idx) {
            currentLine.write(wrapInline(ins.substring(idx, nl), attrs));
          }
          final isTrailingBlockAttr = nl == ins.length - 1;
          flushLine(isTrailingBlockAttr ? attrs : null);
          idx = nl + 1;
        }
      } else if (ins is Map) {
        final imgs = NotebookDocumentCodec.extractInlineImages([rawOp]);
        if (imgs.isNotEmpty) {
          if (currentLine.isNotEmpty) flushLine(null);
          lines.add('![Chart Screenshot](images/${imgs.first.imageId}.webp)');
        } else if (ins.containsKey('candlebook_divider') ||
            (ins['custom'] is String &&
                (ins['custom'] as String).contains('candlebook_divider'))) {
          if (currentLine.isNotEmpty) flushLine(null);
          lines.add('---');
        }
      }
    }

    if (currentLine.isNotEmpty) {
      flushLine(null);
    }

    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines.join('\n');
  }

  static List<dynamic> _markdownToDeltaOps(
    String markdown, {
    required Map<String, DriveTxtImageRef> imageRefMap,
    required String entryDateKey,
  }) {
    final ops = <dynamic>[];
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');

    final imgRegex = RegExp(
      r'^!\[[^\]]*\]\((?:images/)?([^)/]+?)(?:\.[a-zA-Z0-9]+)?\)$',
    );

    void appendInlineSegments(String text) {
      if (text.isEmpty) return;
      final tokenRegex = RegExp(
        r'(\*\*[^*]+\*\*|~~[^~]+~~|<u>[^<]+</u>|`[^`]+`|\*[^*]+\*)',
      );
      var pos = 0;
      for (final m in tokenRegex.allMatches(text)) {
        if (m.start > pos) {
          ops.add({'insert': text.substring(pos, m.start)});
        }
        final tok = m.group(0)!;
        if (tok.startsWith('**') && tok.endsWith('**')) {
          ops.add({
            'insert': tok.substring(2, tok.length - 2),
            'attributes': {'bold': true},
          });
        } else if (tok.startsWith('~~') && tok.endsWith('~~')) {
          ops.add({
            'insert': tok.substring(2, tok.length - 2),
            'attributes': {'strike': true},
          });
        } else if (tok.startsWith('<u>') && tok.endsWith('</u>')) {
          ops.add({
            'insert': tok.substring(3, tok.length - 4),
            'attributes': {'underline': true},
          });
        } else if (tok.startsWith('`') && tok.endsWith('`')) {
          ops.add({
            'insert': tok.substring(1, tok.length - 1),
            'attributes': {'code': true},
          });
        } else if (tok.startsWith('*') && tok.endsWith('*')) {
          ops.add({
            'insert': tok.substring(1, tok.length - 1),
            'attributes': {'italic': true},
          });
        }
        pos = m.end;
      }
      if (pos < text.length) {
        ops.add({'insert': text.substring(pos)});
      }
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();

      final imgMatch = imgRegex.firstMatch(trimmed);
      if (imgMatch != null) {
        final rawId = imgMatch.group(1)!.trim();
        final ref = imageRefMap[rawId];
        final width = ref?.width ?? 360.0;
        final preset = ref?.preset ?? NotebookDocumentCodec.sizePresetFromWidth(width);
        final payload = jsonEncode({
          'imageId': rawId,
          'storagePath': 'entries/$entryDateKey/images/$rawId.webp',
          'displayWidth': width,
          'sizePreset': preset,
        });
        ops.add({
          'insert': {
            'custom': jsonEncode({'candlebook_image': payload}),
          },
        });
        ops.add({'insert': '\n'});
        continue;
      }

      if (trimmed == '---') {
        ops.add({
          'insert': {
            'custom': jsonEncode({'candlebook_divider': true}),
          },
        });
        ops.add({'insert': '\n'});
        continue;
      }

      Map<String, dynamic>? lineAttrs;
      var content = line;

      final headerMatch = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
      if (headerMatch != null) {
        lineAttrs = {'header': headerMatch.group(1)!.length};
        content = headerMatch.group(2)!;
      } else if (line.startsWith('- [x] ') || line.startsWith('- [X] ')) {
        lineAttrs = {'list': 'checked'};
        content = line.substring(6);
      } else if (line.startsWith('- [ ] ')) {
        lineAttrs = {'list': 'unchecked'};
        content = line.substring(6);
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        lineAttrs = {'list': 'bullet'};
        content = line.substring(2);
      } else if (RegExp(r'^\d+\.\s+').hasMatch(line)) {
        lineAttrs = {'list': 'ordered'};
        content = line.replaceFirst(RegExp(r'^\d+\.\s+'), '');
      } else if (line.startsWith('> ')) {
        lineAttrs = {'blockquote': true};
        content = line.substring(2);
      }

      appendInlineSegments(content);
      ops.add({
        'insert': '\n',
        'attributes': ?lineAttrs,
      });
    }

    if (ops.isEmpty) {
      ops.add({'insert': '\n'});
    }
    return ops;
  }
}
