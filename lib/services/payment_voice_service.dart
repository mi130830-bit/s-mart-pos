import 'dart:async';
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
/// จัดการเล่นเสียงภาษาไทยแจ้งเตือนเงินเข้า ขานยอดตอนกดคิดเงิน และแจ้งส่วนลด
/// - ดึงเสียง MP3 จาก Edge-TTS ผ่าน HTTP API บน LXC 101 / LXC 104 (พร้อม Google TTS Fallback)
/// - เก็บแคชไฟล์เสียงไว้ใน Local Application Support Directory ของแต่ละเครื่อง
/// - เล่นเสียงผ่าน Native Win32 MCI (winmm.dll) และ Fallback ด้วย PowerShell MediaPlayer
class PaymentVoiceService {
  static final PaymentVoiceService _instance = PaymentVoiceService._internal();
  factory PaymentVoiceService() => _instance;
  PaymentVoiceService._internal();

  String? _cachedDirPath;
  Timer? _prefetchTimer;
  double? _pendingPrefetchAmount;
  String? _lastPrefetchedFile;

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

  /// ดึงรายชื่อ TTS URL ตามลำดับความสำคัญ (LAN -> Custom -> Cloudflare -> Google TTS)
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
    urls.add('https://translate.google.com/translate_tts?ie=UTF-8&tl=th&client=tw-ob&q=$encoded');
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
  /// เช่น 1200.0 -> "หนึ่งพันสองร้อยบาท", 20.50 -> "ยี่สิบบาทห้าสิบสตางค์", 0.0 (allowZero: true) -> "ศูนย์บาท"
  static String formatSpokenAmount(double amount, {bool allowZero = false}) {
    final rounded = (amount * 100).round() / 100;
    if (rounded < 0 || (!allowZero && rounded == 0)) return '';
    if (rounded == 0) return 'ศูนย์บาท';
    try {
      String text = ThaiBahtText.format(rounded, wrapParentheses: false);
      if (text.endsWith('ถ้วน')) {
        text = text.substring(0, text.length - 4);
      }
      return text.trim();
    } catch (_) {
      final amountStr = (rounded == rounded.truncateToDouble())
          ? rounded.toInt().toString()
          : rounded.toStringAsFixed(2);
      return '$amountStr บาท';
    }
  }

  /// สร้างประโยคขานยอดชำระตอนกดคิดเงิน ("ยอดชำระ ... ค่ะ")
  static String? buildCheckoutSentence(double amount) {
    final spoken = formatSpokenAmount(amount);
    if (spoken.isEmpty) return null;
    return 'ยอดชำระ $spoken ค่ะ';
  }

  /// สร้างประโยคแจ้งส่วนลดและยอดชำระที่เหลือ ("มีส่วนลด ... ยอดชำระที่เหลือ ... ค่ะ")
  static String? buildDiscountSentence(double discountAmount, double remainingAmount) {
    final spokenDisc = formatSpokenAmount(discountAmount);
    if (spokenDisc.isEmpty) return null;
    final safeRem = remainingAmount < 0 ? 0.0 : remainingAmount;
    final spokenRem = formatSpokenAmount(safeRem, allowZero: true);
    if (spokenRem.isEmpty) return null;
    return 'มีส่วนลด $spokenDisc ยอดชำระที่เหลือ $spokenRem ค่ะ';
  }

  static String _amountKey(double amount) {
    final rounded = (amount * 100).round() / 100;
    final s = (rounded == rounded.truncateToDouble())
        ? rounded.toInt().toString()
        : rounded.toStringAsFixed(2);
    return s.replaceAll('.', '_');
  }

  Future<bool> _isCheckoutVoiceEnabled() async {
    final cached = SettingsService().getString('__local_checkout_voice_enabled');
    if (cached != null) {
      return cached.toLowerCase() == 'true' || cached == '1';
    }
    final enabled = await LocalSettingsService().getCheckoutVoiceEnabled();
    await SettingsService().setCheckoutVoiceEnabled(enabled);
    return enabled;
  }

