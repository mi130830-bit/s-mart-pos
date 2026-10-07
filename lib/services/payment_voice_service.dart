import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:win32/win32.dart';
import 'settings_service.dart';
import 'local_settings_service.dart';
import 'utils/thai_baht_text.dart';

/// PaymentVoiceService
/// จัดการเล่นเสียงภาษาไทยแจ้งเตือนเงินเข้า ("ได้รับยอดเงิน [XXX] บาท แล้วค่ะ")
/// - ดึงเสียง MP3 จาก Edge-TTS ผ่าน HTTP API บน LXC 101 / LXC 104
/// - เก็บแคชไฟล์เสียงไว้ใน Local Application Support Directory ของแต่ละเครื่อง
/// - หากดึงไม่ทันหรือไม่มีเน็ต จะเล่นไฟล์เสียงเริ่มต้นที่ Bundle มากับแอปทันที
/// - เล่นเสียงผ่าน Windows Media Player (PowerShell detached) ทำงานได้บน Windows ทุกเครื่อง
class PaymentVoiceService {
  static final PaymentVoiceService _instance = PaymentVoiceService._internal();
  factory PaymentVoiceService() => _instance;
  PaymentVoiceService._internal();

  String? _cachedDirPath;

  /// ดึงโฟลเดอร์แคชเสียงของแต่ละเครื่อง
  Future<String> _getCacheDirPath() async {
    if (_cachedDirPath != null) return _cachedDirPath!;
    try {
      final appSupport = await getApplicationSupportDirectory();
      final dir = Directory('${appSupport.path}\\voice_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cachedDirPath = dir.path;
      return _cachedDirPath!;
    } catch (e) {
      // Fallback เผื่อเข้าถึง AppSupport ไม่ได้
      final fallbackDir = Directory(r'C:\pos_desktop\voice_cache');
      if (!await fallbackDir.exists()) {
        await fallbackDir.create(recursive: true);
      }
      _cachedDirPath = fallbackDir.path;
      return _cachedDirPath!;
    }
  }

  /// ดึงรายชื่อ TTS URL ตามลำดับความสำคัญ (LAN -> Custom -> Cloudflare)
  List<String> _getTtsUrls(String sentence) {
    final encoded = Uri.encodeQueryComponent(sentence);
    final settingsApi = SettingsService().getString('api_url');
    final urls = <String>[
      'http://192.168.1.202:8080/api/v1/cashier-feed/tts?text=$encoded',
      'http://192.168.1.204:8000/api/v1/tts?text=$encoded',
    ];
    if (settingsApi != null && settingsApi.isNotEmpty) {
      final clean = settingsApi.replaceAll(RegExp(r'/+$'), '');
      urls.add('$clean/cashier-feed/tts?text=$encoded');
    }
    urls.add('https://api.namecheap.work/api/v1/cashier-feed/tts?text=$encoded');
    return urls;
  }

  /// สกัดไฟล์เสียงเริ่มต้นจาก assets ถ้ายังไม่มีในเครื่อง
  Future<File?> _ensureDefaultAssetAudio(String cacheDir) async {
    final defaultFile = File('$cacheDir\\payment_default.mp3');
    if (await defaultFile.exists() && await defaultFile.length() > 0) {
      return defaultFile;
    }
    try {
      final data = await rootBundle.load('assets/audio/payment_received.mp3');
      final bytes = data.buffer.asUint8List();
      await defaultFile.writeAsBytes(bytes, flush: true);
      return defaultFile;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Failed to extract asset audio: $e');
      }
      return null;
    }
  }

  /// แปลงตัวเลขเป็นคำอ่านภาษาไทยสำหรับการสังเคราะห์เสียงพูด
  /// เช่น 1200.0 -> "หนึ่งพันสองร้อยบาท"
  /// 150.0 -> "หนึ่งร้อยห้าสิบบาท"
  /// 20.50 -> "ยี่สิบบาทห้าสิบสตางค์"
  String _formatThaiSpokenAmount(double amount) {
    if (amount <= 0) return '';
    try {
      String text = ThaiBahtText.format(amount, wrapParentheses: false);
      if (text.endsWith('ถ้วน')) {
        text = text.substring(0, text.length - 4);
      }
      return text.trim();
    } catch (_) {
      final amountStr = (amount == amount.truncateToDouble())
          ? amount.toInt().toString()
          : amount.toStringAsFixed(2);
      return '$amountStr บาท';
    }
  }

