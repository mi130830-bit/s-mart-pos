import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'settings_service.dart';
import 'alert_service.dart';
import 'payment_voice_service.dart';

/// CashierFeedService
/// บริการส่งข้อมูลยอดขายหน้าจอ POS Desktop ไปยัง Backend (LXC 101)
/// เพื่อบรอดแคสต์ต่อให้หน้าจอ ESP32 (CYD 2.8") และแดชบอร์ดดูยอด
/// ทำงานแบบ Background Non-blocking (Unawaited) ไม่กระทบความเร็วของระบบขายหน้าร้าน 100%
class CashierFeedService {
  static final CashierFeedService _instance = CashierFeedService._internal();
  factory CashierFeedService() => _instance;
  CashierFeedService._internal();

  final http.Client _client = http.Client();
  DateTime _lastSentTime = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastSentPayload = '';

  // StreamController สำหรับแจ้งเตือนเงินเข้า Real-time
  final StreamController<Map<String, dynamic>> _paymentEventsController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get onPaymentReceived =>
      _paymentEventsController.stream;

  bool _isListeningPaymentStream = false;
  http.Client? _streamClient;


  // ชื่อเครื่องคอมพิวเตอร์ปัจจุบัน (เช่น MITI) สำหรับระบบ Smart Auto-Slotting
  String get deviceName {
    try {
      return Platform.localHostname.trim();
    } catch (_) {
      return 'POS-DESKTOP';
    }
  }

  // หมายเลขเครื่องแคชเชียร์ (Station ID): ล็อคจับคู่ 1-to-1 กับจอ ESP32
  int get machineId {
    final savedId = SettingsService().getInt('cashier_machine_id');
    if (savedId > 0) return savedId;

    // ตรวจจับตาม Hostname คอมพิวเตอร์อัตโนมัติ (MITI/MS = 2, เครื่องแคชเชียร์ = 1)
    final name = deviceName.toUpperCase();
    if (name.contains('MITI') || name.contains('MS')) {
      return 2;
    }
    return 1;
  }

  // URL ปลายทาง (ลองต่อ LAN ตรง 192.168.1.202 ก่อนเพื่อความเร็วสูงสุด)
  List<String> get _targetUrls {
    final settingsApi = SettingsService().getString('api_url');
    final urls = <String>[
      'http://192.168.1.202:8080/api/v1/cashier-feed/update',
    ];
    if (settingsApi != null && settingsApi.isNotEmpty) {
      final clean = settingsApi.replaceAll(RegExp(r'/+$'), '');
      urls.add('$clean/cashier-feed/update');
    }
    urls.add('https://api.namecheap.work/api/v1/cashier-feed/update');
    return urls;
  }

  /// 🛒 อัปเดตรายการสินค้า / ยอดรวมในตะกร้า
  void updateCart({
    required double total,
    int itemCount = 0,
    double received = 0.0,
    double change = 0.0,
    String customerName = '-',
  }) {
    _sendFeed({
      'deviceKey': deviceName,
      'status': total > 0 ? 'SCANNING' : 'IDLE',
      'total': total,
      'received': received,
      'change': change,
      'itemCount': itemCount,
      'paymentType': 'NONE',
      'customerName': customerName,
      'qrPayload': '',
      'signatureRequired': false,
      'signatureBase64': '',
    });
  }

  /// 📱 แสดง QR Code PromptPay บนจอ ESP32
  void showQrCode({
    required double total,
    required String qrData,
    int itemCount = 0,
    String customerName = '-',
  }) {
    _sendFeed({
      'deviceKey': deviceName,
      'status': 'PAYMENT_PROMPTPAY',
      'total': total,
      'received': total,
      'change': 0.0,
      'itemCount': itemCount,
      'paymentType': 'PROMPTPAY',
      'customerName': customerName,
      'qrPayload': qrData,
    });
  }

  /// ✍️ ขอลายเซ็นลูกค้าเมื่อเลือกชำระแบบลงบัญชี (Credit)
  void requestSignature({
    required double total,
    String customerName = 'ลูกค้าลงบัญชี',
    int itemCount = 0,
  }) {
    _sendFeed({
      'deviceKey': deviceName,
      'status': 'SIGNING_REQUIRED',
      'signatureRequired': true,
      'total': total,
      'received': 0.0,
      'change': 0.0,
      'itemCount': itemCount,
      'paymentType': 'CREDIT',
      'customerName': customerName,
      'qrPayload': '',
    });
  }

