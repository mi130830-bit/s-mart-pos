import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';
import 'package:http/http.dart' as http;
import '../../services/firebase_service.dart';
import '../../services/telegram_service.dart';
import '../../services/mysql_service.dart';
import '../../services/settings_service.dart';
import '../../models/customer.dart';
import '../../models/order_item.dart';
import '../../repositories/delivery_history_repository.dart';
import '../logger_service.dart';
import 'delivery_distance_service.dart';
import 'delivery_cleanup_service.dart';

class DeliveryIntegrationService {
  final MySQLService _dbService;
  final FirebaseService _firebaseService;
  final TelegramService _telegramService = TelegramService();

  late final DeliveryDistanceService _distanceService;
  late final DeliveryCleanupService _cleanupService;

  /// Static callback — ถูก set อัตโนมัติเมื่อ DeliveryIntegrationService ถูกสร้าง
  /// ให้ DebtorRepository เรียกได้โดยไม่ต้อง import DeliveryIntegrationService โดยตรง
  /// เพราะ debtor_repository.dart เป็น part file ที่ไม่รู้จัก service layer
  static Future<void> Function(int orderId)? onOrderPaymentChanged;

  DeliveryIntegrationService(this._dbService, this._firebaseService) {
    _distanceService = DeliveryDistanceService();
    _cleanupService =
        DeliveryCleanupService(_dbService, _firebaseService, _distanceService);
    _cleanupService.startAutoCleanupTimer();
    // Self-register callback so DebtorRepository can call this without direct import
    DeliveryIntegrationService.onOrderPaymentChanged = syncOrderPaymentToCloudJob;
  }

  void dispose() {
    _cleanupService.dispose();
  }

  /// Fetch Active (Pending/Shipping/Accepted/Enroute) Jobs from MySQL directly
  Future<List<Map<String, dynamic>>> fetchActiveDeliveryJobs() async {
    try {
      await _cleanupService.cleanupExpiredPickupJobs();
      final res = await _dbService.query('''
        SELECT dj.*, o.grandTotal, o.received, o.changeAmount, o.paymentMethod,
               o.deliveryType, o.note AS orderNote, o.customerId,
               COALESCE(NULLIF(CONCAT_WS(' ', NULLIF(c.firstName,''), NULLIF(c.lastName,'')), ''), c.firstName, 'ลูกค้าทั่วไป') AS customerName,
               c.phone AS customerPhone,
               COALESCE(NULLIF(o.shippingAddress,''), c.address, '') AS customerAddress,
               c.gpsLocation AS customerGps
        FROM delivery_jobs dj
        LEFT JOIN `order` o ON o.id = dj.orderId
        LEFT JOIN customer c ON c.id = o.customerId
        WHERE dj.status IN ('PENDING', 'SHIPPING', 'ACCEPTED', 'ENROUTE')
        ORDER BY dj.createdAt DESC LIMIT 200
      ''');

      return res.map((r) {
        final oid = int.tryParse(r['orderId']?.toString() ?? '0') ?? 0;
        final fid = r['firebaseJobId']?.toString().trim() ?? '';
        final jobId = fid.isNotEmpty ? fid : oid.toString();
        final grandTotal = double.tryParse(r['grandTotal']?.toString() ?? '') ??
            double.tryParse(r['totalAmountOverride']?.toString() ?? '0') ??
            0.0;
        final received = double.tryParse(r['received']?.toString() ?? '0') ?? 0.0;
        final change = double.tryParse(r['changeAmount']?.toString() ?? '0') ?? 0.0;
        final collected = (received - change).clamp(0.0, grandTotal);
        final outstanding = oid > 0 && r['grandTotal'] != null
            ? (grandTotal - collected).clamp(0.0, grandTotal)
            : grandTotal;

        String driverName = '';
        String vehiclePlate = '';
        try {
          final rawTeam = r['deliveryTeamJson']?.toString() ?? '';
          if (rawTeam.isNotEmpty) {
            final team = jsonDecode(rawTeam) as List;
            final drivers = <String>[];
            for (final m in team) {
              if (m is! Map) continue;
              final t = (m['type']?.toString() ?? '').toLowerCase();
              final n = (m['name']?.toString() ?? '').trim();
              final p = (m['licensePlate'] ?? m['vehicle_plate'] ?? '').toString().trim();
              if (t == 'car' || t == 'vehicle') {
                if (vehiclePlate.isEmpty) vehiclePlate = (p.isNotEmpty ? p : n).toUpperCase();
              } else if (n.isNotEmpty) {
                drivers.add(n);
              }
            }
            driverName = drivers.join(', ');
          }
          if (vehiclePlate.isEmpty) {
            final rawV = r['vehicleIdsJson']?.toString() ?? '';
            if (rawV.isNotEmpty) {
              final vList = jsonDecode(rawV) as List;
              if (vList.isNotEmpty) vehiclePlate = vList.first.toString().toUpperCase();
            }
          }
        } catch (_) {}

        final custName = (r['customerNameOverride']?.toString().trim().isNotEmpty == true)
            ? r['customerNameOverride']!.toString().trim()
            : (r['customerName']?.toString() ?? 'ลูกค้าทั่วไป');
        final custPhone = (r['customerPhoneOverride']?.toString().trim().isNotEmpty == true)
            ? r['customerPhoneOverride']!.toString().trim()
            : (r['customerPhone']?.toString() ?? '');
        final custAddr = (r['customerAddressOverride']?.toString().trim().isNotEmpty == true)
            ? r['customerAddressOverride']!.toString().trim()
            : (r['customerAddress']?.toString() ?? '');
        final gps = (r['customerGpsOverride']?.toString().trim().isNotEmpty == true)
            ? r['customerGpsOverride']!.toString().trim()
            : (r['customerGps']?.toString().trim() ?? '');
        String locUrl = '';
        if (gps.contains(',')) {
          locUrl = 'https://maps.google.com/?q=$gps';
        }
        final djNote = r['note']?.toString() ?? '';
        final ordNote = r['orderNote']?.toString() ?? '';

        return <String, dynamic>{
          'id': jobId,
          'localOrderId': oid,
          'status': (r['status']?.toString() ?? 'PENDING').toLowerCase(),
          'job_type': r['jobType']?.toString() ?? r['deliveryType']?.toString() ?? 'delivery',
          'customer': {
            'name': custName,
            'phoneNumber': custPhone,
            'address': custAddr,
          },
          'created_at': r['createdAt']?.toString() ?? '',
          'destination_location': locUrl,
          'price': outstanding,
          'driverName': driverName,
          'vehiclePlate': vehiclePlate,
          'details': djNote.isNotEmpty ? djNote : ordNote,
          'note': djNote.isNotEmpty ? djNote : ordNote,
        };
      }).toList();
    } catch (e) {
      LoggerService.error('DeliveryIntegration', 'fetchActiveDeliveryJobs SQL error', e);
      return [];
    }
  }

