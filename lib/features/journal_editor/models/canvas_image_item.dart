import 'dart:math' as math;

/// Layout properties for a freely positioned screenshot inside a ruled
/// notebook page. Persisted with the journal entry so coordinates, dimensions,
/// stacking order, and aspect-lock state survive save, reload, and sync.
class CanvasImageItem {
  const CanvasImageItem({
    required this.imageId,
    required this.storagePath,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.zIndex,
    this.lockAspect = true,
    this.naturalAspectRatio = 1.5,
  });

  final String imageId;
  final String storagePath;
  final double x;
  final double y;
  final double width;
  final double height;
  final int zIndex;
  final bool lockAspect;
  final double naturalAspectRatio;

  static const double minWidth = 90.0;
  static const double minHeight = 68.0;

  CanvasImageItem copyWith({
    String? imageId,
    String? storagePath,
    double? x,
    double? y,
    double? width,
    double? height,
    int? zIndex,
    bool? lockAspect,
    double? naturalAspectRatio,
  }) {
    return CanvasImageItem(
      imageId: imageId ?? this.imageId,
      storagePath: storagePath ?? this.storagePath,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      zIndex: zIndex ?? this.zIndex,
      lockAspect: lockAspect ?? this.lockAspect,
      naturalAspectRatio: naturalAspectRatio ?? this.naturalAspectRatio,
    );
  }

  /// Clamps position and size inside the usable notebook page width and non-negative Y
  /// so images can never vanish off-canvas.
  CanvasImageItem clampedToBounds({
    required double maxPageWidth,
    double maxPageHeight = 6000.0,
  }) {
    final safeMaxW = math.max(minWidth, maxPageWidth);
    final clampedW = width.clamp(minWidth, safeMaxW).toDouble();
    final clampedH = height.clamp(minHeight, 2400.0).toDouble();
    final maxX = math.max(0.0, safeMaxW - clampedW);
    final clampedX = x.clamp(0.0, maxX).toDouble();
    final clampedY = y.clamp(0.0, math.max(0.0, maxPageHeight - clampedH)).toDouble();

    return copyWith(
      x: clampedX,
      y: clampedY,
      width: clampedW,
      height: clampedH,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': imageId,
        'imageId': imageId,
        'storagePath': storagePath,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'zIndex': zIndex,
        'lockAspect': lockAspect,
        'lockAspectRatio': lockAspect,
        'naturalAspectRatio': naturalAspectRatio,
        'aspectRatio': naturalAspectRatio,
      };

  static CanvasImageItem? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final imageId =
        ((raw['imageId'] as String?) ?? (raw['id'] as String?) ?? '').trim();
    if (imageId.isEmpty) return null;

    final w = ((raw['width'] as num?)?.toDouble() ?? 280.0).clamp(minWidth, 2400.0);
    final h = ((raw['height'] as num?)?.toDouble() ?? 190.0).clamp(minHeight, 2400.0);
    final aspect = (raw['naturalAspectRatio'] as num?)?.toDouble() ??
        (raw['aspectRatio'] as num?)?.toDouble() ??
        (w / h);
    final lock = (raw['lockAspect'] as bool?) ??
        (raw['lockAspectRatio'] as bool?) ??
        true;

    return CanvasImageItem(
      imageId: imageId,
      storagePath: (raw['storagePath'] as String?) ?? '',
      x: (raw['x'] as num?)?.toDouble() ?? 24.0,
      y: (raw['y'] as num?)?.toDouble() ?? 140.0,
      width: w.toDouble(),
      height: h.toDouble(),
      zIndex: (raw['zIndex'] as num?)?.toInt() ?? 0,
      lockAspect: lock,
      naturalAspectRatio: aspect > 0.05 ? aspect : 1.5,
    );
  }
}
