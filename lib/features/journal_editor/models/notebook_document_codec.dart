import 'dart:convert';
import 'dart:typed_data';
import 'package:candlebook/features/journal_editor/models/canvas_image_item.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';

class InlineDocumentImageMeta {
  const InlineDocumentImageMeta({
    required this.imageId,
    required this.rawSource,
    required this.mimeType,
    required this.extension,
    required this.isDataUri,
    this.storagePath,
    this.displayWidth,
    this.sizePreset,
    this.bytes,
  });

  final String imageId;
  final String rawSource;
  final String mimeType;
  final String extension;
  final bool isDataUri;
  final String? storagePath;
  final double? displayWidth;
  final String? sizePreset;
  final Uint8List? bytes;
}

class DecodedNotebookDocument {
  const DecodedNotebookDocument({
    required this.deltaOps,
    required this.canvasImages,
  });

  final List<dynamic> deltaOps;
  final List<CanvasImageItem> canvasImages;
}

/// Encodes, decodes, sanitizes, and heals Candlebook notebook documents.
/// Ensures all images are locked into clean in-flow block nodes (`candlebook_image`
/// or inline `image`) without erratic floating/absolute positioning, while keeping
/// full backward-compatibility with legacy `canvasImages` and Website Quill v2 deltas.
class NotebookDocumentCodec {
  NotebookDocumentCodec._();

  static const Set<String> _namedColors = {
    'transparent',
    'black',
    'black12',
    'black26',
    'black38',
    'black45',
    'black54',
    'black87',
    'white',
    'white10',
    'white12',
    'white24',
    'white30',
    'white38',
    'white54',
    'white60',
    'white70',
    'red',
    'redAccent',
    'amber',
    'amberAccent',
    'yellow',
    'yellowAccent',
    'teal',
    'tealAccent',
    'purple',
    'purpleAccent',
    'pink',
    'pinkAccent',
    'orange',
    'orangeAccent',
    'deepOrange',
    'deepOrangeAccent',
    'indigo',
    'indigoAccent',
    'lime',
    'limeAccent',
    'grey',
    'blueGrey',
    'green',
    'greenAccent',
    'lightGreen',
    'lightGreenAccent',
    'blue',
    'blueAccent',
    'lightBlue',
    'lightBlueAccent',
    'cyan',
    'cyanAccent',
    'brown',
    'inherit',
  };

  static const Set<String> _supportedLists = {
    'ordered',
    'bullet',
    'checked',
    'unchecked',
  };

  static const Set<String> _supportedAligns = {
    'left',
    'center',
    'right',
    'justify',
  };

  static String sizePresetFromWidth(double? width) {
    final w = width ?? 360.0;
    if (w <= 270.0) return 'S';
    if (w <= 460.0) return 'M';
    return 'L';
  }

  static double widthForSizePreset(String? preset, {double maxWidth = 560.0}) {
    switch ((preset ?? 'M').toUpperCase()) {
      case 'S':
        return 220.0.clamp(160.0, maxWidth);
      case 'L':
        return 520.0.clamp(180.0, maxWidth);
      case 'M':
      default:
        return 360.0.clamp(180.0, maxWidth);
    }
  }

  static DecodedNotebookDocument decode(String rawContentJson) {
    try {
      dynamic decoded = jsonDecode(rawContentJson);
      if (decoded is String && decoded.trim().isNotEmpty) {
        decoded = jsonDecode(decoded);
      }

      if (decoded is List) {
        return DecodedNotebookDocument(
          deltaOps: sanitizeDeltaOps(decoded),
          canvasImages: const [],
        );
      }
      if (decoded is Map) {
        dynamic rawDelta = decoded['delta'] ?? decoded['ops'];
        if (rawDelta is Map && rawDelta['ops'] is List) {
          rawDelta = rawDelta['ops'];
        }
        final deltaOps = sanitizeDeltaOps(
          rawDelta is List ? rawDelta : const [],
        );
        final rawImages = decoded['canvasImages'];
        final images = <CanvasImageItem>[];
        if (rawImages is List) {
          for (final item in rawImages) {
            final parsed = CanvasImageItem.tryFromJson(item);
            if (parsed != null) images.add(parsed);
          }
        }
        images.sort((a, b) => a.zIndex.compareTo(b.zIndex));
        return DecodedNotebookDocument(
          deltaOps: deltaOps,
          canvasImages: images,
        );
      }
    } catch (_) {}

    return const DecodedNotebookDocument(
      deltaOps: [
        {'insert': '\n'}
      ],
      canvasImages: [],
    );
  }

