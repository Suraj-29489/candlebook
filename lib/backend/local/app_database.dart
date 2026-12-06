import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Local SQLite table for journal entries + offline/conflict sync metadata.
class LocalJournalEntries extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get entryDateKey => text()();
  TextColumn get title => text().withDefault(const Constant(''))();
  TextColumn get contentJson =>
      text().withDefault(const Constant('[{"insert":"\\n"}]'))();
  TextColumn get plainText => text().withDefault(const Constant(''))();
  TextColumn get mood => text().nullable()();
  BoolColumn get showMarginLine =>
      boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get baseUpdatedAt => dateTime().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pendingUpsert'))();
  TextColumn get conflictPayloadJson => text().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Local SQLite table for user-defined journal tags.
class LocalJournalTags extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get name => text()();
  TextColumn get colorHex => text().withDefault(const Constant('#704628'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pendingUpsert'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Join table connecting journal entries and tags.
class LocalEntryTags extends Table {
  TextColumn get entryId => text()();
  TextColumn get tagId => text()();
  TextColumn get userId => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {entryId, tagId};
}

/// Local SQLite table for cropped inline images and pending upload queue.
class LocalJournalImages extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get entryId => text()();
  TextColumn get storagePath => text()();
  BlobColumn get localBytes => blob().nullable()();
  TextColumn get originalFilename => text().nullable()();
  IntColumn get width => integer().withDefault(const Constant(0))();
  IntColumn get height => integer().withDefault(const Constant(0))();
  RealColumn get displayWidth => real().nullable()();
  TextColumn get uploadStatus =>
      text().withDefault(const Constant('pendingUpload'))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Local app preferences and user settings (theme options, margin line default, etc.).
class LocalAppPreferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    LocalJournalEntries,
    LocalJournalTags,
    LocalEntryTags,
    LocalJournalImages,
    LocalAppPreferences,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  AppDatabase.forTesting(super.executor) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'candlebook_journal_db',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }
}
