import 'dart:async';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/image_cropper/freeform_image_cropper_dialog.dart';
import 'package:candlebook/features/journal_editor/models/canvas_image_item.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/features/journal_editor/widgets/conflict_resolution_dialog.dart';
import 'package:candlebook/features/journal_editor/widgets/freeform_canvas_image.dart';
import 'package:candlebook/features/journal_editor/widgets/notebook_divider_embed.dart';
import 'package:candlebook/features/journal_editor/widgets/notebook_image_embed.dart';
import 'package:candlebook/features/journal_editor/widgets/synchronized_ruled_lines.dart';
import 'package:candlebook/shared/models/app_preferences_model.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';
import 'package:candlebook/shared/widgets/sync_status_badge.dart';

/// Core Ruled Notebook Journal Editor supporting free writing, optional
/// default sections, custom tags, text highlights, freely positioned &
/// resizable screenshots, autosave, offline drafts, and conflict resolution.
class JournalEditorScreen extends ConsumerStatefulWidget {
  const JournalEditorScreen({
    super.key,
    required this.dateKey,
  });

  final String dateKey;

  @override
  ConsumerState<JournalEditorScreen> createState() =>
      _JournalEditorScreenState();
}

class _JournalEditorScreenState extends ConsumerState<JournalEditorScreen> {
  late DateTime _entryDate;
  late TextEditingController _titleController;
  late QuillController _quillController;
  late FocusNode _editorFocusNode;
  late ScrollController _pageScrollController;
  late ScrollController _editorScrollController;

  JournalEntry? _currentEntry;
  String? _selectedMood;
  bool _showMarginLine = true;
  List<String> _selectedTagIds = [];
  List<CanvasImageItem> _canvasImages = [];
  String? _selectedCanvasImageId;
  final Map<String, Uint8List> _imageBytesCache = {};
  double _lastCanvasWidth = 640.0;

  bool _isLoading = true;
  bool _isDirty = false;
  bool _isSaving = false;
  DateTime? _lastSavedAt;
  Timer? _autosaveTimer;
  double _scrollOffset = 0.0;
  bool _showSectionTemplates = false;
  int _editorRevision = 0;
  int _controllerGeneration = 0;

  final _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _entryDate = JournalDateUtils.fromDateKey(widget.dateKey);
    _titleController = TextEditingController();
    _quillController = QuillController.basic();
    _editorFocusNode = FocusNode();
    _pageScrollController = ScrollController()
      ..addListener(() {
        if (!mounted) return;
        setState(() {
          _scrollOffset = _pageScrollController.offset;
        });
      });
    _editorScrollController = ScrollController();