  /// Self-healing normalizer:
  /// 1. Normalizes any malformed/floating image embeds into clean in-flow block nodes.
  /// 2. Migrates any legacy floating `canvasImages` cleanly into in-flow block nodes
  ///    at the end of `deltaOps` (preserving every image without deletion).
  /// 3. Appends any orphaned [extraImages] for the same date that are missing
  ///    from `deltaOps` cleanly at the end of the document.
  static ({
    List<dynamic> deltaOps,
    String contentJson,
    String plainText,
    bool changed,
  }) healToInFlowDocument(
    String rawContentJson, {
    List<JournalImageRecord> extraImages = const [],
    Set<String> deletedImageIds = const {},
  }) {
    final decoded = decode(rawContentJson);
    final ops = List<dynamic>.from(decoded.deltaOps);
    var changed = decoded.canvasImages.isNotEmpty;

    final existingImageIds = <String>{
      for (final ii in extractInlineImages(ops)) ii.imageId,
    };

    void appendInFlowBlock({
      required String imageId,
      required String storagePath,
      double? displayWidth,
      String? sizePreset,
    }) {
      if (imageId.isEmpty ||
          deletedImageIds.contains(imageId) ||
          !existingImageIds.add(imageId)) {
        return;
      }
      if (ops.isNotEmpty) {
        final lastInsert = ops.last['insert'];
        if (lastInsert is! String || !lastInsert.endsWith('\n')) {
          ops.add(<String, dynamic>{'insert': '\n'});
        }
      }
      final w = (displayWidth ?? 360.0).clamp(160.0, 560.0).toDouble();
      final preset = sizePreset ?? sizePresetFromWidth(w);
      final payload = jsonEncode({
        'imageId': imageId,
        'storagePath': storagePath,
        'displayWidth': w,
        'sizePreset': preset,
      });
      ops.add(<String, dynamic>{
        'insert': <String, dynamic>{
          'custom': jsonEncode({'candlebook_image': payload}),
        },
      });
      ops.add(<String, dynamic>{'insert': '\n'});
      changed = true;
    }

    // Migrate legacy floating canvasImages into locked-in-flow block nodes
    // ordered vertically by their previous Y position so visual order stays intact.
    if (decoded.canvasImages.isNotEmpty) {
      final sorted = [...decoded.canvasImages]
        ..sort((a, b) {
          final dy = a.y.compareTo(b.y);
          return dy != 0 ? dy : a.zIndex.compareTo(b.zIndex);
        });
      for (final ci in sorted) {
        appendInFlowBlock(
          imageId: ci.imageId,
          storagePath: ci.storagePath,
          displayWidth: ci.width,
          sizePreset: sizePresetFromWidth(ci.width),
        );
      }
    }

    // Re-anchor any orphaned date images that exist in SQLite/Drive/Gallery
    // but were dropped or broken in the body.
    for (final rec in extraImages) {
      if (rec.deletedAt != null) continue;
      appendInFlowBlock(
        imageId: rec.id,
        storagePath: rec.storagePath,
        displayWidth: rec.displayWidth ?? 360.0,
        sizePreset: sizePresetFromWidth(rec.displayWidth),
      );
    }

    final sanitized = sanitizeDeltaOps(ops);
    final encoded = encode(deltaOps: sanitized, canvasImages: const []);
    final plain = deltaOpsToPlainText(sanitized);
    if (encoded != rawContentJson) {
      changed = true;
    }
    return (
      deltaOps: sanitized,
      contentJson: encoded,
      plainText: plain,
      changed: changed,
    );
  }

