import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../services/verification_service.dart';
import '../db_config.dart';
import '../env_config.dart';
import '../middlewares/internal_service_auth_middleware.dart';
import '../middlewares/ip_rate_limiter.dart';
import '../middlewares/jwt_middleware.dart';
import '../middlewares/role_middleware.dart';
import 'cashier_feed_controller.dart';

class PaymentWebhookAuth {
  const PaymentWebhookAuth._();

  static String _readHeader(Map<String, String> headers, String targetKey) {
    final lower = targetKey.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) {
        return entry.value.trim();
      }
    }
    return '';
  }

  static bool isAuthorized({
    required Map<String, String> headers,
    required String primarySecret,
    required String legacySecret,
  }) {
    final primary = primarySecret.trim();
    final legacy = legacySecret.trim();
    // Fail-closed: reject webhook requests whenever no secret is configured.
    if (primary.isEmpty && legacy.isEmpty) return false;

    var supplied = _readHeader(headers, 'x-payment-webhook-key');
    if (supplied.isEmpty) {
      supplied = _readHeader(headers, 'x-payment-secret');
    }
    if (supplied.isEmpty) return false;

    if (primary.isNotEmpty &&
        InternalServiceAuth.constantTimeEquals(supplied, primary)) {
      return true;
    }
    if (legacy.isNotEmpty &&
        InternalServiceAuth.constantTimeEquals(supplied, legacy)) {
      return true;
    }
    return false;
  }
}

class PaymentController {
  final VerificationService _verifier = VerificationService();

  Router get router {
    final router = Router();
    final webhookLimiter = ipRateLimitMiddleware(
      maxRequests: 60,
      window: const Duration(minutes: 1),
    );
    final adminKeyGuard = Pipeline()
        .addMiddleware(jwtMiddleware())
        .addMiddleware(requireRoles({'admin', 'owner'}));
    final verifySlipGuard = Pipeline()
        .addMiddleware(jwtMiddleware())
        .addMiddleware(requireRoles({'admin', 'owner', 'manager', 'cashier', 'driver'}));
    router.post('/verify-slip', verifySlipGuard.addHandler(_handleVerifySlip));
    router.post('/webhook', webhookLimiter(_handlePaymentWebhook));
    router.get('/webhook-key', adminKeyGuard.addHandler(_handleGetWebhookKey));
    return router;
  }

  Future<Response> _handleGetWebhookKey(Request request) async {
    final primaryKey = (EnvConfig()['PAYMENT_WEBHOOK_SECRET'] ?? '').trim();
    return Response.ok(
      jsonEncode({
        'status': 'ok',
        'configured': primaryKey.isNotEmpty,
        'webhookKey': primaryKey,
      }),
      headers: {
        'Content-Type': 'application/json',
        'Cache-Control': 'private, no-store',
      },
    );
  }


