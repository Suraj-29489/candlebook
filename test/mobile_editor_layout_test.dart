import 'dart:convert';
import 'package:drift/native.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/features/gallery/gallery_screen.dart';
import 'package:candlebook/features/journal_editor/journal_editor_screen.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/features/journal_editor/widgets/synchronized_ruled_lines.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';
import 'package:candlebook/shared/widgets/sync_status_badge.dart';

Widget _wrapEditor({
  required JournalRepository repo,
  required String dateKey,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  return ProviderScope(
    overrides: [
      journalRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme(),
      localizationsDelegates: const [
        FlutterQuillLocalizations.delegate,
      ],
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: JournalEditorScreen(dateKey: dateKey),
        ),
      ),
    ),
  );
}

void main() {
  test('RuledWritingLinesPainter measures exact 32px pitch across styles', () {
    for (final fontSize in [13.5, 16.0, 17.5, 19.5, 22.0]) {
      final style = AppTheme.sansStyle(
        fontSize: fontSize,
        height: AppConstants.ruledLineHeight / fontSize,
        leadingDistribution: TextLeadingDistribution.even,
      );
      final metrics = RuledWritingLinesPainter.measureMetrics(style: style);
      expect(
        metrics.lineStep,
        closeTo(AppConstants.ruledLineHeight, 0.25),
        reason: 'Font size $fontSize must maintain 32px ruled line pitch',
      );
      expect(metrics.firstRuleY, inInclusiveRange(12.0, 32.0));
    }
  });

  for (final size in [
    const Size(360, 740), // Small Android phone
    const Size(430, 932), // Larger Android phone
    const Size(1280, 900), // Desktop browser
  ]) {
    testWidgets(
      'JournalEditorScreen renders cleanly without overlap or overflow at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final repo = JournalRepository(localStore: LocalJournalStore(db));
        await repo.saveEntry(
          userId: 'local-guest',
          entryDate: DateTime(2026, 12, 5),
          title:
              'Multi-line opening title on mobile that wraps cleanly without desyncing ruled paper lines',
          contentJson: jsonEncode([
            {
              'insert': 'London Session Review',
              'attributes': {'header': 1}
            },
            {'insert': '\n'},
            {
              'insert':
                  'Patience paid off on EUR/USD breakout retest across multiple wrapped lines that must align with every horizontal notebook rule below the alphabetic baseline. '
            },
            {
              'insert': 'Bold focus',
              'attributes': {'bold': true, 'background': '#F6DF9F'}
            },
            {'insert': ' and '},
            {
              'insert': 'italic reflection',
              'attributes': {'italic': true, 'underline': true}
            },
            {'insert': '.\n'}
          ]),
          plainText:
              'London Session Review\nPatience paid off on EUR/USD breakout retest...',
          triggerSync: false,
        );

        await tester.pumpWidget(
          _wrapEditor(
            repo: repo,
            dateKey: '2026-12-05',
            textScaler: size.width < 720
                ? const TextScaler.linear(1.15)
                : TextScaler.noScaling,
          ),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 250));

        expect(tester.takeException(), isNull);

        // Save button is accessible across all screen sizes
        expect(find.byIcon(Icons.save_outlined), findsOneWidget);

        // SynchronizedRuledLines wraps QuillEditor and computes rules matching every rendered visual line
        final ruledFinder = find.byType(SynchronizedRuledLines);
        expect(ruledFinder, findsOneWidget);
        final renderRuled =
            tester.renderObject<RenderSynchronizedRuledLines>(ruledFinder);
        final rules = renderRuled.computeRuleYPositions();
        expect(rules.length, greaterThan(6));

        // Verify every rule is strictly increasing and spaced at realistic line pitch
        for (var i = 1; i < rules.length; i++) {
          expect(rules[i], greaterThan(rules[i - 1] + 20.0));
        }

        if (size.width < 720) {
          // Verify all 5 mobile header items exist and have zero overlap
          final backRect = tester.getRect(find.byTooltip('Back'));
          final badgeRect = tester.getRect(find.byType(SyncStatusBadge));
          final sectionsRect =
              tester.getRect(find.byTooltip('Sections & Navigation'));
          final saveRect = tester.getRect(find.text('Save'));
          final moreRect = tester.getRect(find.byTooltip('More options'));

          expect(backRect.overlaps(badgeRect), isFalse);
          expect(badgeRect.overlaps(sectionsRect), isFalse);
          expect(sectionsRect.overlaps(saveRect), isFalse);
          expect(saveRect.overlaps(moreRect), isFalse);
          expect(moreRect.right, lessThanOrEqualTo(size.width));

          // Compact mobile toolbar uses concise 'Photo' & 'Save' controls
          expect(find.text('Photo'), findsOneWidget);
          expect(find.text('Save'), findsOneWidget);
        } else {
          // Desktop toolbar keeps full labels
          expect(find.text('Insert Screenshot'), findsOneWidget);
          expect(find.text('Save Entry'), findsOneWidget);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );
  }

  testWidgets(
    'JournalEditorScreen safely sanitizes Website Quill v2 deltas with rgb colors, custom divider, and sizes',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = JournalRepository(localStore: LocalJournalStore(db));
      await repo.saveEntry(
        userId: 'local-guest',
        entryDate: DateTime(2026, 12, 4),
        title: '',
        mood: 'Calm',
        contentJson: jsonEncode({
          'version': 2,
          'delta': [
            {
              'insert': 'so today was nfp day i tradsferred 100 then addd more 39',
              'attributes': {
                'background': 'rgb(246, 223, 159)',
                'color': 'rgb(67, 40, 21)',
                'size': '16px',
              },
            },
            {
              'insert': '\n',
              'attributes': {'header': '2'},
            },
            {
              'insert': {'candlebook_divider': true},
            },
            {
              'insert': {'unknown_paste_embed': {'foo': 'bar'}},
            },
            {'insert': '\n'},
          ],
          'canvasImages': [],
        }),
        plainText: 'so today was nfp day i tradsferred 100 then addd more 39',
        triggerSync: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            journalRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            localizationsDelegates: const [
              FlutterQuillLocalizations.delegate,
            ],
            home: const JournalEditorScreen(dateKey: '2026-12-04'),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.byType(QuillEditor), findsOneWidget);
      expect(find.textContaining('nfp day', findRichText: true), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'JournalEditorScreen and GalleryScreen render and hydrate Website inline base64 images between paragraphs',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Minimal valid 1x1 PNG data URIs (distinct payloads -> distinct IDs)
      const png1B64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
      const png2B64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
      const dataUri1 = 'data:image/png;base64,$png1B64';
      const dataUri2 = 'data:image/png;base64,$png2B64';

      expect(
        NotebookDocumentCodec.deterministicInlineImageId(dataUri1),
        isNot(NotebookDocumentCodec.deterministicInlineImageId(dataUri2)),
      );

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = JournalRepository(localStore: LocalJournalStore(db));
      await repo.saveEntry(
        userId: 'local-guest',
        entryDate: DateTime(2026, 12, 4),
        title: '',
        mood: 'Calm',
        contentJson: jsonEncode({
          'version': 2,
          'delta': [
            {'insert': 'Paragraph one trading reflection.\n'},
            {
              'insert': {'image': dataUri1}
            },
            {'insert': '\nParagraph two continuation.\n'},
            {
              'insert': {'image': dataUri2}
            },
            {'insert': '\n'},
          ],
          'canvasImages': [],
        }),
        plainText: 'Paragraph one trading reflection.\nParagraph two continuation.',
        triggerSync: false,
      );

      // Verify both inline images hydrated automatically into LocalJournalImages
      final storedEntry =
          await repo.getEntryByDate('local-guest', DateTime(2026, 12, 4));
      expect(storedEntry, isNotNull);
      final hydratedImages = await repo.getImagesForEntry(storedEntry!.id);
      expect(hydratedImages.length, 2);

      // Verify Editor renders BOTH paragraphs + BOTH inline WebInlineImageEmbedBuilder images
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            journalRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            localizationsDelegates: const [
              FlutterQuillLocalizations.delegate,
            ],
            home: const JournalEditorScreen(dateKey: '2026-12-04'),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.textContaining('Paragraph one', findRichText: true), findsOneWidget);
      expect(find.textContaining('Paragraph two', findRichText: true), findsOneWidget);
      expect(find.byType(Image), findsNWidgets(2));

      // Verify GalleryScreen displays both inline screenshots grouped under Dec 4, 2026
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            journalRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: const GalleryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('No screenshots inserted yet'), findsNothing);
      expect(find.byType(Image), findsNWidgets(2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