  /// ✅ ชำระเงินสำเร็จ / แสดงยอดรับและเงินทอน
  void showSuccess({
    required double total,
    required double received,
    required double change,
    int itemCount = 0,
    String paymentType = 'CASH',
    String customerName = '-',
  }) {
    _sendFeed({
      'deviceKey': deviceName,
      'status': 'COMPLETED',
      'total': total,
      'received': received,
      'change': change,
      'itemCount': itemCount,
      'paymentType': paymentType,
      'customerName': customerName,
      'qrPayload': '',
    });
  }

  /// ⏸️ กลับสู่หน้าพร้อมขาย (Idle)
  void showIdle() {
    _sendFeed({
      'deviceKey': deviceName,
      'status': 'IDLE',
      'total': 0.0,
      'received': 0.0,
      'change': 0.0,
      'itemCount': 0,
      'paymentType': 'NONE',
      'customerName': '-',
      'qrPayload': '',
      'signatureBase64': '',
      'signatureRequired': false,
    });
  }

  /// ✍️ ดึงภาพลายเซ็นล่าสุดจาก Backend แล้วล้างออกทันที (One-time use — ป้องกันลายเซ็นเก่าติดบิลถัดไป)
  Future<Uint8List?> fetchLatestSignature() async {
    for (final url in _targetUrls) {
      try {
        final statusUrl = url.replaceAll('/update', '/status');
        final res = await _client
            .get(Uri.parse(statusUrl))
            .timeout(const Duration(milliseconds: 1200));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final machines = data['machines'] as List<dynamic>? ?? [];

          // หาเครื่องที่ตรงกับ machineId หรือ deviceName
          for (final m in machines) {
            final mKey = m['deviceKey']?.toString() ?? '';
            final mId = int.tryParse(m['machineId']?.toString() ?? '0') ?? 0;
            if (mId == machineId || (mKey.isNotEmpty && mKey == deviceName)) {
              final sig = m['signatureBase64']?.toString() ?? '';
              Uint8List? bytes;
              if (sig.isNotEmpty && sig.startsWith('data:image')) {
                bytes = base64Decode(sig.split(',').last);
              } else if (sig.isNotEmpty && sig.length > 80) {
                bytes = base64Decode(sig);
              }
              if (bytes != null) {
                // ✅ ล้างลายเซ็นออกจาก Backend ทันทีหลังอ่าน (ใช้ได้ครั้งเดียว)
                clearSignature();
                return bytes;
              }
            }
          }
          break; // เซิร์ฟเวอร์ตอบ 200 OK แล้ว ไม่ต้องวนยิง Cloudflare ซ้ำ
        }
      } catch (_) {}
    }
    return null;
  }

  /// 🔍 ตรวจสอบว่ามีสัญญาณยืนยันเงินเข้าจากหน้าจอ ESP32 (ที่พี่ติกดยืนยัน) หรือไม่
  Future<bool> checkPaymentApproved({int? targetMachineId}) async {
    final mId = targetMachineId ?? machineId;
    for (final url in _targetUrls) {
      try {
        final checkUrl = url.replaceAll('/update', '/payment-status/$mId');
        final res = await _client
            .get(Uri.parse(checkUrl))
            .timeout(const Duration(milliseconds: 1000));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          if (data['approved'] == true) {
            debugPrint('💰 [CashierFeed] Payment APPROVED received from ESP32 for M$mId!');
            return true;
          }
          return false; // LAN ตอบ 200 แล้ว ไม่ต้องยิง URL สำรอง/Cloudflare ซ้ำ
        }
      } catch (_) {}
    }
    return false;
  }

  /// 🧹 ล้างลายเซ็นที่ค้างบน Backend ทันที (ป้องกันลายเซ็นเก่าติดบิลถัดไป)
  void clearSignature({int? targetMachineId}) {
    final mId = targetMachineId ?? machineId;
    unawaited(() async {
      for (final url in _targetUrls) {
        final sigUrl = url.replaceAll('/update', '/signature');
        try {
          await _client
              .post(
                Uri.parse(sigUrl),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({'machineId': mId, 'signature': '', 'clear': true}),
              )
              .timeout(const Duration(milliseconds: 1500));
          break; // สำเร็จแค่ตัวแรกก็พอ
        } catch (_) {}
      }
    }());
  }

  /// ส่งข้อมูลแบบ Non-blocking (Fire-and-forget พร้อม Throttle ป้องกันส่งซ้ำรัวๆ)
  void _sendFeed(Map<String, dynamic> data) {
    unawaited(() async {
      try {
        final payloadData = Map<String, dynamic>.from(data);
        payloadData['machineId'] = machineId;
        final payload = jsonEncode(payloadData);
        final now = DateTime.now();

        // ป้องกันส่งข้อมูลเดิมซ้ำภายใน 300ms
        if (payload == _lastSentPayload &&
            now.difference(_lastSentTime).inMilliseconds < 300) {
          return;
        }
        _lastSentPayload = payload;
        _lastSentTime = now;

        // ลองยิงตามลำดับ URL (LAN เร็วสุด 192.168.1.202)
        for (final url in _targetUrls) {
          try {
            final uri = Uri.parse(url);
            final res = await _client
                .post(
                  uri,
                  headers: {'Content-Type': 'application/json'},
                  body: payload,
                )
                .timeout(const Duration(milliseconds: 1200));

            if (res.statusCode == 200) {
              // debugPrint('📡 [CashierFeed] Sent to $url OK');
              break; // สำเร็จแล้ว หยุดลูป
            }
          } catch (_) {
            // ลอง URL ถัดไปเงียบๆ ไม่รบกวนหน้าจอขาย
          }
        }
      } catch (e) {
        // Safe fail — ห้าม throw ขัดจังหวะ POS เด็ดขาด
        if (kDebugMode) {
          debugPrint('⚠️ [CashierFeed] Error: $e');
        }
      }
    }());
  }

  /// 🎧 เริ่มฟังการแจ้งเตือนเงินเข้าแบบ Real-time (SSE Stream) จาก Backend
  void startPaymentListener() {
    if (_isListeningPaymentStream) return;
    _isListeningPaymentStream = true;
    _runPaymentSseLoop();
  }

  /// ⏹️ หยุดฟังการแจ้งเตือน
  void stopPaymentListener() {
    _isListeningPaymentStream = false;
    _streamClient?.close();
    _streamClient = null;
  }

  void _runPaymentSseLoop() async {
    while (_isListeningPaymentStream) {
      bool connectedAny = false;
      for (final url in _targetUrls) {
        if (!_isListeningPaymentStream) break;
        final sseUrl = url.replaceAll('/update', '/stream');
        try {
          _streamClient?.close();
          _streamClient = http.Client();
          final request = http.Request('GET', Uri.parse(sseUrl));
          request.headers['Accept'] = 'text/event-stream';
          request.headers['Cache-Control'] = 'no-cache';

          final response = await _streamClient!.send(request).timeout(const Duration(seconds: 15));
          if (response.statusCode == 200) {
            connectedAny = true;
            debugPrint('📡 [CashierFeed] Connected to SSE Payment Stream at $sseUrl');

            await response.stream
                .transform(utf8.decoder)
                .transform(const LineSplitter())
                .forEach((line) {
              if (line.startsWith('data: ')) {
                final jsonStr = line.substring(6).trim();
                if (jsonStr.isNotEmpty) {
                  try {
                    final data = jsonDecode(jsonStr) as Map<String, dynamic>;
                    final event = data['event']?.toString() ?? '';
                    if (event == 'PAYMENT_RECEIVED') {
                      final double amount = (data['amount'] as num?)?.toDouble() ?? 0.0;
                      final String sourceLabel = data['sourceLabel']?.toString() ?? 'ระบบรับเงิน';
                      final String? rawText = data['text']?.toString();

                      debugPrint('💰 [CashierFeed] Real-time Payment Received: $amount THB ($sourceLabel)');

                      // 1. กระจายสัญญาณให้ผู้ฟังในแอป (เช่น หน้าคิดเงิน)
                      _paymentEventsController.add(data);

                      // 2. ส่งเสียงพูดผ่านลำโพงคอมพิวเตอร์
                      PaymentVoiceService().speakPaymentReceived(amount);

                      // 3. แสดงแบนเนอร์สีเขียวแจ้งเตือนบนหน้าจอคอม
                      AlertService.showPaymentNotification(
                        amount: amount,
                        sourceLabel: sourceLabel,
                        rawText: rawText,
                      );
                    }
                  } catch (e) {
                    debugPrint('⚠️ [CashierFeed] Parse SSE error: $e');
                  }
                }
              }
            });
          }
        } catch (_) {
          // Stream disconnected or connection failed - retry next URL
        }
        if (connectedAny) break;
      }

      // หน่วงเวลา 3 วินาทีก่อนพยายามเชื่อมต่อใหม่ (Auto-reconnect)
      await Future.delayed(const Duration(seconds: 3));
    }
  }
}