  /// Public method ให้ UI เรียก Sync ได้จากหน้ารายงาน
  Future<void> syncNow() async {
    LoggerService.info(
        'DeliveryIntegration', 'Manual Sync triggered from UI (SQL Mode)...');
    try {
      await _cleanupService.cleanupExpiredPickupJobs();
      await _cleanupService.cleanupArchivableJobs();

      final repo = DeliveryHistoryRepository(db: _dbService);
      final settings = SettingsService();
      final coordsFilled = await repo.backfillDestinationCoords();
      if (coordsFilled > 0) {
        LoggerService.info('DeliveryIntegration',
            'Coordinates filled for $coordsFilled records.');
      }
      final shopLat = settings.shopLatitude;
      final shopLng = settings.shopLongitude;
      if (shopLat != 0.0 && shopLng != 0.0) {
        final distFilled = await repo.backfillDistanceAndFuel(
          shopLat: shopLat,
          shopLng: shopLng,
          calcRoadDistance: _distanceService.getRoadDistanceRoundTrip,
        );
        if (distFilled > 0) {
          LoggerService.info('DeliveryIntegration',
              'Distance/fuel recalculated for $distFilled records.');
        }
      }
      LoggerService.info('DeliveryIntegration', 'Manual Sync complete.');
    } catch (e) {
      LoggerService.error('DeliveryIntegration', 'Sync encountered errors', e);
    }
  }

