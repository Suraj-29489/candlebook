import 'dart:convert';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:candlebook/backend/google_drive/drive_txt_codec.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/backend/repositories/sync_conflict_helper.dart';
import 'package:candlebook/core/utilities/chart_media_compressor.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/features/journal_editor/models/notebook_document_codec.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';

Uint8List _sampleLargePng({int width = 2400, int height = 1600}) {
  final picture = img.Image(width: width, height: height);
  img.fill(picture, color: img.ColorRgb8(244, 233, 217));
  img.fillRect(
    picture,
    x1: 100,
    y1: 100,
    x2: width - 100,
    y2: height - 100,
    color: img.ColorRgb8(112, 70, 40),
  );
  return Uint8List.fromList(img.encodePng(picture));
}

void main() {
  test('IST date keys map late-night UTC timestamps accurately to Asia/Kolkata (+05:30)', () {
    // 2026-12-07 18:29:59 UTC == 2026-12-07 23:59:59 IST
    final beforeMidnightIst = DateTime.utc(2026, 12, 7, 18, 29, 59);
    expect(JournalDateUtils.toIstDateKey(beforeMidnightIst), '2026-12-07');

    // 2026-12-07 18:30:00 UTC == 2026-12-08 00:00:00 IST
    final midnightIst = DateTime.utc(2026, 12, 7, 18, 30, 0);
    expect(JournalDateUtils.toIstDateKey(midnightIst), '2026-12-08');

    // 2026-12-07 19:00:00 UTC == 2026-12-08 00:30:00 IST
    final halfPastMidnightIst = DateTime.utc(2026, 12, 7, 19, 0, 0);
    expect(JournalDateUtils.toIstDateKey(halfPastMidnightIst), '2026-12-08');

    expect(JournalDateUtils.toIstIsoString(halfPastMidnightIst), contains('+05:30'));
    final parsedDate = JournalDateUtils.fromDateKey('2026-12-07');
    expect(parsedDate.year, 2026);
    expect(parsedDate.month, 12);
    expect(parsedDate.day, 7);
  });

  test('SyncConflictHelper auto-adopts non-empty cloud version over empty Focused local draft', () {
    final fullDelta = jsonEncode([
      {'insert': 'Full 180-word Dec 7 entry text with confluence notes.\n'},
      {
        'insert': {
          'candlebook_image': {'imageId': 'img-a', 'displayWidth': 420}
        }
      },
      {'insert': '\n'},
      {
        'insert': {
          'candlebook_image': {'imageId': 'img-b', 'displayWidth': 420}
        }
      },
      {'insert': '\n'},
    ]);

    final outcome = SyncConflictHelper.evaluateMerge(
      entryDateKey: '2026-12-07',
      localTitle: '',
      localContentJson: '[{"insert":"\\n"}]',
      localPlainText: '',
      localMood: 'Focused',
      localMargin: true,
      localUpdatedAt: DateTime.utc(2026, 12, 7, 17, 5),
      localHasPendingEdits: true,
      remoteTitle: 'Dec 7 London/NY',
      remoteContentJson: fullDelta,
      remotePlainText: 'Full 180-word Dec 7 entry text with confluence notes.',
      remoteMood: 'Disciplined',
      remoteMargin: true,
      remoteUpdatedAt: DateTime.utc(2026, 12, 7, 17, 0),
      flagDivergentWhenBothNonEmpty: true,
    );

    expect(outcome, SyncMergeOutcome.adoptRemote);
  });

  test('Auto-heal resolves empty-local conflict, keeps dual conflicts and Merge Both preserves union of images',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final store = LocalJournalStore(db);
    final repo = JournalRepository(localStore: store);

    final dec7Remote = ConflictRemoteVersion(
      title: 'Dec 7 Complete',
      contentJson: jsonEncode([
        {'insert': 'Cloud notes from web.\n'},
        {
          'insert': {
            'candlebook_image': {'imageId': 'dec7-img-1', 'displayWidth': 420}
          }
        },
        {'insert': '\n'},
        {
          'insert': {
            'candlebook_image': {'imageId': 'dec7-img-2', 'displayWidth': 420}
          }
        },
        {'insert': '\n'},
      ]),
      plainText: 'Cloud notes from web.',
      mood: 'Focused',
      showMarginLine: true,
      tagIds: const [],
      updatedAt: DateTime.utc(2026, 12, 7, 16, 0),
    );

    // Seed Dec 7 with blank local draft + populated remote conflict.
    await store.upsertEntry(
      JournalEntry(
        id: 'entry-dec7',
        userId: 'user-1',
        entryDateKey: '2026-12-07',
        title: '',
        contentJson: '[{"insert":"\\n"}]',
        plainText: '',
        mood: 'Focused',
        showMarginLine: true,
        tagIds: const [],
        createdAt: DateTime.utc(2026, 12, 7, 17, 0),
        updatedAt: DateTime.utc(2026, 12, 7, 17, 5),
        syncStatus: EntrySyncStatus.conflict,
        conflictPayloadJson: jsonEncode(dec7Remote.toJson()),
      ),
    );

    // Verify ConflictRemoteVersion.fromJson safely decodes snake_case payloads too.
    final snakeParsed = ConflictRemoteVersion.fromJson({
      'title': 'Snake Payload',
      'content_json': '[{"insert":"Hello\\n"}]',
      'plain_text': 'Hello',
      'show_margin_line': false,
      'tag_ids': ['t1'],
      'updated_at': '2026-12-08T05:00:00Z',
    });
    expect(snakeParsed.contentJson, '[{"insert":"Hello\\n"}]');
    expect(snakeParsed.plainText, 'Hello');
    expect(snakeParsed.showMarginLine, isFalse);
    expect(snakeParsed.tagIds, ['t1']);

    // Seed Dec 8 with genuine dual edits (both sides non-empty + distinct images).
    final dec8Remote = ConflictRemoteVersion(
      title: 'Dec 8 Web',
      contentJson: jsonEncode([
        {'insert': 'Web session reflections.\n'},
        {
          'insert': {
            'candlebook_image': {'imageId': 'shared-img', 'displayWidth': 420}
          }
        },
        {'insert': '\n'},
        {
          'insert': {
            'candlebook_image': {'imageId': 'web-only-img', 'displayWidth': 420}
          }
        },
        {'insert': '\n'},
      ]),
      plainText: 'Web session reflections.',
      mood: 'Calm',
      showMarginLine: true,
      tagIds: const ['t-web'],
      updatedAt: DateTime.utc(2026, 12, 8, 9, 0),
    );

    await store.upsertEntry(
      JournalEntry(
        id: 'entry-dec8',
        userId: 'user-1',
        entryDateKey: '2026-12-08',
        title: 'Dec 8 Phone',
        contentJson: jsonEncode([
          {'insert': 'Mobile session execution.\n'},
          {
            'insert': {
              'candlebook_image': {'imageId': 'shared-img', 'displayWidth': 420}
            }
          },
          {'insert': '\n'},
          {
            'insert': {
              'candlebook_image': {'imageId': 'mobile-only-img', 'displayWidth': 420}
            }
          },
          {'insert': '\n'},
        ]),
        plainText: 'Mobile session execution.',
        mood: 'Focused',
        showMarginLine: true,
        tagIds: const ['t-mob'],
        createdAt: DateTime.utc(2026, 12, 8, 8, 0),
        updatedAt: DateTime.utc(2026, 12, 8, 9, 5),
        syncStatus: EntrySyncStatus.conflict,
        conflictPayloadJson: jsonEncode(dec8Remote.toJson()),
      ),
    );

    final healedCount = await repo.autoHealEntriesAndConflicts('user-1');
    expect(healedCount, greaterThanOrEqualTo(1));

    final fixedDec7 = await repo.getEntryById('entry-dec7');
    expect(fixedDec7!.syncStatus, isNot(EntrySyncStatus.conflict));
    expect(fixedDec7.plainText, 'Cloud notes from web.');
    expect(fixedDec7.contentJson, contains('dec7-img-1'));
    expect(fixedDec7.contentJson, contains('dec7-img-2'));

    final stillConflictedDec8 = await repo.getEntryById('entry-dec8');
    expect(stillConflictedDec8!.syncStatus, EntrySyncStatus.conflict);

    final mergedDec8 = await repo.resolveConflictMergeBoth(stillConflictedDec8);
    expect(mergedDec8.syncStatus, EntrySyncStatus.pendingUpsert);
    expect(mergedDec8.plainText, contains('Mobile session execution.'));
    expect(mergedDec8.plainText, contains('Web session reflections.'));
    final mergedImages = NotebookDocumentCodec.extractAllImageIds(mergedDec8.contentJson);
    expect(mergedImages.toSet(), {'shared-img', 'mobile-only-img', 'web-only-img'});
    expect(mergedImages.where((id) => id == 'shared-img').length, 1);

    repo.dispose();
  });

  test('NotebookDocumentCodec heals erratic float attrs and recovers orphaned entry images in-flow', () {
    final malformed = jsonEncode([
      {
        'insert': 'Trade log paragraph.\n',
      },
      {
        'insert': {
          'candlebook_image': {
            'imageId': 'img-1',
            'displayWidth': 500,
          },
        },
        'attributes': {
          'float': 'right',
          'position': 'absolute',
          'top': 120,
          'left': 80,
          'style': 'position:absolute;',
        },
      },
      {'insert': '\n'},
    ]);

    final healed = NotebookDocumentCodec.healToInFlowDocument(
      malformed,
      extraImages: [
        JournalImageRecord(
          id: 'img-2',
          userId: 'u1',
          entryId: 'e1',
          storagePath: 'Candlebook/entries/2026-12-07/images/img-2.webp',
          width: 400,
          height: 300,
          createdAt: DateTime.utc(2026, 12, 7),
        ),
      ],
    );

    expect(healed.changed, isTrue);
    expect(healed.contentJson, isNot(contains('float')));
    expect(healed.contentJson, isNot(contains('position')));
    expect(NotebookDocumentCodec.extractAllImageIds(healed.contentJson), ['img-1', 'img-2']);
  });

  test('DriveTxtCodec roundtrips frontmatter, formatting, and image blocks accurately', () {
    final entry = JournalEntry(
      id: 'e-txt',
      userId: 'u1',
      entryDateKey: '2026-12-07',
      title: 'IST Entry Test',
      contentJson: jsonEncode([
        {'insert': 'Pre-market bias', 'attributes': {'header': 2}},
        {'insert': '\nWaited for ', 'attributes': {'background': '#F7E396'}},
        {'insert': 'retest.\n'},
        {
          'insert': {
            'candlebook_image': {'imageId': 'chart-1', 'displayWidth': 420}
          }
        },
        {'insert': '\n'},
      ]),
      plainText: 'Pre-market bias\nWaited for retest.',
      mood: 'Disciplined',
      showMarginLine: true,
      tagIds: const ['tag-1'],
      createdAt: DateTime.utc(2026, 12, 7, 10, 0),
      updatedAt: DateTime.utc(2026, 12, 7, 15, 30),
    );

    final serialized = DriveTxtCodec.serializeEntry(entry);
    expect(serialized, contains('date: 2026-12-07'));
    expect(serialized, contains('+05:30'));
    expect(serialized, contains('![Chart Screenshot](images/chart-1.webp)'));

    final parsed = DriveTxtCodec.parseEntry(serialized);
    expect(parsed, isNotNull);
    expect(parsed!.entryDateKey, '2026-12-07');
    expect(parsed.title, 'IST Entry Test');
    expect(parsed.mood, 'Disciplined');
    expect(parsed.contentJson, contains('chart-1'));
    expect(parsed.contentJson, contains('#F7E396'));
  });

  test('ChartMediaCompressor inspects dimensions and safely handles oversized inputs', () async {
    final largeBytes = _sampleLargePng(width: 2400, height: 1600);
    final origDims = ChartMediaCompressor.detectImageDimensions(largeBytes);
    expect(origDims?.width, 2400);
    expect(origDims?.height, 1600);

    // Note: in headless Dart VM unit tests without Android native codec,
    // compressChartScreenshot falls back cleanly to rawBytes on MissingPluginException.
    final result = await ChartMediaCompressor.compressChartScreenshot(largeBytes);
    expect(result.isNotEmpty, isTrue);
  });
}
