import 'dart:convert';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';

void main() {
  late AppDatabase db;
  late LocalJournalStore store;
  late JournalRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = LocalJournalStore(db);
    repo = JournalRepository(localStore: store);
  });

  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  test('saves entry and prevents duplicate active entries on the same date',
      () async {
    final date = DateTime(2026, 12, 5);
    final first = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: date,
      title: 'Morning Opening Range',
      contentJson: jsonEncode([
        {'insert': 'Waited patiently for volume confirmation.\n'}
      ]),
      plainText: 'Waited patiently for volume confirmation.',
      mood: 'Patient',
      triggerSync: false,
    );

    final second = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: date,
      title: 'Updated Afternoon Reflection',
      contentJson: jsonEncode([
        {'insert': 'Stuck to plan and avoided overtrading.\n'}
      ]),
      plainText: 'Stuck to plan and avoided overtrading.',
      mood: 'Calm',
      triggerSync: false,
    );

    final all = await store.getAllEntries('local-guest');
    expect(all.length, 1);
    expect(second.id, first.id);
    expect(all.first.title, 'Updated Afternoon Reflection');
    expect(all.first.mood, 'Calm');
  });

  test('supports custom tags CRUD and entry associations without losing entries',
      () async {
    final tagA = await repo.createOrGetTag(
      userId: 'local-guest',
      name: 'Patience',
    );
    final tagB = await repo.createOrGetTag(
      userId: 'local-guest',
      name: 'Premarket Plan',
    );

    final entry = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: DateTime(2026, 12, 4),
      title: 'Disciplined Session',
      contentJson: jsonEncode([
        {'insert': 'Followed checklist.\n'}
      ]),
      plainText: 'Followed checklist.',
      tagIds: [tagA.id, tagB.id],
      triggerSync: false,
    );

    expect(entry.tagIds, containsAll([tagA.id, tagB.id]));

    await repo.renameTag(tagA, 'Deep Patience');
    final allTags = await store.getAllTags('local-guest');
    expect(allTags.any((t) => t.name == 'Deep Patience'), isTrue);

    await repo.deleteTag(tagB);
    final refreshedEntry = await repo.getEntryById(entry.id);
    expect(refreshedEntry, isNotNull);
    expect(refreshedEntry!.tagIds, [tagA.id]);
  });

  test('preserves both versions on conflict and merges cleanly', () async {
    final now = DateTime.now().toUtc();
    final remote = ConflictRemoteVersion(
      title: 'Remote Device Notes',
      contentJson: jsonEncode([
        {'insert': 'From mobile phone.\n'}
      ]),
      plainText: 'From mobile phone.',
      updatedAt: now,
    );

    final conflicted = JournalEntry(
      id: 'entry-1',
      userId: 'user-123',
      entryDateKey: '2026-12-05',
      title: 'Web Laptop Notes',
      contentJson: jsonEncode([
        {'insert': 'From web browser.\n'}
      ]),
      plainText: 'From web browser.',
      createdAt: now.subtract(const Duration(hours: 1)),
      updatedAt: now,
      syncStatus: EntrySyncStatus.conflict,
      conflictPayloadJson: jsonEncode(remote.toJson()),
    );
    await store.upsertEntry(conflicted);

    final merged = await repo.resolveConflictMergeBoth(conflicted);
    expect(merged.hasConflict, isFalse);
    expect(merged.plainText, contains('From web browser.'));
    expect(merged.plainText, contains('From mobile phone.'));
  });

  test('stores cropped image records offline and handles soft deletion',
      () async {
    final entry = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: DateTime(2026, 12, 3),
      title: 'Chart Setup',
      contentJson: jsonEncode([
        {'insert': 'Reviewing 15m structure.\n'}
      ]),
      plainText: 'Reviewing 15m structure.',
      triggerSync: false,
    );

    final img = await repo.saveCroppedImage(
      userId: 'local-guest',
      entryId: entry.id,
      pngBytes: Uint8List.fromList([137, 80, 78, 71]),
      width: 400,
      height: 300,
      originalFilename: 'setup.png',
    );

    expect(img.uploadStatus, ImageUploadStatus.pendingUpload);
    final imgs = await repo.getImagesForEntry(entry.id);
    expect(imgs.length, 1);

    await repo.deleteImage(img.id);
    final afterDelete = await repo.getImagesForEntry(entry.id);
    expect(afterDelete, isEmpty);
  });

  test('migrates guest data without duplicating entries on the same date',
      () async {
    final date = DateTime(2026, 12, 5);
    await repo.saveEntry(
      userId: 'user-abc',
      entryDate: date,
      title: 'Existing Account Page',
      contentJson: jsonEncode([
        {'insert': 'From web account.\n'}
      ]),
      plainText: 'From web account.',
      triggerSync: false,
    );
    await repo.saveEntry(
      userId: 'local-guest',
      entryDate: date,
      title: 'Guest Mobile Page',
      contentJson: jsonEncode([
        {'insert': 'Written offline on phone.\n'}
      ]),
      plainText: 'Written offline on phone.',
      triggerSync: false,
    );

    await store.migrateGuestDataToUser('user-abc');

    final userEntries = await store.getAllEntries('user-abc');
    expect(userEntries.length, 1);
    expect(userEntries.first.syncStatus, EntrySyncStatus.conflict);
    expect(userEntries.first.remoteConflictVersion?.title, 'Guest Mobile Page');
  });

  test('compresses large contentJson with GZIP in SQLite and restores exact JSON',
      () async {
    final longBody = List.filled(40, 'Disciplined execution on pullback setup. ').join();
    final rawJson = jsonEncode({
      'version': 2,
      'delta': [
        {'insert': '$longBody\n'}
      ],
      'canvasImages': const [],
    });

    final saved = await repo.saveEntry(
      userId: 'local-guest',
      entryDate: DateTime(2026, 12, 6),
      title: 'Compressed Session Note',
      contentJson: rawJson,
      plainText: longBody,
      triggerSync: false,
    );

    final rawRow = await (db.select(db.localJournalEntries)
          ..where((t) => t.id.equals(saved.id)))
        .getSingle();
    expect(rawRow.contentJson.startsWith('gz:'), isTrue);
    expect(rawRow.contentJson.length, lessThan(rawJson.length));

    final restored = await store.getEntryById(saved.id);
    expect(restored?.contentJson, saved.contentJson);
    expect(restored?.contentJson, contains('Disciplined execution on pullback setup.'));

    final bytesAfterCompact = await store.compactOfflineStorage('local-guest');
    expect(bytesAfterCompact, greaterThan(0));
  });
}
