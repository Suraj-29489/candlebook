import 'dart:convert';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:candlebook/backend/google_drive/google_drive_auth_client.dart';
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/backend/google_drive/google_drive_service.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/core/config/app_config.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/features/authentication/auth_screen.dart';
import 'package:candlebook/features/settings/settings_screen.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

class _FakeDriveAuthGateway implements GoogleDriveAuthGateway {
  bool tokenInvalidated = false;
  bool disconnected = false;

  @override
  Future<GoogleDriveAccountInfo> connectInteractive() async {
    return const GoogleDriveAccountInfo(
      email: 'trader@example.com',
      displayName: 'Alex Trader',
    );
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
  }

  @override
  Future<void> invalidateToken() async {
    tokenInvalidated = true;
  }

  @override
  Future<String> obtainAccessToken({bool interactive = false}) async {
    return 'fake-in-memory-access-token';
  }
}

Uint8List _testPngBytes() {
  final image = img.Image(width: 40, height: 30);
  img.fill(image, color: img.ColorRgb8(112, 70, 40));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  testWidgets(
      'AuthScreen renders Candlebook Google Sign-In, privacy info, and offline option cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const AuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Candlebook'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Privacy & Security'), findsOneWidget);
    expect(find.text('Continue Offline (Local Notebook)'), findsOneWidget);
    expect(find.text('Forgot password?'), findsNothing);
  });

  test(
      'GoogleDriveService backs up to Candlebook/<Year>/<YYYY-MM> and restores non-destructively',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = JournalRepository(localStore: LocalJournalStore(db));
    const userId = 'local-guest';

    final tag = await repo.createOrGetTag(userId: userId, name: 'Breakout');
    final entry = await repo.saveEntry(
      userId: userId,
      entryDate: DateTime(2026, 12, 5),
      title: 'NY Session Playbook',
      contentJson: jsonEncode({
        'delta': [
          {'insert': 'Key Level', 'attributes': {'header': 2}},
          {'insert': '\nHeld VWAP support ', 'attributes': {'background': '#F7E396'}},
          {'insert': 'with clean volume.\n'}
        ],
        'canvasImages': [
          {
            'imageId': 'img-1',
            'x': 24.0,
            'y': 140.0,
            'width': 280.0,
            'height': 180.0,
            'zIndex': 0,
            'lockAspect': true,
          }
        ],
      }),
      plainText: 'Key Level\nHeld VWAP support with clean volume.',
      mood: 'Disciplined',
      tagIds: [tag.id],
      triggerSync: false,
    );
    await repo.saveCroppedImage(
      userId: userId,
      entryId: entry.id,
      pngBytes: _testPngBytes(),
      width: 40,
      height: 30,
      originalFilename: 'ny_vwap.png',
    );

    final createdFolders = <String>[];
    final uploadedNames = <String>[];
    var deleteRequests = 0;
    final mockFilesById = <String, ({String name, String mimeType, String? parentId, Uint8List? bytes, String modifiedTime})>{};
    var nextId = 1;
    var clockCounter = 1;

    final fakeAuth = _FakeDriveAuthGateway();
    final mockHttp = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'DELETE') {
        deleteRequests++;
        return http.Response('', 204);
      }

      if (request.method == 'GET' && path == '/drive/v3/files') {
        final q = request.url.queryParameters['q'] ?? '';
        // Folder lookup by name + parent
        final nameMatch = RegExp(r"name = '([^']+)'").firstMatch(q);
        final parentMatch = RegExp(r"'([^']+)' in parents").firstMatch(q);
        final wantName = nameMatch?.group(1);
        final wantParent = parentMatch?.group(1);

        final matched = mockFilesById.entries.where((e) {
          final v = e.value;
          final nameOk = wantName == null || v.name == wantName;
          final parentOk = wantParent == null ||
              (wantParent == 'root' ? v.parentId == null : v.parentId == wantParent);
          return nameOk && parentOk;
        }).map((e) => {
              'id': e.key,
              'name': e.value.name,
              'mimeType': e.value.mimeType,
              'modifiedTime': e.value.modifiedTime,
            }).toList();

        return http.Response(jsonEncode({'files': matched}), 200);
      }

      if (request.method == 'GET' &&
          path.startsWith('/drive/v3/files/') &&
          request.url.queryParameters['alt'] == 'media') {
        final id = path.split('/').last;
        final item = mockFilesById[id];
        if (item == null || item.bytes == null) {
          return http.Response('Not found', 404);
        }
        return http.Response.bytes(item.bytes!, 200);
      }

      if (request.method == 'POST' && path == '/drive/v3/files') {
        final meta = jsonDecode(request.body) as Map<String, dynamic>;
        final id = 'folder_${nextId++}';
        final name = meta['name'] as String;
        final parents = (meta['parents'] as List?)?.cast<String>();
        final modTime = '2026-12-05T12:00:${(clockCounter++).toString().padLeft(2, '0')}Z';
        mockFilesById[id] = (
          name: name,
          mimeType: meta['mimeType'] as String,
          parentId: parents?.firstOrNull,
          bytes: null,
          modifiedTime: modTime,
        );
        createdFolders.add(name);
        return http.Response(
          jsonEncode({'id': id, 'name': name, 'mimeType': meta['mimeType'], 'modifiedTime': modTime}),
          200,
        );
      }

      if ((request.method == 'POST' || request.method == 'PATCH') &&
          path.startsWith('/upload/drive/v3/files')) {
        final rawBody = request.bodyBytes;
        const boundary = '--candlebook_drive_boundary_7f9a21';
        final rawStr = latin1.decode(rawBody);
        final parts = rawStr.split(boundary);
        final metaPart = parts[1].split('\r\n\r\n').last.trim();
        final meta = jsonDecode(metaPart) as Map<String, dynamic>;
        final payloadRaw = parts[2].split('\r\n\r\n').skip(1).join('\r\n\r\n');
        // Handle optional trailing '--' on last boundary split
        var endTrim = payloadRaw.length;
        if (payloadRaw.endsWith('\r\n--')) {
          endTrim -= 4;
        } else if (payloadRaw.endsWith('\r\n')) {
          endTrim -= 2;
        }
        final payloadBytes = Uint8List.fromList(latin1.encode(payloadRaw.substring(0, endTrim)));

        final fileId = request.method == 'PATCH' ? path.split('/').last : 'file_${nextId++}';
        final parents = (meta['parents'] as List?)?.cast<String>();
        final existing = mockFilesById[fileId];
        final modTime = '2026-12-05T12:00:${(clockCounter++).toString().padLeft(2, '0')}Z';
        mockFilesById[fileId] = (
          name: meta['name'] as String,
          mimeType: meta['mimeType'] as String,
          parentId: parents?.firstOrNull ?? existing?.parentId,
          bytes: payloadBytes,
          modifiedTime: modTime,
        );
        uploadedNames.add(meta['name'] as String);
        return http.Response(
          jsonEncode({
            'id': fileId,
            'name': meta['name'],
            'mimeType': meta['mimeType'],
            'modifiedTime': modTime,
          }),
          200,
        );
      }

      return http.Response('Unexpected ${request.method} ${request.url}', 400);
    });

    final drive = GoogleDriveService(authGateway: fakeAuth, httpClient: mockHttp);

    final backupSummary = await drive.backupEntries(repo: repo, userId: userId);
    expect(backupSummary.backedUpEntries, 1);
    expect(backupSummary.uploadedImages, 1);
    expect(createdFolders, ['Candlebook', 'entries', '2026-12-05', 'images']);
    expect(uploadedNames, contains('entry.txt'));
    expect(uploadedNames, contains('candlebook-index.v2.json'));
    expect(deleteRequests, 0);

    // Re-running incremental backup must skip unchanged entry/image without extra uploads or folders
    final deltaSummary = await drive.backupEntries(repo: repo, userId: userId);
    expect(createdFolders.length, 4);
    expect(deltaSummary.uploadedImages, 0);

    // Restore into a fresh empty local store
    final restoreDb = AppDatabase.forTesting(NativeDatabase.memory());
    final restoreRepo = JournalRepository(localStore: LocalJournalStore(restoreDb));
    final restoreSummary = await drive.restoreFromDrive(repo: restoreRepo, userId: userId);
    expect(restoreSummary.restoredEntries, 1);
    expect(restoreSummary.restoredImages, 1);
    expect(restoreSummary.skippedExisting, 0);

    final restoredEntry = await restoreRepo.getEntryByDate(userId, DateTime(2026, 12, 5));
    expect(restoredEntry, isNotNull);
    expect(restoredEntry!.title, 'NY Session Playbook');
    expect(restoredEntry.mood, 'Disciplined');
    expect(restoredEntry.contentJson, contains('candlebook_image'));
    expect(restoredEntry.contentJson, contains('#F7E396'));

    // Non-destructive check: modify local entry and ensure skipExisting does not overwrite
    await restoreRepo.saveEntry(
      userId: userId,
      entryDate: DateTime(2026, 12, 5),
      title: 'Local Edited Title',
      contentJson: '[{"insert":"Keep my local notes intact.\\n"}]',
      plainText: 'Keep my local notes intact.',
      triggerSync: false,
    );
    final skipSummary = await drive.restoreFromDrive(
      repo: restoreRepo,
      userId: userId,
      strategy: RestoreConflictStrategy.skipExisting,
    );
    expect(skipSummary.skippedExisting, 1);
    final keptLocal = await restoreRepo.getEntryByDate(userId, DateTime(2026, 12, 5));
    expect(keptLocal!.title, 'Local Edited Title');

    // Flag-for-review strategy marks conflict without overwriting local text
    final reviewSummary = await drive.restoreFromDrive(
      repo: restoreRepo,
      userId: userId,
      strategy: RestoreConflictStrategy.preserveLocalMarkConflict,
    );
    expect(reviewSummary.markedForReview, 1);
    final conflicted = await restoreRepo.getEntryByDate(userId, DateTime(2026, 12, 5));
    expect(conflicted!.title, 'Local Edited Title');
    expect(conflicted.syncStatus, EntrySyncStatus.conflict);
    expect(conflicted.remoteConflictVersion?.title, 'NY Session Playbook');
  });

  test('Legacy V1 Dec 7 backup restores non-destructively, heals 2nd image into flow, and keeps V1 files untouched',
      () async {
    final mockFiles = <String, ({String name, String mimeType, String? parentId, Uint8List? bytes, String modifiedTime})>{
      'root_cb': (
        name: 'Candlebook',
        mimeType: 'application/vnd.google-apps.folder',
        parentId: null,
        bytes: null,
        modifiedTime: '2026-12-07T18:00:00Z',
      ),
      'f_2026': (
        name: '2026',
        mimeType: 'application/vnd.google-apps.folder',
        parentId: 'root_cb',
        bytes: null,
        modifiedTime: '2026-12-07T18:00:00Z',
      ),
      'f_2026_12': (
        name: '2026-12',
        mimeType: 'application/vnd.google-apps.folder',
        parentId: 'f_2026',
        bytes: null,
        modifiedTime: '2026-12-07T18:00:00Z',
      ),
      'f_2026_12_07': (
        name: '2026-12-07',
        mimeType: 'application/vnd.google-apps.folder',
        parentId: 'f_2026_12',
        bytes: null,
        modifiedTime: '2026-12-07T18:00:00Z',
      ),
      'f_2026_12_07_imgs': (
        name: 'images',
        mimeType: 'application/vnd.google-apps.folder',
        parentId: 'f_2026_12_07',
        bytes: null,
        modifiedTime: '2026-12-07T18:00:00Z',
      ),
      'v1_json': (
        name: '2026-12-07.candlebook.v1.json',
        mimeType: 'application/json',
        parentId: 'f_2026_12_07',
        bytes: utf8.encode(jsonEncode({
          'formatVersion': 1,
          'app': 'Candlebook',
          'dateKey': '2026-12-07',
          'entry': {
            'id': 'entry-dec7',
            'entryDateKey': '2026-12-07',
            'title': 'Dec 7 Session',
            'plainText':
                'Held London low and scaled into NY session with discipline.',
            'mood': 'Disciplined',
            'showMarginLine': true,
            'updatedAt': '2026-12-07T16:30:00.000Z',
            'contentJson': jsonEncode({
              'version': 2,
              'delta': [
                {
                  'insert':
                      'Held London low and scaled into NY session with discipline.\n'
                },
                {
                  'insert': {
                    'candlebook_image': {
                      'imageId': 'dec7-img-1',
                      'displayWidth': 420
                    }
                  }
                },
                {'insert': '\n'}
              ],
              'canvasImages': [
                {
                  'imageId': 'dec7-img-2',
                  'x': 30,
                  'y': 220,
                  'width': 320,
                  'height': 180
                }
              ],
            }),
          },
          'images': [
            {
              'id': 'dec7-img-1',
              'storagePath': 'legacy/dec7_1.png',
              'originalFilename': 'dec7_1.png',
              'width': 40,
              'height': 30,
              'displayWidth': 420,
              'createdAt': '2026-12-07T15:00:00.000Z',
            },
            {
              'id': 'dec7-img-2',
              'storagePath': 'legacy/dec7_2.png',
              'originalFilename': 'dec7_2.png',
              'width': 40,
              'height': 30,
              'displayWidth': 320,
              'createdAt': '2026-12-07T15:05:00.000Z',
            },
          ],
        })),
        modifiedTime: '2026-12-07T16:30:00Z',
      ),
      'v1_img1': (
        name: 'dec7-img-1.png',
        mimeType: 'image/png',
        parentId: 'f_2026_12_07_imgs',
        bytes: _testPngBytes(),
        modifiedTime: '2026-12-07T16:30:00Z',
      ),
      'v1_img2': (
        name: 'dec7-img-2.png',
        mimeType: 'image/png',
        parentId: 'f_2026_12_07_imgs',
        bytes: _testPngBytes(),
        modifiedTime: '2026-12-07T16:30:00Z',
      ),
    };

    var deleteCount = 0;
    final mockHttp = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'DELETE') {
        deleteCount++;
        return http.Response('', 204);
      }
      if (request.method == 'GET' && path == '/drive/v3/files') {
        final q = request.url.queryParameters['q'] ?? '';
        final nameMatch = RegExp(r"name = '([^']+)'").firstMatch(q);
        final parentMatch = RegExp(r"'([^']+)' in parents").firstMatch(q);
        final wantName = nameMatch?.group(1);
        final wantParent = parentMatch?.group(1);
        final matched = mockFiles.entries
            .where((e) =>
                (wantName == null || e.value.name == wantName) &&
                (wantParent == null ||
                    (wantParent == 'root'
                        ? e.value.parentId == null
                        : e.value.parentId == wantParent)))
            .map((e) => {
                  'id': e.key,
                  'name': e.value.name,
                  'mimeType': e.value.mimeType,
                  'modifiedTime': e.value.modifiedTime,
                })
            .toList();
        return http.Response(jsonEncode({'files': matched}), 200);
      }
      if (request.method == 'GET' &&
          path.startsWith('/drive/v3/files/') &&
          request.url.queryParameters['alt'] == 'media') {
        final id = path.split('/').last;
        final file = mockFiles[id];
        return file?.bytes != null
            ? http.Response.bytes(file!.bytes!, 200)
            : http.Response('Not Found', 404);
      }
      return http.Response('Unexpected ${request.method} ${request.url}', 400);
    });

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = JournalRepository(localStore: LocalJournalStore(db));
    final drive = GoogleDriveService(
      authGateway: _FakeDriveAuthGateway(),
      httpClient: mockHttp,
    );

    final summary = await drive.restoreFromDrive(repo: repo, userId: 'local-guest');
    expect(summary.restoredEntries, 1);
    expect(summary.restoredImages, 2);
    expect(deleteCount, 0);

    final dec7 = await repo.getEntryByDate('local-guest', DateTime(2026, 12, 7));
    expect(dec7, isNotNull);
    expect(dec7!.title, 'Dec 7 Session');
    expect(dec7.plainText, contains('Held London low'));
    expect(dec7.contentJson, contains('dec7-img-1'));
    expect(dec7.contentJson, contains('dec7-img-2'));
    expect(dec7.contentJson, isNot(contains('canvasImages')));
  });

  test('GoogleDriveService handles 403 storageQuotaExceeded and 401 authExpired',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = JournalRepository(localStore: LocalJournalStore(db));
    await repo.saveEntry(
      userId: 'local-guest',
      entryDate: DateTime(2026, 12, 5),
      title: 'Quota Check',
      contentJson: '[{"insert":"Test\\n"}]',
      plainText: 'Test',
      triggerSync: false,
    );

    final authQuota = _FakeDriveAuthGateway();
    final quotaHttp = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'error': {
            'code': 403,
            'message': 'The user has exceeded their Drive storage quota.',
            'errors': [
              {'reason': 'storageQuotaExceeded'}
            ],
          }
        }),
        403,
      );
    });
    final quotaDrive = GoogleDriveService(authGateway: authQuota, httpClient: quotaHttp);
    await expectLater(
      quotaDrive.backupEntries(repo: repo, userId: 'local-guest'),
      throwsA(
        isA<GoogleDriveException>()
            .having((e) => e.kind, 'kind', GoogleDriveErrorKind.quotaExceeded),
      ),
    );

    final authExpired = _FakeDriveAuthGateway();
    final expiredHttp = MockClient((_) async => http.Response('Unauthorized', 401));
    final expiredDrive = GoogleDriveService(authGateway: authExpired, httpClient: expiredHttp);
    await expectLater(
      expiredDrive.backupEntries(repo: repo, userId: 'local-guest'),
      throwsA(
        isA<GoogleDriveException>()
            .having((e) => e.kind, 'kind', GoogleDriveErrorKind.authExpired),
      ),
    );
    expect(authExpired.tokenInvalidated, isTrue);
  });

  testWidgets('SettingsScreen displays unified Profile, Drive, Preferences, and About controls cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = JournalRepository(localStore: LocalJournalStore(db));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          journalRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Sign In with Google'), findsOneWidget);
    expect(find.text('Cloud Storage — Google Drive'), findsOneWidget);
    expect(find.text('Connect Google Drive'), findsOneWidget);
    expect(find.text('Automatic backup'), findsOneWidget);
    expect(find.text('Preferences'), findsOneWidget);
    expect(find.text('Paper Theme'), findsOneWidget);
    expect(find.text('About Candlebook'), findsOneWidget);
    expect(find.text('Export JSON Archive'), findsOneWidget);
    expect(find.text('Import JSON Archive'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });

  test('AppConfig ignores placeholder OAuth client IDs', () {
    expect(AppConfig.isGoogleWebClientConfigured, isFalse);
    expect(AppConfig.isGoogleServerClientConfigured, isFalse);
    expect(AppConfig.effectiveAndroidServerClientId, isEmpty);
  });
}
