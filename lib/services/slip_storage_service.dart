import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'api_service.dart';
import 'settings_service.dart';

/// Top-level function for background isolate image compression.
Uint8List _compressSlipBytes(Uint8List rawBytes) {
  // Skip PDF files (%PDF)
  if (rawBytes.length >= 4 &&
      rawBytes[0] == 0x25 &&
      rawBytes[1] == 0x50 &&
      rawBytes[2] == 0x44 &&
      rawBytes[3] == 0x46) {
    return rawBytes;
  }

  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return rawBytes;

  const int maxDimension = 1000;
  final img.Image resized;
  if (decoded.width > maxDimension || decoded.height > maxDimension) {
    resized = decoded.width >= decoded.height
        ? img.copyResize(decoded, width: maxDimension)
        : img.copyResize(decoded, height: maxDimension);
  } else {
    resized = decoded;
  }

  final compressed = Uint8List.fromList(img.encodeJpg(resized, quality: 70));
  return compressed.length < rawBytes.length ? compressed : rawBytes;
}

class SlipStorageService {
  static final SlipStorageService _instance = SlipStorageService._internal();
  factory SlipStorageService() => _instance;
  SlipStorageService._internal();

  /// Directory for storing slips locally on the Windows POS Machine
  Directory get localSlipDirectory {
    final dir = Directory(r'C:\pos_desktop\storage\payment_slips');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static bool _isPdfBytes(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46;

  /// Compresses slip image bytes (max 1000px, JPEG 70%) in a background isolate.
  Future<Uint8List> compressSlip(Uint8List bytes) async {
    try {
      return await compute(_compressSlipBytes, bytes);
    } catch (e) {
      debugPrint('⚠️ [SlipStorage] Compression fallback to raw bytes: $e');
      return bytes;
    }
  }

  /// Saves the slip bytes locally on disk
  Future<File> saveSlipLocally(Uint8List bytes, String poRefId) async {
    final sanitizedRef = poRefId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final ext = _isPdfBytes(bytes) ? 'pdf' : 'jpg';
    final filename =
        'slip_po_${sanitizedRef}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final file = File('${localSlipDirectory.path}\\$filename');
    await file.writeAsBytes(bytes);
    debugPrint('💾 [SlipStorage] Saved slip locally: ${file.path} (${(bytes.length / 1024).round()} KB)');
    return file;
  }

  /// Uploads the slip bytes to the Linux Server (LXC 101) via /jobs/upload
  /// Returns the relative URL on server, e.g. /public/bills/proofs/...
  Future<String?> uploadSlipToServer(Uint8List bytes, String poRefId) async {
    try {
      final sanitizedRef = poRefId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
      final base64Image = base64Encode(bytes);

      final response = await ApiService().post('/jobs/upload', {
        'jobId': 'po_$sanitizedRef',
        'image': base64Image,
      });

      if (response != null && response is Map) {
        final url = response['url']?.toString();
        if (url != null && url.isNotEmpty) {
          debugPrint('☁️ [SlipStorage] Uploaded slip to server: $url');
          return url;
        }
      }
    } catch (e) {
      debugPrint('⚠️ [SlipStorage] Server upload fallback: $e');
    }
    return null;
  }

  /// Master method: Compresses, saves locally, uploads to server, returns best accessible path/URL
  Future<String> processAndStoreSlip(Uint8List bytes, String poRefId) async {
    final optimizedBytes = await compressSlip(bytes);

    // 1. Always save locally first as safe cold storage
    final localFile = await saveSlipLocally(optimizedBytes, poRefId);

    // 2. Upload to server (LXC 101) for permanent backup & cross-device sync
    final serverUrl = await uploadSlipToServer(optimizedBytes, poRefId);

    // If server URL is available, return that; otherwise return local file path
    return serverUrl ?? localFile.path;
  }

  /// Helper to get full URL or local path for display
  static String resolveSlipUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/public/') || trimmed.startsWith('public/')) {
      final clean = trimmed.startsWith('/') ? trimmed : '/$trimmed';
      final base = SettingsService().apiUrl.replaceFirst(RegExp(r'/api/v1/?$'), '');
      return '$base$clean';
    }
    return trimmed;
  }
}
