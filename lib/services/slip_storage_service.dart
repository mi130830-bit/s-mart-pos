import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'settings_service.dart';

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

  /// Saves the slip bytes locally on disk
  Future<File> saveSlipLocally(Uint8List bytes, String poRefId) async {
    final sanitizedRef = poRefId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final filename =
        'slip_po_${sanitizedRef}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final file = File('${localSlipDirectory.path}\\$filename');
    await file.writeAsBytes(bytes);
    debugPrint('💾 [SlipStorage] Saved slip locally: ${file.path}');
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

  /// Master method: Saves locally, uploads to server, returns best accessible path/URL
  Future<String> processAndStoreSlip(Uint8List bytes, String poRefId) async {
    // 1. Always save locally first as safe cold storage
    final localFile = await saveSlipLocally(bytes, poRefId);

    // 2. Upload to server (LXC 101) for permanent backup & cross-device sync
    final serverUrl = await uploadSlipToServer(bytes, poRefId);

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