  Future<({String details, List<Map<String, dynamic>> itemsPayload})>
      _prepareJobItemsAndDetails(
    List<OrderItem> items, {
    String? headerNote,
  }) async {
    final bool filterEnabled = SettingsService().enableWarehouseAutoTag;
    List<OrderItem> jobItems = items;

    if (filterEnabled) {
      Set<int> warehouseProductIds = {};
      try {
        final pIds = items.map((i) => i.productId).toList();
        if (pIds.isNotEmpty) {
          final res = await _dbService.query(
              'SELECT id FROM product WHERE id IN (${pIds.join(',')}) AND isWarehouseItem = 1');
          warehouseProductIds =
              res.map((r) => int.parse(r['id'].toString())).toSet();
        }
      } catch (_) {
        warehouseProductIds = items
            .where((i) => i.product?.isWarehouseItem == true)
            .map((i) => i.productId)
            .toSet();
      }
      final warehouseItems =
          items.where((i) => warehouseProductIds.contains(i.productId)).toList();
      if (warehouseItems.isNotEmpty) {
        jobItems = warehouseItems
            .map((i) => i.product != null
                ? i.copyWith(product: i.product!.copyWith(isWarehouseItem: true))
                : i)
            .toList();
      }
    }

    String details = jobItems.map((i) {
      String txt =
          '${i.productName} x${i.quantity}${i.comment.isNotEmpty ? " (${i.comment})" : ""}';
      if (i.product?.shelfLocation != null && i.product!.shelfLocation!.isNotEmpty) {
        txt += ' [เก็บ: ${i.product!.shelfLocation}]';
      }
      return txt.trim();
    }).join('\n');

    if (filterEnabled && jobItems.length < items.length) {
      details += '\n📦 มีของหน้าร้าน ${items.length - jobItems.length} จำนวนรายการ';
    }
    if (headerNote != null && headerNote.isNotEmpty) {
      details = '$headerNote\n━━━━━━━━━━━━━━━━━━\n$details';
    }

    final itemsPayload = jobItems
        .map((item) => {
              'name': item.productName,
              'qty': item.quantity.toDouble(),
              'price': item.price.toDouble(),
              'total': item.total.toDouble(),
              'location': item.product?.shelfLocation ?? '',
              'is_warehouse': item.product?.isWarehouseItem ?? false,
            })
        .toList();

    return (details: details, itemsPayload: itemsPayload);
  }

  Future<void> createDeliveryJob({
    required int orderId,
    required Customer customer,
    required List<OrderItem> items,
    required double grandTotal,
    double vatAmount = 0.0,
    bool isManual = false,
    String? note,
    Uint8List? billPdfData,
    String jobType = 'delivery',
    String paymentMethod = 'cash',
    int? palletOutQty,
    String? palletType,
  }) async {
    try {
      final bool isPickup = jobType == 'pickup' || jobType == 'customer_pickup';
      final String jobId = orderId.toString();
      final prepared = await _prepareJobItemsAndDetails(items, headerNote: note);
      final itemsJson = jsonEncode(prepared.itemsPayload);

      await _dbService.execute('''
        INSERT INTO delivery_jobs (
          orderId, firebaseJobId, status, jobType, note,
          palletOutQty, palletType, itemsJson, totalAmountOverride, paymentMethodOverride
        ) VALUES (
          :oid, :fid, 'PENDING', :type, :note,
          :pQty, :pType, :items, :total, :pay
        )
        ON DUPLICATE KEY UPDATE
          firebaseJobId = VALUES(firebaseJobId),
          status = 'PENDING',
          jobType = VALUES(jobType),
          note = VALUES(note),
          palletOutQty = VALUES(palletOutQty),
          palletType = VALUES(palletType),
          itemsJson = VALUES(itemsJson),
          totalAmountOverride = VALUES(totalAmountOverride),
          paymentMethodOverride = VALUES(paymentMethodOverride)
      ''', {
        'oid': orderId,
        'fid': jobId,
        'type': jobType,
        'note': prepared.details,
        'pQty': palletOutQty ?? 0,
        'pType': palletType,
        'items': itemsJson,
        'total': grandTotal,
        'pay': paymentMethod,
      });

      // Notify Telegram
      try {
        if (await _telegramService
            .shouldNotify(TelegramService.keyNotifyDelivery)) {
          final title = isPickup
              ? '🛍️ *ลูกค้าเข้ารับเอง (Pickup)*'
              : '🚚 *มีงานจัดส่งใหม่*';
          String msg = '$title ${isManual ? "(Manual)" : ""}\n'
              '━━━━━━━━━━━━━━━━━━\n'
              '🧾 *เลขที่บิล:* #$orderId\n'
              '👤 *ลูกค้า:* ${customer.name}\n'
              '📍 *ที่อยู่:* ${customer.shippingAddress ?? customer.address ?? "-"}\n'
              '💰 *ยอดเงิน:* ${grandTotal.toStringAsFixed(2)} บาท\n';
          if (note != null) msg += '📝 *หมายเหตุ:* $note\n';
          msg += '━━━━━━━━━━━━━━━━━━';
          _telegramService.sendMessage(msg);
        }
      } catch (e) {
        LoggerService.error('DeliveryIntegration', 'Telegram Notify Error', e);
      }

      // [New] ส่ง LINE "กำลังเตรียมสินค้า" (Scenario 21 สำหรับ Cash, 41 สำหรับ Credit)
      try {
        if (customer.id > 0 &&
            customer.lineUserId != null &&
            customer.lineUserId!.isNotEmpty) {
          final urlStr = SettingsService().apiUrl;
          final url = Uri.parse('$urlStr/line-internal/push-scenario');
          final int lineScenario =
              paymentMethod.toLowerCase() == 'credit' ? 41 : 21;
          final payload = {
            'lineUserId': customer.lineUserId,
            'orderId': orderId.toString(),
            'scenario': lineScenario,
            'customerName': customer.name,
            'grandTotal': grandTotal,
          };
          await http
              .post(
                url,
                headers: SettingsService().internalApiHeaders,
                body: jsonEncode(payload),
              )
              .timeout(const Duration(seconds: 5));
          LoggerService.info('DeliveryIntegration',
              '✅ Sent Line Preparing Message (Scenario $lineScenario) for #$orderId');
        }
      } catch (e) {
        LoggerService.error(
            'DeliveryIntegration', 'Failed to send Preparing Line Msg', e);
      }

      if (billPdfData != null) {
        _uploadBillImageInBackground(jobId, orderId, billPdfData);
      }
    } catch (e) {
      LoggerService.error(
          'DeliveryIntegration', 'Error creating delivery job', e);
      if (isManual) rethrow;
    }
  }