  /// Combines two diverged documents cleanly into a single in-flow document,
  /// preserving text from both separated by a divider and keeping the deduplicated
  /// union of all images without dropping or duplicating any screenshot.
  static ({String contentJson, String plainText}) mergeDocuments({
    required String localJson,
    required String remoteJson,
  }) {
    final localHealed = healToInFlowDocument(localJson);
    final remoteHealed = healToInFlowDocument(remoteJson);
    final localImgIds = {
      for (final im in extractInlineImages(localHealed.deltaOps)) im.imageId,
    };

    final dedupedRemoteOps = <dynamic>[];
    for (final rawOp in remoteHealed.deltaOps) {
      final imgs = extractInlineImages([rawOp]);
      if (imgs.isEmpty) {
        dedupedRemoteOps.add(rawOp);
      } else if (imgs.any((im) => !localImgIds.contains(im.imageId))) {
        dedupedRemoteOps.add(rawOp);
      }
    }

    final mergedOps = <dynamic>[
      ...localHealed.deltaOps,
      {'insert': '\n'},
      {
        'insert': <String, dynamic>{
          'custom': jsonEncode({'candlebook_divider': true}),
        },
      },
      {
        'insert': '\n— Merged Version From Other Device —\n',
        'attributes': {'italic': true},
      },
      ...dedupedRemoteOps,
    ];

    final normalized = sanitizeDeltaOps(mergedOps);
    return (
      contentJson: encode(deltaOps: normalized, canvasImages: const []),
      plainText: deltaOpsToPlainText(normalized),
    );
  }

  /// Extracts readable plain text from Quill Delta ops without throwing.
  static String deltaOpsToPlainText(List<dynamic> deltaOps) {
    final buf = StringBuffer();
    for (final rawOp in deltaOps) {
      if (rawOp is! Map) continue;
      final ins = rawOp['insert'];
      if (ins is String) {
        buf.write(ins);
      } else if (ins is Map) {
        if (ins.containsKey('candlebook_divider')) {
          buf.write('\n---\n');
        } else if (ins['custom'] is String) {
          try {
            final parsed = jsonDecode(ins['custom'] as String);
            if (parsed is Map && parsed.containsKey('candlebook_divider')) {
              buf.write('\n---\n');
            }
          } catch (_) {}
        }
      }
    }
    return buf.toString().trim();
  }

  /// Sanitizes arbitrary Quill Delta operations (including Website Quill v2 CSS
  /// attributes and block embeds) so `flutter_quill` never throws during parse,
  /// style resolution, or rendering, and strips any floating/position attributes.
  static List<dynamic> sanitizeDeltaOps(List<dynamic> rawOps) {
    final ops = <Map<String, dynamic>>[];

    for (final rawOp in rawOps) {
      if (rawOp is! Map) continue;
      if (!rawOp.containsKey('insert')) continue;

      final dynamic rawInsert = rawOp['insert'];
      dynamic cleanInsert;
      var isBlockEmbed = false;

      if (rawInsert is String) {
        cleanInsert = rawInsert;
      } else if (rawInsert is Map) {
        cleanInsert = _sanitizeEmbedInsert(rawInsert);
        if (cleanInsert == null) continue;
        isBlockEmbed = true;
      } else {
        continue;
      }

      if (isBlockEmbed) {
        // Guarantee block embeds sit cleanly on their own line so they never
        // float or merge into adjacent text paragraphs.
        if (ops.isNotEmpty) {
          final prevIns = ops.last['insert'];
          if (prevIns is Map) {
            ops.add(<String, dynamic>{'insert': '\n'});
          } else if (prevIns is String && !prevIns.endsWith('\n')) {
            ops.add(<String, dynamic>{'insert': '\n'});
          }
        }
        ops.add(<String, dynamic>{'insert': cleanInsert});
        continue;
      }

      final rawAttrs = rawOp['attributes'];
      final cleanAttrs =
          rawAttrs is Map ? _sanitizeAttributes(rawAttrs) : null;

      ops.add(<String, dynamic>{
        'insert': cleanInsert,
        if (cleanAttrs != null && cleanAttrs.isNotEmpty)
          'attributes': cleanAttrs,
      });
    }

    if (ops.isEmpty) {
      return [
        <String, dynamic>{'insert': '\n'}
      ];
    }

    final lastInsert = ops.last['insert'];
    if (lastInsert is! String || !lastInsert.endsWith('\n')) {
      ops.add(<String, dynamic>{'insert': '\n'});
    }

    return ops;
  }