  /// ดาวน์โหลดไฟล์ TTS และบันทึกแบบ Atomic (.tmp -> rename) ป้องกันไฟล์ไม่สมบูรณ์จาก Race Condition
  Future<bool> _downloadTtsToFile(String sentence, File targetFile) async {
    if (await targetFile.exists() && await targetFile.length() > 0) return true;
    final tmpFile = File('${targetFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      for (final urlStr in _getTtsUrls(sentence)) {
        try {
          final res = await http
              .get(Uri.parse(urlStr), headers: const {'User-Agent': 'Mozilla/5.0'})
              .timeout(const Duration(milliseconds: 2500));
          if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
            await tmpFile.writeAsBytes(res.bodyBytes, flush: true);
            try {
              await tmpFile.rename(targetFile.path);
            } catch (_) {
              await tmpFile.copy(targetFile.path);
              await tmpFile.delete();
            }
            return true;
          }
        } catch (_) {
          // ลอง URL ถัดไป
        }
      }
    } finally {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
    }
    return await targetFile.exists() && await targetFile.length() > 0;
  }

  /// เล่นเสียงขานยอดชำระตอนกดคิดเงิน ("ยอดชำระ ... ค่ะ")
  /// หากโหลดไม่สำเร็จจะข้ามไปเงียบๆ (ห้ามเล่นไฟล์ payment_default.mp3)
  Future<void> speakCheckoutTotal(double amount, {bool force = false}) async {
    final sentence = buildCheckoutSentence(amount);
    if (sentence == null) return;
    if (!force && !await _isCheckoutVoiceEnabled()) return;

    try {
      final cacheDir = await _getCacheDirPath();
      final targetFile = File('$cacheDir\\checkout_due_th_${_amountKey(amount)}.mp3');
      if (await _downloadTtsToFile(sentence, targetFile)) {
        _playAudio(targetFile.path);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Checkout voice error: $e');
      }
    }
  }

  /// เล่นเสียงแจ้งส่วนลดและยอดชำระที่เหลือ ("มีส่วนลด ... ยอดชำระที่เหลือ ... ค่ะ")
  /// หากโหลดไม่สำเร็จจะข้ามไปเงียบๆ
  Future<void> speakDiscountAndRemaining(
    double discountAmount,
    double remainingAmount, {
    bool force = false,
  }) async {
    final sentence = buildDiscountSentence(discountAmount, remainingAmount);
    if (sentence == null) return;
    if (!force && !await _isCheckoutVoiceEnabled()) return;

    try {
      final cacheDir = await _getCacheDirPath();
      final safeRem = remainingAmount < 0 ? 0.0 : remainingAmount;
      final fileName =
          'checkout_disc_th_${_amountKey(discountAmount)}_rem_${_amountKey(safeRem)}.mp3';
      final targetFile = File('$cacheDir\\$fileName');
      if (await _downloadTtsToFile(sentence, targetFile)) {
        _playAudio(targetFile.path);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ [PaymentVoiceService] Discount voice error: $e');
      }
    }
  }

  /// ยกเลิกการ Pre-fetch ที่รอคิวอยู่
  void cancelPrefetch() {
    _prefetchTimer?.cancel();
    _prefetchTimer = null;
    _pendingPrefetchAmount = null;
  }

  /// แอบโหลดไฟล์เสียงขานยอดเก็บลงแคชล่วงหน้าเมื่อยอดในตะกร้านิ่ง 1.5 วินาที (ไม่เล่นเสียง)
  void schedulePrefetchCheckoutTotal(double amount) {
    if (amount <= 0 || !SettingsService().checkoutVoiceEnabled) {
      cancelPrefetch();
      return;
    }
    if (_prefetchTimer?.isActive == true && _pendingPrefetchAmount == amount) {
      return;
    }
    cancelPrefetch();
    _pendingPrefetchAmount = amount;
    _prefetchTimer = Timer(const Duration(milliseconds: 1500), () async {
      _pendingPrefetchAmount = null;
      if (!await _isCheckoutVoiceEnabled()) return;
      final sentence = buildCheckoutSentence(amount);
      if (sentence == null) return;
      final fileName = 'checkout_due_th_${_amountKey(amount)}.mp3';
      if (_lastPrefetchedFile == fileName) return;
      try {
        final cacheDir = await _getCacheDirPath();
        final targetFile = File('$cacheDir\\$fileName');
        if (await _downloadTtsToFile(sentence, targetFile)) {
          _lastPrefetchedFile = fileName;
        }
      } catch (_) {}
    });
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
        final spokenAmount = formatSpokenAmount(amount);
        sentence = 'ได้รับเงิน $spokenAmount เรียบร้อยแล้วค่ะ';
        fileName = 'payment_th_${_amountKey(amount)}.mp3';
      } else {
        sentence = 'ได้รับเงินเรียบร้อยแล้วค่ะ';
        fileName = 'payment_default.mp3';
      }

      final targetFile = File('$cacheDir\\$fileName');

      // 1. เช็คแคชหรือดาวน์โหลดแบบ Atomic
      final ready = await _downloadTtsToFile(sentence, targetFile);

      // 2. หากสำเร็จ เล่นไฟล์จากแคช; หากโหลดไม่ทันเล่นไฟล์สำรองเริ่มต้น
      if (ready) {
        _playAudio(targetFile.path);
      } else if (defaultFile != null && await defaultFile.exists()) {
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
