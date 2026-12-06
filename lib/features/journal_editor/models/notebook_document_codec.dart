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
/// with legacy plain-delta JSON arrays.
class NotebookDocumentCodec {
  NotebookDocumentCodec._();

  static DecodedNotebookDocument decode(String rawContentJson) {
    try {
      final decoded = jsonDecode(rawContentJson);
      if (decoded is List) {
        return DecodedNotebookDocument(
          deltaOps: decoded.isNotEmpty
              ? decoded
              : [
                  {'insert': '\n'}
                ],
          canvasImages: const [],
        );
      }
      if (decoded is Map) {
        final delta = decoded['delta'];
        final deltaOps = (delta is List && delta.isNotEmpty)
            ? delta
            : <dynamic>[
                {'insert': '\n'}
              ];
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

  static String encode({
    required List<dynamic> deltaOps,
    required List<CanvasImageItem> canvasImages,
  }) {
    final normalizedOps = deltaOps.isNotEmpty
        ? deltaOps
        : <dynamic>[
            {'insert': '\n'}
          ];
    if (canvasImages.isEmpty) {
      return jsonEncode(normalizedOps);
    }
    final sorted = [...canvasImages]..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    return jsonEncode({
      'version': 2,
      'delta': normalizedOps,
      'canvasImages': sorted.map((e) => e.toJson()).toList(),
    });
  }
}
