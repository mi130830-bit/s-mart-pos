part of 'line_controller.dart';

extension _LinePushHandlers on LineController {

  // POST /api/v1/line/push-scenario
  // Body: { "lineUserId", "scenario", "orderId", "customerName", "grandTotal", "received", "debtAmount", "totalDebt", "points", "items": [...] }
  Future<Response> _handlePushScenario(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? lineUserId = body['lineUserId'];
      final int? scenario = body['scenario'];
      final String? orderIdStr = body['orderId'];

      if (lineUserId == null || scenario == null || orderIdStr == null) {
        return Response.badRequest(
          body: 'Missing lineUserId, scenario, or orderId',
        );
      }

      final String customerName = body['customerName'] ?? 'ลูกค้า';
      final double grandTotal =
          double.tryParse(body['grandTotal']?.toString() ?? '0') ?? 0.0;
      final double received =
          double.tryParse(body['received']?.toString() ?? '0') ?? 0.0;
      final double totalDebt =
          double.tryParse(body['totalDebt']?.toString() ?? '0') ?? 0.0;
      final int points =
          int.tryParse(body['pointsEarned']?.toString() ?? '0') ?? 0;
      final int frontStoreCount =
          int.tryParse(body['frontStoreItemsCount']?.toString() ?? '0') ??
          0; // ✅ Feature Front Store Item
      final List<dynamic> rawItems = body['items'] ?? [];

      // Generate Item List String
      final itemBuffer = StringBuffer();
      for (final item in rawItems) {
        final name = item['productName'] ?? '';
        final qtyStr = item['quantity']?.toString() ?? '0';
        final priceStr = item['price']?.toString() ?? '0';

        final qty = double.tryParse(qtyStr) ?? 0;
        final price = double.tryParse(priceStr) ?? 0;

        final qtyFmt = qty % 1 == 0
            ? qty.toInt().toString()
            : qty.toStringAsFixed(1);
        final priceFmt = LineController.formatCurrency(price);
        itemBuffer.writeln('  • $name x$qtyFmt (฿$priceFmt)');
      }

      final totalFmt = LineController.formatCurrency(grandTotal);

      // Check current points from DB
      int currentPoints = 0;
      try {
        final conn = await DbConfig().connection;
        final res = await conn.execute(
          '''SELECT COALESCE((SELECT SUM(points_earned - points_used) 
                       FROM point_ledger pl 
                       WHERE pl.customer_id = customer.id 
                         AND points_earned > points_used 
                         AND (expires_at IS NULL OR expires_at > NOW())), 0) as currentPoints
             FROM customer WHERE line_user_id = :uid''',
          {'uid': lineUserId},
        );
        if (res.numOfRows > 0) {
          currentPoints =
              int.tryParse(res.rows.first.colAt(0)?.toString() ?? '0') ?? 0;
        }
      } catch (_) {}

      final pointLine = points > 0
          ? '\n⭐ แต้มที่ได้รับ: +$points (รวมสะสม: $currentPoints คะแนน)'
          : '';

      String message = '';

      switch (scenario) {
        case 1:
          // Case 1: Cash Only (Thank you + Bill Summary) (Attach Receipt)
          message =
              '🧾 *ขอบคุณที่ใช้บริการครับ*\nคุณ $customerName\n\n'
              '🔖 ใบเสร็จเลขที่: #$orderIdStr\n'
              '─────────────────\n'
              '${itemBuffer.toString().trimRight()}\n'
              '─────────────────\n'
              '💰 ยอดสุทธิ: ฿$totalFmt'
              '$pointLine';
          break;
        case 2:
          // Case 2: Cash + Delivery — รายการสั่งซื้อ + ยอด (ไม่มีคำ "กำลังเตรียม" แล้ว)
          message =
              '🧾 *ได้รับรายการสั่งซื้อแล้วครับ*\nคุณ $customerName\n\n'
              '🔖 ใบเสร็จเลขที่: #$orderIdStr\n'
              '${frontStoreCount > 0 ? "📦 สินค้าซื้อหน้าร้าน: $frontStoreCount รายการ\n" : ""}'
              '─────────────────\n'
              '${itemBuffer.toString().trimRight()}\n'
              '─────────────────\n'
              '💰 ยอดสุทธิ: ฿$totalFmt (ชำระแล้ว)'
              '$pointLine';
          break;
        case 3:
          // Case 3: Credit Only (Thank you + Bill Summary + Remaining Debt) (Attach Delivery Note)
          final debtFmt = totalDebt <= 0 ? '0.00 (หมดหนี้แล้ว 🎉)' : LineController.formatCurrency(totalDebt);
          message =
              '📦 *รายการขายเงินเชื่อ*\nคุณ $customerName\n\n'
              '🔖 ใบส่งของเลขที่: #$orderIdStr\n'
              '─────────────────\n'
              '${itemBuffer.toString().trimRight()}\n'
              '─────────────────\n'
              'ยอดบิลนี้: ฿$totalFmt\n'
              '🚨 *หนี้รวมล่าสุด*: ฿$debtFmt'
              '$pointLine';
          break;
        case 4:
          // Case 4: Credit + Delivery — รายการ + ยอด + หนี้ (ไม่มีคำ "กำลังเตรียม" แล้ว)
          final debtFmt = totalDebt <= 0 ? '0.00 (หมดหนี้แล้ว 🎉)' : LineController.formatCurrency(totalDebt);
          message =
              '📦 *ได้รับรายการสั่งซื้อแล้วครับ (ลงบัญชี/COD)*\nคุณ $customerName\n\n'
              '🔖 ใบส่งของเลขที่: #$orderIdStr\n'
              '${frontStoreCount > 0 ? "📦 สินค้าซื้อหน้าร้าน: $frontStoreCount รายการ\n" : ""}'
              '─────────────────\n'
              '${itemBuffer.toString().trimRight()}\n'
              '─────────────────\n'
              'ยอดบิลนี้: ฿$totalFmt\n'
              '🚨 *หนี้รวมล่าสุด*: ฿$debtFmt'
              '$pointLine';
          break;
        case 21:
          // Scenario 21: Cash+Delivery — กำลังเตรียมสินค้า (ส่งโดย DeliveryIntegrationService หลังสร้าง Firestore Job)
          {
            final oid = int.tryParse(orderIdStr) ?? 0;
            String queueDetail = '';
            String trackingDetail = '';
            if (oid > 0) {
              try {
                final qInfo = await CustomerTrackingController.getQueueInfo(oid);
                final token = await CustomerTrackingController.issue(orderId: oid);
                final qNum = qInfo['queueNumber'] ?? 1;
                final ahead = qInfo['pendingAhead'] ?? 0;
                final aheadText = ahead > 0 ? ' (เหลืองานก่อนหน้า $ahead คิว)' : ' (คุณคือคิวถัดไป! 🎉)';
                queueDetail = '\n📋 ลำดับคิวจัดส่ง: คิวที่ $qNum$aheadText';
                if (token != null) {
                  final url = '${EnvConfig().publicUrl}/public/customer_tracking.html#$token';
                  trackingDetail = '\n─────────────────\n📱 ตรวจสอบสถานะคิวนับถอยหลังสด:\n$url';
                }
              } catch (e) {
                stderr.writeln('Queue info error for #$orderIdStr: $e');
              }
            }
            message =
                '⏳ *กำลังเตรียมสินค้าของท่านครับ*\n'
                '🔖 เลขที่: #$orderIdStr'
                '$queueDetail\n'
                '─────────────────\n'
                'เมื่อรถออกจากร้าน ท่านจะได้รับข้อความแจ้งเตือนอีกครั้งครับ 🚚'
                '$trackingDetail';
          }
          break;
        case 41:
          // Scenario 41: Credit+Delivery — กำลังเตรียมสินค้า COD (ส่งโดย DeliveryIntegrationService)
          {
            final oid = int.tryParse(orderIdStr) ?? 0;
            String queueDetail = '';
            String trackingDetail = '';
            if (oid > 0) {
              try {
                final qInfo = await CustomerTrackingController.getQueueInfo(oid);
                final token = await CustomerTrackingController.issue(orderId: oid);
                final qNum = qInfo['queueNumber'] ?? 1;
                final ahead = qInfo['pendingAhead'] ?? 0;
                final aheadText = ahead > 0 ? ' (เหลืองานก่อนหน้า $ahead คิว)' : ' (คุณคือคิวถัดไป! 🎉)';
                queueDetail = '\n📋 ลำดับคิวจัดส่ง: คิวที่ $qNum$aheadText';
                if (token != null) {
                  final url = '${EnvConfig().publicUrl}/public/customer_tracking.html#$token';
                  trackingDetail = '\n─────────────────\n📱 ตรวจสอบสถานะคิวนับถอยหลังสด:\n$url';
                }
              } catch (e) {
                stderr.writeln('Queue info error for #$orderIdStr: $e');
              }
            }
            message =
                '⏳ *กำลังเตรียมสินค้าของท่านครับ*\n'
                '🔖 เลขที่: #$orderIdStr'
                '$queueDetail\n'
                '─────────────────\n'
                'สินค้าจะถูกนำส่งพร้อมเก็บยอด *฿$totalFmt* ปลายทางครับ\n'
                'เมื่อรถออกจากร้าน ท่านจะได้รับข้อความแจ้งเตือนอีกครั้งครับ 🚚'
                '$trackingDetail';
          }
          break;
        case 5:
          // Case 5: Debt Payment (Paid amount + Remaining debt + Thank you) (Attach Receipt)
          final paidFmt = LineController.formatCurrency(received);
          final remainingDebtFmt = totalDebt <= 0 ? '0.00 (หมดหนี้แล้ว 🎉)' : LineController.formatCurrency(totalDebt);
          message =
              '💰 *รับชำระเงินเรียบร้อย*\nคุณ $customerName\n\n'
              '🔖 อ้างอิงบิล/อ้างอิงรายจ่าย: #$orderIdStr\n'
              '─────────────────\n'
              '💵 ยอดชำระครั้งนี้: ฿$paidFmt\n'
              '📊 *ยอดค้างชำระคงเหลือ*: ฿$remainingDebtFmt\n'
              '─────────────────\n'
              'ขอบคุณที่ใช้บริการครับ 🙏';
          break;
        default:
          return Response.badRequest(body: 'Invalid scenario');
      }

      // Send Message first
      await _lineService.pushMessage(lineUserId, message);

      // We do NOT push the image here anymore.
      // The Flutter client will generate the image and call /api/v1/line/push-receipt-image
      // which will save the file and push the image message ONLY WHEN it's ready.

      stdout.writeln(
        '✅ Push Scenario $scenario Sent for Order #$orderIdStr to $lineUserId',
      );
      return Response.ok('Push Scenario $scenario Sent');
    } catch (e, stack) {
      stderr.writeln('Push Scenario Error: $e');
      stderr.writeln(stack);
      return Response.internalServerError(body: 'Failed to push scenario');
    }
  }

  // POST /api/v1/line/push-receipt-image
  // Body: { "lineUserId": "...", "orderId": "...", "image": "<base64>" }
  Future<Response> _handlePushReceiptImage(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? lineUserId = body['lineUserId'];
      final String? orderId = body['orderId'];
      final String? base64Image = body['image'] ?? body['imageBase64'];

      if (lineUserId == null || orderId == null || base64Image == null) {
        return Response.badRequest(
          body: 'Missing lineUserId, orderId, or image',
        );
      }
      final safeOrderId = int.tryParse(orderId);
      if (safeOrderId == null || safeOrderId <= 0) {
        return Response.badRequest(body: 'Invalid orderId');
      }
      if (lineUserId.length > 100 || lineUserId.trim() != lineUserId) {
        return Response.badRequest(body: 'Invalid LINE recipient');
      }
      final filename = 'bill-$safeOrderId.png';
      final saved = await ImageStorageService.saveBase64Image(
        rawEncoded: base64Image,
        subDir: 'bills',
        fileName: filename,
        maxBytes: 6 * 1024 * 1024,
        maxEncodedLength: 8 * 1024 * 1024,
      );

      stdout.writeln(
        '✅ Saved Receipt Image: ${saved.file.path} (${saved.bytes.length} bytes)',
      );

      final String baseUrl = EnvConfig().publicUrl;
      final imageUrl = '$baseUrl${saved.relativeUrl}';
      stdout.writeln('📤 Image URL → $imageUrl');

      await _lineService.pushImage(lineUserId, imageUrl);

      // ✅ 4. Auto-cleanup old bills (older than 7 days)
      _cleanupOldBills(saved.file.parent);

      return Response.ok('Receipt Image Sent');
    } on ImageUploadException catch (e) {
      return Response(e.statusCode, body: e.message);
    } catch (e, stack) {
      stderr.writeln('Push Receipt Image Error: $e');
      stderr.writeln(stack);
      return Response.internalServerError(body: 'Failed to push receipt image');
    }
  }

  void _cleanupOldBills(Directory directory) {
    try {
      final now = DateTime.now();
      final files = directory.listSync().whereType<File>();
      int deletedCount = 0;
      for (final file in files) {
        final lastModified = file.lastModifiedSync();
        if (now.difference(lastModified).inDays >= 7) {
          file.deleteSync();
          deletedCount++;
        }
      }
      if (deletedCount > 0) {
        stdout.writeln('🧹 Cleaned up $deletedCount old bill images.');
      }
    } catch (e) {
      stderr.writeln('⚠️ Failed to clean up old bills: $e');
    }
  }

  // POST /api/v1/line/push-receipt
  Future<Response> _handlePushReceipt(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? lineUserId = body['lineUserId'];
      final String? orderIdStr = body['orderId'];

      if (lineUserId == null || orderIdStr == null) {
        return Response.badRequest(body: 'Missing lineUserId or orderId');
      }

      final conn = await DbConfig().connection;

      // ✅ Query ข้อมูลจาก DB จริง แทนการ parse จาก body (ป้องกัน amount=0.0)
      // 1. ดึงข้อมูล Order
      final orderRes = await conn.execute(
        'SELECT grandTotal FROM `order` WHERE id = :oid',
        {'oid': orderIdStr},
      );
      if (orderRes.numOfRows == 0) {
        return Response.notFound('Order not found');
      }
      final grandTotal =
          double.tryParse(orderRes.rows.first.colAt(0)?.toString() ?? '0') ??
          0.0;

      // 2. ดึงรายการสินค้า (Order Items)
      final itemsRes = await conn.execute(
        '''SELECT oi.productName, oi.quantity, oi.price, oi.total
           FROM orderitem oi
           WHERE oi.orderId = :oid''',
        {'oid': orderIdStr},
      );

      // 3. ดึงแต้มสะสมปัจจุบันของลูกค้า
      final pointsRes = await conn.execute(
        '''SELECT COALESCE((SELECT SUM(points_earned - points_used) 
                   FROM point_ledger pl 
                   WHERE pl.customer_id = c.id 
                     AND points_earned > points_used 
                     AND (expires_at IS NULL OR expires_at > NOW())), 0) as currentPoints
           FROM customer c
           JOIN `order` o ON o.customerId = c.id
           WHERE o.id = :oid''',
        {'oid': orderIdStr},
      );
      final currentPoints =
          int.tryParse(
            pointsRes.rows.firstOrNull?.colAt(0)?.toString() ?? '0',
          ) ??
          0;

      // สุดท้ายรับ points ที่ได้รับจาก request (ถ้าไม่มี คำนวณ fallback)
      final int earnedPoints =
          int.tryParse(body['points']?.toString() ?? '0') ?? 0;

      // 4. สร้างข้อความพร้อมรายการสินค้า
      final itemBuffer = StringBuffer();
      for (final row in itemsRes.rows) {
        final name = row.colAt(0) ?? '';
        final qty = row.colAt(1) ?? '';
        final price = double.tryParse(row.colAt(2)?.toString() ?? '0') ?? 0.0;
        final fmt = price % 1 == 0
            ? price.toInt().toString()
            : price.toStringAsFixed(2);
        itemBuffer.writeln('  • $name x$qty (฿$fmt)');
      }

      final totalFmt = grandTotal % 1 == 0
          ? grandTotal.toInt().toString()
          : grandTotal.toStringAsFixed(2);

      final pointLine = earnedPoints > 0
          ? '\n⭐ แต้มที่ได้รับ: +$earnedPoints (รวมสะสม: $currentPoints คะแนน)'
          : '';

      final message =
          '🧾 ขอบคุณที่ใช้บริการครับ\n\n'
          '🔖 ใบเสร็จเลขที่: #$orderIdStr\n'
          '─────────────────\n'
          '${itemBuffer.toString().trimRight()}\n'
          '─────────────────\n'
          '💰 ยอดสุทธิ: ฿$totalFmt'
          '$pointLine';

      await _lineService.pushMessage(lineUserId, message);

      stdout.writeln('✅ Push Receipt Sent for Order #$orderIdStr');
      return Response.ok('Push Sent');
    } catch (e) {
      stderr.writeln('Push Receipt Error: $e');
      return Response.internalServerError(body: 'Failed to push receipt');
    }
  }

  // POST /api/v1/line/push-image
  Future<Response> _handlePushImage(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? lineUserId = body['lineUserId'];
      final String? filename = body['filename'];
      // Ideally, pass the public base URL from env or request
      // For now, assume ngrok or public IP is set in .env or Settings
      // Fallback to a placeholder if not set, but Line won't load localhost.
      String baseUrl = EnvConfig().publicUrl;

      // If client sends full URL, use it. If filename, construct it.
      String imageUrl;
      if (filename != null &&
          (filename.startsWith('http') || filename.startsWith('https'))) {
        imageUrl = filename;
      } else if (filename != null) {
        imageUrl = '$baseUrl/public/bills/$filename';
      } else {
        return Response.badRequest(body: 'Missing filename');
      }

      if (lineUserId == null) {
        return Response.badRequest(body: 'Missing lineUserId');
      }

      await _lineService.pushImage(lineUserId, imageUrl);
      return Response.ok('Push Image Sent');
    } catch (e) {
      stderr.writeln('Push Image Error: $e');
      return Response.internalServerError(body: 'Failed to push image');
    }
  }

  // POST /api/v1/line/push-message
  Future<Response> _handlePushMessage(Request request) async {
    try {
      final payload = await request.readAsString();
      final body = jsonDecode(payload);

      final String? lineUserId = body['lineUserId'];
      final String? message = body['message'];

      if (lineUserId == null || message == null) {
        return Response.badRequest(body: 'Missing lineUserId or message');
      }

      await _lineService.pushMessage(lineUserId, message);
      return Response.ok('Push Sent');
    } catch (e) {
      stderr.writeln('Push Message Error: $e');
      return Response.internalServerError(body: 'Failed to push message');
    }
  }
}
