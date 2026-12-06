import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/features/journal_editor/models/canvas_image_item.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

enum _CornerHandle { topLeft, topRight, bottomLeft, bottomRight }

/// A freely draggable and 4-corner-resizable screenshot placed directly on the
/// ruled notebook page.
class FreeformCanvasImage extends ConsumerStatefulWidget {
  const FreeformCanvasImage({
    super.key,
    required this.item,
    required this.isSelected,
    required this.maxPageWidth,
    required this.onSelect,
    required this.onUpdate,
    required this.onInteractionEnd,
    this.onLoadedBytes,
  });

  final CanvasImageItem item;
  final bool isSelected;
  final double maxPageWidth;
  final VoidCallback onSelect;
  final ValueChanged<CanvasImageItem> onUpdate;
  final VoidCallback onInteractionEnd;
  final ValueChanged<Uint8List>? onLoadedBytes;

  /// Extra padding around the image bounds so all 4 corner handles remain
  /// fully hit-testable inside the Positioned widget.
  static const double handleMargin = 14.0;

  @override
  ConsumerState<FreeformCanvasImage> createState() =>
      _FreeformCanvasImageState();
}

class _FreeformCanvasImageState extends ConsumerState<FreeformCanvasImage> {
  JournalImageRecord? _record;
  Uint8List? _bytes;
  bool _loading = true;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant FreeformCanvasImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.imageId != widget.item.imageId ||
        oldWidget.item.storagePath != widget.item.storagePath) {
      _loadImage();
    }
  }

  Future<void> _loadImage() async {
    setState(() => _loading = true);
    final repo = ref.read(journalRepositoryProvider);
    final rec = await repo.getImageById(widget.item.imageId);
    Uint8List? resolved;
    if (rec != null) {
      resolved = await repo.resolveImageBytes(rec);
    } else if (widget.item.storagePath.isNotEmpty) {
      resolved = await ref
          .read(supabaseServiceProvider)
          .downloadImageBytes(widget.item.storagePath);
    }
    if (!mounted) return;
    setState(() {
      _record = rec;
      _bytes = resolved;
      _loading = false;
    });
    if (resolved != null) {
      widget.onLoadedBytes?.call(resolved);
    }
  }

  Future<void> _retryUpload() async {
    final rec = _record;
    if (rec == null || _retrying) return;
    setState(() => _retrying = true);
    final updated =
        await ref.read(journalRepositoryProvider).uploadSingleImage(rec);
    if (!mounted) return;
    setState(() {
      _record = updated;
      _retrying = false;
    });
  }

  void _handleMove(Offset delta) {
    final cur = widget.item;
    final next = cur
        .copyWith(
          x: cur.x + delta.dx,
          y: cur.y + delta.dy,
        )
        .clampedToBounds(maxPageWidth: widget.maxPageWidth);
    widget.onUpdate(next);
  }

  void _handleCornerResize(_CornerHandle corner, Offset delta) {
    final cur = widget.item;
    final aspect = cur.naturalAspectRatio > 0.05
        ? cur.naturalAspectRatio
        : (cur.width / math.max(1.0, cur.height));
    const minW = CanvasImageItem.minWidth;
    const minH = CanvasImageItem.minHeight;
    final maxW = math.max(minW, widget.maxPageWidth);

    final anchorRight = cur.x + cur.width;
    final anchorBottom = cur.y + cur.height;

    double nextX = cur.x;
    double nextY = cur.y;
    double nextW = cur.width;
    double nextH = cur.height;

    if (cur.lockAspect) {
      final minAspectW = math.max(minW, minH * aspect);
      switch (corner) {
        case _CornerHandle.bottomRight:
          final wLimit = math.max(minAspectW, maxW - cur.x);
          nextW = (cur.width + delta.dx).clamp(minAspectW, wLimit).toDouble();
          nextH = nextW / aspect;
          break;
        case _CornerHandle.topRight:
          final wLimit = math.min(
            math.max(minAspectW, maxW - cur.x),
            math.max(minAspectW, anchorBottom * aspect),
          );
          nextW = (cur.width + delta.dx).clamp(minAspectW, wLimit).toDouble();
          nextH = nextW / aspect;
          nextY = (anchorBottom - nextH).clamp(0.0, anchorBottom - minH);
          break;
        case _CornerHandle.bottomLeft:
          final wLimit = math.max(minAspectW, anchorRight);
          nextW = (cur.width - delta.dx).clamp(minAspectW, wLimit).toDouble();
          nextH = nextW / aspect;
          nextX = (anchorRight - nextW).clamp(0.0, anchorRight - minW);
          break;
        case _CornerHandle.topLeft:
          final wLimit = math.min(
            math.max(minAspectW, anchorRight),
            math.max(minAspectW, anchorBottom * aspect),
          );
          nextW = (cur.width - delta.dx).clamp(minAspectW, wLimit).toDouble();
          nextH = nextW / aspect;
          nextX = (anchorRight - nextW).clamp(0.0, anchorRight - minW);
          nextY = (anchorBottom - nextH).clamp(0.0, anchorBottom - minH);
          break;
      }
    } else {
      switch (corner) {
        case _CornerHandle.bottomRight:
          nextW = (cur.width + delta.dx)
              .clamp(minW, math.max(minW, maxW - cur.x))
              .toDouble();
          nextH = (cur.height + delta.dy).clamp(minH, 2400.0).toDouble();
          break;
        case _CornerHandle.topRight:
          nextW = (cur.width + delta.dx)
              .clamp(minW, math.max(minW, maxW - cur.x))
              .toDouble();
          nextY = (cur.y + delta.dy)
              .clamp(0.0, math.max(0.0, anchorBottom - minH))
              .toDouble();
          nextH = math.max(minH, anchorBottom - nextY);
          break;
        case _CornerHandle.bottomLeft:
          nextX = (cur.x + delta.dx)
              .clamp(0.0, math.max(0.0, anchorRight - minW))
              .toDouble();
          nextW = math.max(minW, anchorRight - nextX);
          nextH = (cur.height + delta.dy).clamp(minH, 2400.0).toDouble();
          break;
        case _CornerHandle.topLeft:
          nextX = (cur.x + delta.dx)
              .clamp(0.0, math.max(0.0, anchorRight - minW))
              .toDouble();
          nextY = (cur.y + delta.dy)
              .clamp(0.0, math.max(0.0, anchorBottom - minH))
              .toDouble();
          nextW = math.max(minW, anchorRight - nextX);
          nextH = math.max(minH, anchorBottom - nextY);
          break;
      }
    }

    widget.onUpdate(
      cur
          .copyWith(
            x: nextX,
            y: nextY,
            width: nextW,
            height: nextH,
          )
          .clampedToBounds(maxPageWidth: widget.maxPageWidth),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final uploadFailed = _record?.uploadStatus == ImageUploadStatus.failed;
    const m = FreeformCanvasImage.handleMargin;

    return Positioned(
      left: item.x - m,
      top: item.y - m,
      width: item.width + m * 2,
      height: item.height + m * 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: m,
            top: m,
            width: item.width,
            height: item.height,
            child: GestureDetector(
              key: ValueKey('canvas_image_${item.imageId}'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onSelect,
              onPanStart: (_) => widget.onSelect(),
              onPanUpdate: (details) => _handleMove(details.delta),
              onPanEnd: (_) => widget.onInteractionEnd(),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.notebookWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: widget.isSelected
                        ? AppColors.deepBrown
                        : AppColors.subtleBorder,
                    width: widget.isSelected ? 2.0 : 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: widget.isSelected
                          ? AppColors.deepBrown.withValues(alpha: 0.22)
                          : AppColors.parchmentShadow,
                      blurRadius: widget.isSelected ? 16 : 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(4),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_loading)
                        Container(
                          color: AppColors.warmCream,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.deepBrown,
                          ),
                        )
                      else if (_bytes != null)
                        GestureDetector(
                          onDoubleTap: () {
                            final bytes = _bytes;
                            if (bytes == null) return;
                            showDialog<void>(
                              context: context,
                              builder: (ctx) => Dialog.fullscreen(
                                backgroundColor:
                                    AppColors.darkEspresso.withValues(alpha: 0.94),
                                child: Stack(
                                  children: [
                                    Center(
                                      child: InteractiveViewer(
                                        maxScale: 5.0,
                                        child: Image.memory(
                                          bytes,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      top: 16,
                                      right: 16,
                                      child: IconButton.filled(
                                        onPressed: () =>
                                            Navigator.of(ctx).pop(),
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                          child: Image.memory(
                            _bytes!,
                            cacheWidth: 900,
                            fit: item.lockAspect ? BoxFit.contain : BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                        )
                      else
                        Container(
                          color: AppColors.warmCream,
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.broken_image_outlined,
                                color: AppColors.mutedInk,
                                size: 22,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Image offline',
                                style: AppTheme.sansStyle(
                                  fontSize: 11,
                                  color: AppColors.mutedInk,
                                ),
                              ),
                              TextButton(
                                onPressed: _loadImage,
                                child: const Text('Reload'),
                              ),
                            ],
                          ),
                        ),
                      if (widget.isSelected)
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.darkEspresso
                                  .withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.open_with_rounded,
                                  size: 12,
                                  color: AppColors.notebookWhite,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${item.width.round()}×${item.height.round()}',
                                  style: AppTheme.sansStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.notebookWhite,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (uploadFailed)
                        Positioned(
                          left: 6,
                          right: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.notebookWhite
                                  .withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: AppColors.terracottaAlert),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.cloud_off_rounded,
                                  size: 13,
                                  color: AppColors.terracottaAlert,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    'Retry upload',
                                    style: AppTheme.sansStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.terracottaAlert,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: _retrying ? null : _retryUpload,
                                  child: Text(
                                    _retrying ? '…' : 'Retry',
                                    style: AppTheme.sansStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.deepBrown,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Four independent corner resize handles when selected.
          if (widget.isSelected) ...[
            _buildCornerHandle(
              corner: _CornerHandle.topLeft,
              left: 0,
              top: 0,
              keyName: 'resize_tl_${item.imageId}',
            ),
            _buildCornerHandle(
              corner: _CornerHandle.topRight,
              left: item.width,
              top: 0,
              keyName: 'resize_tr_${item.imageId}',
            ),
            _buildCornerHandle(
              corner: _CornerHandle.bottomLeft,
              left: 0,
              top: item.height,
              keyName: 'resize_bl_${item.imageId}',
            ),
            _buildCornerHandle(
              corner: _CornerHandle.bottomRight,
              left: item.width,
              top: item.height,
              keyName: 'resize_br_${item.imageId}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCornerHandle({
    required _CornerHandle corner,
    required double left,
    required double top,
    required String keyName,
  }) {
    const size = FreeformCanvasImage.handleMargin * 2;
    return Positioned(
      left: left,
      top: top,
      width: size,
      height: size,
      child: GestureDetector(
        key: ValueKey(keyName),
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => _handleCornerResize(corner, details.delta),
        onPanEnd: (_) => widget.onInteractionEnd(),
        child: Center(
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: AppColors.notebookWhite,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.deepBrown, width: 2.2),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.parchmentShadow,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating cream-and-brown toolbar anchored cleanly near the selected image.
class SelectedImageFloatingToolbar extends StatelessWidget {
  const SelectedImageFloatingToolbar({
    super.key,
    required this.item,
    required this.maxPageWidth,
    required this.canBringForward,
    required this.canSendBackward,
    required this.onPresetSmall,
    required this.onPresetMedium,
    required this.onPresetLarge,
    required this.onToggleLockAspect,
    required this.onCrop,
    required this.onReplace,
    required this.onBringForward,
    required this.onSendBackward,
    required this.onDelete,
  });

  final CanvasImageItem item;
  final double maxPageWidth;
  final bool canBringForward;
  final bool canSendBackward;
  final VoidCallback onPresetSmall;
  final VoidCallback onPresetMedium;
  final VoidCallback onPresetLarge;
  final VoidCallback onToggleLockAspect;
  final VoidCallback onCrop;
  final VoidCallback onReplace;
  final VoidCallback onBringForward;
  final VoidCallback onSendBackward;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isNarrow = maxPageWidth < 560;
    final toolbarWidth =
        math.min(maxPageWidth - 8, isNarrow ? maxPageWidth - 8 : 580.0)
            .clamp(220.0, 580.0);
    final preferredLeft = item.x + (item.width - toolbarWidth) / 2;
    final clampedLeft = preferredLeft
        .clamp(4.0, math.max(4.0, maxPageWidth - toolbarWidth - 4))
        .toDouble();

    final estimatedHeight = isNarrow ? 86.0 : 44.0;
    final placeBelow = item.y < (estimatedHeight + 16.0);
    final top = placeBelow
        ? (item.y + item.height + 10.0)
        : (item.y - estimatedHeight - 10.0);

    return Positioned(
      left: clampedLeft,
      top: math.max(4.0, top),
      width: toolbarWidth,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.notebookWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.subtleBorder, width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33704628),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            children: [
              _PresetButton(
                label: 'Small',
                active: (item.width - 180).abs() < 12,
                onTap: onPresetSmall,
              ),
              _PresetButton(
                label: 'Medium',
                active: (item.width - 320).abs() < 12,
                onTap: onPresetMedium,
              ),
              _PresetButton(
                label: 'Large',
                active: (item.width - 480).abs() < 12,
                onTap: onPresetLarge,
              ),
              const _ToolbarSep(),
              Tooltip(
                message: item.lockAspect
                    ? 'Aspect ratio locked (tap for freeform stretch)'
                    : 'Freeform stretch active (tap to lock aspect)',
                child: InkWell(
                  onTap: onToggleLockAspect,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: item.lockAspect
                          ? AppColors.warmCream
                          : AppColors.deepBrown,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.subtleBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.lockAspect
                              ? Icons.aspect_ratio_rounded
                              : Icons.open_in_full_rounded,
                          size: 14,
                          color: item.lockAspect
                              ? AppColors.deepBrown
                              : AppColors.notebookWhite,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          item.lockAspect ? 'Lock' : 'Stretch',
                          style: AppTheme.sansStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: item.lockAspect
                                ? AppColors.deepBrown
                                : AppColors.notebookWhite,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const _ToolbarSep(),
              _IconAction(
                tooltip: 'Crop image',
                icon: Icons.crop_rounded,
                onTap: onCrop,
              ),
              _IconAction(
                tooltip: 'Replace image',
                icon: Icons.swap_horiz_rounded,
                onTap: onReplace,
              ),
              _IconAction(
                tooltip: 'Bring forward',
                icon: Icons.flip_to_front_rounded,
                enabled: canBringForward,
                onTap: onBringForward,
              ),
              _IconAction(
                tooltip: 'Send backward',
                icon: Icons.flip_to_back_rounded,
                enabled: canSendBackward,
                onTap: onSendBackward,
              ),
              _IconAction(
                tooltip: 'Delete image',
                icon: Icons.delete_outline_rounded,
                color: AppColors.terracottaAlert,
                onTap: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetButton extends StatelessWidget {
  const _PresetButton({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.deepBrown : AppColors.warmCream,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? AppColors.deepBrown : AppColors.subtleBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTheme.sansStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? AppColors.notebookWhite : AppColors.deepBrown,
          ),
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.enabled = true,
    this.color = AppColors.deepBrown,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool enabled;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(32, 32),
        padding: const EdgeInsets.all(4),
      ),
      onPressed: enabled ? onTap : null,
      icon: Icon(
        icon,
        size: 18,
        color: enabled ? color : AppColors.faintInk,
      ),
    );
  }
}

class _ToolbarSep extends StatelessWidget {
  const _ToolbarSep();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: AppColors.warmDivider,
    );
  }
}
