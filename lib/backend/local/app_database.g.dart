// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $LocalJournalEntriesTable extends LocalJournalEntries
    with TableInfo<$LocalJournalEntriesTable, LocalJournalEntry> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalJournalEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryDateKeyMeta = const VerificationMeta(
    'entryDateKey',
  );
  @override
  late final GeneratedColumn<String> entryDateKey = GeneratedColumn<String>(
    'entry_date_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _contentJsonMeta = const VerificationMeta(
    'contentJson',
  );
  @override
  late final GeneratedColumn<String> contentJson = GeneratedColumn<String>(
    'content_json',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('[{"insert":"\\n"}]'),
  );
  static const VerificationMeta _plainTextMeta = const VerificationMeta(
    'plainText',
  );
  @override
  late final GeneratedColumn<String> plainText = GeneratedColumn<String>(
    'plain_text',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _moodMeta = const VerificationMeta('mood');
  @override
  late final GeneratedColumn<String> mood = GeneratedColumn<String>(
    'mood',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _showMarginLineMeta = const VerificationMeta(
    'showMarginLine',
  );
  @override
  late final GeneratedColumn<bool> showMarginLine = GeneratedColumn<bool>(
    'show_margin_line',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("show_margin_line" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _baseUpdatedAtMeta = const VerificationMeta(
    'baseUpdatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> baseUpdatedAt =
      GeneratedColumn<DateTime>(
        'base_updated_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pendingUpsert'),
  );
  static const VerificationMeta _conflictPayloadJsonMeta =
      const VerificationMeta('conflictPayloadJson');
  @override
  late final GeneratedColumn<String> conflictPayloadJson =
      GeneratedColumn<String>(
        'conflict_payload_json',
        aliasedName,
        true,
        type: DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    userId,
    entryDateKey,
    title,
    contentJson,
    plainText,
    mood,
    showMarginLine,
    createdAt,
    updatedAt,
    baseUpdatedAt,
    syncStatus,
    conflictPayloadJson,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_journal_entries';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalJournalEntry> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('entry_date_key')) {
      context.handle(
        _entryDateKeyMeta,
        entryDateKey.isAcceptableOrUnknown(
          data['entry_date_key']!,
          _entryDateKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_entryDateKeyMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    }
    if (data.containsKey('content_json')) {
      context.handle(
        _contentJsonMeta,
        contentJson.isAcceptableOrUnknown(
          data['content_json']!,
          _contentJsonMeta,
        ),
      );
    }
    if (data.containsKey('plain_text')) {
      context.handle(
        _plainTextMeta,
        plainText.isAcceptableOrUnknown(data['plain_text']!, _plainTextMeta),
      );
    }
    if (data.containsKey('mood')) {
      context.handle(
        _moodMeta,
        mood.isAcceptableOrUnknown(data['mood']!, _moodMeta),
      );
    }
    if (data.containsKey('show_margin_line')) {
      context.handle(
        _showMarginLineMeta,
        showMarginLine.isAcceptableOrUnknown(
          data['show_margin_line']!,
          _showMarginLineMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('base_updated_at')) {
      context.handle(
        _baseUpdatedAtMeta,
        baseUpdatedAt.isAcceptableOrUnknown(
          data['base_updated_at']!,
          _baseUpdatedAtMeta,
        ),
      );
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('conflict_payload_json')) {
      context.handle(
        _conflictPayloadJsonMeta,
        conflictPayloadJson.isAcceptableOrUnknown(
          data['conflict_payload_json']!,
          _conflictPayloadJsonMeta,
        ),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalJournalEntry map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalJournalEntry(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      entryDateKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_date_key'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      contentJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_json'],
      )!,
      plainText: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plain_text'],
      )!,
      mood: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mood'],
      ),
      showMarginLine: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}show_margin_line'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      baseUpdatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}base_updated_at'],
      ),
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      conflictPayloadJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conflict_payload_json'],
      ),
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $LocalJournalEntriesTable createAlias(String alias) {
    return $LocalJournalEntriesTable(attachedDatabase, alias);
  }
}

class LocalJournalEntry extends DataClass
    implements Insertable<LocalJournalEntry> {
  final String id;
  final String userId;
  final String entryDateKey;
  final String title;
  final String contentJson;
  final String plainText;
  final String? mood;
  final bool showMarginLine;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? baseUpdatedAt;
  final String syncStatus;
  final String? conflictPayloadJson;
  final DateTime? deletedAt;
  const LocalJournalEntry({
    required this.id,
    required this.userId,
    required this.entryDateKey,
    required this.title,
    required this.contentJson,
    required this.plainText,
    this.mood,
    required this.showMarginLine,
    required this.createdAt,
    required this.updatedAt,
    this.baseUpdatedAt,
    required this.syncStatus,
    this.conflictPayloadJson,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['user_id'] = Variable<String>(userId);
    map['entry_date_key'] = Variable<String>(entryDateKey);
    map['title'] = Variable<String>(title);
    map['content_json'] = Variable<String>(contentJson);
    map['plain_text'] = Variable<String>(plainText);
    if (!nullToAbsent || mood != null) {
      map['mood'] = Variable<String>(mood);
    }
    map['show_margin_line'] = Variable<bool>(showMarginLine);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    if (!nullToAbsent || baseUpdatedAt != null) {
      map['base_updated_at'] = Variable<DateTime>(baseUpdatedAt);
    }
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || conflictPayloadJson != null) {
      map['conflict_payload_json'] = Variable<String>(conflictPayloadJson);
    }
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    return map;
  }

  LocalJournalEntriesCompanion toCompanion(bool nullToAbsent) {
    return LocalJournalEntriesCompanion(
      id: Value(id),
      userId: Value(userId),
      entryDateKey: Value(entryDateKey),
      title: Value(title),
      contentJson: Value(contentJson),
      plainText: Value(plainText),
      mood: mood == null && nullToAbsent ? const Value.absent() : Value(mood),
      showMarginLine: Value(showMarginLine),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      baseUpdatedAt: baseUpdatedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(baseUpdatedAt),
      syncStatus: Value(syncStatus),
      conflictPayloadJson: conflictPayloadJson == null && nullToAbsent
          ? const Value.absent()
          : Value(conflictPayloadJson),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory LocalJournalEntry.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalJournalEntry(
      id: serializer.fromJson<String>(json['id']),
      userId: serializer.fromJson<String>(json['userId']),
      entryDateKey: serializer.fromJson<String>(json['entryDateKey']),
      title: serializer.fromJson<String>(json['title']),
      contentJson: serializer.fromJson<String>(json['contentJson']),
      plainText: serializer.fromJson<String>(json['plainText']),
      mood: serializer.fromJson<String?>(json['mood']),
      showMarginLine: serializer.fromJson<bool>(json['showMarginLine']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      baseUpdatedAt: serializer.fromJson<DateTime?>(json['baseUpdatedAt']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      conflictPayloadJson: serializer.fromJson<String?>(
        json['conflictPayloadJson'],
      ),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'userId': serializer.toJson<String>(userId),
      'entryDateKey': serializer.toJson<String>(entryDateKey),
      'title': serializer.toJson<String>(title),
      'contentJson': serializer.toJson<String>(contentJson),
      'plainText': serializer.toJson<String>(plainText),
      'mood': serializer.toJson<String?>(mood),
      'showMarginLine': serializer.toJson<bool>(showMarginLine),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'baseUpdatedAt': serializer.toJson<DateTime?>(baseUpdatedAt),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'conflictPayloadJson': serializer.toJson<String?>(conflictPayloadJson),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
    };
  }

  LocalJournalEntry copyWith({
    String? id,
    String? userId,
    String? entryDateKey,
    String? title,
    String? contentJson,
    String? plainText,
    Value<String?> mood = const Value.absent(),
    bool? showMarginLine,
    DateTime? createdAt,
    DateTime? updatedAt,
    Value<DateTime?> baseUpdatedAt = const Value.absent(),
    String? syncStatus,
    Value<String?> conflictPayloadJson = const Value.absent(),
    Value<DateTime?> deletedAt = const Value.absent(),
  }) => LocalJournalEntry(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    entryDateKey: entryDateKey ?? this.entryDateKey,
    title: title ?? this.title,
    contentJson: contentJson ?? this.contentJson,
    plainText: plainText ?? this.plainText,
    mood: mood.present ? mood.value : this.mood,
    showMarginLine: showMarginLine ?? this.showMarginLine,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    baseUpdatedAt: baseUpdatedAt.present
        ? baseUpdatedAt.value
        : this.baseUpdatedAt,
    syncStatus: syncStatus ?? this.syncStatus,
    conflictPayloadJson: conflictPayloadJson.present
        ? conflictPayloadJson.value
        : this.conflictPayloadJson,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  LocalJournalEntry copyWithCompanion(LocalJournalEntriesCompanion data) {
    return LocalJournalEntry(
      id: data.id.present ? data.id.value : this.id,
      userId: data.userId.present ? data.userId.value : this.userId,
      entryDateKey: data.entryDateKey.present
          ? data.entryDateKey.value
          : this.entryDateKey,
      title: data.title.present ? data.title.value : this.title,
      contentJson: data.contentJson.present
          ? data.contentJson.value
          : this.contentJson,
      plainText: data.plainText.present ? data.plainText.value : this.plainText,
      mood: data.mood.present ? data.mood.value : this.mood,
      showMarginLine: data.showMarginLine.present
          ? data.showMarginLine.value
          : this.showMarginLine,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      baseUpdatedAt: data.baseUpdatedAt.present
          ? data.baseUpdatedAt.value
          : this.baseUpdatedAt,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      conflictPayloadJson: data.conflictPayloadJson.present
          ? data.conflictPayloadJson.value
          : this.conflictPayloadJson,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalJournalEntry(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('entryDateKey: $entryDateKey, ')
          ..write('title: $title, ')
          ..write('contentJson: $contentJson, ')
          ..write('plainText: $plainText, ')
          ..write('mood: $mood, ')
          ..write('showMarginLine: $showMarginLine, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('baseUpdatedAt: $baseUpdatedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('conflictPayloadJson: $conflictPayloadJson, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    userId,
    entryDateKey,
    title,
    contentJson,
    plainText,
    mood,
    showMarginLine,
    createdAt,
    updatedAt,
    baseUpdatedAt,
    syncStatus,
    conflictPayloadJson,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalJournalEntry &&
          other.id == this.id &&
          other.userId == this.userId &&
          other.entryDateKey == this.entryDateKey &&
          other.title == this.title &&
          other.contentJson == this.contentJson &&
          other.plainText == this.plainText &&
          other.mood == this.mood &&
          other.showMarginLine == this.showMarginLine &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.baseUpdatedAt == this.baseUpdatedAt &&
          other.syncStatus == this.syncStatus &&
          other.conflictPayloadJson == this.conflictPayloadJson &&
          other.deletedAt == this.deletedAt);
}

class LocalJournalEntriesCompanion extends UpdateCompanion<LocalJournalEntry> {
  final Value<String> id;
  final Value<String> userId;
  final Value<String> entryDateKey;
  final Value<String> title;
  final Value<String> contentJson;
  final Value<String> plainText;
  final Value<String?> mood;
  final Value<bool> showMarginLine;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<DateTime?> baseUpdatedAt;
  final Value<String> syncStatus;
  final Value<String?> conflictPayloadJson;
  final Value<DateTime?> deletedAt;
  final Value<int> rowid;
  const LocalJournalEntriesCompanion({
    this.id = const Value.absent(),
    this.userId = const Value.absent(),
    this.entryDateKey = const Value.absent(),
    this.title = const Value.absent(),
    this.contentJson = const Value.absent(),
    this.plainText = const Value.absent(),
    this.mood = const Value.absent(),
    this.showMarginLine = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.baseUpdatedAt = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.conflictPayloadJson = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalJournalEntriesCompanion.insert({
    required String id,
    required String userId,
    required String entryDateKey,
    this.title = const Value.absent(),
    this.contentJson = const Value.absent(),
    this.plainText = const Value.absent(),
    this.mood = const Value.absent(),
    this.showMarginLine = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.baseUpdatedAt = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.conflictPayloadJson = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       userId = Value(userId),
       entryDateKey = Value(entryDateKey),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<LocalJournalEntry> custom({
    Expression<String>? id,
    Expression<String>? userId,
    Expression<String>? entryDateKey,
    Expression<String>? title,
    Expression<String>? contentJson,
    Expression<String>? plainText,
    Expression<String>? mood,
    Expression<bool>? showMarginLine,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<DateTime>? baseUpdatedAt,
    Expression<String>? syncStatus,
    Expression<String>? conflictPayloadJson,
    Expression<DateTime>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      if (entryDateKey != null) 'entry_date_key': entryDateKey,
      if (title != null) 'title': title,
      if (contentJson != null) 'content_json': contentJson,
      if (plainText != null) 'plain_text': plainText,
      if (mood != null) 'mood': mood,
      if (showMarginLine != null) 'show_margin_line': showMarginLine,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (baseUpdatedAt != null) 'base_updated_at': baseUpdatedAt,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (conflictPayloadJson != null)
        'conflict_payload_json': conflictPayloadJson,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalJournalEntriesCompanion copyWith({
    Value<String>? id,
    Value<String>? userId,
    Value<String>? entryDateKey,
    Value<String>? title,
    Value<String>? contentJson,
    Value<String>? plainText,
    Value<String?>? mood,
    Value<bool>? showMarginLine,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<DateTime?>? baseUpdatedAt,
    Value<String>? syncStatus,
    Value<String?>? conflictPayloadJson,
    Value<DateTime?>? deletedAt,
    Value<int>? rowid,
  }) {
    return LocalJournalEntriesCompanion(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      entryDateKey: entryDateKey ?? this.entryDateKey,
      title: title ?? this.title,
      contentJson: contentJson ?? this.contentJson,
      plainText: plainText ?? this.plainText,
      mood: mood ?? this.mood,
      showMarginLine: showMarginLine ?? this.showMarginLine,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      baseUpdatedAt: baseUpdatedAt ?? this.baseUpdatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      conflictPayloadJson: conflictPayloadJson ?? this.conflictPayloadJson,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (entryDateKey.present) {
      map['entry_date_key'] = Variable<String>(entryDateKey.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (contentJson.present) {
      map['content_json'] = Variable<String>(contentJson.value);
    }
    if (plainText.present) {
      map['plain_text'] = Variable<String>(plainText.value);
    }
    if (mood.present) {
      map['mood'] = Variable<String>(mood.value);
    }
    if (showMarginLine.present) {
      map['show_margin_line'] = Variable<bool>(showMarginLine.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (baseUpdatedAt.present) {
      map['base_updated_at'] = Variable<DateTime>(baseUpdatedAt.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (conflictPayloadJson.present) {
      map['conflict_payload_json'] = Variable<String>(
        conflictPayloadJson.value,
      );
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalJournalEntriesCompanion(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('entryDateKey: $entryDateKey, ')
          ..write('title: $title, ')
          ..write('contentJson: $contentJson, ')
          ..write('plainText: $plainText, ')
          ..write('mood: $mood, ')
          ..write('showMarginLine: $showMarginLine, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('baseUpdatedAt: $baseUpdatedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('conflictPayloadJson: $conflictPayloadJson, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalJournalTagsTable extends LocalJournalTags
    with TableInfo<$LocalJournalTagsTable, LocalJournalTag> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalJournalTagsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _colorHexMeta = const VerificationMeta(
    'colorHex',
  );
  @override
  late final GeneratedColumn<String> colorHex = GeneratedColumn<String>(
    'color_hex',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('#704628'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _syncStatusMeta = const VerificationMeta(
    'syncStatus',
  );
  @override
  late final GeneratedColumn<String> syncStatus = GeneratedColumn<String>(
    'sync_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pendingUpsert'),
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    userId,
    name,
    colorHex,
    createdAt,
    updatedAt,
    syncStatus,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_journal_tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalJournalTag> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('color_hex')) {
      context.handle(
        _colorHexMeta,
        colorHex.isAcceptableOrUnknown(data['color_hex']!, _colorHexMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('sync_status')) {
      context.handle(
        _syncStatusMeta,
        syncStatus.isAcceptableOrUnknown(data['sync_status']!, _syncStatusMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalJournalTag map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalJournalTag(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      colorHex: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}color_hex'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
      syncStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_status'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $LocalJournalTagsTable createAlias(String alias) {
    return $LocalJournalTagsTable(attachedDatabase, alias);
  }
}

class LocalJournalTag extends DataClass implements Insertable<LocalJournalTag> {
  final String id;
  final String userId;
  final String name;
  final String colorHex;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String syncStatus;
  final DateTime? deletedAt;
  const LocalJournalTag({
    required this.id,
    required this.userId,
    required this.name,
    required this.colorHex,
    required this.createdAt,
    required this.updatedAt,
    required this.syncStatus,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['user_id'] = Variable<String>(userId);
    map['name'] = Variable<String>(name);
    map['color_hex'] = Variable<String>(colorHex);
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    map['sync_status'] = Variable<String>(syncStatus);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    return map;
  }

  LocalJournalTagsCompanion toCompanion(bool nullToAbsent) {
    return LocalJournalTagsCompanion(
      id: Value(id),
      userId: Value(userId),
      name: Value(name),
      colorHex: Value(colorHex),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
      syncStatus: Value(syncStatus),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory LocalJournalTag.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalJournalTag(
      id: serializer.fromJson<String>(json['id']),
      userId: serializer.fromJson<String>(json['userId']),
      name: serializer.fromJson<String>(json['name']),
      colorHex: serializer.fromJson<String>(json['colorHex']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
      syncStatus: serializer.fromJson<String>(json['syncStatus']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'userId': serializer.toJson<String>(userId),
      'name': serializer.toJson<String>(name),
      'colorHex': serializer.toJson<String>(colorHex),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
      'syncStatus': serializer.toJson<String>(syncStatus),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
    };
  }

  LocalJournalTag copyWith({
    String? id,
    String? userId,
    String? name,
    String? colorHex,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? syncStatus,
    Value<DateTime?> deletedAt = const Value.absent(),
  }) => LocalJournalTag(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    name: name ?? this.name,
    colorHex: colorHex ?? this.colorHex,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    syncStatus: syncStatus ?? this.syncStatus,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  LocalJournalTag copyWithCompanion(LocalJournalTagsCompanion data) {
    return LocalJournalTag(
      id: data.id.present ? data.id.value : this.id,
      userId: data.userId.present ? data.userId.value : this.userId,
      name: data.name.present ? data.name.value : this.name,
      colorHex: data.colorHex.present ? data.colorHex.value : this.colorHex,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      syncStatus: data.syncStatus.present
          ? data.syncStatus.value
          : this.syncStatus,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalJournalTag(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('name: $name, ')
          ..write('colorHex: $colorHex, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    userId,
    name,
    colorHex,
    createdAt,
    updatedAt,
    syncStatus,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalJournalTag &&
          other.id == this.id &&
          other.userId == this.userId &&
          other.name == this.name &&
          other.colorHex == this.colorHex &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt &&
          other.syncStatus == this.syncStatus &&
          other.deletedAt == this.deletedAt);
}

class LocalJournalTagsCompanion extends UpdateCompanion<LocalJournalTag> {
  final Value<String> id;
  final Value<String> userId;
  final Value<String> name;
  final Value<String> colorHex;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<String> syncStatus;
  final Value<DateTime?> deletedAt;
  final Value<int> rowid;
  const LocalJournalTagsCompanion({
    this.id = const Value.absent(),
    this.userId = const Value.absent(),
    this.name = const Value.absent(),
    this.colorHex = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.syncStatus = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalJournalTagsCompanion.insert({
    required String id,
    required String userId,
    required String name,
    this.colorHex = const Value.absent(),
    required DateTime createdAt,
    required DateTime updatedAt,
    this.syncStatus = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       userId = Value(userId),
       name = Value(name),
       createdAt = Value(createdAt),
       updatedAt = Value(updatedAt);
  static Insertable<LocalJournalTag> custom({
    Expression<String>? id,
    Expression<String>? userId,
    Expression<String>? name,
    Expression<String>? colorHex,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<String>? syncStatus,
    Expression<DateTime>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      if (name != null) 'name': name,
      if (colorHex != null) 'color_hex': colorHex,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (syncStatus != null) 'sync_status': syncStatus,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalJournalTagsCompanion copyWith({
    Value<String>? id,
    Value<String>? userId,
    Value<String>? name,
    Value<String>? colorHex,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<String>? syncStatus,
    Value<DateTime?>? deletedAt,
    Value<int>? rowid,
  }) {
    return LocalJournalTagsCompanion(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      colorHex: colorHex ?? this.colorHex,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (colorHex.present) {
      map['color_hex'] = Variable<String>(colorHex.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (syncStatus.present) {
      map['sync_status'] = Variable<String>(syncStatus.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalJournalTagsCompanion(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('name: $name, ')
          ..write('colorHex: $colorHex, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('syncStatus: $syncStatus, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalEntryTagsTable extends LocalEntryTags
    with TableInfo<$LocalEntryTagsTable, LocalEntryTag> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalEntryTagsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _tagIdMeta = const VerificationMeta('tagId');
  @override
  late final GeneratedColumn<String> tagId = GeneratedColumn<String>(
    'tag_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [entryId, tagId, userId, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_entry_tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalEntryTag> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('tag_id')) {
      context.handle(
        _tagIdMeta,
        tagId.isAcceptableOrUnknown(data['tag_id']!, _tagIdMeta),
      );
    } else if (isInserting) {
      context.missing(_tagIdMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entryId, tagId};
  @override
  LocalEntryTag map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalEntryTag(
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      )!,
      tagId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}tag_id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $LocalEntryTagsTable createAlias(String alias) {
    return $LocalEntryTagsTable(attachedDatabase, alias);
  }
}

class LocalEntryTag extends DataClass implements Insertable<LocalEntryTag> {
  final String entryId;
  final String tagId;
  final String userId;
  final DateTime createdAt;
  const LocalEntryTag({
    required this.entryId,
    required this.tagId,
    required this.userId,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entry_id'] = Variable<String>(entryId);
    map['tag_id'] = Variable<String>(tagId);
    map['user_id'] = Variable<String>(userId);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  LocalEntryTagsCompanion toCompanion(bool nullToAbsent) {
    return LocalEntryTagsCompanion(
      entryId: Value(entryId),
      tagId: Value(tagId),
      userId: Value(userId),
      createdAt: Value(createdAt),
    );
  }

  factory LocalEntryTag.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalEntryTag(
      entryId: serializer.fromJson<String>(json['entryId']),
      tagId: serializer.fromJson<String>(json['tagId']),
      userId: serializer.fromJson<String>(json['userId']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entryId': serializer.toJson<String>(entryId),
      'tagId': serializer.toJson<String>(tagId),
      'userId': serializer.toJson<String>(userId),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  LocalEntryTag copyWith({
    String? entryId,
    String? tagId,
    String? userId,
    DateTime? createdAt,
  }) => LocalEntryTag(
    entryId: entryId ?? this.entryId,
    tagId: tagId ?? this.tagId,
    userId: userId ?? this.userId,
    createdAt: createdAt ?? this.createdAt,
  );
  LocalEntryTag copyWithCompanion(LocalEntryTagsCompanion data) {
    return LocalEntryTag(
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      tagId: data.tagId.present ? data.tagId.value : this.tagId,
      userId: data.userId.present ? data.userId.value : this.userId,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalEntryTag(')
          ..write('entryId: $entryId, ')
          ..write('tagId: $tagId, ')
          ..write('userId: $userId, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(entryId, tagId, userId, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalEntryTag &&
          other.entryId == this.entryId &&
          other.tagId == this.tagId &&
          other.userId == this.userId &&
          other.createdAt == this.createdAt);
}

class LocalEntryTagsCompanion extends UpdateCompanion<LocalEntryTag> {
  final Value<String> entryId;
  final Value<String> tagId;
  final Value<String> userId;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const LocalEntryTagsCompanion({
    this.entryId = const Value.absent(),
    this.tagId = const Value.absent(),
    this.userId = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalEntryTagsCompanion.insert({
    required String entryId,
    required String tagId,
    required String userId,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : entryId = Value(entryId),
       tagId = Value(tagId),
       userId = Value(userId),
       createdAt = Value(createdAt);
  static Insertable<LocalEntryTag> custom({
    Expression<String>? entryId,
    Expression<String>? tagId,
    Expression<String>? userId,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entryId != null) 'entry_id': entryId,
      if (tagId != null) 'tag_id': tagId,
      if (userId != null) 'user_id': userId,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalEntryTagsCompanion copyWith({
    Value<String>? entryId,
    Value<String>? tagId,
    Value<String>? userId,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return LocalEntryTagsCompanion(
      entryId: entryId ?? this.entryId,
      tagId: tagId ?? this.tagId,
      userId: userId ?? this.userId,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (tagId.present) {
      map['tag_id'] = Variable<String>(tagId.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalEntryTagsCompanion(')
          ..write('entryId: $entryId, ')
          ..write('tagId: $tagId, ')
          ..write('userId: $userId, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalJournalImagesTable extends LocalJournalImages
    with TableInfo<$LocalJournalImagesTable, LocalJournalImage> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalJournalImagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _userIdMeta = const VerificationMeta('userId');
  @override
  late final GeneratedColumn<String> userId = GeneratedColumn<String>(
    'user_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _storagePathMeta = const VerificationMeta(
    'storagePath',
  );
  @override
  late final GeneratedColumn<String> storagePath = GeneratedColumn<String>(
    'storage_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _localBytesMeta = const VerificationMeta(
    'localBytes',
  );
  @override
  late final GeneratedColumn<Uint8List> localBytes = GeneratedColumn<Uint8List>(
    'local_bytes',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originalFilenameMeta = const VerificationMeta(
    'originalFilename',
  );
  @override
  late final GeneratedColumn<String> originalFilename = GeneratedColumn<String>(
    'original_filename',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _widthMeta = const VerificationMeta('width');
  @override
  late final GeneratedColumn<int> width = GeneratedColumn<int>(
    'width',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _heightMeta = const VerificationMeta('height');
  @override
  late final GeneratedColumn<int> height = GeneratedColumn<int>(
    'height',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _displayWidthMeta = const VerificationMeta(
    'displayWidth',
  );
  @override
  late final GeneratedColumn<double> displayWidth = GeneratedColumn<double>(
    'display_width',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _uploadStatusMeta = const VerificationMeta(
    'uploadStatus',
  );
  @override
  late final GeneratedColumn<String> uploadStatus = GeneratedColumn<String>(
    'upload_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pendingUpload'),
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    userId,
    entryId,
    storagePath,
    localBytes,
    originalFilename,
    width,
    height,
    displayWidth,
    uploadStatus,
    lastError,
    createdAt,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_journal_images';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalJournalImage> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('user_id')) {
      context.handle(
        _userIdMeta,
        userId.isAcceptableOrUnknown(data['user_id']!, _userIdMeta),
      );
    } else if (isInserting) {
      context.missing(_userIdMeta);
    }
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('storage_path')) {
      context.handle(
        _storagePathMeta,
        storagePath.isAcceptableOrUnknown(
          data['storage_path']!,
          _storagePathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_storagePathMeta);
    }
    if (data.containsKey('local_bytes')) {
      context.handle(
        _localBytesMeta,
        localBytes.isAcceptableOrUnknown(data['local_bytes']!, _localBytesMeta),
      );
    }
    if (data.containsKey('original_filename')) {
      context.handle(
        _originalFilenameMeta,
        originalFilename.isAcceptableOrUnknown(
          data['original_filename']!,
          _originalFilenameMeta,
        ),
      );
    }
    if (data.containsKey('width')) {
      context.handle(
        _widthMeta,
        width.isAcceptableOrUnknown(data['width']!, _widthMeta),
      );
    }
    if (data.containsKey('height')) {
      context.handle(
        _heightMeta,
        height.isAcceptableOrUnknown(data['height']!, _heightMeta),
      );
    }
    if (data.containsKey('display_width')) {
      context.handle(
        _displayWidthMeta,
        displayWidth.isAcceptableOrUnknown(
          data['display_width']!,
          _displayWidthMeta,
        ),
      );
    }
    if (data.containsKey('upload_status')) {
      context.handle(
        _uploadStatusMeta,
        uploadStatus.isAcceptableOrUnknown(
          data['upload_status']!,
          _uploadStatusMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LocalJournalImage map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalJournalImage(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      userId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}user_id'],
      )!,
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      )!,
      storagePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}storage_path'],
      )!,
      localBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}local_bytes'],
      ),
      originalFilename: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}original_filename'],
      ),
      width: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}width'],
      )!,
      height: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}height'],
      )!,
      displayWidth: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}display_width'],
      ),
      uploadStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}upload_status'],
      )!,
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $LocalJournalImagesTable createAlias(String alias) {
    return $LocalJournalImagesTable(attachedDatabase, alias);
  }
}

class LocalJournalImage extends DataClass
    implements Insertable<LocalJournalImage> {
  final String id;
  final String userId;
  final String entryId;
  final String storagePath;
  final Uint8List? localBytes;
  final String? originalFilename;
  final int width;
  final int height;
  final double? displayWidth;
  final String uploadStatus;
  final String? lastError;
  final DateTime createdAt;
  final DateTime? deletedAt;
  const LocalJournalImage({
    required this.id,
    required this.userId,
    required this.entryId,
    required this.storagePath,
    this.localBytes,
    this.originalFilename,
    required this.width,
    required this.height,
    this.displayWidth,
    required this.uploadStatus,
    this.lastError,
    required this.createdAt,
    this.deletedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['user_id'] = Variable<String>(userId);
    map['entry_id'] = Variable<String>(entryId);
    map['storage_path'] = Variable<String>(storagePath);
    if (!nullToAbsent || localBytes != null) {
      map['local_bytes'] = Variable<Uint8List>(localBytes);
    }
    if (!nullToAbsent || originalFilename != null) {
      map['original_filename'] = Variable<String>(originalFilename);
    }
    map['width'] = Variable<int>(width);
    map['height'] = Variable<int>(height);
    if (!nullToAbsent || displayWidth != null) {
      map['display_width'] = Variable<double>(displayWidth);
    }
    map['upload_status'] = Variable<String>(uploadStatus);
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    return map;
  }

  LocalJournalImagesCompanion toCompanion(bool nullToAbsent) {
    return LocalJournalImagesCompanion(
      id: Value(id),
      userId: Value(userId),
      entryId: Value(entryId),
      storagePath: Value(storagePath),
      localBytes: localBytes == null && nullToAbsent
          ? const Value.absent()
          : Value(localBytes),
      originalFilename: originalFilename == null && nullToAbsent
          ? const Value.absent()
          : Value(originalFilename),
      width: Value(width),
      height: Value(height),
      displayWidth: displayWidth == null && nullToAbsent
          ? const Value.absent()
          : Value(displayWidth),
      uploadStatus: Value(uploadStatus),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
      createdAt: Value(createdAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
    );
  }

  factory LocalJournalImage.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalJournalImage(
      id: serializer.fromJson<String>(json['id']),
      userId: serializer.fromJson<String>(json['userId']),
      entryId: serializer.fromJson<String>(json['entryId']),
      storagePath: serializer.fromJson<String>(json['storagePath']),
      localBytes: serializer.fromJson<Uint8List?>(json['localBytes']),
      originalFilename: serializer.fromJson<String?>(json['originalFilename']),
      width: serializer.fromJson<int>(json['width']),
      height: serializer.fromJson<int>(json['height']),
      displayWidth: serializer.fromJson<double?>(json['displayWidth']),
      uploadStatus: serializer.fromJson<String>(json['uploadStatus']),
      lastError: serializer.fromJson<String?>(json['lastError']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'userId': serializer.toJson<String>(userId),
      'entryId': serializer.toJson<String>(entryId),
      'storagePath': serializer.toJson<String>(storagePath),
      'localBytes': serializer.toJson<Uint8List?>(localBytes),
      'originalFilename': serializer.toJson<String?>(originalFilename),
      'width': serializer.toJson<int>(width),
      'height': serializer.toJson<int>(height),
      'displayWidth': serializer.toJson<double?>(displayWidth),
      'uploadStatus': serializer.toJson<String>(uploadStatus),
      'lastError': serializer.toJson<String?>(lastError),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
    };
  }

  LocalJournalImage copyWith({
    String? id,
    String? userId,
    String? entryId,
    String? storagePath,
    Value<Uint8List?> localBytes = const Value.absent(),
    Value<String?> originalFilename = const Value.absent(),
    int? width,
    int? height,
    Value<double?> displayWidth = const Value.absent(),
    String? uploadStatus,
    Value<String?> lastError = const Value.absent(),
    DateTime? createdAt,
    Value<DateTime?> deletedAt = const Value.absent(),
  }) => LocalJournalImage(
    id: id ?? this.id,
    userId: userId ?? this.userId,
    entryId: entryId ?? this.entryId,
    storagePath: storagePath ?? this.storagePath,
    localBytes: localBytes.present ? localBytes.value : this.localBytes,
    originalFilename: originalFilename.present
        ? originalFilename.value
        : this.originalFilename,
    width: width ?? this.width,
    height: height ?? this.height,
    displayWidth: displayWidth.present ? displayWidth.value : this.displayWidth,
    uploadStatus: uploadStatus ?? this.uploadStatus,
    lastError: lastError.present ? lastError.value : this.lastError,
    createdAt: createdAt ?? this.createdAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  LocalJournalImage copyWithCompanion(LocalJournalImagesCompanion data) {
    return LocalJournalImage(
      id: data.id.present ? data.id.value : this.id,
      userId: data.userId.present ? data.userId.value : this.userId,
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      storagePath: data.storagePath.present
          ? data.storagePath.value
          : this.storagePath,
      localBytes: data.localBytes.present
          ? data.localBytes.value
          : this.localBytes,
      originalFilename: data.originalFilename.present
          ? data.originalFilename.value
          : this.originalFilename,
      width: data.width.present ? data.width.value : this.width,
      height: data.height.present ? data.height.value : this.height,
      displayWidth: data.displayWidth.present
          ? data.displayWidth.value
          : this.displayWidth,
      uploadStatus: data.uploadStatus.present
          ? data.uploadStatus.value
          : this.uploadStatus,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalJournalImage(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('entryId: $entryId, ')
          ..write('storagePath: $storagePath, ')
          ..write('localBytes: $localBytes, ')
          ..write('originalFilename: $originalFilename, ')
          ..write('width: $width, ')
          ..write('height: $height, ')
          ..write('displayWidth: $displayWidth, ')
          ..write('uploadStatus: $uploadStatus, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    userId,
    entryId,
    storagePath,
    $driftBlobEquality.hash(localBytes),
    originalFilename,
    width,
    height,
    displayWidth,
    uploadStatus,
    lastError,
    createdAt,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalJournalImage &&
          other.id == this.id &&
          other.userId == this.userId &&
          other.entryId == this.entryId &&
          other.storagePath == this.storagePath &&
          $driftBlobEquality.equals(other.localBytes, this.localBytes) &&
          other.originalFilename == this.originalFilename &&
          other.width == this.width &&
          other.height == this.height &&
          other.displayWidth == this.displayWidth &&
          other.uploadStatus == this.uploadStatus &&
          other.lastError == this.lastError &&
          other.createdAt == this.createdAt &&
          other.deletedAt == this.deletedAt);
}

class LocalJournalImagesCompanion extends UpdateCompanion<LocalJournalImage> {
  final Value<String> id;
  final Value<String> userId;
  final Value<String> entryId;
  final Value<String> storagePath;
  final Value<Uint8List?> localBytes;
  final Value<String?> originalFilename;
  final Value<int> width;
  final Value<int> height;
  final Value<double?> displayWidth;
  final Value<String> uploadStatus;
  final Value<String?> lastError;
  final Value<DateTime> createdAt;
  final Value<DateTime?> deletedAt;
  final Value<int> rowid;
  const LocalJournalImagesCompanion({
    this.id = const Value.absent(),
    this.userId = const Value.absent(),
    this.entryId = const Value.absent(),
    this.storagePath = const Value.absent(),
    this.localBytes = const Value.absent(),
    this.originalFilename = const Value.absent(),
    this.width = const Value.absent(),
    this.height = const Value.absent(),
    this.displayWidth = const Value.absent(),
    this.uploadStatus = const Value.absent(),
    this.lastError = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalJournalImagesCompanion.insert({
    required String id,
    required String userId,
    required String entryId,
    required String storagePath,
    this.localBytes = const Value.absent(),
    this.originalFilename = const Value.absent(),
    this.width = const Value.absent(),
    this.height = const Value.absent(),
    this.displayWidth = const Value.absent(),
    this.uploadStatus = const Value.absent(),
    this.lastError = const Value.absent(),
    required DateTime createdAt,
    this.deletedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       userId = Value(userId),
       entryId = Value(entryId),
       storagePath = Value(storagePath),
       createdAt = Value(createdAt);
  static Insertable<LocalJournalImage> custom({
    Expression<String>? id,
    Expression<String>? userId,
    Expression<String>? entryId,
    Expression<String>? storagePath,
    Expression<Uint8List>? localBytes,
    Expression<String>? originalFilename,
    Expression<int>? width,
    Expression<int>? height,
    Expression<double>? displayWidth,
    Expression<String>? uploadStatus,
    Expression<String>? lastError,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? deletedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (userId != null) 'user_id': userId,
      if (entryId != null) 'entry_id': entryId,
      if (storagePath != null) 'storage_path': storagePath,
      if (localBytes != null) 'local_bytes': localBytes,
      if (originalFilename != null) 'original_filename': originalFilename,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (displayWidth != null) 'display_width': displayWidth,
      if (uploadStatus != null) 'upload_status': uploadStatus,
      if (lastError != null) 'last_error': lastError,
      if (createdAt != null) 'created_at': createdAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalJournalImagesCompanion copyWith({
    Value<String>? id,
    Value<String>? userId,
    Value<String>? entryId,
    Value<String>? storagePath,
    Value<Uint8List?>? localBytes,
    Value<String?>? originalFilename,
    Value<int>? width,
    Value<int>? height,
    Value<double?>? displayWidth,
    Value<String>? uploadStatus,
    Value<String?>? lastError,
    Value<DateTime>? createdAt,
    Value<DateTime?>? deletedAt,
    Value<int>? rowid,
  }) {
    return LocalJournalImagesCompanion(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      entryId: entryId ?? this.entryId,
      storagePath: storagePath ?? this.storagePath,
      localBytes: localBytes ?? this.localBytes,
      originalFilename: originalFilename ?? this.originalFilename,
      width: width ?? this.width,
      height: height ?? this.height,
      displayWidth: displayWidth ?? this.displayWidth,
      uploadStatus: uploadStatus ?? this.uploadStatus,
      lastError: lastError ?? this.lastError,
      createdAt: createdAt ?? this.createdAt,
      deletedAt: deletedAt ?? this.deletedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (userId.present) {
      map['user_id'] = Variable<String>(userId.value);
    }
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (storagePath.present) {
      map['storage_path'] = Variable<String>(storagePath.value);
    }
    if (localBytes.present) {
      map['local_bytes'] = Variable<Uint8List>(localBytes.value);
    }
    if (originalFilename.present) {
      map['original_filename'] = Variable<String>(originalFilename.value);
    }
    if (width.present) {
      map['width'] = Variable<int>(width.value);
    }
    if (height.present) {
      map['height'] = Variable<int>(height.value);
    }
    if (displayWidth.present) {
      map['display_width'] = Variable<double>(displayWidth.value);
    }
    if (uploadStatus.present) {
      map['upload_status'] = Variable<String>(uploadStatus.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalJournalImagesCompanion(')
          ..write('id: $id, ')
          ..write('userId: $userId, ')
          ..write('entryId: $entryId, ')
          ..write('storagePath: $storagePath, ')
          ..write('localBytes: $localBytes, ')
          ..write('originalFilename: $originalFilename, ')
          ..write('width: $width, ')
          ..write('height: $height, ')
          ..write('displayWidth: $displayWidth, ')
          ..write('uploadStatus: $uploadStatus, ')
          ..write('lastError: $lastError, ')
          ..write('createdAt: $createdAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalAppPreferencesTable extends LocalAppPreferences
    with TableInfo<$LocalAppPreferencesTable, LocalAppPreference> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalAppPreferencesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_app_preferences';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalAppPreference> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  LocalAppPreference map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalAppPreference(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $LocalAppPreferencesTable createAlias(String alias) {
    return $LocalAppPreferencesTable(attachedDatabase, alias);
  }
}

class LocalAppPreference extends DataClass
    implements Insertable<LocalAppPreference> {
  final String key;
  final String value;
  const LocalAppPreference({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  LocalAppPreferencesCompanion toCompanion(bool nullToAbsent) {
    return LocalAppPreferencesCompanion(key: Value(key), value: Value(value));
  }

  factory LocalAppPreference.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalAppPreference(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  LocalAppPreference copyWith({String? key, String? value}) =>
      LocalAppPreference(key: key ?? this.key, value: value ?? this.value);
  LocalAppPreference copyWithCompanion(LocalAppPreferencesCompanion data) {
    return LocalAppPreference(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalAppPreference(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalAppPreference &&
          other.key == this.key &&
          other.value == this.value);
}

class LocalAppPreferencesCompanion extends UpdateCompanion<LocalAppPreference> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const LocalAppPreferencesCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalAppPreferencesCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<LocalAppPreference> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalAppPreferencesCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return LocalAppPreferencesCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalAppPreferencesCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LocalJournalEntriesTable localJournalEntries =
      $LocalJournalEntriesTable(this);
  late final $LocalJournalTagsTable localJournalTags = $LocalJournalTagsTable(
    this,
  );
  late final $LocalEntryTagsTable localEntryTags = $LocalEntryTagsTable(this);
  late final $LocalJournalImagesTable localJournalImages =
      $LocalJournalImagesTable(this);
  late final $LocalAppPreferencesTable localAppPreferences =
      $LocalAppPreferencesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    localJournalEntries,
    localJournalTags,
    localEntryTags,
    localJournalImages,
    localAppPreferences,
  ];
}

typedef $$LocalJournalEntriesTableCreateCompanionBuilder =
    LocalJournalEntriesCompanion Function({
      required String id,
      required String userId,
      required String entryDateKey,
      Value<String> title,
      Value<String> contentJson,
      Value<String> plainText,
      Value<String?> mood,
      Value<bool> showMarginLine,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<DateTime?> baseUpdatedAt,
      Value<String> syncStatus,
      Value<String?> conflictPayloadJson,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });
typedef $$LocalJournalEntriesTableUpdateCompanionBuilder =
    LocalJournalEntriesCompanion Function({
      Value<String> id,
      Value<String> userId,
      Value<String> entryDateKey,
      Value<String> title,
      Value<String> contentJson,
      Value<String> plainText,
      Value<String?> mood,
      Value<bool> showMarginLine,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<DateTime?> baseUpdatedAt,
      Value<String> syncStatus,
      Value<String?> conflictPayloadJson,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });

class $$LocalJournalEntriesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalJournalEntriesTable> {
  $$LocalJournalEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entryDateKey => $composableBuilder(
    column: $table.entryDateKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get plainText => $composableBuilder(
    column: $table.plainText,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mood => $composableBuilder(
    column: $table.mood,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get showMarginLine => $composableBuilder(
    column: $table.showMarginLine,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get baseUpdatedAt => $composableBuilder(
    column: $table.baseUpdatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conflictPayloadJson => $composableBuilder(
    column: $table.conflictPayloadJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalJournalEntriesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalJournalEntriesTable> {
  $$LocalJournalEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entryDateKey => $composableBuilder(
    column: $table.entryDateKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get plainText => $composableBuilder(
    column: $table.plainText,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mood => $composableBuilder(
    column: $table.mood,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get showMarginLine => $composableBuilder(
    column: $table.showMarginLine,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get baseUpdatedAt => $composableBuilder(
    column: $table.baseUpdatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conflictPayloadJson => $composableBuilder(
    column: $table.conflictPayloadJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalJournalEntriesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalJournalEntriesTable> {
  $$LocalJournalEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get entryDateKey => $composableBuilder(
    column: $table.entryDateKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get contentJson => $composableBuilder(
    column: $table.contentJson,
    builder: (column) => column,
  );

  GeneratedColumn<String> get plainText =>
      $composableBuilder(column: $table.plainText, builder: (column) => column);

  GeneratedColumn<String> get mood =>
      $composableBuilder(column: $table.mood, builder: (column) => column);

  GeneratedColumn<bool> get showMarginLine => $composableBuilder(
    column: $table.showMarginLine,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get baseUpdatedAt => $composableBuilder(
    column: $table.baseUpdatedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get conflictPayloadJson => $composableBuilder(
    column: $table.conflictPayloadJson,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$LocalJournalEntriesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalJournalEntriesTable,
          LocalJournalEntry,
          $$LocalJournalEntriesTableFilterComposer,
          $$LocalJournalEntriesTableOrderingComposer,
          $$LocalJournalEntriesTableAnnotationComposer,
          $$LocalJournalEntriesTableCreateCompanionBuilder,
          $$LocalJournalEntriesTableUpdateCompanionBuilder,
          (
            LocalJournalEntry,
            BaseReferences<
              _$AppDatabase,
              $LocalJournalEntriesTable,
              LocalJournalEntry
            >,
          ),
          LocalJournalEntry,
          PrefetchHooks Function()
        > {
  $$LocalJournalEntriesTableTableManager(
    _$AppDatabase db,
    $LocalJournalEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalJournalEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalJournalEntriesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalJournalEntriesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String> entryDateKey = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> contentJson = const Value.absent(),
                Value<String> plainText = const Value.absent(),
                Value<String?> mood = const Value.absent(),
                Value<bool> showMarginLine = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<DateTime?> baseUpdatedAt = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<String?> conflictPayloadJson = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalJournalEntriesCompanion(
                id: id,
                userId: userId,
                entryDateKey: entryDateKey,
                title: title,
                contentJson: contentJson,
                plainText: plainText,
                mood: mood,
                showMarginLine: showMarginLine,
                createdAt: createdAt,
                updatedAt: updatedAt,
                baseUpdatedAt: baseUpdatedAt,
                syncStatus: syncStatus,
                conflictPayloadJson: conflictPayloadJson,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String userId,
                required String entryDateKey,
                Value<String> title = const Value.absent(),
                Value<String> contentJson = const Value.absent(),
                Value<String> plainText = const Value.absent(),
                Value<String?> mood = const Value.absent(),
                Value<bool> showMarginLine = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<DateTime?> baseUpdatedAt = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<String?> conflictPayloadJson = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalJournalEntriesCompanion.insert(
                id: id,
                userId: userId,
                entryDateKey: entryDateKey,
                title: title,
                contentJson: contentJson,
                plainText: plainText,
                mood: mood,
                showMarginLine: showMarginLine,
                createdAt: createdAt,
                updatedAt: updatedAt,
                baseUpdatedAt: baseUpdatedAt,
                syncStatus: syncStatus,
                conflictPayloadJson: conflictPayloadJson,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalJournalEntriesTable, LocalJournalEntry>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalJournalEntriesTable,
                    LocalJournalEntry
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalJournalEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalJournalEntriesTable,
      LocalJournalEntry,
      $$LocalJournalEntriesTableFilterComposer,
      $$LocalJournalEntriesTableOrderingComposer,
      $$LocalJournalEntriesTableAnnotationComposer,
      $$LocalJournalEntriesTableCreateCompanionBuilder,
      $$LocalJournalEntriesTableUpdateCompanionBuilder,
      (
        LocalJournalEntry,
        BaseReferences<
          _$AppDatabase,
          $LocalJournalEntriesTable,
          LocalJournalEntry
        >,
      ),
      LocalJournalEntry,
      PrefetchHooks Function()
    >;
typedef $$LocalJournalTagsTableCreateCompanionBuilder =
    LocalJournalTagsCompanion Function({
      required String id,
      required String userId,
      required String name,
      Value<String> colorHex,
      required DateTime createdAt,
      required DateTime updatedAt,
      Value<String> syncStatus,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });
typedef $$LocalJournalTagsTableUpdateCompanionBuilder =
    LocalJournalTagsCompanion Function({
      Value<String> id,
      Value<String> userId,
      Value<String> name,
      Value<String> colorHex,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<String> syncStatus,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });

class $$LocalJournalTagsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalJournalTagsTable> {
  $$LocalJournalTagsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalJournalTagsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalJournalTagsTable> {
  $$LocalJournalTagsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get colorHex => $composableBuilder(
    column: $table.colorHex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalJournalTagsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalJournalTagsTable> {
  $$LocalJournalTagsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get colorHex =>
      $composableBuilder(column: $table.colorHex, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<String> get syncStatus => $composableBuilder(
    column: $table.syncStatus,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$LocalJournalTagsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalJournalTagsTable,
          LocalJournalTag,
          $$LocalJournalTagsTableFilterComposer,
          $$LocalJournalTagsTableOrderingComposer,
          $$LocalJournalTagsTableAnnotationComposer,
          $$LocalJournalTagsTableCreateCompanionBuilder,
          $$LocalJournalTagsTableUpdateCompanionBuilder,
          (
            LocalJournalTag,
            BaseReferences<
              _$AppDatabase,
              $LocalJournalTagsTable,
              LocalJournalTag
            >,
          ),
          LocalJournalTag,
          PrefetchHooks Function()
        > {
  $$LocalJournalTagsTableTableManager(
    _$AppDatabase db,
    $LocalJournalTagsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalJournalTagsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalJournalTagsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalJournalTagsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> colorHex = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<String> syncStatus = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalJournalTagsCompanion(
                id: id,
                userId: userId,
                name: name,
                colorHex: colorHex,
                createdAt: createdAt,
                updatedAt: updatedAt,
                syncStatus: syncStatus,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String userId,
                required String name,
                Value<String> colorHex = const Value.absent(),
                required DateTime createdAt,
                required DateTime updatedAt,
                Value<String> syncStatus = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalJournalTagsCompanion.insert(
                id: id,
                userId: userId,
                name: name,
                colorHex: colorHex,
                createdAt: createdAt,
                updatedAt: updatedAt,
                syncStatus: syncStatus,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalJournalTagsTable, LocalJournalTag>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalJournalTagsTable,
                    LocalJournalTag
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalJournalTagsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalJournalTagsTable,
      LocalJournalTag,
      $$LocalJournalTagsTableFilterComposer,
      $$LocalJournalTagsTableOrderingComposer,
      $$LocalJournalTagsTableAnnotationComposer,
      $$LocalJournalTagsTableCreateCompanionBuilder,
      $$LocalJournalTagsTableUpdateCompanionBuilder,
      (
        LocalJournalTag,
        BaseReferences<_$AppDatabase, $LocalJournalTagsTable, LocalJournalTag>,
      ),
      LocalJournalTag,
      PrefetchHooks Function()
    >;
typedef $$LocalEntryTagsTableCreateCompanionBuilder =
    LocalEntryTagsCompanion Function({
      required String entryId,
      required String tagId,
      required String userId,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$LocalEntryTagsTableUpdateCompanionBuilder =
    LocalEntryTagsCompanion Function({
      Value<String> entryId,
      Value<String> tagId,
      Value<String> userId,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

class $$LocalEntryTagsTableFilterComposer
    extends Composer<_$AppDatabase, $LocalEntryTagsTable> {
  $$LocalEntryTagsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get tagId => $composableBuilder(
    column: $table.tagId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalEntryTagsTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalEntryTagsTable> {
  $$LocalEntryTagsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get tagId => $composableBuilder(
    column: $table.tagId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalEntryTagsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalEntryTagsTable> {
  $$LocalEntryTagsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get entryId =>
      $composableBuilder(column: $table.entryId, builder: (column) => column);

  GeneratedColumn<String> get tagId =>
      $composableBuilder(column: $table.tagId, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$LocalEntryTagsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalEntryTagsTable,
          LocalEntryTag,
          $$LocalEntryTagsTableFilterComposer,
          $$LocalEntryTagsTableOrderingComposer,
          $$LocalEntryTagsTableAnnotationComposer,
          $$LocalEntryTagsTableCreateCompanionBuilder,
          $$LocalEntryTagsTableUpdateCompanionBuilder,
          (
            LocalEntryTag,
            BaseReferences<_$AppDatabase, $LocalEntryTagsTable, LocalEntryTag>,
          ),
          LocalEntryTag,
          PrefetchHooks Function()
        > {
  $$LocalEntryTagsTableTableManager(
    _$AppDatabase db,
    $LocalEntryTagsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalEntryTagsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalEntryTagsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalEntryTagsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> entryId = const Value.absent(),
                Value<String> tagId = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalEntryTagsCompanion(
                entryId: entryId,
                tagId: tagId,
                userId: userId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entryId,
                required String tagId,
                required String userId,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => LocalEntryTagsCompanion.insert(
                entryId: entryId,
                tagId: tagId,
                userId: userId,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalEntryTagsTable, LocalEntryTag>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalEntryTagsTable,
                    LocalEntryTag
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalEntryTagsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalEntryTagsTable,
      LocalEntryTag,
      $$LocalEntryTagsTableFilterComposer,
      $$LocalEntryTagsTableOrderingComposer,
      $$LocalEntryTagsTableAnnotationComposer,
      $$LocalEntryTagsTableCreateCompanionBuilder,
      $$LocalEntryTagsTableUpdateCompanionBuilder,
      (
        LocalEntryTag,
        BaseReferences<_$AppDatabase, $LocalEntryTagsTable, LocalEntryTag>,
      ),
      LocalEntryTag,
      PrefetchHooks Function()
    >;
typedef $$LocalJournalImagesTableCreateCompanionBuilder =
    LocalJournalImagesCompanion Function({
      required String id,
      required String userId,
      required String entryId,
      required String storagePath,
      Value<Uint8List?> localBytes,
      Value<String?> originalFilename,
      Value<int> width,
      Value<int> height,
      Value<double?> displayWidth,
      Value<String> uploadStatus,
      Value<String?> lastError,
      required DateTime createdAt,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });
typedef $$LocalJournalImagesTableUpdateCompanionBuilder =
    LocalJournalImagesCompanion Function({
      Value<String> id,
      Value<String> userId,
      Value<String> entryId,
      Value<String> storagePath,
      Value<Uint8List?> localBytes,
      Value<String?> originalFilename,
      Value<int> width,
      Value<int> height,
      Value<double?> displayWidth,
      Value<String> uploadStatus,
      Value<String?> lastError,
      Value<DateTime> createdAt,
      Value<DateTime?> deletedAt,
      Value<int> rowid,
    });

class $$LocalJournalImagesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalJournalImagesTable> {
  $$LocalJournalImagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get storagePath => $composableBuilder(
    column: $table.storagePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get localBytes => $composableBuilder(
    column: $table.localBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get originalFilename => $composableBuilder(
    column: $table.originalFilename,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get displayWidth => $composableBuilder(
    column: $table.displayWidth,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get uploadStatus => $composableBuilder(
    column: $table.uploadStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalJournalImagesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalJournalImagesTable> {
  $$LocalJournalImagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get userId => $composableBuilder(
    column: $table.userId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entryId => $composableBuilder(
    column: $table.entryId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get storagePath => $composableBuilder(
    column: $table.storagePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get localBytes => $composableBuilder(
    column: $table.localBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get originalFilename => $composableBuilder(
    column: $table.originalFilename,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get displayWidth => $composableBuilder(
    column: $table.displayWidth,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get uploadStatus => $composableBuilder(
    column: $table.uploadStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalJournalImagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalJournalImagesTable> {
  $$LocalJournalImagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get userId =>
      $composableBuilder(column: $table.userId, builder: (column) => column);

  GeneratedColumn<String> get entryId =>
      $composableBuilder(column: $table.entryId, builder: (column) => column);

  GeneratedColumn<String> get storagePath => $composableBuilder(
    column: $table.storagePath,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get localBytes => $composableBuilder(
    column: $table.localBytes,
    builder: (column) => column,
  );

  GeneratedColumn<String> get originalFilename => $composableBuilder(
    column: $table.originalFilename,
    builder: (column) => column,
  );

  GeneratedColumn<int> get width =>
      $composableBuilder(column: $table.width, builder: (column) => column);

  GeneratedColumn<int> get height =>
      $composableBuilder(column: $table.height, builder: (column) => column);

  GeneratedColumn<double> get displayWidth => $composableBuilder(
    column: $table.displayWidth,
    builder: (column) => column,
  );

  GeneratedColumn<String> get uploadStatus => $composableBuilder(
    column: $table.uploadStatus,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);
}

class $$LocalJournalImagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalJournalImagesTable,
          LocalJournalImage,
          $$LocalJournalImagesTableFilterComposer,
          $$LocalJournalImagesTableOrderingComposer,
          $$LocalJournalImagesTableAnnotationComposer,
          $$LocalJournalImagesTableCreateCompanionBuilder,
          $$LocalJournalImagesTableUpdateCompanionBuilder,
          (
            LocalJournalImage,
            BaseReferences<
              _$AppDatabase,
              $LocalJournalImagesTable,
              LocalJournalImage
            >,
          ),
          LocalJournalImage,
          PrefetchHooks Function()
        > {
  $$LocalJournalImagesTableTableManager(
    _$AppDatabase db,
    $LocalJournalImagesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalJournalImagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalJournalImagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalJournalImagesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> userId = const Value.absent(),
                Value<String> entryId = const Value.absent(),
                Value<String> storagePath = const Value.absent(),
                Value<Uint8List?> localBytes = const Value.absent(),
                Value<String?> originalFilename = const Value.absent(),
                Value<int> width = const Value.absent(),
                Value<int> height = const Value.absent(),
                Value<double?> displayWidth = const Value.absent(),
                Value<String> uploadStatus = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalJournalImagesCompanion(
                id: id,
                userId: userId,
                entryId: entryId,
                storagePath: storagePath,
                localBytes: localBytes,
                originalFilename: originalFilename,
                width: width,
                height: height,
                displayWidth: displayWidth,
                uploadStatus: uploadStatus,
                lastError: lastError,
                createdAt: createdAt,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String userId,
                required String entryId,
                required String storagePath,
                Value<Uint8List?> localBytes = const Value.absent(),
                Value<String?> originalFilename = const Value.absent(),
                Value<int> width = const Value.absent(),
                Value<int> height = const Value.absent(),
                Value<double?> displayWidth = const Value.absent(),
                Value<String> uploadStatus = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                required DateTime createdAt,
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalJournalImagesCompanion.insert(
                id: id,
                userId: userId,
                entryId: entryId,
                storagePath: storagePath,
                localBytes: localBytes,
                originalFilename: originalFilename,
                width: width,
                height: height,
                displayWidth: displayWidth,
                uploadStatus: uploadStatus,
                lastError: lastError,
                createdAt: createdAt,
                deletedAt: deletedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalJournalImagesTable, LocalJournalImage>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalJournalImagesTable,
                    LocalJournalImage
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalJournalImagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalJournalImagesTable,
      LocalJournalImage,
      $$LocalJournalImagesTableFilterComposer,
      $$LocalJournalImagesTableOrderingComposer,
      $$LocalJournalImagesTableAnnotationComposer,
      $$LocalJournalImagesTableCreateCompanionBuilder,
      $$LocalJournalImagesTableUpdateCompanionBuilder,
      (
        LocalJournalImage,
        BaseReferences<
          _$AppDatabase,
          $LocalJournalImagesTable,
          LocalJournalImage
        >,
      ),
      LocalJournalImage,
      PrefetchHooks Function()
    >;
typedef $$LocalAppPreferencesTableCreateCompanionBuilder =
    LocalAppPreferencesCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$LocalAppPreferencesTableUpdateCompanionBuilder =
    LocalAppPreferencesCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$LocalAppPreferencesTableFilterComposer
    extends Composer<_$AppDatabase, $LocalAppPreferencesTable> {
  $$LocalAppPreferencesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalAppPreferencesTableOrderingComposer
    extends Composer<_$AppDatabase, $LocalAppPreferencesTable> {
  $$LocalAppPreferencesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalAppPreferencesTableAnnotationComposer
    extends Composer<_$AppDatabase, $LocalAppPreferencesTable> {
  $$LocalAppPreferencesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$LocalAppPreferencesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LocalAppPreferencesTable,
          LocalAppPreference,
          $$LocalAppPreferencesTableFilterComposer,
          $$LocalAppPreferencesTableOrderingComposer,
          $$LocalAppPreferencesTableAnnotationComposer,
          $$LocalAppPreferencesTableCreateCompanionBuilder,
          $$LocalAppPreferencesTableUpdateCompanionBuilder,
          (
            LocalAppPreference,
            BaseReferences<
              _$AppDatabase,
              $LocalAppPreferencesTable,
              LocalAppPreference
            >,
          ),
          LocalAppPreference,
          PrefetchHooks Function()
        > {
  $$LocalAppPreferencesTableTableManager(
    _$AppDatabase db,
    $LocalAppPreferencesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalAppPreferencesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalAppPreferencesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$LocalAppPreferencesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalAppPreferencesCompanion(
                key: key,
                value: value,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => LocalAppPreferencesCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalAppPreferencesTable, LocalAppPreference>(
                    table,
                  ),
                  BaseReferences<
                    _$AppDatabase,
                    $LocalAppPreferencesTable,
                    LocalAppPreference
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalAppPreferencesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LocalAppPreferencesTable,
      LocalAppPreference,
      $$LocalAppPreferencesTableFilterComposer,
      $$LocalAppPreferencesTableOrderingComposer,
      $$LocalAppPreferencesTableAnnotationComposer,
      $$LocalAppPreferencesTableCreateCompanionBuilder,
      $$LocalAppPreferencesTableUpdateCompanionBuilder,
      (
        LocalAppPreference,
        BaseReferences<
          _$AppDatabase,
          $LocalAppPreferencesTable,
          LocalAppPreference
        >,
      ),
      LocalAppPreference,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LocalJournalEntriesTableTableManager get localJournalEntries =>
      $$LocalJournalEntriesTableTableManager(_db, _db.localJournalEntries);
  $$LocalJournalTagsTableTableManager get localJournalTags =>
      $$LocalJournalTagsTableTableManager(_db, _db.localJournalTags);
  $$LocalEntryTagsTableTableManager get localEntryTags =>
      $$LocalEntryTagsTableTableManager(_db, _db.localEntryTags);
  $$LocalJournalImagesTableTableManager get localJournalImages =>
      $$LocalJournalImagesTableTableManager(_db, _db.localJournalImages);
  $$LocalAppPreferencesTableTableManager get localAppPreferences =>
      $$LocalAppPreferencesTableTableManager(_db, _db.localAppPreferences);
}
