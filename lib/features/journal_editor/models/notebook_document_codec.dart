import 'dart:convert';
import 'package:candlebook/features/journal_editor/models/canvas_image_item.dart';

class DecodedNotebookDocument {
  const DecodedNotebookDocument({
    required this.deltaOps,
    required this.canvasImages,
  });

  final List<dynamic> deltaOps;
  final List<CanvasImageItem> canvasImages;
}

/// Encodes and decodes notebook entries containing both Flutter Quill Delta
/// operations and free-positioned canvas images, while remaining 100% compatible
/// with legacy plain-delta JSON arrays and Website Quill v2 deltas.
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

  /// Sanitizes arbitrary Quill Delta operations (including Website Quill v2 CSS
  /// attributes and block embeds) so `flutter_quill` never throws during parse,
  /// style resolution, or rendering.
  static List<dynamic> sanitizeDeltaOps(List<dynamic> rawOps) {
    final ops = <Map<String, dynamic>>[];

    for (final rawOp in rawOps) {
      if (rawOp is! Map) continue;
      if (!rawOp.containsKey('insert')) continue;

      final dynamic rawInsert = rawOp['insert'];
      dynamic cleanInsert;

      if (rawInsert is String) {
        cleanInsert = rawInsert;
      } else if (rawInsert is Map) {
        cleanInsert = _sanitizeEmbedInsert(rawInsert);
        if (cleanInsert == null) continue;
      } else {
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
      final data = raw is String ? raw : jsonEncode(raw);
      return <String, dynamic>{
        'custom': jsonEncode({'candlebook_image': data}),
      };
    }

    if (map.containsKey('custom')) {
      final val = map['custom'];
      if (val is String) {
        return <String, dynamic>{'custom': val};
      }
      if (val is Map) {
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
          // Drop unknown attributes from external HTML pastes so Flutter Quill
          // never triggers unexpected rendering assertions.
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

  static String encode({
    required List<dynamic> deltaOps,
    required List<CanvasImageItem> canvasImages,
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