  static Map<String, dynamic>? _sanitizeEmbedInsert(Map<dynamic, dynamic> map) {
    if (map.isEmpty) return null;

    if (map.containsKey('candlebook_divider')) {
      return <String, dynamic>{
        'custom': jsonEncode({'candlebook_divider': ''}),
      };
    }

    if (map.containsKey('candlebook_image')) {
      final raw = map['candlebook_image'];
      final normalized = _normalizeCandlebookImagePayload(raw);
      return <String, dynamic>{
        'custom': jsonEncode({'candlebook_image': jsonEncode(normalized)}),
      };
    }

    if (map.containsKey('custom')) {
      final val = map['custom'];
      if (val is String) {
        try {
          final parsed = jsonDecode(val);
          if (parsed is Map && parsed.containsKey('candlebook_image')) {
            final normalized =
                _normalizeCandlebookImagePayload(parsed['candlebook_image']);
            return <String, dynamic>{
              'custom':
                  jsonEncode({'candlebook_image': jsonEncode(normalized)}),
            };
          }
        } catch (_) {}
        return <String, dynamic>{'custom': val};
      }
      if (val is Map) {
        if (val.containsKey('candlebook_image')) {
          final normalized =
              _normalizeCandlebookImagePayload(val['candlebook_image']);
          return <String, dynamic>{
            'custom': jsonEncode({'candlebook_image': jsonEncode(normalized)}),
          };
        }
        return <String, dynamic>{'custom': jsonEncode(val)};
      }
      return null;
    }

    final firstKey = map.keys.first?.toString() ?? '';
    if (firstKey.isEmpty) return null;
    final firstVal = map.values.first;
    return <String, dynamic>{
      firstKey: firstVal is String ? firstVal : jsonEncode(firstVal),
    };
  }

