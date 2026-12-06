import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Gallery view displaying screenshots embedded across journal entries, grouped
/// by entry date. Tapping any image opens its associated journal entry.
class GalleryScreen extends ConsumerWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final images =
        ref.watch(journalImagesProvider).value ?? const <JournalImageRecord>[];
    final entries =
        ref.watch(journalEntriesProvider).value ?? const <JournalEntry>[];
    final entryById = {for (final e in entries) e.id: e};
    final entryByImageId = <String, JournalEntry>{};
    for (final e in entries) {
      final decoded = NotebookDocumentCodec.decode(e.contentJson);
      for (final ci in decoded.canvasImages) {
        entryByImageId[ci.imageId] = e;
      }
      for (final ii in NotebookDocumentCodec.extractInlineImages(decoded.deltaOps)) {
        entryByImageId[ii.imageId] = e;
      }
    }

    // Group images by their associated entry date key (newest first), falling back
    // to image createdAt date so synced images are never hidden.
    final grouped = <String, List<JournalImageRecord>>{};
    final seenIds = <String>{};
    for (final img in images) {
      seenIds.add(img.id);
      final entry = entryById[img.entryId] ?? entryByImageId[img.id];
      final dateKey = entry?.entryDateKey ??
          JournalDateUtils.toDateKey(img.createdAt.toLocal());
      grouped.putIfAbsent(dateKey, () => []).add(img);
    }
    for (final e in entries) {
      final decoded = NotebookDocumentCodec.decode(e.contentJson);
      for (final ci in decoded.canvasImages) {
        if (!seenIds.add(ci.imageId)) continue;
        grouped.putIfAbsent(e.entryDateKey, () => []).add(
              JournalImageRecord(
                id: ci.imageId,
                userId: e.userId,
                entryId: e.id,
                storagePath: ci.storagePath,
                originalFilename: 'Chart Screenshot',
                width: ci.width.round(),
                height: ci.height.round(),
                displayWidth: ci.width,
                uploadStatus: ImageUploadStatus.uploaded,
                createdAt: e.updatedAt,
              ),
            );
      }
      for (final ii in NotebookDocumentCodec.extractInlineImages(decoded.deltaOps)) {
        if (!seenIds.add(ii.imageId)) continue;
        grouped.putIfAbsent(e.entryDateKey, () => []).add(
              JournalImageRecord(
                id: ii.imageId,
                userId: e.userId,
                entryId: e.id,
                storagePath: '${e.userId}/${e.id}/${ii.imageId}.${ii.extension}',
                localBytes: ii.bytes,
                originalFilename: 'inline_chart.${ii.extension}',
                width: 0,
                height: 0,
                displayWidth: 420.0,
                uploadStatus: ImageUploadStatus.uploaded,
                createdAt: e.updatedAt,
              ),
            );
      }
    }
    final dateKeys = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1100 ? 4 : (width >= 720 ? 3 : 2);

    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: PaperBackground(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              width >= 820 ? 28 : 16,
              20,
              width >= 820 ? 28 : 16,
              24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Screenshot Gallery',
                  style: AppTheme.serifStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  'Grouped by journal date • Tap any screenshot to open its journal page',
                  style: AppTheme.sansStyle(
                    fontSize: 13,
                    color: AppColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: dateKeys.isEmpty
                      ? Center(
                          child: NotebookPageCard(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.photo_library_outlined,
                                  size: 38,
                                  color: AppColors.faintInk,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No screenshots inserted yet',
                                  style: AppTheme.serifStyle(
                                    fontSize: 19,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Insert and crop screenshots directly inside any journal entry.',
                                  textAlign: TextAlign.center,
                                  style: AppTheme.sansStyle(
                                    fontSize: 13,
                                    color: AppColors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: dateKeys.length,
                          itemBuilder: (context, idx) {
                            final dateKey = dateKeys[idx];
                            final dayImages = grouped[dateKey]!;
                            final date = JournalDateUtils.fromDateKey(dateKey);
                            final entry = entryById[dayImages.first.entryId] ??
                                entryByImageId[dayImages.first.id];
                            final subtitle = entry?.displayTitle ??
                                'Saved Journal Screenshot';

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 22),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () =>
                                        context.push('/editor/$dateKey'),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text.rich(
                                              TextSpan(
                                                children: [
                                                  TextSpan(
                                                    text: JournalDateUtils
                                                        .formatReadableDate(
                                                            date),
                                                    style: AppTheme.serifStyle(
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  TextSpan(
                                                    text: '  • $subtitle',
                                                    style: AppTheme.sansStyle(
                                                      fontSize: 13,
                                                      color: AppColors.mutedInk,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  GridView.builder(
                                    shrinkWrap: true,
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    itemCount: dayImages.length,
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: columns,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      childAspectRatio: 1.25,
                                    ),
                                    itemBuilder: (context, imgIdx) {
                                      final record = dayImages[imgIdx];
                                      return _GalleryImageTile(
                                        image: record,
                                        onTap: () =>
                                            context.push('/editor/$dateKey'),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GalleryImageTile extends ConsumerStatefulWidget {
  const _GalleryImageTile({
    required this.image,
    required this.onTap,
  });

  final JournalImageRecord image;
  final VoidCallback onTap;

  @override
  ConsumerState<_GalleryImageTile> createState() => _GalleryImageTileState();
}

class _GalleryImageTileState extends ConsumerState<_GalleryImageTile> {
  Uint8List? _bytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final resolved =
        await ref.read(journalRepositoryProvider).resolveImageBytes(widget.image);
    if (!mounted) return;
    setState(() {
      _bytes = resolved;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotebookPageCard(
      padding: const EdgeInsets.all(6),
      borderRadius: 14,
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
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
              Image.memory(
                _bytes!,
                cacheWidth: 600,
                fit: BoxFit.cover,
              )
            else
              Container(
                color: AppColors.warmCream,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.image_not_supported_outlined,
                  color: AppColors.mutedInk,
                ),
              ),
            if (widget.image.uploadStatus == ImageUploadStatus.failed)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.terracottaAlert,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.cloud_off_rounded,
                    size: 13,
                    color: AppColors.notebookWhite,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
