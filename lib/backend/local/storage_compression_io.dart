import 'dart:convert';
import 'dart:io';

String compressTextWithPrefix(String raw, String prefix) {
  try {
    final encoded = utf8.encode(raw);
    final compressed = gzip.encode(encoded);
    final payload = '$prefix${base64Encode(compressed)}';
    return payload.length < raw.length ? payload : raw;
  } catch (_) {
    return raw;
  }
}

String decompressTextWithPrefix(String stored, String prefix) {
  try {
    final b64 = stored.substring(prefix.length);
    final bytes = base64Decode(b64);
    return utf8.decode(gzip.decode(bytes));
  } catch (_) {
    return stored;
  }
}