  static Map<String, dynamic> _normalizeCandlebookImagePayload(dynamic raw) {
    Map<dynamic, dynamic> src = const {};
    if (raw is Map) {
      src = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) src = decoded;
      } catch (_) {}
    }
    final imageId = (src['imageId'] ?? src['id'] ?? '').toString().trim();
    final storagePath = (src['storagePath'] ?? '').toString().trim();
    final rawWidth = (src['displayWidth'] ?? src['width']) as num?;
    final displayWidth =
        rawWidth != null && rawWidth.isFinite && rawWidth > 0
            ? rawWidth.toDouble().clamp(160.0, 680.0)
            : 360.0;
    final preset =
        (src['sizePreset'] as String?)?.trim().toUpperCase().isNotEmpty == true
            ? (src['sizePreset'] as String).trim().toUpperCase()
            : sizePresetFromWidth(displayWidth);
    final caption = (src['caption'] as String?)?.trim();
    return {
      'imageId': imageId,
      'storagePath': storagePath,
      'displayWidth': displayWidth,
      'sizePreset': preset,
      if (caption != null && caption.isNotEmpty) 'caption': caption,
    };
  }

  static Map<String, dynamic> _sanitizeAttributes(Map<dynamic, dynamic> raw) {
    final out = <String, dynamic>{};

    raw.forEach((rawKey, val) {
      final key = rawKey?.toString() ?? '';
      if (key.isEmpty || val == null || val == false) return;

      switch (key) {
        case 'color':
        case 'background':
          final normalized = _normalizeColorString(val.toString());
          if (normalized != null) out[key] = normalized;
          break;

        case 'header':
          final level = _parseHeaderLevel(val);
          if (level != null) out[key] = level;
          break;

        case 'size':
          final size = _normalizeSizeValue(val);
          if (size != null) out[key] = size;
          break;

        case 'list':
          final s = val.toString().trim().toLowerCase();
          if (_supportedLists.contains(s)) {
            out[key] = s;
          } else if (s == 'check') {
            out[key] = 'unchecked';
          }
          break;

        case 'align':
          final s = val.toString().trim().toLowerCase();
          if (_supportedAligns.contains(s)) out[key] = s;
          break;

        case 'script':
          final s = val.toString().trim().toLowerCase();
          if (s == 'sub' || s == 'super') out[key] = s;
          break;

        case 'indent':
          final level = val is num ? val.toInt() : int.tryParse(val.toString());
          if (level != null && level > 0) out[key] = level.clamp(1, 8);
          break;

        case 'bold':
        case 'italic':
        case 'underline':
        case 'strike':
        case 'code':
        case 'blockquote':
        case 'code-block':
        case 'small':
          if (val == true || val == 'true') out[key] = true;
          break;

        case 'link':
          final s = val.toString().trim();
          if (s.isNotEmpty) out[key] = s;
          break;

        case 'font':
        case 'direction':
          final s = val.toString().trim();
          if (s.isNotEmpty) out[key] = s;
          break;

        case 'line-height':
          if (val == 'normal' ||
              val == 'tight' ||
              val == 'oneAndHalf' ||
              val == 'double') {
            out[key] = val;
          }
          break;

        default:
          // Drop unknown/floating CSS/layout attributes (`float`, `position`, `x`, `y`,
          // `style`, etc.) so images and text stay cleanly in-flow.
          break;
      }
    });

    return out;
  }

  static int? _parseHeaderLevel(dynamic val) {
    final parsed = val is num ? val.round() : int.tryParse(val.toString());
    if (parsed == null || parsed < 1 || parsed > 6) return null;
    return parsed;
  }

  static dynamic _normalizeSizeValue(dynamic val) {
    if (val is num) {
      return val > 0 && val.isFinite ? val.toDouble() : null;
    }
    final s = val.toString().trim().toLowerCase();
    if (s == 'small' || s == 'large' || s == 'huge') return s;
    if (s == 'normal' || s == 'medium' || s == 'initial') return null;

    final stripped = s.replaceFirst(RegExp(r'(px|pt)$'), '');
    final numVal = double.tryParse(stripped);
    if (numVal != null && numVal > 0 && numVal.isFinite) {
      return numVal.clamp(8.0, 72.0).toString();
    }
    return null;
  }

  static String? _normalizeColorString(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    if (_namedColors.contains(s)) return s;

    if (s.startsWith('#')) {
      final hex = s.substring(1);
      if (RegExp(r'^[0-9a-fA-F]{3}$').hasMatch(hex)) {
        final expanded = hex.split('').map((c) => '$c$c').join();
        return '#${expanded.toUpperCase()}';
      }
      if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex) ||
          RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(hex)) {
        return '#${hex.toUpperCase()}';
      }
      return null;
    }

    final rgbMatch = RegExp(
      r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([0-9.]+))?\s*\)$',
      caseSensitive: false,
    ).firstMatch(s);
    if (rgbMatch != null) {
      final r = int.parse(rgbMatch.group(1)!).clamp(0, 255);
      final g = int.parse(rgbMatch.group(2)!).clamp(0, 255);
      final b = int.parse(rgbMatch.group(3)!).clamp(0, 255);
      final aRaw = rgbMatch.group(4);
      if (aRaw != null) {
        final a = double.tryParse(aRaw);
        if (a == null) return null;
        if (a <= 0) return 'transparent';
        if (a < 1) {
          return 'rgba($r, $g, $b, ${a.clamp(0.0, 1.0)})';
        }
      }
      final hex =
          '${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}';
      return '#${hex.toUpperCase()}';
    }

    return null;
  }

  /// Computes the exact same deterministic cross-platform ID as Website's
  /// `deterministicInlineImageId` for inline `data:image/...` embeds.
  static String deterministicInlineImageId(String rawSrc) {
    final commaIdx = rawSrc.indexOf(',');
    final payload = commaIdx >= 0 ? rawSrc.substring(commaIdx + 1) : rawSrc;
    final normalized = payload.replaceAll(RegExp(r'\s+'), '');

    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    final len = normalized.length;
    for (var i = 0; i < len; i++) {
      final c = normalized.codeUnitAt(i) & 0xff;
      h1 = ((h1 ^ c) * 0x01000193) & 0xffffffff;
      final rev = normalized.codeUnitAt(len - 1 - i) & 0xff;
      h2 = ((h2 ^ rev) * 0x01000193) & 0xffffffff;
    }
    final p1 = h1.toRadixString(16).padLeft(8, '0');
    final p2 = h2.toRadixString(16).padLeft(8, '0');
    final pLen = len.toRadixString(16).padLeft(6, '0');
    return 'inline-$p1$p2$pLen';
  }

  static ({Uint8List bytes, String mimeType, String extension})?
      tryDecodeDataImageUri(String dataUri) {
    final match = RegExp(
      r'^data:image/([a-zA-Z0-9.+-]+)(?:;[^,]*)?;base64,([\s\S]+)$',
      caseSensitive: false,
    ).firstMatch(dataUri.trim());
    if (match == null) return null;
    final subtype = match.group(1)!.toLowerCase();
    final b64 = match.group(2)!.replaceAll(RegExp(r'\s+'), '');
    try {
      final bytes = base64Decode(b64);
      if (bytes.isEmpty) return null;
      final mimeType = subtype == 'webp'
          ? 'image/webp'
          : (subtype == 'jpeg' || subtype == 'jpg'
              ? 'image/jpeg'
              : 'image/png');
      final extension = subtype == 'webp'
          ? 'webp'
          : (subtype == 'jpeg' || subtype == 'jpg' ? 'jpg' : 'png');
      return (bytes: bytes, mimeType: mimeType, extension: extension);
    } catch (_) {
      return null;
    }
  }

  /// Extracts all inline rich-text image embeds (`{"insert": {"image": ...}}`
  /// and `{"insert": {"candlebook_image": ...}}`) in document order.
  static List<InlineDocumentImageMeta> extractInlineImages(
    List<dynamic> deltaOps,
  ) {
    final result = <InlineDocumentImageMeta>[];
    final seen = <String>{};

    for (final rawOp in deltaOps) {
      if (rawOp is! Map) continue;
      final insert = rawOp['insert'];
      if (insert is! Map) continue;

      if (insert.containsKey('image') && insert['image'] is String) {
        final src = (insert['image'] as String).trim();
        if (src.isEmpty) continue;
        if (src.startsWith('data:image/')) {
          final id = deterministicInlineImageId(src);
          if (!seen.add(id)) continue;
          final decoded = tryDecodeDataImageUri(src);
          if (decoded != null) {
            result.add(
              InlineDocumentImageMeta(
                imageId: id,
                rawSource: src,
                mimeType: decoded.mimeType,
                extension: decoded.extension,
                isDataUri: true,
                bytes: decoded.bytes,
              ),
            );
          }
        } else if (src.startsWith('candlebook://image/')) {
          final id = src.substring('candlebook://image/'.length).trim();
          if (id.isNotEmpty && seen.add(id)) {
            result.add(
              InlineDocumentImageMeta(
                imageId: id,
                rawSource: src,
                mimeType: 'image/webp',
                extension: 'webp',
                isDataUri: false,
              ),
            );
          }
        }
        continue;
      }

      dynamic customImg;
      if (insert.containsKey('candlebook_image')) {
        customImg = insert['candlebook_image'];
      } else if (insert['custom'] is String) {
        try {
          final decoded = jsonDecode(insert['custom'] as String);
          if (decoded is Map) {
            customImg = decoded['candlebook_image'];
          }
        } catch (_) {}
      }
      if (customImg != null) {
        final normalized = _normalizeCandlebookImagePayload(customImg);
        final imgId = (normalized['imageId'] as String?) ?? '';
        if (imgId.isNotEmpty && seen.add(imgId)) {
          result.add(
            InlineDocumentImageMeta(
              imageId: imgId,
              rawSource: 'candlebook://image/$imgId',
              mimeType: 'image/webp',
              extension: 'webp',
              isDataUri: false,
              storagePath: normalized['storagePath'] as String?,
              displayWidth: (normalized['displayWidth'] as num?)?.toDouble(),
              sizePreset: normalized['sizePreset'] as String?,
            ),
          );
        }
      }
    }

    return result;
  }

  /// Extracts all referenced image IDs (inline + any legacy canvasImages).
  static List<String> extractAllImageIds(String rawContentJson) {
    final decoded = decode(rawContentJson);
    final ids = <String>[];
    final seen = <String>{};
    for (final ii in extractInlineImages(decoded.deltaOps)) {
      if (seen.add(ii.imageId)) ids.add(ii.imageId);
    }
    for (final ci in decoded.canvasImages) {
      if (seen.add(ci.imageId)) ids.add(ci.imageId);
    }
    return ids;
  }

  static String encode({
    required List<dynamic> deltaOps,
    List<CanvasImageItem> canvasImages = const [],
  }) {
    final normalizedOps = sanitizeDeltaOps(deltaOps);
    if (canvasImages.isEmpty) {
      return jsonEncode(normalizedOps);
    }
    final sorted = [...canvasImages]
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    return jsonEncode({
      'version': 2,
      'delta': normalizedOps,
      'canvasImages': sorted.map((e) => e.toJson()).toList(),
    });
  }
}
