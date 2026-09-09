import 'dart:io';
import 'package:flutter/foundation.dart';

/// PaymentVoiceService
/// จัดการเล่นเสียงภาษาไทยแจ้งเตือนเงินเข้า ("เงินเข้าแล้ว ยอด [XXX] บาทค่ะ")
/// ผ่าน edge-tts บนสมองกล AI LXC 104 และเล่นเสียงออกลำโพงคอมพิวเตอร์ผ่าน Windows Media Player
class PaymentVoiceService {
  static final PaymentVoiceService _instance = PaymentVoiceService._internal();
  factory PaymentVoiceService() => _instance;
  PaymentVoiceService._internal();

  static const String _voiceCacheDir = r'C:\pos_desktop\voice_cache';

  /// เล่นไฟล์เสียงภาษาไทยแจ้งเตือนเงินเข้า
  Future<void> speakPaymentReceived(double amount) async {
    try {
      final cacheDir = Directory(_voiceCacheDir);
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }

      final amountText = amount > 0 ? '${amount.toStringAsFixed(0)} บาท' : '';
      final sentence = 'เงินเข้าแล้วค่ะ ยอด $amountText';
      final fileName = 'payment_${amount.toInt()}.mp3';
      final filePath = '$_voiceCacheDir\\$fileName';
      final defaultFilePath = '$_voiceCacheDir\\payment_received.mp3';

      final file = File(filePath);
      final defaultFile = File(defaultFilePath);

      // ถ้ามีไฟล์เฉพาะยอดนี้ ให้เล่นทันที
      if (await file.exists()) {
        _playAudio(filePath);
      } else {
        // ถ้ายังไม่มี ให้เล่น default ทันที แล้วสร้างไฟล์ยอดนี้เก็บในแคช
        if (await defaultFile.exists()) {
          _playAudio(defaultFilePath);
        }
        try {
          final res = await Process.run('ssh', [
            'root@192.168.1.204',
            'edge-tts --voice th-TH-PremwadeeNeural --text "$sentence" --write-media /tmp/$fileName',
          ]).timeout(const Duration(seconds: 4));
          if (res.exitCode == 0) {
            await Process.run('scp', [
              'root@192.168.1.204:/tmp/$fileName',
              filePath,
            ]).timeout(const Duration(seconds: 3));
          }
        } catch (_) {}
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Voice error: $e');
      }
    }
  }

  void _playAudio(String path) {
    try {
      final psCmd = '''
Add-Type -AssemblyName presentationCore
\$player = New-Object System.Windows.Media.MediaPlayer
\$player.Open('$path')
\$player.Play()
Start-Sleep -Seconds 4
''';
      Process.start('powershell', ['-NoProfile', '-Command', psCmd]);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Play audio error: $e');
      }
    }
  }
}