  Future<Response> _handleVerifySlip(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? base64Image = body['image'];
      final double amount = double.tryParse(body['amount'].toString()) ?? 0.0;

      if (base64Image == null || base64Image.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'No image provided'}),
        );
      }

      // Call Service
      final result = await _verifier.verifySlip(
        fileBase64: base64Image,
        amount: amount,
      );

      // Check Mock Result
      if (result['status'] == 200) {
        final data = result['data'];
        // Simple validation: Check amount
        final slipAmount = double.tryParse(data['amount'].toString()) ?? 0.0;

        if ((slipAmount - amount).abs() < 0.01) {
          return Response.ok(
            jsonEncode({
              'success': true,
              'message': 'ตรวจสอบสลิปสำเร็จ',
              'data': data,
            }),
          );
        } else {
          return Response.ok(
            jsonEncode({
              'success': false,
              'message': 'ยอดเงินไม่ตรง (Slip: $slipAmount, Bill: $amount)',
            }),
          );
        }
      } else {
        return Response.internalServerError(
          body: jsonEncode({'error': 'Verification failed'}),
        );
      }
    } catch (e) {
      stderr.writeln('❌ [PaymentController] verify-slip error: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Verification error'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// In-memory cache ป้องกันการแจ้งเตือนยอดเงินซ้ำ (Deduplication sliding window 60s)
  static final Map<String, DateTime> _recentDeduplicationMap = {};

  /// 📲 รับสัญญาณ Webhook ยอดเงินเข้าจาก S-Link (ดักจากแอปธนาคาร: มั่งมี, แม่มณี, K SHOP, ถุงเงิน, ttb)
  Future<Response> _handlePaymentWebhook(Request request) async {
    try {
      final primaryKey = (EnvConfig()['PAYMENT_WEBHOOK_SECRET'] ?? '').trim();
      final legacyKey =
          (EnvConfig()['PAYMENT_WEBHOOK_LEGACY_SECRET'] ?? '').trim();
      if (!PaymentWebhookAuth.isAuthorized(
        headers: request.headers,
        primarySecret: primaryKey,
        legacySecret: legacyKey,
      )) {
        return Response.unauthorized(
          jsonEncode({'error': 'Invalid payment webhook key'}),
          headers: {
            'Content-Type': 'application/json',
            'Cache-Control': 'no-store',
          },
        );
      }
      final payload = await request.readAsString();
      if (payload.trim().isEmpty) {
        return Response.badRequest(body: jsonEncode({'error': 'Empty payload'}));
      }
      final body = jsonDecode(payload) as Map<String, dynamic>;

      final String rawSource = (body['source'] ?? body['bank'] ?? 'mungmee').toString().toLowerCase().trim();
      final String rawPackage = (body['packageName'] ?? '').toString().trim();
      final String title = (body['title'] ?? '').toString().trim();
      final String text = (body['text'] ?? body['raw_text'] ?? '').toString().trim();
      final String combinedText = '$title $text'.trim();
      final String lowerCombined = '$title $text $rawPackage $rawSource'.toLowerCase();

      // 🛑 0. กรองเฉพาะการแจ้งเตือนจาก LINE เท่านั้นตามคำสั่งพี่ติ: "ต้องการดักแค่ข้อความจากไลน์เลยบ๊อบ ง่ายดี ทุกธนาคารแจ้งเตือนผ่านไลน์ได้หมดแล้ว"
      final lowerPkg = rawPackage.toLowerCase();
      final lowerSrc = rawSource.toLowerCase();
      final isFromLine = lowerPkg.contains('line') || lowerSrc.contains('line');
      if (!isFromLine) {
        stdout.writeln('🛑 [PaymentController] Non-LINE notification skipped: [$rawPackage / $rawSource] $combinedText');
        return Response.ok(
          jsonEncode({
            'status': 'ignored',
            'reason': 'Only LINE payment notifications are accepted',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // 🛑 1. ป้องกัน Echo Loop / Self-Notification เด็ดขาด (ตัดวงจรที่ดักจับ Telegram หรือข้อความแจ้งเตือนของตัวเอง)
      if (_isEchoOrSelfAlert(rawPackage: rawPackage, combinedText: combinedText, lowerCombined: lowerCombined)) {
        stdout.writeln('🛑 [PaymentController] Echo loop / Self-notification skipped: [$rawPackage] $combinedText');
        return Response.ok(
          jsonEncode({
            'status': 'ignored',
            'reason': 'Echo loop or self-notification prevented',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // 🛑 2. กรองยอดเงินออก (Debit / Expense) เด็ดขาดตามคำสั่งพี่ติ: "ดักจับยอดเงินเข้าอย่างเดียวนะ ยอดเงินออกไม่ต้อง"
      if (_isOutgoingOrDebit(combinedText: combinedText, lowerCombined: lowerCombined)) {
        stdout.writeln('🛑 [PaymentController] Outgoing/Debit notification skipped: $combinedText');
        return Response.ok(
          jsonEncode({
            'status': 'ignored',
            'reason': 'Outgoing or debit transaction skipped (Income only)',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // 🛑 3. ตรวจสอบยืนยันว่าต้องเป็น "ยอดเงินเข้า" (Credit / Income) จริงๆ เท่านั้น
      if (!_isIncomingOrCredit(combinedText: combinedText, lowerCombined: lowerCombined, rawSource: rawSource)) {
        stdout.writeln('🛑 [PaymentController] Non-incoming transaction skipped: $combinedText');
        return Response.ok(
          jsonEncode({
            'status': 'ignored',
            'reason': 'Not an incoming payment notification',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // สกัดชื่อผู้ให้บริการ / ธนาคารที่อ่านเข้าใจง่าย
      String sourceLabel = 'แจ้งเตือนเงินเข้าบัญชี';
      if (rawSource.contains('kbank') || rawPackage.contains('kbank') || lowerCombined.contains('kbank') || lowerCombined.contains('k plus') || lowerCombined.contains('กสิกร')) {
        sourceLabel = 'KBank Live (กสิกร)';
      } else if (rawSource.contains('scb') || rawPackage.contains('scb') || lowerCombined.contains('scb') || lowerCombined.contains('ไทยพาณิชย์') || lowerCombined.contains('แม่มณี')) {
        sourceLabel = 'SCB Connect (ไทยพาณิชย์)';
      } else if (rawSource.contains('krungthai') || rawPackage.contains('krungthai') || lowerCombined.contains('krungthai') || lowerCombined.contains('connext') || lowerCombined.contains('กรุงไทย')) {
        sourceLabel = 'Krungthai Connext (กรุงไทย)';
      } else if (rawSource.contains('krungsri') || rawPackage.contains('krungsri') || lowerCombined.contains('krungsri') || lowerCombined.contains('simple') || lowerCombined.contains('มั่งมี')) {
        sourceLabel = 'Krungsri Simple (กรุงศรี)';
      } else if (rawSource.contains('ttb') || rawPackage.contains('ttb') || lowerCombined.contains('ttb') || lowerCombined.contains('tmb')) {
        sourceLabel = 'ttb connect';
      } else if (rawSource.contains('gsb') || rawPackage.contains('gsb') || lowerCombined.contains('gsb') || lowerCombined.contains('ออมสิน')) {
        sourceLabel = 'GSB Society (ออมสิน)';
      } else if (rawSource.contains('dungngern') || rawPackage.contains('dungngern') || rawSource.contains('paotung') || lowerCombined.contains('ถุงเงิน')) {
        sourceLabel = 'ถุงเงิน (กรุงไทย)';
      } else if (rawSource.contains('custom')) {
        sourceLabel = 'ระบบแจ้งเตือนร้านค้า';
      }

      // ดึงยอดเงิน (ถ้าส่ง amount มา หรือสกัดจาก Regex ในข้อความ)
      double amount = (body['amount'] as num?)?.toDouble() ?? 0.0;
      if (amount <= 0) {
        final reg = RegExp(r'(?:ยอดเงิน|ยอด|เงินเข้า|จำนวนเงิน|จำนวน|รับเงิน|ได้รับเงิน)?[:\s]*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)\s*(?:บาท|บ\.)?');
        final match = reg.firstMatch(combinedText);
        if (match != null) {
          final str = match.group(1)!.replaceAll(',', '');
          amount = double.tryParse(str) ?? 0.0;
        }
      }

      if (amount <= 0) {
        final fallbackReg = RegExp(r'([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)\s*(?:บาท|บ\.)');
        final fallbackMatch = fallbackReg.firstMatch(combinedText);
        if (fallbackMatch != null) {
          final str = fallbackMatch.group(1)!.replaceAll(',', '');
          amount = double.tryParse(str) ?? 0.0;
        }
      }

      if (amount <= 0.0) {
        stdout.writeln('⚠️ [PaymentController] Ignored webhook: Zero or unparseable amount ($amount)');
        return Response.ok(
          jsonEncode({
            'status': 'ignored',
            'reason': 'Zero or invalid payment amount',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // สกัดเลขที่บัญชีหรือแท็กท้ายบัญชีถ้ามี (เช่น XXX-1-84760-X -> 84760)
      String accountTag = '';
      final accMatch = RegExp(r'(?:[xX\d]{1,4}[-\s]?[xX\d]{1,5}[-\s]?([xX\d]{3,5})[-\s]?[xX\d]{1,2}|บัญชี\s*([xX\d\-]+))').firstMatch(combinedText);
      if (accMatch != null) {
        accountTag = (accMatch.group(1) ?? accMatch.group(2) ?? '').replaceAll('-', '').trim().toLowerCase();
      }

      // สกัดรหัสธนาคารสำหรับ Dedup Key (เพื่อไม่ให้เปลี่ยนชื่อแอปแล้วหลุดตัวกรอง)
      String bankCode = 'generic';
      if (lowerCombined.contains('krungsri') || lowerCombined.contains('กรุงศรี') || lowerCombined.contains('มั่งมี')) {
        bankCode = 'krungsri';
      } else if (lowerCombined.contains('kbank') || lowerCombined.contains('กสิกร')) {
        bankCode = 'kbank';
      } else if (lowerCombined.contains('scb') || lowerCombined.contains('ไทยพาณิชย์') || lowerCombined.contains('แม่มณี')) {
        bankCode = 'scb';
      } else if (lowerCombined.contains('krungthai') || lowerCombined.contains('กรุงไทย') || lowerCombined.contains('connext') || lowerCombined.contains('ถุงเงิน')) {
        bankCode = 'krungthai';
      } else if (lowerCombined.contains('ttb') || lowerCombined.contains('tmb')) {
        bankCode = 'ttb';
      } else if (lowerCombined.contains('gsb') || lowerCombined.contains('ออมสิน')) {
        bankCode = 'gsb';
      }

      final now = DateTime.now();

      // 🛑 4. ป้องกันการยิงซ้ำ (In-Memory Deduplication Window 60 วินาที)
      // ผูก Key ด้วย ธนาคาร + ยอดเงิน + เลขบัญชีท้าย (ตัด text.hashCode ทิ้ง 100% เพื่อป้องกันหลุดกรองจากข้อความยาวสั้นต่างกัน)
      final dedupKey = '$bankCode:${amount.toStringAsFixed(2)}${accountTag.isNotEmpty ? ':$accountTag' : ''}';
      final lastProcessed = _recentDeduplicationMap[dedupKey];
      if (lastProcessed != null && now.difference(lastProcessed).inSeconds < 60) {
        stdout.writeln('⚠️ [PaymentController] Duplicate payment skipped within 60s: $dedupKey');
        return Response.ok(
          jsonEncode({
            'status': 'ignored',
            'reason': 'Duplicate payment notification within 60 seconds',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }
      _recentDeduplicationMap[dedupKey] = now;
      // ล้าง Cache เก่าที่เกิน 5 นาทีเพื่อป้องกัน Memory รั่ว
      _recentDeduplicationMap.removeWhere((_, time) => now.difference(time).inMinutes > 5);

      final amountStr = (amount == amount.truncateToDouble())
          ? amount.toInt().toString()
          : amount.toStringAsFixed(2);

      // 1. กระจายสัญญาณ SSE ไปยัง POS Desktop ทุกเครื่องทันที!
      CashierFeedController.broadcastPaymentEvent({
        'event': 'PAYMENT_RECEIVED',
        'source': rawSource,
        'sourceLabel': sourceLabel,
        'amount': amount,
        'title': title,
        'text': text,
        'receivedAt': now.toIso8601String(),
      });

      // 2. บันทึกลงฐานข้อมูล MySQL (Audit Log)
      String clientIp = '';
      try {
        final connInfo = request.context['shelf.io.connection_info'] as HttpConnectionInfo?;
        if (connInfo != null) clientIp = connInfo.remoteAddress.address;
        if (clientIp.isEmpty) {
          clientIp = request.headers['x-forwarded-for'] ?? request.headers['x-real-ip'] ?? '';
        }

        final conn = await DbConfig().connection;
        await conn.execute(
          "INSERT INTO cashier_payment_confirm_logs (machineId, amount, deviceIp, source, status, createdAt) "
          "VALUES (1, :amount, :deviceIp, :source, 'RECEIVED', NOW())",
          {
            'amount': amount,
            'deviceIp': clientIp.isNotEmpty ? clientIp : null,
            'source': sourceLabel,
          },
        );
      } catch (dbErr) {
        stderr.writeln('⚠️ [PaymentController] DB error: $dbErr');
      }

      // 3. ส่งแจ้งเตือนเข้า Telegram กลุ่ม 'POS notfy'
      final timeFormatted = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
      final tgMessage =
          '💰 *เงินเข้าบัญชีร้านค้า!*\n'
          '🏦 *ช่องทาง:* $sourceLabel\n'
          '💵 *ยอดเงิน:* *$amountStr บาท*\n'
          '⏰ *เวลา:* $timeFormatted น.\n'
          '📝 *ข้อความ:* `${text.isNotEmpty ? text : title}`';
      _sendTelegramPaymentAlert(tgMessage);

      return Response.ok(
        jsonEncode({
          'status': 'ok',
          'message': 'Payment notification received and broadcasted',
          'amount': amount,
          'source': sourceLabel,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ [PaymentController] webhook error: $e');
      return Response.badRequest(
        body: jsonEncode({'error': 'Invalid webhook request'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// ส่งแจ้งเตือน Telegram บอท 'POS notfy'
  void _sendTelegramPaymentAlert(String message) {
    try {
      final token = EnvConfig().telegramNotifyToken;
      final chatId = EnvConfig().telegramNotifyChatId;
      if (token.isEmpty || chatId.isEmpty) return;

      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 4);
      final uri = Uri.parse('https://api.telegram.org/bot$token/sendMessage');

      client.postUrl(uri).then((req) {
        req.headers.set('Content-Type', 'application/json');
        req.add(utf8.encode(jsonEncode({
          'chat_id': chatId,
          'text': message,
          'parse_mode': 'Markdown',
        })));
        return req.close();
      }).then((resp) {
        client.close();
      }).catchError((err) {
        client.close();
        stderr.writeln('⚠️ [PaymentController/Telegram] Send failed: $err');
      });
    } catch (_) {}
  }

  /// 🛑 ตรวจสอบการวนลูป Echo Loop / Notification ของตัวเอง
  bool _isEchoOrSelfAlert({
    required String rawPackage,
    required String combinedText,
    required String lowerCombined,
  }) {
    // 1. ตรวจสอบ Package Name ของแอปแชท / โซเชียล
    final blacklistedPackages = [
      'org.telegram.messenger',
      'org.telegram.plus',
      'org.thunderdog.challegram',
      'telegram',
      'com.facebook.orca',
      'com.discord',
      'com.slack',
    ];

    final lowerPkg = rawPackage.toLowerCase();
    for (final bp in blacklistedPackages) {
      if (lowerPkg.contains(bp)) return true;
    }

    // 2. ตรวจสอบคำบ่งชี้ว่าเป็นข้อความที่บอท POS notify หรือระบบร้านเป็นคนส่งเอง
    final selfKeywords = [
      'pos notfy',
      'pos notify',
      'เงินเข้าบัญชีร้านค้า!',
      'ระบบแจ้งเตือนร้านค้า',
      'ช่องทาง:',
    ];

    for (final kw in selfKeywords) {
      if (lowerCombined.contains(kw)) return true;
    }

    return false;
  }

  /// 🛑 ตรวจสอบว่าเป็นรายการยอดเงินออก / โอนเงินออก / ชำระเงินหรือไม่ (Income only)
  bool _isOutgoingOrDebit({
    required String combinedText,
    required String lowerCombined,
  }) {
    final debitKeywords = [
      'โอนเงินสำเร็จ',
      'โอนเงินให้',
      'คุณได้โอนเงิน',
      'โอนไปยัง',
      'โอนให้',
      'โอนออก',
      'เงินออก',
      'หักบัญชี',
      'หักเงิน',
      'ถอนเงิน',
      'ชำระเงิน',
      'ชำระค่า',
      'จ่ายเงิน',
      'จ่ายบิล',
      'ซื้อสินค้า',
      'สแกนจ่าย',
      'ตัดเงิน',
      'ค่าธรรมเนียม',
    ];

    for (final kw in debitKeywords) {
      if (lowerCombined.contains(kw)) {
        return true;
      }
    }

    return false;
  }

  /// 🛑 ตรวจสอบว่าเป็นรายการยอดเงินเข้าบัญชีจริง
  bool _isIncomingOrCredit({
    required String combinedText,
    required String lowerCombined,
    required String rawSource,
  }) {
    // หากระบุว่าเป็นแอป Merchant ชัดเจน
    if (rawSource.contains('mungmee') ||
        rawSource.contains('maemanee') ||
        rawSource.contains('kshop') ||
        rawSource.contains('dungngern') ||
        rawSource.contains('smartshop')) {
      return true;
    }

    // ต้องมีคำยืนยันการรับเงินเข้า
    final creditKeywords = [
      'มีเงินเข้า',
      'เงินเข้า',
      'รับเงิน',
      'ได้รับเงิน',
      'โอนเข้า',
      'เงินโอนเข้า',
      'รับโอน',
      'ยอดเงินเข้า',
      'รับชำระ',
    ];

    for (final kw in creditKeywords) {
      if (lowerCombined.contains(kw)) {
        return true;
      }
    }

    return false;
  }
}


