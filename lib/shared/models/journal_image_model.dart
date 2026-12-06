import 'dart:typed_data';

enum ImageUploadStatus {
  pendingUpload,
  uploaded,
  failed;

  static ImageUploadStatus fromName(String? raw) {
    return ImageUploadStatus.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => ImageUploadStatus.pendingUpload,
    );
  }
}

class JournalImageRecord {
  const JournalImageRecord({
    required this.id,
    required this.userId,
    required this.entryId,
    required this.storagePath,
    this.localBytes,
    this.originalFilename,
    required this.width,
    required this.height,
    this.displayWidth,
    this.uploadStatus = ImageUploadStatus.pendingUpload,
    this.lastError,
    required this.createdAt,
    this.deletedAt,
  });

  final String id;
  final String userId;
  final String entryId;
  final String storagePath;
  final Uint8List? localBytes;
  final String? originalFilename;
  final int width;
  final int height;
  final double? displayWidth;
  final ImageUploadStatus uploadStatus;
  final String? lastError;
  final DateTime createdAt;
  final DateTime? deletedAt;

  double get aspectRatio => height > 0 ? width / height : 1.333;

  JournalImageRecord copyWith({
    String? id,
    String? userId,
    String? entryId,
    String? storagePath,
    Uint8List? localBytes,
    String? originalFilename,
    int? width,
    int? height,
    double? displayWidth,
    ImageUploadStatus? uploadStatus,
    String? lastError,
    bool clearError = false,
    DateTime? createdAt,
    DateTime? deletedAt,
  }) {
    return JournalImageRecord(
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
      lastError: clearError ? null : (lastError ?? this.lastError),
      createdAt: createdAt ?? this.createdAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
