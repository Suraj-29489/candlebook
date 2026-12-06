import 'dart:math' as math;
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:image/image.dart' as img;
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

class CroppedImageResult {
  const CroppedImageResult({
    required this.bytes,
    required this.width,
    required this.height,
    this.filename,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final String? filename;
}

enum _CropDragTarget {
  none,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  topEdge,
  bottomEdge,
  leftEdge,
  rightEdge,
  moveRect,
}

/// Cross-platform freeform image cropper with independent 4-edge and 4-corner
/// handles, pinch/slider zoom, pan, 90° rotation, reset, and live crop preview.
class FreeformImageCropperDialog extends StatefulWidget {
  const FreeformImageCropperDialog({
    super.key,
    required this.imageBytes,
    this.filename,
  });

  final Uint8List imageBytes;
  final String? filename;

  static Future<CroppedImageResult?> show(
    BuildContext context, {
    required Uint8List imageBytes,
    String? filename,
  }) {
    return showDialog<CroppedImageResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FreeformImageCropperDialog(
        imageBytes: imageBytes,
        filename: filename,
      ),
    );
  }

  @override
  State<FreeformImageCropperDialog> createState() =>
      _FreeformImageCropperDialogState();
}

class _FreeformImageCropperDialogState
    extends State<FreeformImageCropperDialog> {
  img.Image? _workingImage;
  Uint8List? _displayBytes;
  String? _decodeError;
  bool _isProcessing = true;
  bool _isConfirming = false;

  /// Normalized crop rectangle in `[0.0, 1.0]` image coordinates.
  Rect _cropNorm = const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
  _CropDragTarget _activeTarget = _CropDragTarget.none;

  double _zoom = 1.0;
  double _baseZoom = 1.0;
  Offset _panOffset = Offset.zero;
  int _rotationQuarterTurns = 0;

  CroppedImageResult? _previewResult;
  bool _showPreview = false;

  @override
  void initState() {
    super.initState();
    _decodeInitialImage();
  }

  Future<void> _decodeInitialImage() async {
    try {
      final decoded = img.decodeImage(widget.imageBytes);
      if (decoded == null) {
        setState(() {
          _decodeError = 'Unsupported or corrupted image format.';
          _isProcessing = false;
        });
        return;
      }

      var oriented = img.bakeOrientation(decoded);
      // Guard against very large camera photos causing memory spikes on web/mobile.
      const maxDim = 1800;
      if (oriented.width > maxDim || oriented.height > maxDim) {
        if (oriented.width >= oriented.height) {
          oriented = img.copyResize(oriented, width: maxDim);
        } else {
          oriented = img.copyResize(oriented, height: maxDim);
        }
      }

      final encoded = Uint8List.fromList(img.encodePng(oriented));
      if (!mounted) return;
      setState(() {
        _workingImage = oriented;
        _displayBytes = encoded;
        _isProcessing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _decodeError = 'Unable to load image: $e';
        _isProcessing = false;
      });
    }
  }

  void _rotate90({required bool clockwise}) {
    final base = _workingImage;
    if (base == null) return;
    setState(() => _isProcessing = true);
    final rotated = img.copyRotate(base, angle: clockwise ? 90 : -90);
    final bytes = Uint8List.fromList(img.encodePng(rotated));
    setState(() {
      _workingImage = rotated;
      _displayBytes = bytes;
      _rotationQuarterTurns = (_rotationQuarterTurns + (clockwise ? 1 : 3)) % 4;
      _cropNorm = const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
      _zoom = 1.0;
      _panOffset = Offset.zero;
      _showPreview = false;
      _previewResult = null;
      _isProcessing = false;
    });
  }

  void _resetCrop() {
    setState(() {
      _cropNorm = const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
      _zoom = 1.0;
      _panOffset = Offset.zero;
      _showPreview = false;
      _previewResult = null;
    });
  }

  CroppedImageResult? _buildCroppedResult() {
    final source = _workingImage;
    if (source == null) return null;

    final left = (_cropNorm.left * source.width)
        .round()
        .clamp(0, math.max(0, source.width - 2))
        .toInt();
    final top = (_cropNorm.top * source.height)
        .round()
        .clamp(0, math.max(0, source.height - 2))
        .toInt();
    final right = (_cropNorm.right * source.width)
        .round()
        .clamp(left + 2, source.width)
        .toInt();
    final bottom = (_cropNorm.bottom * source.height)
        .round()
        .clamp(top + 2, source.height)
        .toInt();

    final cropW = math.max(2, right - left);
    final cropH = math.max(2, bottom - top);

    var cropped = img.copyCrop(
      source,
      x: left,
      y: top,
      width: cropW,
      height: cropH,
    );
    const maxCropDim = 1440;
    if (cropped.width > maxCropDim || cropped.height > maxCropDim) {
      if (cropped.width >= cropped.height) {
        cropped = img.copyResize(
          cropped,
          width: maxCropDim,
          interpolation: img.Interpolation.average,
        );
      } else {
        cropped = img.copyResize(
          cropped,
          height: maxCropDim,
          interpolation: img.Interpolation.average,
        );
      }
    }
    final compact = _encodeCompactChartImage(cropped);
    return CroppedImageResult(
      bytes: compact,
      width: cropped.width,
      height: cropped.height,
      filename: widget.filename,
    );
  }

  /// Compresses cropped chart screenshots cleanly for phone SQLite & Drive storage.
  Uint8List _encodeCompactChartImage(img.Image target) {
    final jpgBytes = Uint8List.fromList(img.encodeJpg(target, quality: 84));
    if (target.hasAlpha) {
      final pngBytes = Uint8List.fromList(img.encodePng(target, level: 9));
      return pngBytes.length <= jpgBytes.length * 1.15 ? pngBytes : jpgBytes;
    }
    return jpgBytes;
  }

  void _togglePreview() {
    if (_showPreview) {
      setState(() => _showPreview = false);
      return;
    }
    final res = _buildCroppedResult();
    if (res == null) return;
    setState(() {
      _previewResult = res;
      _showPreview = true;
    });
  }

  void _confirmInsert() {
    if (_isConfirming) return;
    setState(() => _isConfirming = true);
    final result = _previewResult ?? _buildCroppedResult();
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  Rect _computeImageDisplayRect(Size viewportSize) {
    final image = _workingImage;
    if (image == null || viewportSize.isEmpty) {
      return Rect.zero;
    }
    const padding = 20.0;
    final availW = math.max(40.0, viewportSize.width - padding * 2);
    final availH = math.max(40.0, viewportSize.height - padding * 2);
    final imgAspect = image.width / image.height;
    final boxAspect = availW / availH;

    double baseW;
    double baseH;
    if (imgAspect > boxAspect) {
      baseW = availW;
      baseH = availW / imgAspect;
    } else {
      baseH = availH;
      baseW = availH * imgAspect;
    }

    final scaledW = baseW * _zoom;
    final scaledH = baseH * _zoom;
    final center = Offset(viewportSize.width / 2, viewportSize.height / 2) +
        _panOffset;

    return Rect.fromCenter(
      center: center,
      width: scaledW,
      height: scaledH,
    );
  }

  _CropDragTarget _hitTestCropHandle(Offset localPos, Rect cropRect) {
    const cornerHit = 28.0;
    const edgeHit = 22.0;

    if ((localPos - cropRect.topLeft).distance <= cornerHit) {
      return _CropDragTarget.topLeft;
    }
    if ((localPos - cropRect.topRight).distance <= cornerHit) {
      return _CropDragTarget.topRight;
    }
    if ((localPos - cropRect.bottomLeft).distance <= cornerHit) {
      return _CropDragTarget.bottomLeft;
    }
    if ((localPos - cropRect.bottomRight).distance <= cornerHit) {
      return _CropDragTarget.bottomRight;
    }

    if ((localPos.dy - cropRect.top).abs() <= edgeHit &&
        localPos.dx >= cropRect.left - 8 &&
        localPos.dx <= cropRect.right + 8) {
      return _CropDragTarget.topEdge;
    }
    if ((localPos.dy - cropRect.bottom).abs() <= edgeHit &&
        localPos.dx >= cropRect.left - 8 &&
        localPos.dx <= cropRect.right + 8) {
      return _CropDragTarget.bottomEdge;
    }
    if ((localPos.dx - cropRect.left).abs() <= edgeHit &&
        localPos.dy >= cropRect.top - 8 &&
        localPos.dy <= cropRect.bottom + 8) {
      return _CropDragTarget.leftEdge;
    }
    if ((localPos.dx - cropRect.right).abs() <= edgeHit &&
        localPos.dy >= cropRect.top - 8 &&
        localPos.dy <= cropRect.bottom + 8) {
      return _CropDragTarget.rightEdge;
    }

    if (cropRect.contains(localPos)) {
      return _CropDragTarget.moveRect;
    }
    return _CropDragTarget.none;
  }

  void _applyDragDelta(Offset delta, Rect imageRect) {
    if (imageRect.width <= 1 || imageRect.height <= 1) return;
    final dxNorm = delta.dx / imageRect.width;
    final dyNorm = delta.dy / imageRect.height;
    const minSpan = 0.08;

    var l = _cropNorm.left;
    var t = _cropNorm.top;
    var r = _cropNorm.right;
    var b = _cropNorm.bottom;

    switch (_activeTarget) {
      case _CropDragTarget.topLeft:
        l = (l + dxNorm).clamp(0.0, r - minSpan);
        t = (t + dyNorm).clamp(0.0, b - minSpan);
        break;
      case _CropDragTarget.topRight:
        r = (r + dxNorm).clamp(l + minSpan, 1.0);
        t = (t + dyNorm).clamp(0.0, b - minSpan);
        break;
      case _CropDragTarget.bottomLeft:
        l = (l + dxNorm).clamp(0.0, r - minSpan);
        b = (b + dyNorm).clamp(t + minSpan, 1.0);
        break;
      case _CropDragTarget.bottomRight:
        r = (r + dxNorm).clamp(l + minSpan, 1.0);
        b = (b + dyNorm).clamp(t + minSpan, 1.0);
        break;
      case _CropDragTarget.topEdge:
        t = (t + dyNorm).clamp(0.0, b - minSpan);
        break;
      case _CropDragTarget.bottomEdge:
        b = (b + dyNorm).clamp(t + minSpan, 1.0);
        break;
      case _CropDragTarget.leftEdge:
        l = (l + dxNorm).clamp(0.0, r - minSpan);
        break;
      case _CropDragTarget.rightEdge:
        r = (r + dxNorm).clamp(l + minSpan, 1.0);
        break;
      case _CropDragTarget.moveRect:
        final w = r - l;
        final h = b - t;
        final nextL = (l + dxNorm).clamp(0.0, 1.0 - w);
        final nextT = (t + dyNorm).clamp(0.0, 1.0 - h);
        l = nextL;
        t = nextT;
        r = nextL + w;
        b = nextT + h;
        break;
      case _CropDragTarget.none:
        _panOffset += delta;
        return;
    }

    setState(() {
      _cropNorm = Rect.fromLTRB(l, t, r, b);
      _showPreview = false;
      _previewResult = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final isCompact = screenSize.width < 700;
    final dialogW = math.min(screenSize.width - (isCompact ? 16 : 64), 860.0);
    final dialogH = math.min(screenSize.height - (isCompact ? 24 : 56), 720.0);

    final cropPixelWidth = _workingImage == null
        ? 0
        : ((_cropNorm.width * _workingImage!.width).round());
    final cropPixelHeight = _workingImage == null
        ? 0
        : ((_cropNorm.height * _workingImage!.height).round());

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isCompact ? 8 : 24,
        vertical: isCompact ? 12 : 24,
      ),
      child: SizedBox(
        width: dialogW,
        height: dialogH,
        child: NotebookPageCard(
          padding: EdgeInsets.zero,
          borderRadius: 20,
          child: Column(
            children: [
              // Header
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: const BoxDecoration(
                  color: AppColors.warmCream,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  border: Border(
                    bottom: BorderSide(color: AppColors.subtleBorder),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.crop_rounded, color: AppColors.deepBrown),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Crop Screenshot',
                            style: AppTheme.serifStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (_workingImage != null)
                            Text(
                              'Freeform • $cropPixelWidth × $cropPixelHeight px',
                              style: AppTheme.sansStyle(
                                fontSize: 12,
                                color: AppColors.mutedInk,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancel',
                      onPressed: () => Navigator.of(context).pop(null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),

              // Main Cropper / Preview Canvas
              Expanded(
                child: _isProcessing
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.deepBrown,
                        ),
                      )
                    : _decodeError != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _decodeError!,
                                style: AppTheme.sansStyle(
                                  color: AppColors.terracottaAlert,
                                  fontWeight: FontWeight.w600,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : _showPreview && _previewResult != null
                            ? Container(
                                color: AppColors.paperBeige.withValues(alpha: 0.4),
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  children: [
                                    Text(
                                      'Preview (${_previewResult!.width} × ${_previewResult!.height} px)',
                                      style: AppTheme.sansStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.deepBrown,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: AppColors.notebookWhite,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color: AppColors.subtleBorder,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: AppColors.parchmentShadow,
                                              blurRadius: 12,
                                              offset: Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        padding: const EdgeInsets.all(10),
                                        child: Image.memory(
                                          _previewResult!.bytes,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Container(
                                color: const Color(0xFF2B1C12),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final viewport = constraints.biggest;
                                    final imageRect =
                                        _computeImageDisplayRect(viewport);
                                    final cropRect = Rect.fromLTRB(
                                      imageRect.left +
                                          _cropNorm.left * imageRect.width,
                                      imageRect.top +
                                          _cropNorm.top * imageRect.height,
                                      imageRect.left +
                                          _cropNorm.right * imageRect.width,
                                      imageRect.top +
                                          _cropNorm.bottom * imageRect.height,
                                    );

                                    return GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onScaleStart: (details) {
                                        _baseZoom = _zoom;
                                        _activeTarget = _hitTestCropHandle(
                                          details.localFocalPoint,
                                          cropRect,
                                        );
                                      },
                                      onScaleUpdate: (details) {
                                        if (details.pointerCount >= 2 ||
                                            (details.scale - 1.0).abs() > 0.01) {
                                          setState(() {
                                            _zoom = (_baseZoom * details.scale)
                                                .clamp(1.0, 4.0);
                                            _panOffset +=
                                                details.focalPointDelta;
                                          });
                                          return;
                                        }
                                        _applyDragDelta(
                                          details.focalPointDelta,
                                          imageRect,
                                        );
                                      },
                                      onScaleEnd: (_) {
                                        _activeTarget = _CropDragTarget.none;
                                      },
                                      child: Stack(
                                        clipBehavior: Clip.hardEdge,
                                        children: [
                                          if (_displayBytes != null)
                                            Positioned.fromRect(
                                              rect: imageRect,
                                              child: Image.memory(
                                                _displayBytes!,
                                                fit: BoxFit.fill,
                                                gaplessPlayback: true,
                                              ),
                                            ),
                                          Positioned.fill(
                                            child: CustomPaint(
                                              painter: _CropOverlayPainter(
                                                cropRect: cropRect,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
              ),

              // Controls & Actions Bar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: const BoxDecoration(
                  color: AppColors.warmCream,
                  borderRadius:
                      BorderRadius.vertical(bottom: Radius.circular(20)),
                  border: Border(top: BorderSide(color: AppColors.subtleBorder)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Zoom & Rotate Toolbar
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Rotate Left',
                              onPressed: _isProcessing
                                  ? null
                                  : () => _rotate90(clockwise: false),
                              icon: const Icon(Icons.rotate_left_rounded),
                            ),
                            IconButton(
                              tooltip: 'Rotate Right',
                              onPressed: _isProcessing
                                  ? null
                                  : () => _rotate90(clockwise: true),
                              icon: const Icon(Icons.rotate_right_rounded),
                            ),
                            TextButton.icon(
                              onPressed: _isProcessing ? null : _resetCrop,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Reset'),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.zoom_in_rounded,
                              size: 18,
                              color: AppColors.mutedInk,
                            ),
                            SizedBox(
                              width: isCompact ? 110 : 150,
                              child: Slider(
                                value: _zoom,
                                min: 1.0,
                                max: 4.0,
                                activeColor: AppColors.deepBrown,
                                inactiveColor: AppColors.subtleBorder,
                                onChanged: (v) => setState(() => _zoom = v),
                              ),
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          onPressed:
                              _workingImage == null ? null : _togglePreview,
                          icon: Icon(
                            _showPreview
                                ? Icons.crop_free_rounded
                                : Icons.visibility_outlined,
                            size: 17,
                          ),
                          label: Text(_showPreview ? 'Back to Crop' : 'Preview'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () => Navigator.of(context).pop(null),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          onPressed: (_workingImage == null || _isConfirming)
                              ? null
                              : _confirmInsert,
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: Text(
                            _isConfirming
                                ? 'Inserting…'
                                : 'Confirm & Insert',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  const _CropOverlayPainter({required this.cropRect});

  final Rect cropRect;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || cropRect.isEmpty) return;

    // Dim everything outside the crop rectangle.
    final overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRect(cropRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );

    // Crisp crop border.
    canvas.drawRect(
      cropRect,
      Paint()
        ..color = AppColors.notebookWhite
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Rule-of-thirds subtle guidelines.
    final gridPaint = Paint()
      ..color = AppColors.notebookWhite.withValues(alpha: 0.32)
      ..strokeWidth = 0.9;
    final dx = cropRect.width / 3;
    final dy = cropRect.height / 3;
    canvas.drawLine(
      Offset(cropRect.left + dx, cropRect.top),
      Offset(cropRect.left + dx, cropRect.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(cropRect.left + dx * 2, cropRect.top),
      Offset(cropRect.left + dx * 2, cropRect.bottom),
      gridPaint,
    );
    canvas.drawLine(
      Offset(cropRect.left, cropRect.top + dy),
      Offset(cropRect.right, cropRect.top + dy),
      gridPaint,
    );
    canvas.drawLine(
      Offset(cropRect.left, cropRect.top + dy * 2),
      Offset(cropRect.right, cropRect.top + dy * 2),
      gridPaint,
    );

    // Corner handles (warm parchment/white thick brackets).
    final cornerPaint = Paint()
      ..color = AppColors.warmCream
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    const len = 18.0;
    // Top-left
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(len, 0), cornerPaint);
    canvas.drawLine(cropRect.topLeft, cropRect.topLeft + const Offset(0, len), cornerPaint);
    // Top-right
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(-len, 0), cornerPaint);
    canvas.drawLine(cropRect.topRight, cropRect.topRight + const Offset(0, len), cornerPaint);
    // Bottom-left
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(len, 0), cornerPaint);
    canvas.drawLine(cropRect.bottomLeft, cropRect.bottomLeft + const Offset(0, -len), cornerPaint);
    // Bottom-right
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(-len, 0), cornerPaint);
    canvas.drawLine(cropRect.bottomRight, cropRect.bottomRight + const Offset(0, -len), cornerPaint);

    // Independent edge midpoint pills (top, bottom, left, right).
    final edgePaint = Paint()
      ..color = AppColors.warmCream
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    const edgeLen = 14.0;
    canvas.drawLine(
      Offset(cropRect.center.dx - edgeLen, cropRect.top),
      Offset(cropRect.center.dx + edgeLen, cropRect.top),
      edgePaint,
    );
    canvas.drawLine(
      Offset(cropRect.center.dx - edgeLen, cropRect.bottom),
      Offset(cropRect.center.dx + edgeLen, cropRect.bottom),
      edgePaint,
    );
    canvas.drawLine(
      Offset(cropRect.left, cropRect.center.dy - edgeLen),
      Offset(cropRect.left, cropRect.center.dy + edgeLen),
      edgePaint,
    );
    canvas.drawLine(
      Offset(cropRect.right, cropRect.center.dy - edgeLen),
      Offset(cropRect.right, cropRect.center.dy + edgeLen),
      edgePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect;
  }
}
