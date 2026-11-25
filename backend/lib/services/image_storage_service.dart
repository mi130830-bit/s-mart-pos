import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../env_config.dart';

class ImageUploadException implements Exception {
  const ImageUploadException(this.statusCode, this.message);
  final int statusCode;
  final String message;
}

/// Shared Base64 image decoding, size validation, and writable directory storage
/// used across Product, Job, Chat, StockAudit, Line, and Paint controllers.
class ImageStorageService {
  ImageStorageService._();

  static final RegExp _dataUriPrefix =
      RegExp(r'^data:image\/[a-zA-Z0-9.+-]+;base64,');

  static String stripDataUriPrefix(String encoded) =>
      encoded.replaceFirst(_dataUriPrefix, '');

  static Uint8List decodeBase64Bounded(
    String rawEncoded, {
    int maxBytes = 10 * 1024 * 1024,
    int maxEncodedLength = 14000000,
    String emptyMessage = 'No image data',
  }) {
    final cleaned = stripDataUriPrefix(rawEncoded.trim());
    if (cleaned.isEmpty) {
      throw ImageUploadException(400, emptyMessage);
    }
    if (cleaned.length > maxEncodedLength) {
      throw ImageUploadException(
        413,
        'Image exceeds ${(maxBytes / (1024 * 1024)).round()}MB limit',
      );
    }
    final bytes = base64Decode(cleaned);
    if (bytes.isEmpty) {
      throw ImageUploadException(400, emptyMessage);
    }
    if (bytes.length > maxBytes) {
      throw ImageUploadException(
        413,
        'Image exceeds ${(maxBytes / (1024 * 1024)).round()}MB limit',
      );
    }
    return bytes;
  }

  /// Decodes and writes a Base64 image under `${EnvConfig().writableDir}/$subDir`.
  /// Returns `{ 'file': File, 'fileName': String, 'relativeUrl': String, 'bytes': Uint8List }`.
  static Future<({
    File file,
    String fileName,
    String relativeUrl,
    Uint8List bytes,
  })> saveBase64Image({
    required String rawEncoded,
    required String subDir,
    required String fileName,
    int maxBytes = 10 * 1024 * 1024,
    int maxEncodedLength = 14000000,
    String emptyMessage = 'No image data',
  }) async {
    final bytes = decodeBase64Bounded(
      rawEncoded,
      maxBytes: maxBytes,
      maxEncodedLength: maxEncodedLength,
      emptyMessage: emptyMessage,
    );
    final dir = Directory('${EnvConfig().writableDir}/$subDir');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes);
    return (
      file: file,
      fileName: fileName,
      relativeUrl: '/public/$subDir/$fileName',
      bytes: bytes,
    );
  }

  static String randomSuffix() => Random().nextInt(9999).toString();
}
