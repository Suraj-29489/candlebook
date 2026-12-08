import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

class NotebookImageEmbedPayload {
  const NotebookImageEmbedPayload({
    required this.imageId,
    required this.storagePath,
    this.displayWidth,
    this.sizePreset,
    this.caption,
  });

  final String imageId;
  final String storagePath;
  final double? displayWidth;
  final String? sizePreset;
  final String? caption;

  String toJsonString() {
    final preset =
        sizePreset ?? NotebookDocumentCodec.sizePresetFromWidth(displayWidth);
    final width =
        displayWidth ?? NotebookDocumentCodec.widthForSizePreset(preset);
    return jsonEncode({
      'imageId': imageId,
      'storagePath': storagePath,
      'displayWidth': width,
      'sizePreset': preset,
      if (caption != null && caption!.isNotEmpty) 'caption': caption,
    });
  }

  static NotebookImageEmbedPayload? tryParse(dynamic data) {
    try {
      Map<dynamic, dynamic>? map;
      if (data is String) {
        final decoded = jsonDecode(data);
        if (decoded is Map) map = decoded;
      } else if (data is Map) {
        map = data;
      }
      if (map != null) {
        final w = (map['displayWidth'] as num?)?.toDouble();
        final rawPreset = map['sizePreset'] as String?;
        final preset = (rawPreset != null && rawPreset.isNotEmpty)
            ? rawPreset.toUpperCase()
            : NotebookDocumentCodec.sizePresetFromWidth(w);
        return NotebookImageEmbedPayload(
          imageId: (map['imageId'] as String?) ?? '',
          storagePath: (map['storagePath'] as String?) ?? '',
          displayWidth: w ?? NotebookDocumentCodec.widthForSizePreset(preset),
          sizePreset: preset,
          caption: map['caption'] as String?,
        );
      }
    } catch (_) {}
    return null;
  }
}

/// Custom Quill EmbedBuilder rendering locked in-flow block screenshots
/// between paragraphs, with S/M/L/Full presets, Crop, Replace, Zoom & Remove.
class NotebookImageEmbedBuilder extends EmbedBuilder {
  NotebookImageEmbedBuilder({
    required this.onResize,
    required this.onReplace,
    required this.onDelete,
    this.onCrop,
  });

  static const String embedType = 'candlebook_image';

  final Future<void> Function(
    int offset,
    NotebookImageEmbedPayload payload,
    double nextWidth,
  ) onResize;
  final Future<void> Function(
    int offset,
    NotebookImageEmbedPayload payload,
  ) onReplace;
  final Future<void> Function(
    int offset,
    NotebookImageEmbedPayload payload,
  ) onDelete;
  final Future<void> Function(
    int offset,
    NotebookImageEmbedPayload payload,
  )? onCrop;

  @override
  String get key => embedType;

  @override
  bool get expanded => false;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final payload = NotebookImageEmbedPayload.tryParse(embedContext.node.value.data);
    if (payload == null || payload.imageId.isEmpty) {
      return const SizedBox.shrink();
    }

    return _InlineNotebookImageCard(
      payload: payload,
      readOnly: embedContext.readOnly,
      onResize: (w) => onResize(embedContext.node.offset, payload, w),
      onCrop: onCrop == null
          ? null
          : () => onCrop!(embedContext.node.offset, payload),
      onReplace: () => onReplace(embedContext.node.offset, payload),
      onDelete: () => onDelete(embedContext.node.offset, payload),
    );
  }
}

class _InlineNotebookImageCard extends ConsumerStatefulWidget {
  const _InlineNotebookImageCard({
    required this.payload,
    required this.readOnly,
    required this.onResize,
    required this.onReplace,
    required this.onDelete,
    this.onCrop,
  });

  final NotebookImageEmbedPayload payload;
  final bool readOnly;
  final Future<void> Function(double nextWidth) onResize;
  final Future<void> Function()? onCrop;
  final Future<void> Function() onReplace;
  final Future<void> Function() onDelete;

  @override
  ConsumerState<_InlineNotebookImageCard> createState() =>
      _InlineNotebookImageCardState();
}

