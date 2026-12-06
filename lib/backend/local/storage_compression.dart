import 'storage_compression_stub.dart'
    if (dart.library.io) 'storage_compression_io.dart' as impl;

/// Lossless offline text/JSON compressor used before persisting payloads to SQLite.
class StorageCompression {
  static const String _prefix = 'gz:';

  static String compressIfSmaller(String raw) {
    if (raw.isEmpty || raw.startsWith(_prefix) || raw.length < 180) {
      return raw;
    }
    return impl.compressTextWithPrefix(raw, _prefix);
  }

  static String decompressIfNeeded(String stored) {
    if (!stored.startsWith(_prefix)) return stored;
    return impl.decompressTextWithPrefix(stored, _prefix);
  }
}