  /// เล่นไฟล์เสียงภาษาไทยแจ้งเตือนเงินเข้า
  /// รูปแบบเสียง: "ได้รับเงิน [ยอดอ่านภาษาไทย] เรียบร้อยแล้วค่ะ"
  /// - force: true สำหรับการกดทดสอบเสียงจากหน้าตั้งค่า (จะเล่นเสียงแม้ปิดระบบอยู่)
  Future<void> speakPaymentReceived(double amount, {bool force = false}) async {
    // ✅ ตรวจสอบการตั้งค่าเปิด/ปิดเสียงของเครื่องนี้ (Default: false ปิดอยู่)
    if (!force) {
      bool isEnabled = SettingsService().paymentVoiceAlertEnabled;
      if (!isEnabled) {
        // Fallback: ตรวจสอบจาก LocalSettingsService ตรงๆ ป้องกันกรณี Memory cache พลาดจังหวะโหลด
        isEnabled = await LocalSettingsService().getPaymentVoiceAlertEnabled();
        if (isEnabled) {
          await SettingsService().setPaymentVoiceAlertEnabled(true);
        }
      }
      if (!isEnabled) {
        if (kDebugMode) {
          debugPrint(
              '🔇 [PaymentVoiceService] Payment voice alert is disabled on this machine. Muted.');
        }
        return;
      }
    }

    try {
      final cacheDir = await _getCacheDirPath();
      final defaultFile = await _ensureDefaultAssetAudio(cacheDir);

      final String sentence;
      final String fileName;

      if (amount > 0) {
        final amountStr = (amount == amount.truncateToDouble())
            ? amount.toInt().toString()
            : amount.toStringAsFixed(2);
        final spokenAmount = _formatThaiSpokenAmount(amount);
        sentence = 'ได้รับเงิน $spokenAmount เรียบร้อยแล้วค่ะ';
        fileName = 'payment_th_${amountStr.replaceAll('.', '_')}.mp3';
      } else {
        sentence = 'ได้รับเงินเรียบร้อยแล้วค่ะ';
        fileName = 'payment_default.mp3';
      }

      final targetPath = '$cacheDir\\$fileName';
      final targetFile = File(targetPath);

      // 1. ถ้ามีไฟล์ในแคชอยู่แล้ว เล่นทันที 0ms Latency
      if (await targetFile.exists() && await targetFile.length() > 0) {
        _playAudio(targetPath);
        return;
      }

      // 2. ถ้ายังไม่มีในแคช พยายามดาวน์โหลดผ่าน HTTP TTS ภายใน 1.5 วินาที
      bool downloaded = false;
      final urls = _getTtsUrls(sentence);

      for (final urlStr in urls) {
        try {
          final res = await http.get(Uri.parse(urlStr)).timeout(const Duration(milliseconds: 2500));
          if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
            await targetFile.writeAsBytes(res.bodyBytes, flush: true);
            downloaded = true;
            break;
          }
        } catch (_) {
          // ลอง URL ถัดไป
        }
      }

      // 3. หากดาวน์โหลดสำเร็จ เล่นไฟล์ที่เพิ่งโหลดมา
      if (downloaded && await targetFile.exists()) {
        _playAudio(targetPath);
      } else if (defaultFile != null && await defaultFile.exists()) {
        // หากโหลดไม่ทันหรือเน็ตหลุด เล่นเสียงเริ่มต้นทันที
        _playAudio(defaultFile.path);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Voice error: $e');
      }
    }
  }

  /// เล่นไฟล์เสียงภาษาไทยแจ้งเตือนเงินเข้า
  /// - ชั้นที่ 1: เล่นผ่าน Native Win32 Multimedia MCI (winmm.dll) - เร็วที่สุด 0ms ทำงานตรงกับ sound card โดยไม่ต้องพึ่ง PowerShell
  /// - ชั้นที่ 2: Fallback ผ่าน Windows Media Player (PowerShell detached)
  void _playAudio(String path) {
    // 1. Native Windows Multimedia (MCI)
    try {
      final cleanPath = path.replaceAll('/', '\\');

      final closeCmd = 'close pos_voice'.toNativeUtf16();
      mciSendString(closeCmd, nullptr, 0, 0);
      free(closeCmd);

      final openCmd = 'open "$cleanPath" type mpegvideo alias pos_voice'.toNativeUtf16();
      final openRes = mciSendString(openCmd, nullptr, 0, 0);
      free(openCmd);

      if (openRes == 0) {
        final playCmd = 'play pos_voice'.toNativeUtf16();
        final playRes = mciSendString(playCmd, nullptr, 0, 0);
        free(playCmd);
        if (playRes == 0) {
          if (kDebugMode) {
            debugPrint('🔊 [PaymentVoiceService] Native MCI playing: $cleanPath');
          }
          return;
        }
      }
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] MCI open/play code: $openRes, falling back to PowerShell');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Native MCI error: $e');
      }
    }

    // 2. Fallback ผ่าน Windows Media Player
    try {
      final cleanPath = path.replaceAll('/', '\\').replaceAll("'", "''");
      final psCmd = '''
Add-Type -AssemblyName presentationCore
\$player = New-Object System.Windows.Media.MediaPlayer
\$player.Volume = 1.0
\$player.Open([System.Uri]'$cleanPath')
Start-Sleep -Milliseconds 600
\$player.Play()
Start-Sleep -Seconds 4
''';
      Process.start(
        'powershell',
        ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', psCmd],
        mode: ProcessStartMode.detached,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Play audio error: $e');
      }
    }
  }
}