    _titleController.addListener(_onDocumentEdited);
    _loadEntry();
  }

  @override
  void didUpdateWidget(covariant JournalEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dateKey != widget.dateKey) {
      _flushPendingSaveSync();
      _entryDate = JournalDateUtils.fromDateKey(widget.dateKey);
      _loadEntry();
    }
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    if (_isDirty) {
      unawaited(_persistEntry(showFeedback: false, triggerSync: true));
    }
    _titleController.removeListener(_onDocumentEdited);
    _titleController.dispose();
    _quillController.removeListener(_onQuillChanged);
    _quillController.dispose();
    _editorFocusNode.dispose();
    _pageScrollController.dispose();
    _editorScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadEntry() async {
    setState(() => _isLoading = true);
    final user = ref.read(activeUserProvider);
    final repo = ref.read(journalRepositoryProvider);
    final existing = await repo.getEntryByDate(user.id, _entryDate);
    final defaultMargin = await repo.getPreference('default_margin_line');

    _quillController.removeListener(_onQuillChanged);

    final decodedDoc = existing != null
        ? NotebookDocumentCodec.decode(existing.contentJson)
        : const DecodedNotebookDocument(
            deltaOps: [
              {'insert': '\n'}
            ],
            canvasImages: [],
          );

    final doc = _safeQuillDocument(decodedDoc.deltaOps);

    final previousController = _quillController;
    _quillController = QuillController(
      document: doc,
      selection: const TextSelection.collapsed(offset: 0),
    )..addListener(_onQuillChanged);
    _controllerGeneration++;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      previousController.dispose();
    });

    _titleController.removeListener(_onDocumentEdited);
    _titleController.text = existing?.title ?? '';
    _titleController.addListener(_onDocumentEdited);

    if (!mounted) return;
    setState(() {
      _currentEntry = existing;
      _selectedMood = existing?.mood;
      _showMarginLine = existing?.showMarginLine ?? (defaultMargin != 'false');
      _selectedTagIds = List<String>.from(existing?.tagIds ?? const []);
      _canvasImages = List<CanvasImageItem>.from(decodedDoc.canvasImages);
      _selectedCanvasImageId = null;
      _isLoading = false;
      _isDirty = false;
      _lastSavedAt = existing?.updatedAt.toLocal();
      _editorRevision++;
    });
  }

  Document _safeQuillDocument(List<dynamic> deltaOps) {
    try {
      final sanitized = NotebookDocumentCodec.sanitizeDeltaOps(deltaOps);
      if (sanitized.isNotEmpty) {
        return Document.fromJson(sanitized);
      }
    } catch (_) {}
    return Document();
  }

  void _onQuillChanged() {
    if (mounted) {
      setState(() => _editorRevision++);
    }
    _onDocumentEdited();
  }

  void _onDocumentEdited() {
    if (_isLoading) return;
    if (!_isDirty) {
      setState(() => _isDirty = true);
    }
    if (!ref.read(appPreferencesProvider).autoSaveEnabled) return;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted && _isDirty) {
        _persistEntry(showFeedback: false, triggerSync: true);
      }
    });
  }

  Future<void> _flushPendingSaveSync() async {
    _autosaveTimer?.cancel();
    if (_isDirty) {
      await _persistEntry(showFeedback: false, triggerSync: true);
    }
  }

  Future<JournalEntry?> _persistEntry({
    required bool showFeedback,
    required bool triggerSync,
  }) async {
    if (_isSaving) return _currentEntry;
    setState(() => _isSaving = true);

    try {
      final user = ref.read(activeUserProvider);
      final repo = ref.read(journalRepositoryProvider);
      final opsJson = NotebookDocumentCodec.encode(
        deltaOps: _quillController.document.toDelta().toJson(),
        canvasImages: _canvasImages,
      );
      final plain = _quillController.document.toPlainText().trimRight();

      final saved = await repo.saveEntry(
        id: _currentEntry?.id,
        userId: user.id,
        entryDate: _entryDate,
        title: _titleController.text,
        contentJson: opsJson,
        plainText: plain,
        mood: _selectedMood,
        showMarginLine: _showMarginLine,
        tagIds: _selectedTagIds,
        triggerSync: triggerSync,
      );

      if (!mounted) return saved;
      setState(() {
        _currentEntry = saved;
        _isDirty = false;
        _isSaving = false;
        _lastSavedAt = saved.updatedAt.toLocal();
      });

      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Journal page saved')),
        );
      }
      return saved;
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save draft: $e')),
        );
      }
      return null;
    }
  }

  Future<void> _deleteEntry() async {
    final entry = _currentEntry;
    if (entry == null) {
      if (mounted) context.pop();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Journal Page?'),
        content: Text(
          'Remove the entry for ${JournalDateUtils.formatReadableDate(_entryDate)}? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Page'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.terracottaAlert,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    _autosaveTimer?.cancel();
    _isDirty = false;
    await ref.read(journalRepositoryProvider).deleteEntry(entry);
    if (mounted) context.pop();
  }

  Future<void> _openConflictDialog() async {
    final entry = _currentEntry;
    final remote = entry?.remoteConflictVersion;
    if (entry == null || remote == null) return;

    final choice = await ConflictResolutionDialog.show(
      context,
      localEntry: entry,
      remoteVersion: remote,
    );
    if (choice == null || !mounted) return;

    final repo = ref.read(journalRepositoryProvider);
    JournalEntry updated;
    switch (choice) {
      case ConflictChoice.keepLocal:
        updated = await repo.resolveConflictKeepLocal(entry);
        break;
      case ConflictChoice.keepRemote:
        updated = await repo.resolveConflictKeepRemote(entry);
        break;
      case ConflictChoice.mergeBoth:
        updated = await repo.resolveConflictMergeBoth(entry);
        break;
    }

    if (!mounted) return;
    final decoded = NotebookDocumentCodec.decode(updated.contentJson);
    _quillController.removeListener(_onQuillChanged);
    final previousController = _quillController;
    _quillController = QuillController(
      document: _safeQuillDocument(decoded.deltaOps),
      selection: const TextSelection.collapsed(offset: 0),
    )..addListener(_onQuillChanged);
    _controllerGeneration++;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      previousController.dispose();
    });
    _titleController.text = updated.title;

    setState(() {
      _currentEntry = updated;
      _selectedMood = updated.mood;
      _canvasImages = decoded.canvasImages;
      _selectedCanvasImageId = null;
      _isDirty = false;
    });
  }

  // --------------------------------------------------------------------------
  // Image Picking, Automatic Cropping & Free-Positioned Canvas Controls
  // --------------------------------------------------------------------------

  Future<void> _pickAndInsertImage({String? replaceCanvasImageId}) async {
    final source = await _chooseImageSource();
    if (source == null || !mounted) return;

    Uint8List rawBytes;
    String? filename;

    try {
      if (source == _ImagePickMode.file) {
        final picked = await FilePicker.pickFile(type: FileType.image);
        if (picked == null) return;
        rawBytes = await picked.readAsBytes();
        filename = picked.name;
      } else {
        final picked = await _imagePicker.pickImage(
          source: source == _ImagePickMode.camera
              ? ImageSource.camera
              : ImageSource.gallery,
        );
        if (picked == null) return;
        rawBytes = await picked.readAsBytes();
        filename = picked.name;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not read selected image: $e')),
        );
      }
      return;
    }

    if (!mounted) return;
    if (rawBytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selected image could not be loaded.')),
      );
      return;
    }

    // Mandatory automatic crop interface before inserting.
    final cropped = await FreeformImageCropperDialog.show(
      context,
      imageBytes: rawBytes,
      filename: filename,
    );

    if (cropped == null || !mounted) {
      return; // User cancelled cropping; insert nothing.
    }

    final ensuredEntry = _currentEntry ??
        await _persistEntry(showFeedback: false, triggerSync: false);
    if (ensuredEntry == null || !mounted) return;

    final user = ref.read(activeUserProvider);
    final repo = ref.read(journalRepositoryProvider);
    final aspect = cropped.height > 0 ? cropped.width / cropped.height : 1.5;

    final savedImg = await repo.saveCroppedImage(
      userId: user.id,
      entryId: ensuredEntry.id,
      pngBytes: cropped.bytes,
      width: cropped.width,
      height: cropped.height,
      originalFilename: cropped.filename,
      displayWidth: 320.0,
    );
    _imageBytesCache[savedImg.id] = cropped.bytes;

    if (!mounted) return;

    if (replaceCanvasImageId != null) {
      final idx =
          _canvasImages.indexWhere((e) => e.imageId == replaceCanvasImageId);
      if (idx != -1) {
        final oldItem = _canvasImages[idx];
        final nextWidth = oldItem.width.clamp(
          CanvasImageItem.minWidth,
          math.max(CanvasImageItem.minWidth, _lastCanvasWidth),
        );
        final nextHeight = (nextWidth / aspect).clamp(
          CanvasImageItem.minHeight,
          1200.0,
        );
        final replacement = oldItem
            .copyWith(
              imageId: savedImg.id,
              storagePath: savedImg.storagePath,
              width: nextWidth.toDouble(),
              height: nextHeight.toDouble(),
              naturalAspectRatio: aspect,
            )
            .clampedToBounds(maxPageWidth: _lastCanvasWidth);

        setState(() {
          _canvasImages = [..._canvasImages]..[idx] = replacement;
          _selectedCanvasImageId = replacement.imageId;
        });
        await repo.deleteImage(oldItem.imageId);
      }
    } else {
      final defaultW = math.min(320.0, math.max(180.0, _lastCanvasWidth * 0.65));
      final defaultH = (defaultW / aspect).clamp(CanvasImageItem.minHeight, 620.0);
      final maxZ = _canvasImages.fold<int>(
        -1,
        (best, item) => math.max(best, item.zIndex),
      );
      final stagger = (_canvasImages.length % 4) * 22.0;
      final startX = (24.0 + stagger)
          .clamp(0.0, math.max(0.0, _lastCanvasWidth - defaultW));
      final startY = (_scrollOffset + 150.0 + stagger).clamp(110.0, 2400.0);

      final item = CanvasImageItem(
        imageId: savedImg.id,
        storagePath: savedImg.storagePath,
        x: startX.toDouble(),
        y: startY.toDouble(),
        width: defaultW.toDouble(),
        height: defaultH.toDouble(),
        zIndex: maxZ + 1,
        lockAspect: true,
        naturalAspectRatio: aspect,
      ).clampedToBounds(maxPageWidth: _lastCanvasWidth);

      setState(() {
        _canvasImages = [..._canvasImages, item];
        _selectedCanvasImageId = item.imageId;
      });
    }

    if (savedImg.uploadStatus == ImageUploadStatus.failed && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Image placed on page locally; cloud upload can be retried on the image.',
          ),
        ),
      );
    }

    _onDocumentEdited();
    await _persistEntry(showFeedback: false, triggerSync: true);
  }

  Future<void> _recropCanvasImage(CanvasImageItem item) async {
    var bytes = _imageBytesCache[item.imageId];
    if (bytes == null) {
      final repo = ref.read(journalRepositoryProvider);
      final rec = await repo.getImageById(item.imageId);
      if (rec != null) {
        bytes = await repo.resolveImageBytes(rec);
      }
    }
    if (!mounted || bytes == null || bytes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Image bytes are still loading.')),
        );
      }
      return;
    }

    final cropped = await FreeformImageCropperDialog.show(
      context,
      imageBytes: bytes,
      filename: 'cropped_${item.imageId}.png',
    );
    if (cropped == null || !mounted) return;

    final ensuredEntry = _currentEntry ??
        await _persistEntry(showFeedback: false, triggerSync: false);
    if (ensuredEntry == null || !mounted) return;

    final user = ref.read(activeUserProvider);
    final repo = ref.read(journalRepositoryProvider);
    final aspect = cropped.height > 0 ? cropped.width / cropped.height : 1.5;

    final savedImg = await repo.saveCroppedImage(
      userId: user.id,
      entryId: ensuredEntry.id,
      pngBytes: cropped.bytes,
      width: cropped.width,
      height: cropped.height,
      originalFilename: cropped.filename,
      displayWidth: item.width,
    );
    _imageBytesCache[savedImg.id] = cropped.bytes;

    final idx = _canvasImages.indexWhere((e) => e.imageId == item.imageId);
    if (idx != -1 && mounted) {
      final nextH = (item.width / aspect).clamp(CanvasImageItem.minHeight, 1200.0);
      final updated = item
          .copyWith(
            imageId: savedImg.id,
            storagePath: savedImg.storagePath,
            height: nextH.toDouble(),
            naturalAspectRatio: aspect,
          )
          .clampedToBounds(maxPageWidth: _lastCanvasWidth);

      setState(() {
        _canvasImages = [..._canvasImages]..[idx] = updated;
        _selectedCanvasImageId = updated.imageId;
      });
      await repo.deleteImage(item.imageId);
      _onDocumentEdited();
      await _persistEntry(showFeedback: false, triggerSync: true);
    }
  }

  void _updateCanvasImageLive(CanvasImageItem updated) {
    final idx = _canvasImages.indexWhere((e) => e.imageId == updated.imageId);
    if (idx == -1) return;
    setState(() {
      _canvasImages = [..._canvasImages]..[idx] = updated;
      if (!_isDirty) _isDirty = true;
    });
  }

  void _commitCanvasImageChange() {
    _onDocumentEdited();
  }

  void _applySizePreset(CanvasImageItem item, double targetWidth) {
    final clampedW = targetWidth.clamp(
      CanvasImageItem.minWidth,
      math.max(CanvasImageItem.minWidth, _lastCanvasWidth),
    );
    final aspect = item.naturalAspectRatio > 0.05
        ? item.naturalAspectRatio
        : (item.width / math.max(1.0, item.height));
    final nextH = (clampedW / aspect).clamp(CanvasImageItem.minHeight, 1200.0);
    final updated = item
        .copyWith(width: clampedW.toDouble(), height: nextH.toDouble())
        .clampedToBounds(maxPageWidth: _lastCanvasWidth);
    _updateCanvasImageLive(updated);
    _commitCanvasImageChange();
  }

  void _toggleAspectLock(CanvasImageItem item) {
    final updated = item.copyWith(lockAspect: !item.lockAspect);
    _updateCanvasImageLive(updated);
    _commitCanvasImageChange();
  }

  void _bringForward(CanvasImageItem item) {
    final sorted = [..._canvasImages]
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    final idx = sorted.indexWhere((e) => e.imageId == item.imageId);
    if (idx == -1 || idx == sorted.length - 1) return;

    final next = sorted[idx + 1];
    sorted[idx + 1] = item.copyWith(zIndex: idx + 1);
    sorted[idx] = next.copyWith(zIndex: idx);

    for (var i = 0; i < sorted.length; i++) {
      sorted[i] = sorted[i].copyWith(zIndex: i);
    }
    setState(() => _canvasImages = sorted);
    _commitCanvasImageChange();
  }

  void _sendBackward(CanvasImageItem item) {
    final sorted = [..._canvasImages]
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    final idx = sorted.indexWhere((e) => e.imageId == item.imageId);
    if (idx <= 0) return;

    final prev = sorted[idx - 1];
    sorted[idx - 1] = item.copyWith(zIndex: idx - 1);
    sorted[idx] = prev.copyWith(zIndex: idx);

    for (var i = 0; i < sorted.length; i++) {
      sorted[i] = sorted[i].copyWith(zIndex: i);
    }
    setState(() => _canvasImages = sorted);
    _commitCanvasImageChange();
  }

  Future<void> _deleteCanvasImage(CanvasImageItem item) async {
    setState(() {
      _canvasImages =
          _canvasImages.where((e) => e.imageId != item.imageId).toList();
      if (_selectedCanvasImageId == item.imageId) {
        _selectedCanvasImageId = null;
      }
    });
    await ref.read(journalRepositoryProvider).deleteImage(item.imageId);
    _onDocumentEdited();
    await _persistEntry(showFeedback: false, triggerSync: true);
  }

  Future<_ImagePickMode?> _chooseImageSource() async {
    if (kIsWeb) {
      return _ImagePickMode.file;
    }
    return showModalBottomSheet<_ImagePickMode>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from Gallery'),
                onTap: () => Navigator.of(ctx).pop(_ImagePickMode.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.folder_open_outlined),
                title: const Text('Browse Files'),
                onTap: () => Navigator.of(ctx).pop(_ImagePickMode.file),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a Photo'),
                onTap: () => Navigator.of(ctx).pop(_ImagePickMode.camera),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Legacy inline image embed helpers (kept for backwards compatibility)
  Future<void> _resizeLegacyInlineImage(
    int offset,
    NotebookImageEmbedPayload payload,
    double nextWidth,
  ) async {
    final updatedPayload = NotebookImageEmbedPayload(
      imageId: payload.imageId,
      storagePath: payload.storagePath,
      displayWidth: nextWidth,
      caption: payload.caption,
    );
    _quillController.replaceText(
      offset,
      1,
      CustomBlockEmbed(
        NotebookImageEmbedBuilder.embedType,
        updatedPayload.toJsonString(),
      ),
      TextSelection.collapsed(offset: offset + 1),
    );
    await ref
        .read(journalRepositoryProvider)
        .updateImageDisplayWidth(payload.imageId, nextWidth);
  }

  Future<void> _deleteLegacyInlineImage(
    int offset,
    NotebookImageEmbedPayload payload,
  ) async {
    _quillController.replaceText(
      offset,
      1,
      '',
      TextSelection.collapsed(offset: offset),
    );
    await ref.read(journalRepositoryProvider).deleteImage(payload.imageId);
  }

  Future<void> _deleteWebInlineImage(int offset, String? imageId) async {
    _quillController.replaceText(
      offset,
      1,
      '',
      TextSelection.collapsed(offset: offset),
    );
    if (imageId != null && imageId.isNotEmpty) {
      await ref.read(journalRepositoryProvider).deleteImage(imageId);
    }
  }

  // --------------------------------------------------------------------------
  // Sections, Headings, Dividers, Highlights, Tags
  // --------------------------------------------------------------------------

  void _insertHighlightedSection(String headingTitle) {
    final docLen = _quillController.document.length;
    var index = _quillController.selection.baseOffset.clamp(0, docLen - 1);
    final plain = _quillController.document.toPlainText();
    if (index > 0 && index <= plain.length && plain[index - 1] != '\n') {
      _quillController.document.insert(index, '\n');
      index += 1;
    }

    final delta = Delta()
      ..retain(index)
      ..insert(headingTitle, {
        'bold': true,
        'background': '#F6DF9F',
        'color': '#432815',
      })
      ..insert('\n', {'header': 2})
      ..insert('\n');

    _quillController.compose(
      delta,
      TextSelection.collapsed(offset: index + headingTitle.length + 1),
      ChangeSource.local,
    );
    _editorFocusNode.requestFocus();
  }

  void _insertCustomHeadingDialog() async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Insert Custom Heading'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g., Pre-Market Bias or Afternoon Review',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Insert'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (title != null && title.trim().isNotEmpty) {
      _insertHighlightedSection(title.trim());
    }
  }

  void _insertDivider() {
    final index = _quillController.selection.baseOffset
        .clamp(0, _quillController.document.length - 1);
    _quillController.replaceText(
      index,
      0,
      CustomBlockEmbed(NotebookDividerEmbedBuilder.embedType, 'hr'),
      TextSelection.collapsed(offset: index + 1),
    );
    _quillController.document.insert(index + 1, '\n');
    _quillController.updateSelection(
      TextSelection.collapsed(offset: index + 2),
      ChangeSource.local,
    );
  }

  void _toggleInlineAttribute(Attribute attr) {
    final current = _quillController.getSelectionStyle().attributes;
    final hasAttr = current.containsKey(attr.key) &&
        current[attr.key]?.value == attr.value;
    _quillController.formatSelection(
      hasAttr ? Attribute.clone(attr, null) : attr,
    );
  }

  void _applyHighlightColor(String? hex) {
    if (hex == null) {
      _quillController.formatSelection(Attribute.background);
      return;
    }
    _quillController.formatSelection(BackgroundAttribute(hex));
  }

  Future<void> _openTagSelector() async {
    final user = ref.read(activeUserProvider);
    final repo = ref.read(journalRepositoryProvider);
    final newTagCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (context, dialogRef, _) {
          final allTags =
              dialogRef.watch(journalTagsProvider).value ?? const <JournalTag>[];
          return StatefulBuilder(
            builder: (context, setModalState) {
              return AlertDialog(
                title: const Text('Page Tags'),
                content: SizedBox(
                  width: 380,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: newTagCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Create new tag…',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () async {
                              final name = newTagCtrl.text.trim();
                              if (name.isEmpty) return;
                              final created = await repo.createOrGetTag(
                                userId: user.id,
                                name: name,
                              );
                              newTagCtrl.clear();
                              if (!_selectedTagIds.contains(created.id)) {
                                setState(() {
                                  _selectedTagIds = [
                                    ..._selectedTagIds,
                                    created.id,
                                  ];
                                });
                                _onDocumentEdited();
                              }
                              setModalState(() {});
                            },
                            child: const Text('Add'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (allTags.isEmpty)
                        Text(
                          'No tags yet. Create your first tag above.',
                          style: AppTheme.sansStyle(
                            fontSize: 13,
                            color: AppColors.mutedInk,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: allTags.map((tag) {
                            final selected = _selectedTagIds.contains(tag.id);
                            final tagColor = AppColors.fromHex(tag.colorHex);
                            return FilterChip(
                              selected: selected,
                              label: Text(tag.name),
                              selectedColor: tagColor,
                              checkmarkColor: AppColors.notebookWhite,
                              labelStyle: AppTheme.sansStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? AppColors.notebookWhite
                                    : AppColors.textBrown,
                              ),
                              onSelected: (val) {
                                setState(() {
                                  if (val) {
                                    _selectedTagIds = [..._selectedTagIds, tag.id];
                                  } else {
                                    _selectedTagIds = _selectedTagIds
                                        .where((id) => id != tag.id)
                                        .toList();
                                  }
                                });
                                _onDocumentEdited();
                                setModalState(() {});
                              },
                            );
                          }).toList(),
                        ),
                    ],
                  ),
                ),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Done'),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
    newTagCtrl.dispose();
  }

  void _navigateToAdjacentDay(int deltaDays) async {
    await _flushPendingSaveSync();
    if (!mounted) return;
    final nextDate = _entryDate.add(Duration(days: deltaDays));
    ref.read(selectedDateProvider.notifier).selectDate(nextDate);
    context.pushReplacement('/editor/${JournalDateUtils.toDateKey(nextDate)}');
  }

  void _openMobileSectionsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.menu_book_rounded,
                      color: AppColors.deepBrown, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Page Navigation & Sections',
                      style: AppTheme.serifStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _navigateToAdjacentDay(-1);
                      },
                      icon: const Icon(Icons.chevron_left_rounded, size: 18),
                      label: const Text('Prev Day'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _navigateToAdjacentDay(1);
                      },
                      icon: const Icon(Icons.chevron_right_rounded, size: 18),
                      label: const Text('Next Day'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Insert Highlighted Section',
                style: AppTheme.sansStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.mutedInk,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...AppConstants.optionalSectionPresets.map(
                    (section) => ActionChip(
                      label: Text(section),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _insertHighlightedSection(section);
                      },
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Custom Heading'),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _insertCustomHeadingDialog();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allTags =
        ref.watch(journalTagsProvider).value ?? const <JournalTag>[];
    final selectedTags =
        allTags.where((t) => _selectedTagIds.contains(t.id)).toList();
    final user = ref.watch(activeUserProvider);

    final badgeState = _currentEntry?.hasConflict == true
        ? SyncIndicatorState.conflict
        : (_isSaving || _isDirty
            ? SyncIndicatorState.saving
            : (user.isLocalOnly
                ? SyncIndicatorState.offlineDraft
                : (_currentEntry?.syncStatus == EntrySyncStatus.pendingUpsert
                    ? SyncIndicatorState.offlineDraft
                    : SyncIndicatorState.synced)));

    final width = MediaQuery.sizeOf(context).width;
    final isCompact = width < 720;
    final prefs = ref.watch(appPreferencesProvider);
    final baseFontSize = prefs.writingFontSize;
    final baseSerif = prefs.writingFontFamily == WritingFontFamily.serif;
    final linePitch = math.max(AppConstants.ruledLineHeight, baseFontSize * 2.0);

    final sortedCanvasImages = [..._canvasImages]
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
    final selectedItem = _selectedCanvasImageId == null
        ? null
        : sortedCanvasImages
            .where((e) => e.imageId == _selectedCanvasImageId)
            .firstOrNull;
    final selectedIdx = selectedItem == null
        ? -1
        : sortedCanvasImages.indexWhere((e) => e.imageId == selectedItem.imageId);

    final maxImageBottom = sortedCanvasImages.fold<double>(
      0.0,
      (maxY, item) => math.max(maxY, item.y + item.height + 64.0),
    );
    final minEditorAreaHeight = math.max(460.0, maxImageBottom);

    final outerHorizontalPad = isCompact ? 6.0 : 28.0;
    final marginOffset = isCompact ? 28.0 : 52.0;
    final innerLeftPad = isCompact
        ? (_showMarginLine ? 38.0 : 12.0)
        : (_showMarginLine ? 72.0 : 34.0);
    final innerRightPad = isCompact ? 12.0 : 36.0;
    final toolbarWidget = _NotebookFormattingToolbar(
      controller: _quillController,
      isCompact: isCompact,
      showSectionPresets: _showSectionTemplates,
      onToggleSections: () => setState(
        () => _showSectionTemplates = !_showSectionTemplates,
      ),
      onToggleAttr: _toggleInlineAttribute,
      onApplyHighlight: _applyHighlightColor,
      onInsertImage: () => _pickAndInsertImage(),
      onInsertDivider: _insertDivider,
      onInsertSection: _insertHighlightedSection,
      onInsertCustomHeading: _insertCustomHeadingDialog,
    );

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _isDirty) {
          unawaited(_persistEntry(showFeedback: false, triggerSync: true));
        }
      },
      child: Scaffold(
        backgroundColor: prefs.paperThemeTone.canvasColor,
        appBar: isCompact
            ? AppBar(
                toolbarHeight: 52,
                backgroundColor: prefs.paperThemeTone.canvasColor,
                automaticallyImplyLeading: false,
                titleSpacing: 4,
                title: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () {
                        if (Navigator.of(context).canPop()) {
                          context.pop();
                        } else {
                          context.go('/journal');
                        }
                      },
                      constraints:
                          const BoxConstraints(minWidth: 38, minHeight: 38),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.arrow_back_rounded, size: 21),
                    ),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SyncStatusBadge(
                          state: badgeState,
                          compact: true,
                          detailText: _isSaving
                              ? 'Saving…'
                              : (_isDirty
                                  ? 'Unsaved'
                                  : (_lastSavedAt != null
                                      ? (user.isLocalOnly
                                          ? 'Saved locally'
                                          : (_currentEntry?.syncStatus ==
                                                  EntrySyncStatus.pendingUpsert
                                              ? 'Pending sync'
                                              : 'Synced'))
                                      : 'Blank')),
                          onTap: _currentEntry?.hasConflict == true
                              ? _openConflictDialog
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Sections & Navigation',
                      onPressed: _openMobileSectionsSheet,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.menu_book_outlined, size: 20),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _isSaving
                          ? null
                          : () => _persistEntry(
                                showFeedback: true,
                                triggerSync: true,
                              ),
                      icon: const Icon(Icons.save_outlined, size: 15),
                      label: const Text('Save'),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More options',
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 34, minHeight: 36),
                      iconSize: 20,
                      onSelected: (value) {
                        switch (value) {
                          case 'prev_day':
                            _navigateToAdjacentDay(-1);
                          case 'next_day':
                            _navigateToAdjacentDay(1);
                          case 'toggle_margin':
                            setState(() => _showMarginLine = !_showMarginLine);
                            _onDocumentEdited();
                          case 'delete':
                            _deleteEntry();
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'prev_day',
                          child: Row(
                            children: [
                              Icon(Icons.chevron_left_rounded,
                                  color: AppColors.deepBrown, size: 19),
                              SizedBox(width: 8),
                              Text('Previous Day'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'next_day',
                          child: Row(
                            children: [
                              Icon(Icons.chevron_right_rounded,
                                  color: AppColors.deepBrown, size: 19),
                              SizedBox(width: 8),
                              Text('Next Day'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'toggle_margin',
                          child: Row(
                            children: [
                              Icon(
                                _showMarginLine
                                    ? Icons.format_indent_increase_rounded
                                    : Icons.format_align_left_rounded,
                                color: AppColors.deepBrown,
                                size: 19,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _showMarginLine
                                    ? 'Hide Left Margin Rule'
                                    : 'Show Left Margin Rule',
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline_rounded,
                                  color: AppColors.terracottaAlert, size: 19),
                              SizedBox(width: 8),
                              Text('Delete Entry'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            : AppBar(
                backgroundColor: prefs.paperThemeTone.canvasColor,
                titleSpacing: 6,
                title: Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous day',
                      onPressed: () => _navigateToAdjacentDay(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Flexible(
                      child: Text(
                        JournalDateUtils.formatShortDate(_entryDate),
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.serifStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      onPressed: () => _navigateToAdjacentDay(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SyncStatusBadge(
                      state: badgeState,
                      compact: false,
                      detailText: _isSaving
                          ? 'Saving…'
                          : (_isDirty
                              ? 'Unsaved edits'
                              : (_lastSavedAt != null
                                  ? (user.isLocalOnly
                                      ? 'Saved locally'
                                      : (_currentEntry?.syncStatus ==
                                              EntrySyncStatus.pendingUpsert
                                          ? 'Pending sync'
                                          : 'Saved'))
                                  : 'Blank page')),
                      onTap: _currentEntry?.hasConflict == true
                          ? _openConflictDialog
                          : null,
                    ),
                  ),
                  IconButton(
                    tooltip: _showMarginLine
                        ? 'Hide left margin rule'
                        : 'Show left margin rule',
                    onPressed: () {
                      setState(() => _showMarginLine = !_showMarginLine);
                      _onDocumentEdited();
                    },
                    icon: Icon(
                      _showMarginLine
                          ? Icons.format_indent_increase_rounded
                          : Icons.format_align_left_rounded,
                    ),
                  ),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: FilledButton.icon(
                      onPressed: _isSaving
                          ? null
                          : () => _persistEntry(
                                showFeedback: true,
                                triggerSync: true,
                              ),
                      icon: const Icon(Icons.save_outlined, size: 17),
                      label: const Text('Save Entry'),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More options',
                    padding: const EdgeInsets.all(8),
                    onSelected: (value) {
                      if (value == 'delete') {
                        _deleteEntry();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                color: AppColors.terracottaAlert, size: 19),
                            SizedBox(width: 8),
                            Text('Delete Entry'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
        body: PaperBackground(
          backgroundColor: prefs.paperThemeTone.canvasColor,
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.deepBrown),
                )
              : Column(
                  children: [
                    if (_currentEntry?.hasConflict == true)
                      Container(
                        width: double.infinity,
                        color: AppColors.terracottaAlert.withValues(alpha: 0.14),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: AppColors.terracottaAlert,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'This entry was modified on another device. Resolve versions without losing your notes.',
                                style: AppTheme.sansStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.terracottaAlert,
                                ),
                              ),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.terracottaAlert,
                              ),
                              onPressed: _openConflictDialog,
                              child: const Text('Resolve'),
                            ),
                          ],
                        ),
                      ),

                    // Desktop formatting bar sits neatly above the notebook page.
                    if (!isCompact) toolbarWidget,

                    // Ruled Notebook Writing Area + Free-Positioned Screenshot Layer
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _pageScrollController,
                        padding: EdgeInsets.fromLTRB(
                          outerHorizontalPad,
                          isCompact ? 10 : 16,
                          outerHorizontalPad,
                          isCompact ? 20 : 48,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 840),
                            child: NotebookPageCard(
                              padding: EdgeInsets.zero,
                              borderRadius: isCompact ? 12 : 16,
                              color: prefs.paperThemeTone.pageColor,
                              child: ClipRRect(
                                borderRadius:
                                    BorderRadius.circular(isCompact ? 12 : 16),
                                child: CustomPaint(
                                  painter: NotebookMarginRulePainter(
                                    showMarginLine: _showMarginLine,
                                    marginOffset: marginOffset,
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      innerLeftPad,
                                      isCompact ? 16 : 24,
                                      innerRightPad,
                                      isCompact ? 28 : 42,
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final pageWidth = math.max(
                                          220.0,
                                          constraints.maxWidth,
                                        );
                                        _lastCanvasWidth = pageWidth;

                                        return Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            // Base Document Layer (Header + Rich Text Editor)
                                            Listener(
                                              behavior:
                                                  HitTestBehavior.translucent,
                                              onPointerDown: (_) {
                                                if (_selectedCanvasImageId !=
                                                    null) {
                                                  setState(() =>
                                                      _selectedCanvasImageId =
                                                          null);
                                                }
                                              },
                                              child: ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  minHeight:
                                                      minEditorAreaHeight,
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  children: [
                                                    // Handwritten date caption
                                                    Row(
                                                      children: [
                                                        Expanded(
                                                          child: Text(
                                                            JournalDateUtils
                                                                .formatReadableDate(
                                                                    _entryDate),
                                                            style: AppTheme
                                                                .handwritingStyle(
                                                              fontSize:
                                                                  isCompact
                                                                      ? 19
                                                                      : 21,
                                                              color: AppColors
                                                                  .mutedInk,
                                                            ),
                                                          ),
                                                        ),
                                                        if (isCompact) ...[
                                                          IconButton(
                                                            tooltip:
                                                                'Previous day',
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            constraints:
                                                                const BoxConstraints(
                                                              minWidth: 32,
                                                              minHeight: 32,
                                                            ),
                                                            padding:
                                                                EdgeInsets.zero,
                                                            onPressed: () =>
                                                                _navigateToAdjacentDay(
                                                                    -1),
                                                            icon: const Icon(
                                                              Icons
                                                                  .chevron_left_rounded,
                                                              size: 20,
                                                              color: AppColors
                                                                  .mutedInk,
                                                            ),
                                                          ),
                                                          IconButton(
                                                            tooltip: 'Next day',
                                                            visualDensity:
                                                                VisualDensity
                                                                    .compact,
                                                            constraints:
                                                                const BoxConstraints(
                                                              minWidth: 32,
                                                              minHeight: 32,
                                                            ),
                                                            padding:
                                                                EdgeInsets.zero,
                                                            onPressed: () =>
                                                                _navigateToAdjacentDay(
                                                                    1),
                                                            icon: const Icon(
                                                              Icons
                                                                  .chevron_right_rounded,
                                                              size: 20,
                                                              color: AppColors
                                                                  .mutedInk,
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    SizedBox(
                                                        height:
                                                            isCompact ? 4 : 6),

                                                    // Serif Entry Title
                                                    TextField(
                                                      controller:
                                                          _titleController,
                                                      style:
                                                          AppTheme.serifStyle(
                                                        fontSize:
                                                            isCompact ? 22 : 28,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: AppColors
                                                            .darkEspresso,
                                                      ),
                                                      maxLines: null,
                                                      decoration:
                                                          InputDecoration(
                                                        hintText:
                                                            'Entry title (optional)…',
                                                        hintStyle: AppTheme
                                                            .serifStyle(
                                                          fontSize: isCompact
                                                              ? 22
                                                              : 28,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: AppColors
                                                              .faintInk,
                                                        ),
                                                        filled: false,
                                                        border:
                                                            InputBorder.none,
                                                        enabledBorder:
                                                            InputBorder.none,
                                                        focusedBorder:
                                                            InputBorder.none,
                                                        contentPadding:
                                                            EdgeInsets.zero,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 10),

                                                    // Tags & Optional Neutral Reflection Marker
                                                    Wrap(
                                                      spacing: 8,
                                                      runSpacing: 8,
                                                      crossAxisAlignment:
                                                          WrapCrossAlignment
                                                              .center,
                                                      children: [
                                                        ...selectedTags
                                                            .map((tag) {
                                                          final color =
                                                              AppColors.fromHex(
                                                                  tag.colorHex);
                                                          return InputChip(
                                                            label:
                                                                Text(tag.name),
                                                            backgroundColor: color
                                                                .withValues(
                                                                    alpha: 0.14),
                                                            side: BorderSide(
                                                              color: color
                                                                  .withValues(
                                                                      alpha:
                                                                          0.35),
                                                            ),
                                                            labelStyle: AppTheme
                                                                .sansStyle(
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color: color,
                                                            ),
                                                            onDeleted: () {
                                                              setState(() {
                                                                _selectedTagIds =
                                                                    _selectedTagIds
                                                                        .where((id) =>
                                                                            id !=
                                                                            tag.id)
                                                                        .toList();
                                                              });
                                                              _onDocumentEdited();
                                                            },
                                                          );
                                                        }),
                                                        ActionChip(
                                                          avatar: const Icon(
                                                            Icons
                                                                .label_outline_rounded,
                                                            size: 16,
                                                          ),
                                                          label: const Text(
                                                              'Add Tag'),
                                                          onPressed:
                                                              _openTagSelector,
                                                        ),
                                                        PopupMenuButton<
                                                            String?>(
                                                          tooltip:
                                                              'Mindset / Reflection',
                                                          onSelected: (mood) {
                                                            setState(() =>
                                                                _selectedMood =
                                                                    mood);
                                                            _onDocumentEdited();
                                                          },
                                                          itemBuilder: (_) => [
                                                            const PopupMenuItem<
                                                                String?>(
                                                              value: null,
                                                              child: Text(
                                                                  'Clear marker'),
                                                            ),
                                                            ...AppConstants
                                                                .reflectionMoods
                                                                .map(
                                                              (m) =>
                                                                  PopupMenuItem<
                                                                      String?>(
                                                                value: m,
                                                                child: Text(m),
                                                              ),
                                                            ),
                                                          ],
                                                          child: Chip(
                                                            avatar: const Icon(
                                                              Icons
                                                                  .psychology_alt_outlined,
                                                              size: 16,
                                                            ),
                                                            label: Text(
                                                              _selectedMood ??
                                                                  'Mindset',
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    SizedBox(
                                                        height: isCompact
                                                            ? 12
                                                            : 18),

                                                    // Rich-Text Ruled Quill Editor synchronized directly to rendered line baselines
                                                    SynchronizedRuledLines(
                                                      baseTextStyle:
                                                          _ruledBaseStyle(
                                                        fontSize: baseFontSize,
                                                        serif: baseSerif,
                                                        linePitch: linePitch,
                                                      ),
                                                      textScaler: MediaQuery
                                                          .textScalerOf(
                                                              context),
                                                      leftBleed: innerLeftPad,
                                                      rightBleed: innerRightPad,
                                                      repaintToken:
                                                          _editorRevision,
                                                      child: ConstrainedBox(
                                                        constraints:
                                                            BoxConstraints(
                                                          minHeight: math.max(
                                                            416.0,
                                                            maxImageBottom,
                                                          ),
                                                        ),
                                                        child: QuillEditor(
                                                          key: ValueKey(
                                                            'quill_${widget.dateKey}_$_controllerGeneration',
                                                          ),
                                                          controller:
                                                              _quillController,
                                                          focusNode:
                                                              _editorFocusNode,
                                                          scrollController:
                                                              _editorScrollController,
                                                          config:
                                                              QuillEditorConfig(
                                                            scrollable: false,
                                                            autoFocus: false,
                                                            expands: false,
                                                            scrollBottomInset:
                                                                isCompact
                                                                    ? 110
                                                                    : 36,
                                                            padding:
                                                                EdgeInsets.zero,
                                                            placeholder:
                                                                'Write freely about today\'s session, mindset, observations, or insert screenshots anywhere on this page…',
                                                            customStyles:
                                                                _buildQuillStyles(
                                                              baseFontSize:
                                                                  baseFontSize,
                                                              baseSerif:
                                                                  baseSerif,
                                                              linePitch:
                                                                  linePitch,
                                                            ),
                                                            unknownEmbedBuilder:
                                                                const _UnknownNotebookEmbedBuilder(),
                                                            embedBuilders: [
                                                              WebInlineImageEmbedBuilder(
                                                                onDelete:
                                                                    _deleteWebInlineImage,
                                                              ),
                                                              NotebookImageEmbedBuilder(
                                                                onResize:
                                                                    _resizeLegacyInlineImage,
                                                                onReplace: (offset,
                                                                        _) =>
                                                                    _pickAndInsertImage(),
                                                                onDelete:
                                                                    _deleteLegacyInlineImage,
                                                              ),
                                                              NotebookDividerEmbedBuilder(),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),

                                            // Free-Positioned Overlapping Screenshot Layer
                                            for (final item
                                                in sortedCanvasImages)
                                              FreeformCanvasImage(
                                                key: ValueKey(
                                                    'canvas_${item.imageId}'),
                                                item: item.clampedToBounds(
                                                  maxPageWidth: pageWidth,
                                                ),
                                                isSelected:
                                                    _selectedCanvasImageId ==
                                                        item.imageId,
                                                maxPageWidth: pageWidth,
                                                onSelect: () => setState(() =>
                                                    _selectedCanvasImageId =
                                                        item.imageId),
                                                onUpdate: _updateCanvasImageLive,
                                                onInteractionEnd:
                                                    _commitCanvasImageChange,
                                                onLoadedBytes: (bytes) {
                                                  _imageBytesCache[
                                                      item.imageId] = bytes;
                                                },
                                              ),

                                            // Floating Controls Toolbar for Selected Image
                                            if (selectedItem != null)
                                              SelectedImageFloatingToolbar(
                                                item: selectedItem
                                                    .clampedToBounds(
                                                  maxPageWidth: pageWidth,
                                                ),
                                                maxPageWidth: pageWidth,
                                                canBringForward: selectedIdx >=
                                                        0 &&
                                                    selectedIdx <
                                                        sortedCanvasImages
                                                                .length -
                                                            1,
                                                canSendBackward:
                                                    selectedIdx > 0,
                                                onPresetSmall: () =>
                                                    _applySizePreset(
                                                        selectedItem, 180.0),
                                                onPresetMedium: () =>
                                                    _applySizePreset(
                                                        selectedItem, 320.0),
                                                onPresetLarge: () =>
                                                    _applySizePreset(
                                                        selectedItem, 480.0),
                                                onToggleLockAspect: () =>
                                                    _toggleAspectLock(
                                                        selectedItem),
                                                onCrop: () =>
                                                    _recropCanvasImage(
                                                        selectedItem),
                                                onReplace: () =>
                                                    _pickAndInsertImage(
                                                  replaceCanvasImageId:
                                                      selectedItem.imageId,
                                                ),
                                                onBringForward: () =>
                                                    _bringForward(selectedItem),
                                                onSendBackward: () =>
                                                    _sendBackward(selectedItem),
                                                onDelete: () =>
                                                    _deleteCanvasImage(
                                                        selectedItem),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Keyboard-aware compact mobile formatting dock
                    if (isCompact)
                      SafeArea(
                        top: false,
                        child: toolbarWidget,
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  TextStyle _ruledBaseStyle({
    double fontSize = 16.0,
    FontWeight fontWeight = FontWeight.w400,
    FontStyle fontStyle = FontStyle.normal,
    Color color = AppColors.textBrown,
    bool serif = false,
    double linePitch = AppConstants.ruledLineHeight,
  }) {
    final height = linePitch / fontSize;
    return serif
        ? AppTheme.serifStyle(
            fontSize: fontSize,
            fontWeight: fontWeight,
            fontStyle: fontStyle,
            height: height,
            leadingDistribution: TextLeadingDistribution.even,
            color: color,
          )
        : AppTheme.sansStyle(
            fontSize: fontSize,
            fontWeight: fontWeight,
            fontStyle: fontStyle,
            height: height,
            leadingDistribution: TextLeadingDistribution.even,
            color: color,
          );
  }

  DefaultStyles _buildQuillStyles({
    double baseFontSize = 16.0,
    bool baseSerif = false,
    double linePitch = AppConstants.ruledLineHeight,
  }) {
    // Every block and inline style locks to the exact ruled pitch and zero
    // extra vertical spacing so baselines stay aligned across headings, lists,
    // quotes, and font sizes.
    final baseStyle = _ruledBaseStyle(
      fontSize: baseFontSize,
      serif: baseSerif,
      linePitch: linePitch,
    );
    final zeroBlock = DefaultTextBlockStyle(
      baseStyle,
      const HorizontalSpacing(0, 0),
      VerticalSpacing.zero,
      VerticalSpacing.zero,
      null,
    );
    return DefaultStyles(
      paragraph: zeroBlock,
      h1: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: AppColors.darkEspresso,
          serif: true,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      h2: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: 19.5,
          fontWeight: FontWeight.w600,
          color: AppColors.deepBrown,
          serif: true,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      h3: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: 17.5,
          fontWeight: FontWeight.w600,
          color: AppColors.deepBrown,
          serif: true,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      h4: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.w600,
          color: AppColors.deepBrown,
          serif: true,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      h5: zeroBlock,
      h6: zeroBlock,
      lineHeightNormal: zeroBlock,
      lineHeightTight: zeroBlock,
      lineHeightOneAndHalf: zeroBlock,
      lineHeightDouble: zeroBlock,
      placeHolder: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: baseFontSize,
          serif: baseSerif,
          color: AppColors.faintInk,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      lists: DefaultListBlockStyle(
        baseStyle,
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
        null,
      ),
      indent: zeroBlock,
      align: zeroBlock,
      leading: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: baseFontSize,
          serif: baseSerif,
          color: AppColors.mutedInk,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(0, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      quote: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: baseFontSize,
          fontStyle: FontStyle.italic,
          color: AppColors.mutedInk,
          serif: true,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(14, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        const BoxDecoration(
          border: Border(
            left: BorderSide(color: AppColors.deepBrown, width: 3),
          ),
        ),
      ),
      code: DefaultTextBlockStyle(
        _ruledBaseStyle(
          fontSize: math.max(13.5, baseFontSize - 1.5),
          color: AppColors.darkEspresso,
          linePitch: linePitch,
        ),
        const HorizontalSpacing(10, 0),
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        BoxDecoration(
          color: AppColors.paperBeige.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
      small: _ruledBaseStyle(fontSize: 13.5, linePitch: linePitch),
      sizeSmall: _ruledBaseStyle(fontSize: 13.5, linePitch: linePitch),
      sizeLarge: _ruledBaseStyle(fontSize: 18.5, linePitch: linePitch),
      sizeHuge: _ruledBaseStyle(fontSize: 21.5, linePitch: linePitch),
    );
  }
}

enum _ImagePickMode { gallery, file, camera }

class _NotebookFormattingToolbar extends StatelessWidget {
  const _NotebookFormattingToolbar({
    required this.controller,
    required this.isCompact,
    required this.showSectionPresets,
    required this.onToggleSections,
    required this.onToggleAttr,
    required this.onApplyHighlight,
    required this.onInsertImage,
    required this.onInsertDivider,
    required this.onInsertSection,
    required this.onInsertCustomHeading,
  });

  final QuillController controller;
  final bool isCompact;
  final bool showSectionPresets;
  final VoidCallback onToggleSections;
  final ValueChanged<Attribute> onToggleAttr;
  final ValueChanged<String?> onApplyHighlight;
  final VoidCallback onInsertImage;
  final VoidCallback onInsertDivider;
  final ValueChanged<String> onInsertSection;
  final VoidCallback onInsertCustomHeading;

  @override
  Widget build(BuildContext context) {
    final iconSize = isCompact ? 17.5 : 19.0;
    final buttonConstraints = isCompact
        ? const BoxConstraints(minWidth: 34, minHeight: 36)
        : const BoxConstraints(minWidth: 40, minHeight: 40);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isCompact ? AppColors.warmCream : AppColors.notebookWhite,
        border: const Border(
          top: BorderSide(color: AppColors.warmDivider),
          bottom: BorderSide(color: AppColors.subtleBorder),
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 6 : 12,
        vertical: isCompact ? 4 : 6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isCompact && showSectionPresets) ...[
            _buildSectionStrip(),
            const Divider(height: 8),
          ],
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final attrs = controller.getSelectionStyle().attributes;
              final isBold = attrs.containsKey(Attribute.bold.key);
              final isItalic = attrs.containsKey(Attribute.italic.key);
              final isUnderline = attrs.containsKey(Attribute.underline.key);
              final isStrike = attrs.containsKey(Attribute.strikeThrough.key);
              final isBullet =
                  attrs[Attribute.list.key]?.value == Attribute.ul.value;
              final isOrdered =
                  attrs[Attribute.list.key]?.value == Attribute.ol.value;
              final isChecklist =
                  attrs[Attribute.list.key]?.value == Attribute.unchecked.value ||
                      attrs[Attribute.list.key]?.value == Attribute.checked.value;
              final isQuote = attrs.containsKey(Attribute.blockQuote.key);

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _ToolbarIconAction(
                      tooltip: 'Undo',
                      icon: Icons.undo_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: controller.hasUndo ? controller.undo : null,
                    ),
                    _ToolbarIconAction(
                      tooltip: 'Redo',
                      icon: Icons.redo_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: controller.hasRedo ? controller.redo : null,
                    ),
                    _ToolbarPipe(compact: isCompact),
                    _FormatToggle(
                      tooltip: 'Bold',
                      selected: isBold,
                      icon: Icons.format_bold_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.bold),
                    ),
                    _FormatToggle(
                      tooltip: 'Italic',
                      selected: isItalic,
                      icon: Icons.format_italic_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.italic),
                    ),
                    _FormatToggle(
                      tooltip: 'Underline',
                      selected: isUnderline,
                      icon: Icons.format_underlined_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.underline),
                    ),
                    _FormatToggle(
                      tooltip: 'Strikethrough',
                      selected: isStrike,
                      icon: Icons.strikethrough_s_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.strikeThrough),
                    ),
                    _ToolbarPipe(compact: isCompact),
                    PopupMenuButton<String?>(
                      tooltip: 'Font Size',
                      onSelected: (size) {
                        if (size == null) {
                          controller.formatSelection(Attribute.size);
                        } else {
                          controller.formatSelection(SizeAttribute(size));
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'small', child: Text('Small')),
                        PopupMenuItem(value: null, child: Text('Normal')),
                        PopupMenuItem(value: 'large', child: Text('Large')),
                        PopupMenuItem(value: 'huge', child: Text('Editorial')),
                      ],
                      child: SizedBox(
                        height: 36,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 4 : 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.format_size_rounded,
                                size: iconSize,
                                color: AppColors.deepBrown,
                              ),
                              Icon(
                                Icons.arrow_drop_down_rounded,
                                size: isCompact ? 14 : 18,
                                color: AppColors.deepBrown,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<int>(
                      tooltip: 'Text Style',
                      onSelected: (level) {
                        if (level == 0) {
                          controller.formatSelection(Attribute.header);
                        } else if (level == 1) {
                          controller.formatSelection(Attribute.h1);
                        } else if (level == 2) {
                          controller.formatSelection(Attribute.h2);
                        } else {
                          controller.formatSelection(Attribute.h3);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 0, child: Text('Body Text')),
                        PopupMenuItem(value: 1, child: Text('Heading 1')),
                        PopupMenuItem(value: 2, child: Text('Heading 2')),
                        PopupMenuItem(value: 3, child: Text('Heading 3')),
                      ],
                      child: SizedBox(
                        height: 36,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 4 : 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.title_rounded,
                                size: iconSize,
                                color: AppColors.deepBrown,
                              ),
                              Icon(
                                Icons.arrow_drop_down_rounded,
                                size: isCompact ? 14 : 18,
                                color: AppColors.deepBrown,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<String?>(
                      tooltip: 'Highlight Text',
                      onSelected: onApplyHighlight,
                      itemBuilder: (_) => [
                        const PopupMenuItem<String?>(
                          value: null,
                          child: Text('Clear Highlight'),
                        ),
                        ...AppConstants.highlightSwatches.map(
                          (s) => PopupMenuItem<String?>(
                            value: s.hex,
                            child: Row(
                              children: [
                                Container(
                                  width: 18,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: s.color,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                        color: AppColors.subtleBorder),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(s.label),
                              ],
                            ),
                          ),
                        ),
                      ],
                      child: SizedBox(
                        height: 36,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 4 : 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.border_color_outlined,
                                size: iconSize,
                                color: AppColors.deepBrown,
                              ),
                              Icon(
                                Icons.arrow_drop_down_rounded,
                                size: isCompact ? 14 : 18,
                                color: AppColors.deepBrown,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    _ToolbarPipe(compact: isCompact),
                    _FormatToggle(
                      tooltip: 'Bullet List',
                      selected: isBullet,
                      icon: Icons.format_list_bulleted_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.ul),
                    ),
                    _FormatToggle(
                      tooltip: 'Numbered List',
                      selected: isOrdered,
                      icon: Icons.format_list_numbered_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.ol),
                    ),
                    _FormatToggle(
                      tooltip: 'Checklist',
                      selected: isChecklist,
                      icon: Icons.check_box_outlined,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.unchecked),
                    ),
                    _FormatToggle(
                      tooltip: 'Quote',
                      selected: isQuote,
                      icon: Icons.format_quote_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: () => onToggleAttr(Attribute.blockQuote),
                    ),
                    _ToolbarIconAction(
                      tooltip: 'Insert Ink Divider',
                      icon: Icons.horizontal_rule_rounded,
                      iconSize: iconSize,
                      constraints: buttonConstraints,
                      onPressed: onInsertDivider,
                    ),
                    _ToolbarPipe(compact: isCompact),
                    if (isCompact) ...[
                      Tooltip(
                        message: 'Insert Screenshot',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: onInsertImage,
                          child: Container(
                            height: 34,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: AppColors.paperBeige,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.subtleBorder,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_photo_alternate_outlined,
                                  size: iconSize,
                                  color: AppColors.deepBrown,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Photo',
                                  style: AppTheme.sansStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.deepBrown,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _FormatToggle(
                        tooltip: 'Sections',
                        selected: showSectionPresets,
                        icon: showSectionPresets
                            ? Icons.expand_more_rounded
                            : Icons.auto_awesome_mosaic_outlined,
                        iconSize: iconSize,
                        constraints: buttonConstraints,
                        onPressed: onToggleSections,
                      ),
                    ] else ...[
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.paperBeige,
                          foregroundColor: AppColors.deepBrown,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                        ),
                        onPressed: onInsertImage,
                        icon: const Icon(Icons.add_photo_alternate_outlined,
                            size: 18),
                        label: const Text('Insert Screenshot'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 8),
                        ),
                        onPressed: onToggleSections,
                        icon: Icon(
                          showSectionPresets
                              ? Icons.expand_less_rounded
                              : Icons.auto_awesome_mosaic_outlined,
                          size: 17,
                        ),
                        label: const Text('Sections'),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          if (!isCompact && showSectionPresets) ...[
            const Divider(height: 10),
            _buildSectionStrip(),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionStrip() {
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Text(
              'Optional headings: ',
              style: AppTheme.sansStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.mutedInk,
              ),
            ),
            ...AppConstants.optionalSectionPresets.map(
              (section) => Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  label: Text(section),
                  onPressed: () => onInsertSection(section),
                ),
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Custom Heading'),
              onPressed: onInsertCustomHeading,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarIconAction extends StatelessWidget {
  const _ToolbarIconAction({
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.constraints,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final double iconSize;
  final BoxConstraints constraints;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: constraints,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: iconSize),
    );
  }
}

class _FormatToggle extends StatelessWidget {
  const _FormatToggle({
    required this.tooltip,
    required this.selected,
    required this.icon,
    required this.iconSize,
    required this.constraints,
    required this.onPressed,
  });

  final String tooltip;
  final bool selected;
  final IconData icon;
  final double iconSize;
  final BoxConstraints constraints;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: constraints,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor:
            selected ? AppColors.paperBeige : Colors.transparent,
        foregroundColor:
            selected ? AppColors.darkEspresso : AppColors.deepBrown,
      ),
      icon: Icon(icon, size: iconSize),
    );
  }
}

class _ToolbarPipe extends StatelessWidget {
  const _ToolbarPipe({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: compact ? 18 : 22,
      margin: EdgeInsets.symmetric(horizontal: compact ? 4 : 6),
      color: AppColors.warmDivider,
    );
  }
}

class _UnknownNotebookEmbedBuilder extends EmbedBuilder {
  const _UnknownNotebookEmbedBuilder();

  @override
  String get key => 'unknown';

  @override
  bool get expanded => true;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    return const SizedBox.shrink();
  }
}