  /// อัปเดตรายการสินค้าของบิลจัดส่ง (กรณีมีการแก้ไขบิล)
  Future<void> updateDeliveryJobItems({
    required int orderId,
    required List<OrderItem> items,
    required double grandTotal,
    String? oldStatus,
    double oldGrandTotal = 0.0,
    double oldReceived = 0.0,
    double? newOutstanding,
  }) async {
    try {
      final existsRes = await _dbService.query(
          'SELECT orderId FROM delivery_jobs WHERE orderId = :oid',
          {'oid': orderId});
      if (existsRes.isEmpty) return;

      final bool wasFullyPaid = oldGrandTotal - oldReceived <= 0.001;
      final bool isPaidToUnpaid = wasFullyPaid && (newOutstanding ?? 0) > 0.001;
      final header = isPaidToUnpaid
          ? '⚠️ จ่ายแล้วบางส่วน! เก็บเงินปลายทางเพิ่มเฉพาะส่วนต่าง: ฿${newOutstanding!.toStringAsFixed(2)}'
          : '⚠️ มีการแก้ไขรายการสินค้า!';
      final prepared = await _prepareJobItemsAndDetails(items, headerNote: header);

      await _dbService.execute('''
        UPDATE delivery_jobs
        SET note = :note,
            itemsJson = :items,
            totalAmountOverride = :price,
            paymentMethodOverride = COALESCE(:payMethod, paymentMethodOverride)
        WHERE orderId = :oid
      ''', {
        'note': prepared.details,
        'items': jsonEncode(prepared.itemsPayload),
        'price': isPaidToUnpaid ? newOutstanding : grandTotal,
        'payMethod': isPaidToUnpaid ? 'credit' : null,
        'oid': orderId,
      });

      LoggerService.info('DeliveryIntegration',
          '✅ Updated SQL delivery_jobs for Order #$orderId');

      try {
        if (await _telegramService
            .shouldNotify(TelegramService.keyNotifyDelivery)) {
          String msg = '⚠️ *มีการแก้ไขรายการบิลจัดส่ง*\n'
              '━━━━━━━━━━━━━━━━━━\n'
              '🧾 *เลขที่บิล:* #$orderId\n'
              '💰 *ยอดเงินใหม่:* ${grandTotal.toStringAsFixed(2)} บาท\n'
              '━━━━━━━━━━━━━━━━━━\n'
              'แอปคนขับอัปเดตข้อมูลจาก SQL อัตโนมัติแล้ว';
          _telegramService.sendMessage(msg);
        }
      } catch (e) {
        LoggerService.error(
            'DeliveryIntegration', 'Telegram Notify Edit Error', e);
      }
    } catch (e) {
      LoggerService.error(
          'DeliveryIntegration', 'Error updating delivery job items', e);
    }
  }