class _InlineNotebookImageCardState
    extends ConsumerState<_InlineNotebookImageCard> {
  JournalImageRecord? _record;
  Uint8List? _bytes;
  bool _loading = true;
  bool _showControls = false;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant _InlineNotebookImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.payload.imageId != widget.payload.imageId ||
        oldWidget.payload.storagePath != widget.payload.storagePath) {
      _loadImage();
    }
  }

  Future<void> _loadImage() async {
    setState(() => _loading = true);
    final repo = ref.read(journalRepositoryProvider);
    final rec = await repo.getImageById(widget.payload.imageId);
    Uint8List? resolved;
    if (rec != null) {
      resolved = await repo.resolveImageBytes(rec);
    } else if (widget.payload.storagePath.isNotEmpty) {
      resolved = await ref
          .read(supabaseServiceProvider)
          .downloadImageBytes(widget.payload.storagePath);
    }

    if (!mounted) return;
    setState(() {
      _record = rec;
      _bytes = resolved;
      _loading = false;
    });
  }

  Future<void> _retryUpload() async {
    final rec = _record;
    if (rec == null || _retrying) return;
    setState(() => _retrying = true);
    final updated = await ref.read(journalRepositoryProvider).uploadSingleImage(rec);
    if (!mounted) return;
    setState(() {
      _record = updated;
      _retrying = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final maxAvailWidth = (MediaQuery.sizeOf(context).width - 96).clamp(180.0, 680.0);
    final targetWidth =
        (widget.payload.displayWidth ?? 420.0).clamp(160.0, maxAvailWidth);
    final aspect = _record?.aspectRatio ?? 1.5;
    final uploadFailed = _record?.uploadStatus == ImageUploadStatus.failed;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: targetWidth,
          child: MouseRegion(
            onEnter: (_) => setState(() => _showControls = true),
            onExit: (_) => setState(() => _showControls = false),
            child: GestureDetector(
              onTap: widget.readOnly
                  ? null
                  : () => setState(() => _showControls = !_showControls),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.notebookWhite,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _showControls
                        ? AppColors.deepBrown
                        : AppColors.subtleBorder,
                    width: _showControls ? 1.5 : 1.0,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.parchmentShadow,
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _loading
                          ? AspectRatio(
                              aspectRatio: aspect,
                              child: Container(
                                color: AppColors.warmCream,
                                alignment: Alignment.center,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.deepBrown,
                                ),
                              ),
                            )
                          : _bytes != null
                              ? GestureDetector(
                                  onTap: () {
                                    final bytes = _bytes;
                                    if (bytes == null) return;
                                    showDialog<void>(
                                      context: context,
                                      builder: (ctx) => Dialog.fullscreen(
                                        backgroundColor: AppColors.darkEspresso
                                            .withValues(alpha: 0.94),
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
                                                icon: const Icon(
                                                    Icons.close_rounded),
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
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                  ),
                                )
                              : AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: Container(
                                    color: AppColors.warmCream,
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.broken_image_outlined,
                                          color: AppColors.mutedInk,
                                          size: 28,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Image unavailable offline',
                                          style: AppTheme.sansStyle(
                                            fontSize: 12.5,
                                            color: AppColors.mutedInk,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        TextButton(
                                          onPressed: _loadImage,
                                          child: const Text('Reload'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                    ),
                    if (uploadFailed)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.terracottaAlert
                                .withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                size: 15,
                                color: AppColors.terracottaAlert,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Saved locally — upload failed',
                                  style: AppTheme.sansStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.terracottaAlert,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _retrying ? null : _retryUpload,
                                child: Text(_retrying ? 'Retrying…' : 'Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!widget.readOnly && _showControls) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.warmCream,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.warmDivider),
                        ),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _SizeChip(
                              label: 'S',
                              isActive: (widget.payload.sizePreset ??
                                      NotebookDocumentCodec.sizePresetFromWidth(
                                          targetWidth)) ==
                                  'S',
                              onTap: () => widget.onResize(
                                NotebookDocumentCodec.widthForSizePreset('S',
                                    maxWidth: maxAvailWidth),
                              ),
                            ),
                            _SizeChip(
                              label: 'M',
                              isActive: (widget.payload.sizePreset ??
                                      NotebookDocumentCodec.sizePresetFromWidth(
                                          targetWidth)) ==
                                  'M',
                              onTap: () => widget.onResize(
                                NotebookDocumentCodec.widthForSizePreset('M',
                                    maxWidth: maxAvailWidth),
                              ),
                            ),
                            _SizeChip(
                              label: 'L',
                              isActive: (widget.payload.sizePreset ??
                                      NotebookDocumentCodec.sizePresetFromWidth(
                                          targetWidth)) ==
                                  'L',
                              onTap: () => widget.onResize(
                                NotebookDocumentCodec.widthForSizePreset('L',
                                    maxWidth: maxAvailWidth),
                              ),
                            ),
                            _SizeChip(
                              label: 'Full',
                              isActive: targetWidth >= maxAvailWidth - 12,
                              onTap: () => widget.onResize(maxAvailWidth),
                            ),
                            if (widget.onCrop != null)
                              TextButton.icon(
                                onPressed: widget.onCrop,
                                icon: const Icon(Icons.crop_rounded, size: 16),
                                label: const Text('Crop'),
                              ),
                            TextButton.icon(
                              onPressed: widget.onReplace,
                              icon: const Icon(Icons.crop_rotate_rounded,
                                  size: 16),
                              label: const Text('Replace'),
                            ),
                            TextButton.icon(
                              onPressed: widget.onDelete,
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.terracottaAlert,
                              ),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 16),
                              label: const Text('Remove'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SizeChip extends StatelessWidget {
  const _SizeChip({
    required this.label,
    required this.onTap,
    this.isActive = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: isActive ? AppColors.deepBrown : AppColors.notebookWhite,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? AppColors.deepBrown : AppColors.subtleBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTheme.sansStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: isActive ? Colors.white : AppColors.deepBrown,
          ),
        ),
      ),
    );
  }
}

/// Renders standard Quill inline image embeds (`{"insert": {"image": ...}}`)
/// synced from the Website rich-text editor (`data:image/...;base64,...`,
/// `candlebook://image/<id>`, or remote URLs) inline inside `QuillEditor`.
class WebInlineImageEmbedBuilder extends EmbedBuilder {
  WebInlineImageEmbedBuilder({required this.onDelete});

  final Future<void> Function(int offset, String? imageId) onDelete;

  @override
  String get key => BlockEmbed.imageType;

  @override
  bool get expanded => false;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final raw = embedContext.node.value.data?.toString() ?? '';
    if (raw.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    return _WebInlineImageCard(
      rawSource: raw.trim(),
      readOnly: embedContext.readOnly,
      onDelete: (imgId) => onDelete(embedContext.node.offset, imgId),
    );
  }
}

class _WebInlineImageCard extends ConsumerStatefulWidget {
  const _WebInlineImageCard({
    required this.rawSource,
    required this.readOnly,
    required this.onDelete,
  });

  final String rawSource;
  final bool readOnly;
  final Future<void> Function(String? imageId) onDelete;

  @override
  ConsumerState<_WebInlineImageCard> createState() =>
      _WebInlineImageCardState();
}

class _WebInlineImageCardState extends ConsumerState<_WebInlineImageCard> {
  Uint8List? _bytes;
  String? _imageId;
  bool _loading = true;
  bool _showControls = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _WebInlineImageCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawSource != widget.rawSource) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final src = widget.rawSource;
    if (src.startsWith('data:image/')) {
      final decoded = NotebookDocumentCodec.tryDecodeDataImageUri(src);
      final id = NotebookDocumentCodec.deterministicInlineImageId(src);
      if (!mounted) return;
      setState(() {
        _imageId = id;
        _bytes = decoded?.bytes;
        _loading = false;
      });
      return;
    }

    String? imgId;
    if (src.startsWith('candlebook://image/')) {
      imgId = src.substring('candlebook://image/'.length).trim();
    } else if (src.startsWith('{')) {
      try {
        final decoded = jsonDecode(src);
        if (decoded is Map) {
          imgId = (decoded['imageId'] as String?)?.trim();
        }
      } catch (_) {}
    }

    if (imgId != null && imgId.isNotEmpty) {
      setState(() {
        _imageId = imgId;
        _loading = true;
      });
      final repo = ref.read(journalRepositoryProvider);
      final rec = await repo.getImageById(imgId);
      Uint8List? resolved;
      if (rec != null) {
        resolved = await repo.resolveImageBytes(rec);
      } else {
        resolved = await repo.onResolveRemoteImage?.call(imgId);
      }
      if (!mounted) return;
      setState(() {
        _bytes = resolved;
        _loading = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _imageId = null;
      _bytes = null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final maxAvailWidth =
        (MediaQuery.sizeOf(context).width - 84).clamp(180.0, 520.0);
    final isNetworkUrl = widget.rawSource.startsWith('http://') ||
        widget.rawSource.startsWith('https://');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: maxAvailWidth,
          child: GestureDetector(
            onLongPress: widget.readOnly
                ? null
                : () => setState(() => _showControls = !_showControls),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.notebookWhite,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _showControls
                      ? AppColors.deepBrown
                      : AppColors.subtleBorder,
                  width: _showControls ? 1.5 : 1.0,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: AppColors.parchmentShadow,
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _loading
                        ? AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Container(
                              color: AppColors.warmCream,
                              alignment: Alignment.center,
                              child: const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.deepBrown,
                              ),
                            ),
                          )
                        : _bytes != null
                            ? GestureDetector(
                                onTap: () {
                                  final bytes = _bytes;
                                  if (bytes == null) return;
                                  showDialog<void>(
                                    context: context,
                                    builder: (ctx) => Dialog.fullscreen(
                                      backgroundColor: AppColors.darkEspresso
                                          .withValues(alpha: 0.94),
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
                                              icon: const Icon(
                                                  Icons.close_rounded),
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
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                ),
                              )
                            : isNetworkUrl
                                ? Image.network(
                                    widget.rawSource,
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) =>
                                        _brokenPlaceholder(),
                                  )
                                : _brokenPlaceholder(),
                  ),
                  if (!widget.readOnly && _showControls) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          onPressed: () => widget.onDelete(_imageId),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.terracottaAlert,
                          ),
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 16),
                          label: const Text('Remove'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _brokenPlaceholder() {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        color: AppColors.warmCream,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.broken_image_outlined,
              color: AppColors.mutedInk,
              size: 26,
            ),
            const SizedBox(height: 6),
            Text(
              'Image unavailable offline',
              style: AppTheme.sansStyle(
                fontSize: 12,
                color: AppColors.mutedInk,
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: _resolve,
              child: const Text('Reload'),
            ),
          ],
        ),
      ),
    );
  }
}
