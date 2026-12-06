import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';

/// Compresses trading chart screenshots to near-lossless WebP (quality 90)
/// so candlestick wicks, indicator lines, and price labels stay razor-sharp
/// while saving ~50-70% storage compared to PNG.
class ChartMediaCompressor {
  ChartMediaCompressor._();

  static Future<Uint8List> compressChartScreenshot(
    Uint8List rawBytes, {
    int? targetWidth,
    int? targetHeight,
    int quality = 90,
  }) async {
    final safeW = (targetWidth ?? 1920).clamp(1, 1920);
    final safeH = (targetHeight ?? 1440).clamp(1, 1440);
    try {
      final result = await FlutterImageCompress.compressWithList(
        rawBytes,
        minWidth: safeW,
        minHeight: safeH,
        quality: quality,
        format: CompressFormat.webp,
        keepExif: false,
      );
      if (result.isNotEmpty && result.length < rawBytes.length) {
        return result;
      }
      if (result.isNotEmpty && isWebp(result)) {
        return result;
      }
      return rawBytes;
    } on MissingPluginException {
      // Fallback safely inside pure Dart unit tests without native plugin bindings.
      return rawBytes;
    } on UnimplementedError {
      return rawBytes;
    } catch (_) {
      return rawBytes;
    }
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
