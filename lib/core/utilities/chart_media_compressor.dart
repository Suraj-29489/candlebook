import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Compresses and resizes trading chart screenshots to WebP (quality ~81%,
/// max width/height 1920px) so candlestick wicks and indicator labels stay
/// crisp while shrinking file size by ~70-85% compared to raw PNG/JPEG.
class ChartMediaCompressor {
  ChartMediaCompressor._();

  static const int defaultMaxDimension = 1920;
  static const int defaultWebpQuality = 81;

  static Future<Uint8List> compressChartScreenshot(
    Uint8List rawBytes, {
    int? targetWidth,
    int? targetHeight,
    int quality = defaultWebpQuality,
    int maxDimension = defaultMaxDimension,
    bool skipIfAlreadyCompactWebp = false,
  }) async {
    if (rawBytes.isEmpty) return rawBytes;

    final dims = detectImageDimensions(rawBytes);
    final maxAllowed = maxDimension.clamp(320, 4096);

    if (skipIfAlreadyCompactWebp &&
        isWebp(rawBytes) &&
        dims != null &&
        dims.width <= maxAllowed &&
        dims.height <= maxAllowed &&
        rawBytes.length <= 250 * 1024) {
      return rawBytes;
    }

    var safeW = maxAllowed;
    var safeH = maxAllowed;
    if (targetWidth != null && targetHeight != null) {
      safeW = targetWidth.clamp(1, maxAllowed);
      safeH = targetHeight.clamp(1, maxAllowed);
    } else if (dims != null && dims.width > 0 && dims.height > 0) {
      final w = dims.width;
      final h = dims.height;
      if (w <= maxAllowed && h <= maxAllowed) {
        safeW = w;
        safeH = h;
      } else if (w >= h) {
        safeW = maxAllowed;
        safeH = ((h * maxAllowed) / w).round().clamp(1, maxAllowed);
      } else {
        safeH = maxAllowed;
        safeW = ((w * maxAllowed) / h).round().clamp(1, maxAllowed);
      }
    }

    try {
      final result = await FlutterImageCompress.compressWithList(
        rawBytes,
        minWidth: safeW,
        minHeight: safeH,
        quality: quality.clamp(50, 95),
        format: CompressFormat.webp,
        keepExif: false,
      );
      if (result.isNotEmpty) {
        if (!isWebp(rawBytes) || result.length < rawBytes.length) {
          return result;
        }
        if (isWebp(result)) {
          return result;
        }
      }
      return rawBytes;
    } on MissingPluginException {
      // Safe fallback in pure Dart tests without native platform channels.
      return rawBytes;
    } on UnimplementedError {
      return rawBytes;
    } catch (_) {
      return rawBytes;
    }
  }

  /// Fast header-only dimension detector supporting PNG, JPEG, and WebP
  /// without allocating full decoded pixel buffers.
  static ({int width, int height})? detectImageDimensions(Uint8List bytes) {
    if (bytes.length < 16) return null;

    // PNG IHDR chunk starts at byte 16 (width @ 16..19, height @ 20..23)
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      final w = (bytes[16] << 24) |
          (bytes[17] << 16) |
          (bytes[18] << 8) |
          bytes[19];
      final h = (bytes[20] << 24) |
          (bytes[21] << 16) |
          (bytes[22] << 8) |
          bytes[23];
      if (w > 0 && h > 0) return (width: w, height: h);
    }

    // WebP VP8 / VP8L / VP8X headers
    if (isWebp(bytes) && bytes.length >= 30) {
      final chunk = String.fromCharCodes(bytes.sublist(12, 16));
      if (chunk == 'VP8X') {
        final w = 1 +
            (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
        final h = 1 +
            (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
        if (w > 0 && h > 0) return (width: w, height: h);
      } else if (chunk == 'VP8 ' && bytes.length >= 30) {
        final w = (bytes[26] | ((bytes[27] & 0x3F) << 8));
        final h = (bytes[28] | ((bytes[29] & 0x3F) << 8));
        if (w > 0 && h > 0) return (width: w, height: h);
      } else if (chunk == 'VP8L' && bytes.length >= 25) {
        final b0 = bytes[21];
        final b1 = bytes[22];
        final b2 = bytes[23];
        final b3 = bytes[24];
        final w = 1 + (((b1 & 0x3F) << 8) | b0);
        final h = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6));
        if (w > 0 && h > 0) return (width: w, height: h);
      }
    }

    // JPEG SOF0 / SOF2 markers
    if (isJpeg(bytes)) {
      var offset = 2;
      while (offset + 9 < bytes.length) {
        if (bytes[offset] != 0xFF) {
          offset++;
          continue;
        }
        final marker = bytes[offset + 1];
        if (marker == 0xD8 || marker == 0xD9 || marker == 0x01) {
          offset += 2;
          continue;
        }
        if (offset + 3 >= bytes.length) break;
        final segLen = (bytes[offset + 2] << 8) | bytes[offset + 3];
        if ((marker >= 0xC0 && marker <= 0xC3) ||
            (marker >= 0xC5 && marker <= 0xC7) ||
            (marker >= 0xC9 && marker <= 0xCB) ||
            (marker >= 0xCD && marker <= 0xCF)) {
          if (offset + 8 < bytes.length) {
            final h = (bytes[offset + 5] << 8) | bytes[offset + 6];
            final w = (bytes[offset + 7] << 8) | bytes[offset + 8];
            if (w > 0 && h > 0) return (width: w, height: h);
          }
          break;
        }
        if (segLen < 2) break;
        offset += 2 + segLen;
      }
    }

    return null;
  }

  static bool isWebp(Uint8List bytes) {
    return bytes.length >= 12 &&
        bytes[0] == 0x52 && // R
        bytes[1] == 0x49 && // I
        bytes[2] == 0x46 && // F
        bytes[3] == 0x46 && // F
        bytes[8] == 0x57 && // W
        bytes[9] == 0x45 && // E
        bytes[10] == 0x42 && // B
        bytes[11] == 0x50; // P
  }

  static bool isJpeg(Uint8List bytes) {
    return bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
  }

  static ({String mimeType, String extension}) detectImageFormat(
    Uint8List bytes,
  ) {
    if (isWebp(bytes)) {
      return (mimeType: 'image/webp', extension: 'webp');
    }
    if (isJpeg(bytes)) {
      return (mimeType: 'image/jpeg', extension: 'jpg');
    }
    return (mimeType: 'image/png', extension: 'png');
  }
}
