import 'package:candlebook/shared/models/journal_entry_model.dart';

class JournalTag {
  const JournalTag({
    required this.id,
    required this.userId,
    required this.name,
    required this.colorHex,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = EntrySyncStatus.pendingUpsert,
    this.deletedAt,
  });

  final String id;
  final String userId;
  final String name;
  final String colorHex;
  final DateTime createdAt;
  final DateTime updatedAt;
  final EntrySyncStatus syncStatus;
  final DateTime? deletedAt;

  JournalTag copyWith({
    String? id,
    String? userId,
    String? name,
    String? colorHex,
    DateTime? createdAt,
    DateTime? updatedAt,
    EntrySyncStatus? syncStatus,
    DateTime? deletedAt,
  }) {
    return JournalTag(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      colorHex: colorHex ?? this.colorHex,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
