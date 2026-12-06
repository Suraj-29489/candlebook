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

void main() {
  testWidgets(
      'Canvas images: drag, 4-corner aspect/stretch resize, presets, z-order, crop, save & reopen',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final store = LocalJournalStore(db);
    final repo = JournalRepository(localStore: store);

    final today = DateTime(2026, 12, 5);

    // Seed an entry with two overlapping screenshots on the notebook page.
    final entry = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: today,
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

    final initialItems = [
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
        width: 240,
        height: 160,
        zIndex: 1,
        lockAspect: true,
        naturalAspectRatio: 1.5,
      ),
    ];

    await repo.saveEntry(
      id: entry.id,
      userId: 'local-guest',
      entryDate: today,
      title: 'Canvas Layout Test',
      contentJson: NotebookDocumentCodec.encode(
        deltaOps: [
          {'insert': 'Independent journal writing text.\n'}
        ],
        canvasImages: initialItems,
      ),
      plainText: 'Independent journal writing text.',
      triggerSync: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const TradingJournalApp(),
      ),
    );

    // Advance past splash -> Desktop Monthly Dashboard -> Open Dec 5 entry.
    await tester.pump(const Duration(milliseconds: 1850));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Canvas Layout Test').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // Confirm both canvas images and independent text are rendered.
    final img1Finder = find.byKey(ValueKey('canvas_image_${img1.id}'));
    final img2Finder = find.byKey(ValueKey('canvas_image_${img2.id}'));
    expect(img1Finder, findsOneWidget);
    expect(img2Finder, findsOneWidget);

    // Select img1 on its exposed top-left corner (since img2 overlaps img1's center).
    await tester.tapAt(tester.getTopLeft(img1Finder) + const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(ValueKey('resize_tl_${img1.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('resize_tr_${img1.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('resize_bl_${img1.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('resize_br_${img1.id}')), findsOneWidget);
    expect(find.text('Small'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
    expect(find.text('Large'), findsOneWidget);
    expect(find.text('Lock'), findsOneWidget);
    expect(find.byTooltip('Bring forward'), findsOneWidget);
    expect(find.byTooltip('Send backward'), findsOneWidget);

    // 1. Test Bring forward on img1 (zIndex 0 -> 1).
    await tester.tap(find.byTooltip('Bring forward'));
    await tester.pump(const Duration(milliseconds: 200));

    // 2. Test dragging img1 horizontally and vertically (from exposed area or now-in-front img1).
    final beforeDrag = tester.getTopLeft(img1Finder);
    await tester.dragFrom(
      tester.getTopLeft(img1Finder) + const Offset(30, 30),
      const Offset(90, 65),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final afterDrag = tester.getTopLeft(img1Finder);
    expect(afterDrag.dx, greaterThan(beforeDrag.dx + 40));
    expect(afterDrag.dy, greaterThan(beforeDrag.dy + 30));

    // 3. Test Small preset then corner resize with aspect lock preserved.
    await tester.tap(find.text('Small'));
    await tester.pump(const Duration(milliseconds: 200));
    final smallSize = tester.getSize(img1Finder);
    expect(smallSize.width, closeTo(180, 1.0));
    expect(smallSize.height, closeTo(120, 1.0));

    // Drag bottom-right corner handle (+80 dx) -> height scales proportionally (aspect 1.5)!
    await tester.drag(
      find.byKey(ValueKey('resize_br_${img1.id}')),
      const Offset(80, 10),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final lockedSize = tester.getSize(img1Finder);
    expect(lockedSize.width, greaterThan(220));
    expect(lockedSize.width / lockedSize.height, closeTo(1.5, 0.08));

    // 4. Enable Freeform Stretch ('Lock' -> 'Stretch') and stretch height independently.
    await tester.tap(find.text('Lock'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Stretch'), findsOneWidget);

    await tester.drag(
      find.byKey(ValueKey('resize_br_${img1.id}')),
      const Offset(0, 80),
    );
    await tester.pump(const Duration(milliseconds: 200));
    final stretchedSize = tester.getSize(img1Finder);
    expect(stretchedSize.height, greaterThan(lockedSize.height + 50));

    // 5. Save entry, go back, reopen the same entry, and verify all layout properties persisted!
    await tester.tap(find.text('Save Entry'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    final savedEntry = await repo.getEntryByDate('local-guest', today);
    expect(savedEntry, isNotNull);
    final decoded = NotebookDocumentCodec.decode(savedEntry!.contentJson);
    final savedImg1 =
        decoded.canvasImages.firstWhere((e) => e.imageId == img1.id);
    expect(savedImg1.x, greaterThan(80));
    expect(savedImg1.y, greaterThan(190));
    expect(savedImg1.width, closeTo(stretchedSize.width, 2.0));
    expect(savedImg1.height, closeTo(stretchedSize.height, 2.0));
    expect(savedImg1.lockAspect, isFalse);
    expect(savedImg1.zIndex, 1);

    // Navigate back and reopen from Recent Entries to confirm UI restoration.
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Canvas Layout Test').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    final reopenedWidget = tester.widget<FreeformCanvasImage>(
      find.byKey(ValueKey('canvas_${img1.id}')),
    );
    expect(reopenedWidget.item.x, closeTo(savedImg1.x, 0.01));
    expect(reopenedWidget.item.y, closeTo(savedImg1.y, 0.01));
    expect(reopenedWidget.item.width, closeTo(savedImg1.width, 0.01));
    expect(reopenedWidget.item.height, closeTo(savedImg1.height, 0.01));
    expect(reopenedWidget.item.zIndex, 1);
    expect(reopenedWidget.item.lockAspect, isFalse);

    final reopenedPos = tester.getTopLeft(img1Finder);
    final reopenedSize = tester.getSize(img1Finder);
    expect(reopenedPos.dx, closeTo(afterDrag.dx, 6.0));
    expect(reopenedPos.dy, closeTo(afterDrag.dy, 10.0));
    expect(reopenedSize.width, closeTo(stretchedSize.width, 2.0));
    expect(reopenedSize.height, closeTo(stretchedSize.height, 2.0));

    // 6. Test Crop button on floating toolbar opens FreeformImageCropperDialog.
    await tester.tap(img1Finder);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byTooltip('Crop image'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Crop Screenshot'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 200));

    // 7. Test Delete button removes the selected top image (img1) while leaving img2 intact.
    await tester.tap(find.byTooltip('Delete image'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(img1Finder, findsNothing);
    expect(img2Finder, findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    repo.dispose();
  });
}