  /// อัปเดตสถานะชำระเงินลง MySQL `delivery_jobs` ทันทีที่มีการรับชำระหนี้
  /// เพื่อให้ S-Link คนขับเห็นสถานะถูกต้อง Real-time จาก SQL
  Future<void> syncOrderPaymentToCloudJob(int orderId) async {
    try {
      final jobRes = await _dbService.query(
        "SELECT orderId FROM delivery_jobs WHERE orderId = :oid AND status IN ('PENDING', 'SHIPPING', 'ACCEPTED', 'ENROUTE')",
        {'oid': orderId},
      );
      if (jobRes.isEmpty) return;

      final orderRes = await _dbService.query(
        'SELECT customerId, grandTotal, received, paymentMethod, note FROM `order` WHERE id = :id',
        {'id': orderId},
      );
      if (orderRes.isEmpty) return;

      final orderData = orderRes.first;
      final double grandTotal = double.tryParse(orderData['grandTotal'].toString()) ?? 0.0;
      final double received = double.tryParse(orderData['received'].toString()) ?? 0.0;
      final double outstanding = (grandTotal - received).clamp(0.0, grandTotal);
      final bool isFullyPaid = outstanding <= 0.01;
      final bool isPartiallyPaid = received > 0.01 && !isFullyPaid;

      final String payMethod = isFullyPaid ? 'paid' : 'credit';
      final double targetPrice = isFullyPaid ? 0.0 : (isPartiallyPaid ? outstanding : grandTotal);
      final String detailText = isFullyPaid
          ? '🟢 จัดส่งถึงที่ - ชำระเงินแล้ว (ไม่ต้องเก็บเงิน)'
          : (isPartiallyPaid
              ? '⚠️ ชำระแล้วบางส่วน! รอเก็บปลายทางคงเหลือ: ฿${outstanding.toStringAsFixed(2)}'
              : '📝 จัดส่งถึงที่ - ลูกค้าลงบัญชี/เก็บปลายทาง (ยอด ฿${grandTotal.toStringAsFixed(2)})');

      await _dbService.execute('''
        UPDATE delivery_jobs
        SET paymentMethodOverride = :payMethod,
            totalAmountOverride = :price,
            note = :note
        WHERE orderId = :oid
      ''', {
        'payMethod': payMethod,
        'price': targetPrice,
        'note': detailText,
        'oid': orderId,
      });

      LoggerService.info('DeliveryIntegration',
          '✅ SQL delivery_jobs updated (payment sync) for Order #$orderId ($payMethod / ฿$targetPrice)');
    } catch (e) {
      LoggerService.error('DeliveryIntegration',
          'Error syncing payment status to SQL for Order #$orderId', e);
    }
  }

  Future<void> _uploadBillImageInBackground(
      String jobId, int orderId, Uint8List pdfData) async {
    if (pdfData.isEmpty) return;

    LoggerService.info(
        'DeliveryIntegration', 'Processing bill image for Job $jobId...');

    try {
      await Future.delayed(const Duration(seconds: 1));

      // Rasterize PDF to PNG
      await for (var page in Printing.raster(pdfData, pages: [0], dpi: 72)) {
        final pngBytes = await page.toPng();

        // Save to Local Backend Folder
        final filename = 'bill_$orderId.png';
        final basePath = SettingsService().billsBasePath;
        final savePath = '$basePath/$filename';

        final file = File(savePath);
        if (!await file.parent.exists()) {
          await file.parent.create(recursive: true);
        }
        await file.writeAsBytes(pngBytes);
        LoggerService.info('DeliveryIntegration', 'Saved locally: $savePath');
        LoggerService.info('DeliveryIntegration',
            'Saved Delivery Note locally, skipping Line image push for Stage 1.');

        break;
      }
    } catch (e) {
      LoggerService.error('DeliveryIntegration', 'Error processing bill', e);
    }
  }
}
