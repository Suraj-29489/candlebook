import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/app.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/features/journal_editor/models/canvas_image_item.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/features/journal_editor/widgets/freeform_canvas_image.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

Uint8List _samplePng({int width = 300, int height = 200}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(233, 214, 189));
  img.fillRect(
    image,
    x1: 30,
    y1: 30,
    x2: width - 30,
    y2: height - 30,
    color: img.ColorRgb8(112, 70, 40),
  );
  return Uint8List.fromList(img.encodePng(image));
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxSteps = 25,
}) async {
  for (var i = 0; i < maxSteps; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 80));
    if (finder.evaluate().isNotEmpty) return;
  }
}

Future<void> _pumpUntilImageCount(
  WidgetTester tester,
  int minCount, {
  int maxSteps = 30,
}) async {
  for (var i = 0; i < maxSteps; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 80));
    if (find.byType(Image).evaluate().length >= minCount) return;
  }
}

void main() {
  testWidgets(
      'Legacy canvasImages auto-heal into locked in-flow block nodes, support S/M/L resize, crop dialog & persist cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final store = LocalJournalStore(db);
    final repo = JournalRepository(localStore: store);

    final entryDate = DateTime(2026, 12, 5);

    // Seed an entry containing legacy floating canvasImages.
    final entry = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: entryDate,
      title: 'Canvas Layout Test',
      contentJson: '[{"insert":"Independent journal writing text.\\n"}]',
      plainText: 'Independent journal writing text.',
      triggerSync: false,
    );

    final img1 = await repo.saveCroppedImage(
      userId: 'local-guest',
      entryId: entry.id,
      pngBytes: _samplePng(width: 300, height: 200),
      width: 300,
      height: 200,
      originalFilename: 'chart1.png',
    );
    final img2 = await repo.saveCroppedImage(
      userId: 'local-guest',
      entryId: entry.id,
      pngBytes: _samplePng(width: 240, height: 160),
      width: 240,
      height: 160,
      originalFilename: 'chart2.png',
    );

    final legacyItems = [
      CanvasImageItem(
        imageId: img1.id,
        storagePath: img1.storagePath,
        x: 40,
        y: 160,
        width: 240,
        height: 160,
        zIndex: 0,
        lockAspect: true,
        naturalAspectRatio: 1.5,
      ),
      CanvasImageItem(
        imageId: img2.id,
        storagePath: img2.storagePath,
        x: 120,
        y: 200,
        width: 420,
        height: 280,
        zIndex: 1,
        lockAspect: true,
        naturalAspectRatio: 1.5,
      ),
    ];

    // Write legacy V2 envelope directly to SQLite so editor heals on open as well.
    await store.upsertEntry(
      entry.copyWith(
        contentJson: NotebookDocumentCodec.encode(
          deltaOps: [
            {'insert': 'Independent journal writing text.\n'}
          ],
          canvasImages: legacyItems,
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const CandlebookApp(),
      ),
    );

    // Advance past splash -> Monthly Dashboard -> Open Dec 5 entry.
    await tester.pump(const Duration(milliseconds: 1850));
    await _pumpUntilFound(tester, find.text('Canvas Layout Test'));
    await tester.tap(find.text('Canvas Layout Test').first);
    await _pumpUntilFound(tester, find.text('Save Entry'));

    // Wait for async SQLite/isolate image byte loading inside inline embeds.
    await _pumpUntilImageCount(tester, 3);

    // Erratic floating canvas overlays must NEVER render anymore.
    expect(find.byType(FreeformCanvasImage), findsNothing);
    expect(find.byKey(ValueKey('canvas_image_${img1.id}')), findsNothing);
    expect(find.byKey(ValueKey('canvas_image_${img2.id}')), findsNothing);

    // Both migrated screenshots render as inline in-flow block cards (plus sidebar app icon).
    final imageWidgets = find.byType(Image);
    expect(imageWidgets, findsAtLeastNWidgets(2));

    // Tap outer card border padding on chart image card to reveal inline toolbar.
    final chartImageFinder = find.byWidgetPredicate(
      (w) =>
          w is Image &&
          (w.image is MemoryImage || w.image is ResizeImage),
    );
    expect(chartImageFinder, findsAtLeastNWidgets(2));
    final firstImageTopLeft = tester.getTopLeft(chartImageFinder.first);
    await tester.tapAt(firstImageTopLeft - const Offset(3, 3));
    await tester.pump(const Duration(milliseconds: 250));

    // Verify locked in-flow preset buttons appear cleanly (no Stretch / floating drag controls).
    expect(find.text('S'), findsWidgets);
    expect(find.text('M'), findsWidgets);
    expect(find.text('L'), findsWidgets);
    expect(find.text('Crop'), findsWidgets);
    expect(find.text('Remove'), findsWidgets);
    expect(find.text('Stretch'), findsNothing);

    // Resize first image via 'S' preset.
    await tester.tap(find.text('S').first);
    await tester.pump(const Duration(milliseconds: 250));

    // Open crop modal from inline card and close it safely.
    await tester.tap(find.text('Crop').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Crop Screenshot'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 250));

    // Save entry and verify healed persistence: 0 canvasImages, both imageIds preserved in flow.
    await tester.tap(find.text('Save Entry'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    final savedEntry = await repo.getEntryByDate('local-guest', entryDate);
    expect(savedEntry, isNotNull);
    final decoded = NotebookDocumentCodec.decode(savedEntry!.contentJson);
    expect(decoded.canvasImages, isEmpty);
    final allEmbeddedIds = NotebookDocumentCodec.extractAllImageIds(savedEntry.contentJson);
    expect(allEmbeddedIds, containsAll(<String>[img1.id, img2.id]));

    // Navigate back and reopen to confirm persisted inline layout renders cleanly.
    await tester.tap(find.byTooltip('Back'));
    await _pumpUntilFound(tester, find.text('Canvas Layout Test'));

    await tester.tap(find.text('Canvas Layout Test').first);
    await _pumpUntilFound(tester, find.text('Save Entry'));
    await _pumpUntilImageCount(tester, 3);

    expect(find.byType(FreeformCanvasImage), findsNothing);
    expect(chartImageFinder, findsAtLeastNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    repo.dispose();
  });
}
