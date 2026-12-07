import 'dart:convert';
import 'order_point_usage_service.dart';
import 'payment_totals_service.dart';
import 'price_calculation_service.dart';
import 'returns_audit_snapshot.dart';
import 'linked_return_guard.dart';
import 'package:flutter/foundation.dart';

// Services
// Services
import '../mysql_service.dart';
//import '../firebase_service.dart';
import '../notification_service.dart';
// Repositories
import '../../repositories/stock_repository.dart';
import '../../repositories/pre_order_repository.dart';
import '../../repositories/debtor_repository.dart'; // Added
import '../../repositories/customer_repository.dart'; // Added
import 'package:decimal/decimal.dart'; // Added
import 'package:uuid/uuid.dart';

// Models
import '../../models/order_item.dart';
import '../../models/customer.dart';
import '../../models/member_tier.dart';
import '../../models/payment_record.dart';
import '../../models/delivery_type.dart';
import '../../models/promotion.dart'; // Added
import '../settings_service.dart'; // Added
import '../idempotency_payload.dart';
import 'coupon_eligibility_rules.dart';
import 'loyalty_award_rules.dart';
import 'dual_entity_cart_splitter.dart';

part 'order_processing_helpers_part.dart';

class OrderProcessingService {
  final MySQLService _dbService;
  final StockRepository _stockRepo;
  final DebtorRepository _debtorRepo;
  final CustomerRepository _customerRepo;
  final NotificationService _notificationService;
  final SettingsService _settings;

  OrderProcessingService({
    MySQLService? dbService,
    StockRepository? stockRepo,
    DebtorRepository? debtorRepo,
    CustomerRepository? customerRepo,
    NotificationService? notificationService,
    SettingsService? settings,
  })  : _dbService = dbService ?? MySQLService(),
        _stockRepo = stockRepo ?? StockRepository(),
        _debtorRepo = debtorRepo ?? DebtorRepository(),
        _customerRepo =
            customerRepo ?? CustomerRepository(dbService: dbService),
        _notificationService = notificationService ?? NotificationService(),
        _settings = settings ?? SettingsService();

  Future<int> processOrder({
    String? idempotencyKey,
    required List<OrderItem> cart,
    required Customer? currentCustomer,
    required List<PaymentRecord> payments,
    required double total,
    required double discountAmount,
    required double grandTotal,
    DeliveryType deliveryType = DeliveryType.none,
    Uint8List? billPdfData,
    int? userId,
    String? note,
    int pointsUsed = 0, // ✅ แต้มที่ใช้แลก
    double pointRedemptionBase = 0.0,
    String? couponCode,
    double couponDiscountAmount = 0.0,
    int? sourceOnlineOrderId,
    int? returnReferenceOrderId,
    String? auditVatMode,
    double? auditVatRate,
    List<Promotion>? activePromotions, // ✅ โปรโมชั่นที่กำลัง active
    List<AppliedPromotionDetail>? appliedPromoDetails, // ✅ โปรโมชันที่ใช้จริงในบิลนี้พร้อม snapshot
    MemberTier? currentTier, // ✅ ระดับสมาชิก สำหรับคูณแต้ม
  }) async {
    // Legacy non-POS callers may omit a key; the desktop checkout always
    // supplies its persistent dialog key. Do not use this fallback for retry.
    final operationKey = idempotencyKey ?? const Uuid().v4();
    // ✅ Filter out items with 0 quantity (อนุญาต quantity ติดลบสำหรับรายการคืนของ)
    final filteredCart =
        cart.where((item) => item.quantity != Decimal.zero).toList();
    final audit = auditVatMode == null ? null : ReturnsAuditSnapshot.calculate(
      filteredCart, discountAmount, grandTotal, auditVatMode, auditVatRate ?? _settings.vatRate);

    if (filteredCart.isEmpty) {
      throw Exception('ตะกร้าว่างเปล่า (ไม่มีรายการสินค้า)');
    }
    if (pointsUsed > 0 && couponCode != null) {
      throw ArgumentError('ไม่สามารถใช้แต้มและคูปองในบิลเดียวกันได้');
    }
    if (pointsUsed < 0 || couponDiscountAmount < 0) {
      throw ArgumentError('ส่วนลดหรือแต้มไม่ถูกต้อง');
    }
    if (couponCode != null && couponDiscountAmount > pointRedemptionBase) {
      throw ArgumentError('มูลค่าคูปองเกินยอดสินค้าหลังส่วนลด');
    }

    final effectiveReturnReferenceOrderId = returnReferenceOrderId ??
        filteredCart
            .where((item) => item.originalOrderId != null)
            .map((item) => item.originalOrderId)
            .firstOrNull;

    final payloadHash = canonicalPayloadHash({
      'customerId': currentCustomer?.id ?? 0,
      'payments': payments
          .map((payment) => {
                'method': payment.method,
                'amount': payment.amount.toStringAsFixed(4),
              })
          .toList(),
      'total': total.toStringAsFixed(4),
      'discountAmount': discountAmount.toStringAsFixed(4),
      if (audit != null) 'auditVatMode': audit.mode,
      if (audit != null) 'auditVatRate': audit.rate,
      'grandTotal': grandTotal.toStringAsFixed(4),
      'deliveryType': deliveryType.name,
      'note': note?.trim() ?? '',
      'pointsUsed': pointsUsed,
      'pointRedemptionBase': pointRedemptionBase.toStringAsFixed(4),
      'couponCode': couponCode?.toUpperCase() ?? '',
      'couponDiscountAmount': couponDiscountAmount.toStringAsFixed(4),
      'sourceOnlineOrderId': sourceOnlineOrderId ?? 0,
      if (effectiveReturnReferenceOrderId != null)
        'returnReferenceOrderId': effectiveReturnReferenceOrderId,
      'items': filteredCart
          .map((item) => {
                'productId': item.productId,
                'productName': item.productName,
                'quantity': item.quantity.toString(),
                'price': item.price.toString(),
                'discount': item.discount.toString(),
                'total': item.total.toString(),
                'conversionFactor': item.conversionFactor.toString(),
                if (item.originalOrderItemId != null)
                  'originalOrderItemId': item.originalOrderItemId,
                if (item.originalOrderId != null)
                  'originalOrderId': item.originalOrderId,
                if (item.returnReason != null)
                  'returnReason': item.returnReason,
                if (item.returnApprovedBy != null)
                  'returnApprovedBy': item.returnApprovedBy,
              })
          .toList(),
    });
    Future<int?> reconcile() async {
      final rows = await _dbService.query('''
        SELECT id, idempotencyPayloadHash FROM `order`
        WHERE idempotencyKey = :key LIMIT 1
      ''', {'key': operationKey});
      if (rows.isEmpty) return null;
      if (rows.first['idempotencyPayloadHash']?.toString() != payloadHash) {
        throw StateError('รหัสการชำระเงินเดิมถูกใช้กับข้อมูลคนละชุด');
      }
      return int.parse(rows.first['id'].toString());
    }

    if (!_dbService.isConnected()) {
      await _dbService.connect();
    }

    // ---------------------------------------------------------
    // 1. คำนวณยอดรับเงินจริง (ตัด Credit ออก)
    // ---------------------------------------------------------
    double received = 0.0;
    Set<String> methods = {};

    for (var p in payments) {
      bool isCredit = p.method.toUpperCase().contains('CREDIT') ||
          p.method.contains('เงินเชื่อ');

      if (!isCredit) {
        received += p.amount;
      }
      methods.add(p.method);
    }
    String paymentMethodStr = methods.join(',');

    final hasCreditPayment = payments.any((payment) =>
        payment.amount.abs() > 0 &&
        (payment.method.toUpperCase().contains('CREDIT') ||
            payment.method.contains('เงินเชื่อ')));
    if (couponCode != null &&
        !CouponEligibilityRules.checkoutIsFullyPaid(
          received: received,
          grandTotal: grandTotal,
          hasCreditPayment: hasCreditPayment,
        )) {
      throw StateError('บิลที่ใช้คูปองต้องชำระเต็มจำนวนและห้ามมียอดเงินเชื่อ');
    }

    // คำนวณเงินทอน (ถ้าจ่ายด้วยเครดิต received จะน้อยกว่ายอดรวม เงินทอนจะเป็น 0)
    final currentChange = PaymentTotalsService.change(grandTotal, received);
    if (grandTotal < 0 && (payments.length != 1 ||
        (payments.single.amount - grandTotal).abs() > 0.01)) {
      throw StateError('ยอดคืนต้องตรงกับยอดสุทธิและเลือกช่องทางคืนเพียงช่องทางเดียว');
    }

    await OrderPointUsageService(_dbService).ensureSchema();
    if (filteredCart.any((i) => i.isPreOrder)) {
      await PreOrderRepository(db: _dbService).ensureTable();
    }
    try {
      return await _dbService.runExclusiveTransaction(() async {
        final previous = await reconcile();
        if (previous != null) return previous;
        if (audit != null) await ReturnsAuditSnapshot.ensureSchema(_dbService);
        await _ensureCheckoutColumns();
        await _dbService.execute('START TRANSACTION;');
        try {
          if (grandTotal < 0 && hasCreditPayment) {
            if (currentCustomer == null || currentCustomer.id <= 0 ||
                effectiveReturnReferenceOrderId == null) {
              throw StateError('กรุณาเลือกลูกค้าและบิลอ้างอิงก่อนลดหนี้');
            }
            final customerRows = await _dbService.query(
              'SELECT currentDebt FROM customer WHERE id = :id FOR UPDATE',
              {'id': currentCustomer.id});
            final debt = customerRows.isEmpty ? 0.0 :
                double.tryParse('${customerRows.first['currentDebt']}') ?? 0.0;
            if (grandTotal.abs() > debt + 0.001) {
              throw StateError('ยอดคืนเกินหนี้คงเหลือ กรุณาตรวจบิลและยอดที่เคยชำระ');
            }
            final reference = await _dbService.query('''
              SELECT id FROM `order` WHERE id = :id AND customerId = :cid
                AND status IN ('COMPLETED', 'UNPAID', 'PAID') AND grandTotal > 0
              FOR UPDATE
            ''', {'id': effectiveReturnReferenceOrderId, 'cid': currentCustomer.id});
            if (reference.isEmpty) throw StateError('บิลอ้างอิงใช้ไม่ได้หรือไม่ใช่ของลูกค้านี้');
          }

          await LinkedReturnGuard(_dbService).validate(filteredCart);
          Map<String, dynamic>? sourceOrder;
          if (sourceOnlineOrderId != null) {
            sourceOrder = await _lockSourceOnlineOrder(sourceOnlineOrderId);
            if (sourceOrder == null) {
              throw StateError('ไม่พบออเดอร์ออนไลน์ต้นทาง');
            }
            final sourceStatus =
                sourceOrder['status']?.toString().toUpperCase() ?? '';
            final sourcePosOrderId =
                int.tryParse(sourceOrder['posOrderId']?.toString() ?? '');
            final sourceCustomerId =
                int.tryParse(sourceOrder['customerId']?.toString() ?? '');
            if (!{
                  'PENDING',
                  'CONFIRMED',
                  'PREPARING',
                  'READY',
                  'DISPATCHED',
                  'SHIPPING',
                }.contains(sourceStatus) ||
                sourcePosOrderId != null) {
              throw StateError('ออเดอร์ออนไลน์นี้ถูกปิดหรือขายเข้า POS แล้ว');
            }
            if (sourceCustomerId != currentCustomer?.id) {
              throw StateError('สมาชิกในตะกร้าไม่ตรงกับออเดอร์ออนไลน์ต้นทาง');
            }

            // An elapsed reservation must not block checkout, but a still-live
            // reservation may only be consumed by this source order.
            await _dbService.execute('''
              UPDATE reward_coupon
              SET status = CASE WHEN expires_at > NOW()
                                THEN 'ACTIVE' ELSE 'EXPIRED' END,
                  reserved_online_order_id = NULL,
                  reserved_until = NULL
              WHERE reserved_online_order_id = :sourceId
                AND status = 'RESERVED'
                AND (reserved_until IS NULL OR reserved_until <= NOW())
            ''', {'sourceId': sourceOnlineOrderId});
            final liveReservation = await _dbService.query('''
              SELECT coupon_code FROM reward_coupon
              WHERE reserved_online_order_id = :sourceId
                AND status = 'RESERVED' AND reserved_until > NOW()
              LIMIT 1 FOR UPDATE
            ''', {'sourceId': sourceOnlineOrderId});
            if (liveReservation.isNotEmpty &&
                liveReservation.first['coupon_code']
                        ?.toString()
                        .toUpperCase() !=
                    couponCode?.toUpperCase()) {
              throw StateError(
                  'ออเดอร์นี้ยังมีคูปองที่สำรองอยู่ กรุณาใช้คูปองเดิมหรือยกเลิกออเดอร์');
            }
          }

          // Checkout is authoritative: do not accept an arbitrary point amount
          // from a POS/S-Link client. The cap uses the pre-VAT base after ordinary
          // discounts and promotions, as agreed for this shop.
          if (pointsUsed > 0) {
            if (currentCustomer == null || currentCustomer.id <= 0) {
              throw StateError('ต้องเลือกลูกค้าก่อนใช้แต้ม');
            }
            final redemptionRate = _settings.pointRedemptionRate;
            final maxPoints = redemptionRate > 0
                ? (pointRedemptionBase * 0.75 * redemptionRate).floor()
                : 0;
            if (pointsUsed > maxPoints) {
              throw StateError('จำนวนแต้มเกินเพดาน 75% ของยอดขาย');
            }
          }
          // Status ขึ้นกับยอดรับเงิน ไม่ขึ้นกับ deliveryType
          String status =
              (received < grandTotal - 0.01) ? 'UNPAID' : 'COMPLETED';
          double debtAmt = (grandTotal - received).clamp(0.0, double.infinity);
          final fullyPaid = status == 'COMPLETED' && !hasCreditPayment;

          // ✅ ล็อกและอ่านสต็อกสด (ร้านเดิม vs บริษัทใหม่) เพื่อแยกฝั่งอัตโนมัติแบบ FIFO (ของร้านเดิมหมดก่อนจึงตัดบริษัท)
          final productIds = filteredCart
              .where((item) => item.quantity > Decimal.zero && item.productId > 0)
              .map((item) => item.productId)
              .toSet()
              .toList();
          final liveStockMap = <int, ({double stockQty, double companyQty})>{};
          if (productIds.isNotEmpty) {
            final idsCsv = productIds.join(',');
            final liveRows = await _dbService.query(
              'SELECT id, COALESCE(stockQuantity, 0) AS stockQuantity, COALESCE(company_stock_qty, 0) AS company_stock_qty FROM product WHERE id IN ($idsCsv) FOR UPDATE',
            );
            for (final row in liveRows) {
              final pid = int.tryParse(row['id']?.toString() ?? '');
              if (pid == null) continue;
              final stockQty =
                  double.tryParse(row['stockQuantity']?.toString() ?? '0') ?? 0.0;
              final compQty =
                  double.tryParse(row['company_stock_qty']?.toString() ?? '0') ?? 0.0;
              liveStockMap[pid] = (stockQty: stockQty, companyQty: compQty);
            }
          }
          final split = DualEntityCartSplitter.splitCart(
            filteredCart,
            liveStock: liveStockMap.isEmpty ? null : liveStockMap,
          );
          final primaryEntity = split.primaryEntity;

          // คำนวณยอดแยกตามสัดส่วนเมื่อมีรายการผสมทั้ง 2 ฝั่ง
          double round2(double v) => (v * 100).round() / 100.0;
          double primaryTotal = total;
          double primaryDiscount = discountAmount;
          double primaryGrandTotal = grandTotal;
          double primaryReceived = received;
          double primaryChange = currentChange;
          String primaryStatus = status;
          List<PaymentRecord> primaryPayments = payments;
          String primaryPaymentMethodStr = paymentMethodStr;

          double companyTotal = 0.0;
          double companyDiscount = 0.0;
          double companyGrandTotal = 0.0;
          double companyReceived = 0.0;
          double companyChange = 0.0;
          String companyStatus = status;
          List<PaymentRecord> companyPayments = const [];
          String companyPaymentMethodStr = paymentMethodStr;

          if (split.isMixed) {
            final personalSub = split.personalItems
                .fold<double>(0.0, (s, i) => s + i.total.toDouble());
            final companySub = split.companyItems
                .fold<double>(0.0, (s, i) => s + i.total.toDouble());
            final combinedSub = personalSub + companySub;
            final compRatio = combinedSub.abs() > 0.001
                ? (companySub / combinedSub).clamp(0.0, 1.0)
                : 0.0;

            companyGrandTotal = round2(grandTotal * compRatio);
            primaryGrandTotal = round2(grandTotal - companyGrandTotal);
            companyDiscount = round2(discountAmount * compRatio);
            primaryDiscount = round2(discountAmount - companyDiscount);
            companyTotal = round2(total * compRatio);
            primaryTotal = round2(total - companyTotal);

            final payRatio = grandTotal.abs() > 0.01
                ? (companyGrandTotal / grandTotal).clamp(0.0, 1.0)
                : compRatio;
            final persPayList = <PaymentRecord>[];
            final compPayList = <PaymentRecord>[];
            double persRecv = 0.0;
            double compRecv = 0.0;
            for (final p in payments) {
              final cAmt = round2(p.amount * payRatio);
              final pAmt = round2(p.amount - cAmt);
              final isCredit = p.method.toUpperCase().contains('CREDIT') ||
                  p.method.contains('เงินเชื่อ');
              if (pAmt.abs() > 0.001 || payments.length == 1) {
                persPayList.add(PaymentRecord(method: p.method, amount: pAmt));
                if (!isCredit) persRecv += pAmt;
              }
              if (cAmt.abs() > 0.001 || payments.length == 1) {
                compPayList.add(PaymentRecord(method: p.method, amount: cAmt));
                if (!isCredit) compRecv += cAmt;
              }
            }
            primaryPayments = persPayList;
            companyPayments = compPayList;
            primaryReceived = round2(persRecv);
            companyReceived = round2(compRecv);
            primaryChange =
                PaymentTotalsService.change(primaryGrandTotal, primaryReceived);
            companyChange =
                PaymentTotalsService.change(companyGrandTotal, companyReceived);
            primaryStatus =
                (primaryReceived < primaryGrandTotal - 0.01) ? 'UNPAID' : 'COMPLETED';
            companyStatus =
                (companyReceived < companyGrandTotal - 0.01) ? 'UNPAID' : 'COMPLETED';
            primaryPaymentMethodStr =
                primaryPayments.map((p) => p.method).toSet().join(',');
            companyPaymentMethodStr =
                companyPayments.map((p) => p.method).toSet().join(',');
          }

          // 3. Insert Order Header (✅ เพิ่ม userId, changeAmount, deliveryType, note, sales_channel, bill_entity)
          final isOnline = sourceOnlineOrderId != null;
          final channel = isOnline ? 'ONLINE' : 'POS';
          final formattedNote = isOnline
              ? ((note != null && note.isNotEmpty)
                  ? (note.contains('(LINE OA)') ? note : '(LINE OA) $note')
                  : '(LINE OA)')
              : note;
          final String? baseOrderNote = effectiveReturnReferenceOrderId != null
              ? 'คืนสินค้า อ้างอิงบิล #$effectiveReturnReferenceOrderId${formattedNote?.isNotEmpty == true ? '\n$formattedNote' : ''}'
              : (formattedNote != null && formattedNote.isNotEmpty)
                  ? formattedNote
                  : null;

          final sqlOrder = '''
        INSERT INTO `order` (
          customerId, total, discount, grandTotal, 
          paymentMethod, received, changeAmount, 
          userId, branchId, status, deliveryType, note,
          idempotencyKey, idempotencyPayloadHash, sales_channel, return_reference_order_id, bill_entity, createdAt
        )
        VALUES (
          :cid, :total, :disc, :grand, 
          :pm, :rcv, :chg, 
          :uid, :bid, :status, :dtype, :note, :idempotencyKey, :payloadHash, :channel, :retRefId, :billEntity, NOW()
        )
      ''';

          // ✅ Validate Customer Logic (Prevent FK Error)
          dynamic validCid =
              (currentCustomer?.id == 0) ? null : currentCustomer?.id;
          if (validCid != null) {
            final checkCid = await _dbService.query(
                'SELECT id FROM customer WHERE id = :id', {'id': validCid});
            if (checkCid.isEmpty) {
              debugPrint(
                  '⚠️ Customer ID $validCid not found in MySQL. Fallback to Walk-in (NULL).');
              validCid = null;
            }
          }

          final resOrder = await _dbService.execute(sqlOrder, {
            'cid': validCid,
            'total': primaryTotal,
            'disc': primaryDiscount,
            'grand': primaryGrandTotal,
            'pm': primaryPaymentMethodStr,
            'rcv': primaryReceived,
            'chg': primaryChange,
            'uid': userId ?? 1, // ✅ ใส่ userId (ถ้าไม่มี Default เป็น 1/Admin)
            'bid': 1,
            'status': primaryStatus,
            'dtype': deliveryType.name,
            'note': baseOrderNote,
            'idempotencyKey': operationKey,
            'payloadHash': payloadHash,
            'channel': channel,
            'retRefId': effectiveReturnReferenceOrderId,
            'billEntity': primaryEntity,
          });

          final orderId = resOrder.lastInsertID.toInt();
          final orderNum = isOnline ? 'ON-$orderId' : '$orderId';
          try {
            await _dbService.execute(
              "UPDATE `order` SET orderNumber = :num WHERE id = :id",
              {'num': orderNum, 'id': orderId},
            );
          } catch (_) {}

          int? companyOrderId;
          if (split.isMixed) {
            final compNote = baseOrderNote != null
                ? '$baseOrderNote\n[แยกบิลบริษัทอัตโนมัติคู่กับบิลร้านเดิม #$orderId]'
                : '[แยกบิลบริษัทอัตโนมัติคู่กับบิลร้านเดิม #$orderId]';
            final resCompOrder = await _dbService.execute(sqlOrder, {
              'cid': validCid,
              'total': companyTotal,
              'disc': companyDiscount,
              'grand': companyGrandTotal,
              'pm': companyPaymentMethodStr,
              'rcv': companyReceived,
              'chg': companyChange,
              'uid': userId ?? 1,
              'bid': 1,
              'status': companyStatus,
              'dtype': deliveryType.name,
              'note': compNote,
              'idempotencyKey': '$operationKey:COMPANY',
              'payloadHash': payloadHash,
              'channel': channel,
              'retRefId': effectiveReturnReferenceOrderId,
              'billEntity': 'COMPANY',
            });
            companyOrderId = resCompOrder.lastInsertID.toInt();
            final compOrderNum =
                isOnline ? 'ON-$companyOrderId' : '$companyOrderId';
            final linkedPrimaryNote = baseOrderNote != null
                ? '$baseOrderNote\n[แยกบิลอัตโนมัติคู่กับบิลบริษัท #$companyOrderId]'
                : '[แยกบิลอัตโนมัติคู่กับบิลบริษัท #$companyOrderId]';
            try {
              await _dbService.execute(
                "UPDATE `order` SET orderNumber = :num WHERE id = :id",
                {'num': compOrderNum, 'id': companyOrderId},
              );
              await _dbService.execute(
                "UPDATE `order` SET note = :note WHERE id = :id",
                {'note': linkedPrimaryNote, 'id': orderId},
              );
            } catch (_) {}
          }

          // บันทึกประวัติการใช้โปรโมชันติดไว้กับบิล (รองรับแจ้งเตือนและดึงส่วนลดคืนตอนรับคืนสินค้า F6)
          if (appliedPromoDetails != null && appliedPromoDetails.isNotEmpty) {
            try {
              const sqlPromoUsage = '''
                INSERT INTO order_promotion_usage
                  (order_id, promotion_id, promotion_name, promotion_type, discount_amount, promo_snapshot)
                VALUES (:oid, :pid, :pname, :ptype, :disc, :snap)
              ''';
              final double totalSub = (split.isMixed && total > 0) ? total : 0.0;
              final double primaryRatio = (split.isMixed && totalSub > 0)
                  ? (primaryTotal / totalSub).clamp(0.0, 1.0)
                  : 1.0;

              for (final detail in appliedPromoDetails) {
                final promo = detail.promotion;
                final snapJson = jsonEncode(promo.toJson());
                final fullDisc = detail.discountAmount.toDouble();
                final pDisc = split.isMixed ? round2(fullDisc * primaryRatio) : fullDisc;
                await _dbService.execute(sqlPromoUsage, {
                  'oid': orderId,
                  'pid': promo.id,
                  'pname': promo.name,
                  'ptype': promo.type,
                  'disc': pDisc,
                  'snap': snapJson,
                });
                if (companyOrderId != null) {
                  final cDisc = round2(fullDisc - pDisc);
                  await _dbService.execute(sqlPromoUsage, {
                    'oid': companyOrderId,
                    'pid': promo.id,
                    'pname': promo.name,
                    'ptype': promo.type,
                    'disc': cDisc,
                    'snap': snapJson,
                  });
                }
              }
            } catch (e) {
              debugPrint('⚠️ Skipped saving order_promotion_usage: $e');
            }
          }

          // Consume the coupon in this same transaction. The status, owner,
          // expiry and stored discount are all checked again at checkout time.
          if (couponCode != null) {
            if (currentCustomer == null || currentCustomer.id <= 0) {
              throw StateError('ต้องเลือกลูกค้าที่เป็นเจ้าของคูปอง');
            }
            final coupon = await _lockCoupon(couponCode);
            if (coupon == null) {
              throw StateError('ไม่พบคูปองหรือคูปองใช้ไม่ได้');
            }
            final couponStatus =
                coupon['status']?.toString().toUpperCase() ?? '';
            final couponCustomerId =
                int.tryParse(coupon['customer_id']?.toString() ?? '');
            final reservedSourceId = int.tryParse(
                coupon['reserved_online_order_id']?.toString() ?? '');
            final reservedUntil =
                DateTime.tryParse(coupon['reserved_until']?.toString() ?? '');
            final expiresAt =
                DateTime.tryParse(coupon['expires_at']?.toString() ?? '');
            final storedDiscount =
                double.tryParse(coupon['discount_value']?.toString() ?? '') ??
                    -1;
            final now = DateTime.now();
            final eligible = couponCustomerId == currentCustomer.id &&
                expiresAt != null &&
                expiresAt.isAfter(now) &&
                CouponEligibilityRules.canUse(
                  status: couponStatus,
                  requestedSourceOnlineOrderId: sourceOnlineOrderId,
                  reservedOnlineOrderId: reservedSourceId,
                  reservedUntil: reservedUntil,
                  now: now,
                );
            final sourceDiscount = sourceOrder == null
                ? null
                : double.tryParse(
                    sourceOrder['couponDiscount']?.toString() ?? '');
            final discountMatches = couponStatus == 'RESERVED'
                ? (sourceOrder?['couponCode']?.toString().toUpperCase() ==
                        couponCode.toUpperCase() &&
                    sourceDiscount != null &&
                    CouponEligibilityRules.discountMatches(
                        sourceDiscount, couponDiscountAmount) &&
                    storedDiscount + 0.01 >= couponDiscountAmount)
                : CouponEligibilityRules.discountMatches(
                    storedDiscount, couponDiscountAmount);
            if (!eligible || !discountMatches) {
              throw StateError(
                  'คูปองใช้ไม่ได้ เจ้าของ ออเดอร์ ส่วนลด หรือเวลาสำรองไม่ตรงกัน');
            }
            final supportsReservation = coupon['_supportsReservation'] == true;
            final couponResult = await _dbService.execute(
                supportsReservation
                    ? '''UPDATE reward_coupon
                         SET status = 'USED', used_at = NOW(), order_id = :orderId,
                             reserved_online_order_id = NULL, reserved_until = NULL
                         WHERE id = :couponId AND status = :expectedStatus'''
                    : '''UPDATE reward_coupon
                         SET status = 'USED', used_at = NOW(), order_id = :orderId
                         WHERE id = :couponId AND status = :expectedStatus''',
                {
                  'orderId': orderId,
                  'couponId': coupon['id'],
                  'expectedStatus': couponStatus,
                });
            if (couponResult.affectedRows != BigInt.one) {
              throw StateError(
                  'คูปองใช้ไม่ได้ ถูกใช้แล้ว หมดอายุ หรือส่วนลดไม่ตรงกัน');
            }
            await _dbService.execute('''
          UPDATE reward_redemption rr
          JOIN reward_coupon rc ON rc.redemption_id = rr.id
          SET rr.status = 'FULFILLED'
          WHERE rc.coupon_code = :code
        ''', {'code': couponCode.toUpperCase()});
          }

          if (sourceOnlineOrderId != null) {
            final linked = await _dbService.execute('''
              UPDATE online_orders
              SET posOrderId = :posOrderId, status = 'COMPLETED', updatedAt = NOW()
              WHERE id = :sourceId AND posOrderId IS NULL
            ''', {
              'posOrderId': orderId,
              'sourceId': sourceOnlineOrderId,
            });
            if (linked.affectedRows != BigInt.one) {
              throw StateError('ไม่สามารถเชื่อมบิล POS กับออเดอร์ออนไลน์ได้');
            }
          }

          // 4. Insert Items & Cut Stock
          final sqlItem = '''
        INSERT INTO orderitem (
          orderId, productId, productName, quantity, price, costPrice, discount, total, conversionFactor,
          original_order_item_id, original_order_id, original_order_number,
          return_reason, return_approved_by, allocated_bill_discount
        )
        VALUES (
          :oid, :pid, :pname, :qty, :price, :cost, :disc, :total, :factor,
          :origItemId, :origOrderId, :origOrderNum,
          :retReason, :retApprovedBy, :allocatedDisc
        )
      ''';

          Future<void> insertOrderItems({
            required int targetOrderId,
            required List<OrderItem> targetItems,
            required String targetOwnerType,
            required AuditAmounts? targetAudit,
          }) async {
            var localIdx = 0;
            for (final item in targetItems) {
              final isReturn = item.quantity < Decimal.zero;
              final approver = item.returnApprovedBy;
              final reason = item.returnReason ??
                  (isReturn
                      ? (note?.isNotEmpty == true ? note : 'รับคืนสินค้า')
                      : null);

              final insertedItem = await _dbService.execute(sqlItem, {
                'oid': targetOrderId,
                'pid': item.productId,
                'pname': item.productName,
                'qty': item.quantity.toDouble(),
                'price': item.price.toDouble(),
                'cost': item.costPrice.toDouble(),
                'disc': item.discount.toDouble(),
                'total': item.total.toDouble(),
                'factor': item.conversionFactor,
                'origItemId': item.originalOrderItemId,
                'origOrderId': item.originalOrderId,
                'origOrderNum': item.originalOrderNumber,
                'retReason': reason,
                'retApprovedBy': approver,
                'allocatedDisc': item.allocatedBillDiscount?.toDouble() ?? 0.0,
              });
              if (targetAudit != null) {
                double? cost;
                if (!isReturn &&
                    item.product != null &&
                    !item.product!.isComposite &&
                    item.costPrice > Decimal.zero) {
                  cost = item.costPrice.toDouble() *
                      item.quantity.toDouble() *
                      item.conversionFactor;
                } else if (isReturn && item.originalOrderItemId != null) {
                  final original = await _dbService.query('''
                    SELECT s.cost_amount, s.quantity FROM order_item_audit_snapshot s
                    JOIN orderitem oi ON oi.id = s.order_item_id
                    WHERE s.order_item_id = :id AND s.quantity = oi.quantity
                      AND s.line_total = oi.total AND s.conversion_factor = oi.conversionFactor
                    FOR UPDATE
                  ''', {'id': item.originalOrderItemId});
                  if (original.isNotEmpty &&
                      original.first['cost_amount'] != null) {
                    final quantity =
                        double.tryParse('${original.first['quantity']}') ?? 0;
                    if (quantity > 0) {
                      cost = double.parse('${original.first['cost_amount']}') /
                          quantity *
                          item.quantity.toDouble();
                    }
                  }
                }
                await _dbService.execute('''INSERT INTO order_item_audit_snapshot
                  (order_item_id, order_id, quantity, line_total, conversion_factor,
                   net_amount, cost_amount, bill_discount, approved_by)
                  VALUES (:itemId, :orderId, :qty, :total, :factor, :net, :cost, :discount, :approver)
                ''', {
                  'itemId': insertedItem.lastInsertID.toInt(),
                  'orderId': targetOrderId,
                  'qty': item.quantity.toDouble(),
                  'total': item.total.toDouble(),
                  'factor': item.conversionFactor,
                  'net': targetAudit.lineNets[localIdx],
                  'cost': cost,
                  'discount': targetAudit.discounts[localIdx],
                  'approver': approver,
                });
                localIdx++;
              }

              if (item.productId != 0 && item.productId != -999) {
                await _stockRepo.adjustStock(
                  productId: item.productId,
                  quantityChange:
                      -(item.quantity.toDouble() * item.conversionFactor),
                  note: isReturn
                      ? 'รับคืนในบิลขาย #$targetOrderId${item.originalOrderNumber != null ? ' (อ้างอิง #${item.originalOrderNumber})' : ''} (${item.productName})'
                      : 'Sale #$targetOrderId ($targetOwnerType)',
                  type: isReturn ? 'RETURN_IN' : 'SALE',
                  orderId: targetOrderId,
                  useTransaction: false, // ✅ Critical Fix: External transaction
                  ownerType: targetOwnerType,
                );
                if (!isReturn && item.isPreOrder) {
                  await PreOrderRepository(db: _dbService).insertQueueItem(
                    orderId: targetOrderId,
                    productId: item.productId,
                    productName: item.productName,
                    customerId: currentCustomer?.id,
                    customerName: currentCustomer?.name.isNotEmpty == true
                        ? currentCustomer!.name
                        : 'ลูกค้า',
                    customerPhone: currentCustomer?.phone,
                    qtyOrdered: item.quantity.toDouble() * item.conversionFactor,
                    conversionFactor: item.conversionFactor,
                    promisedDate: item.promisedDate ??
                        DateTime.now().add(const Duration(days: 3)),
                    note: item.comment.isNotEmpty ? item.comment : null,
                    createdBy: userId,
                  );
                }
              }
            }
          }

          final List<OrderItem> primaryItemsList =
              split.isMixed ? split.personalItems : filteredCart;
          final AuditAmounts? primaryAudit = split.isMixed && auditVatMode != null
              ? ReturnsAuditSnapshot.calculate(
                  primaryItemsList,
                  primaryDiscount,
                  primaryGrandTotal,
                  auditVatMode,
                  auditVatRate ?? _settings.vatRate,
                )
              : audit;

          await insertOrderItems(
            targetOrderId: orderId,
            targetItems: primaryItemsList,
            targetOwnerType: primaryEntity,
            targetAudit: primaryAudit,
          );

          AuditAmounts? companyAudit;
          if (split.isMixed && companyOrderId != null) {
            companyAudit = auditVatMode != null
                ? ReturnsAuditSnapshot.calculate(
                    split.companyItems,
                    companyDiscount,
                    companyGrandTotal,
                    auditVatMode,
                    auditVatRate ?? _settings.vatRate,
                  )
                : null;
            await insertOrderItems(
              targetOrderId: companyOrderId,
              targetItems: split.companyItems,
              targetOwnerType: 'COMPANY',
              targetAudit: companyAudit,
            );
          }

          // 5. Insert Payments
          if (primaryAudit != null) {
            await _dbService.execute('''INSERT INTO order_audit_snapshot
              (order_id, vat_mode, vat_rate, net_amount, vat_amount, rounding_amount,
               grand_total, bill_discount, item_count, recorded_by)
              VALUES (:id, :mode, :rate, :net, :vat, :rounding, :grand, :discount, :count, :user)
            ''', {
              'id': orderId,
              'mode': primaryAudit.mode,
              'rate': primaryAudit.rate,
              'net': primaryAudit.net,
              'vat': primaryAudit.vat,
              'rounding': primaryAudit.rounding,
              'grand': primaryGrandTotal,
              'discount': primaryDiscount,
              'count': primaryItemsList.length,
              'user': userId,
            });
          }
          if (split.isMixed && companyOrderId != null && companyAudit != null) {
            await _dbService.execute('''INSERT INTO order_audit_snapshot
              (order_id, vat_mode, vat_rate, net_amount, vat_amount, rounding_amount,
               grand_total, bill_discount, item_count, recorded_by)
              VALUES (:id, :mode, :rate, :net, :vat, :rounding, :grand, :discount, :count, :user)
            ''', {
              'id': companyOrderId,
              'mode': companyAudit.mode,
              'rate': companyAudit.rate,
              'net': companyAudit.net,
              'vat': companyAudit.vat,
              'rounding': companyAudit.rounding,
              'grand': companyGrandTotal,
              'discount': companyDiscount,
              'count': split.companyItems.length,
              'user': userId,
            });
          }
          final sqlPayment = '''
        INSERT INTO order_payment (orderId, paymentMethod, amount, createdAt)
        VALUES (:oid, :method, :amt, NOW())
      ''';

          for (var p in primaryPayments) {
            await _dbService.execute(sqlPayment, {
              'oid': orderId,
              'method': p.method,
              'amt': p.amount,
            });
          }
          if (split.isMixed && companyOrderId != null) {
            for (var p in companyPayments) {
              await _dbService.execute(sqlPayment, {
                'oid': companyOrderId,
                'method': p.method,
                'amt': p.amount,
              });
            }
          }

          // 6. Handle Debt (แยกยอดหนี้ลงแต่ละบิลเมื่อเป็นบิลผสม 2 กอง)
          double? updatedDebtBalance;

          if (split.isMixed &&
              companyOrderId != null &&
              currentCustomer != null &&
              currentCustomer.id != 0) {
            final primaryDebtAmt =
                (primaryGrandTotal - primaryReceived).clamp(0.0, double.infinity);
            final companyDebtAmt =
                (companyGrandTotal - companyReceived).clamp(0.0, double.infinity);
            if (primaryDebtAmt > 0.01) {
              final bal = await _debtorRepo.transactDebt(
                customerId: currentCustomer.id,
                amountChange: Decimal.parse(primaryDebtAmt.toStringAsFixed(2)),
                transactionType: 'CREDIT_SALE',
                note: 'ซื้อเชื่อ (Credit Sales)',
                orderId: orderId,
              );
              updatedDebtBalance = bal.toDouble();
            }
            if (companyDebtAmt > 0.01) {
              final bal = await _debtorRepo.transactDebt(
                customerId: currentCustomer.id,
                amountChange: Decimal.parse(companyDebtAmt.toStringAsFixed(2)),
                transactionType: 'CREDIT_SALE',
                note: 'ซื้อเชื่อ (Credit Sales - บริษัท)',
                orderId: companyOrderId,
              );
              updatedDebtBalance = bal.toDouble();
            }
            if (grandTotal < -0.01 && hasCreditPayment) {
              if (primaryGrandTotal < -0.01) {
                final bal = await _debtorRepo.transactDebt(
                  customerId: currentCustomer.id,
                  amountChange:
                      -Decimal.parse(primaryGrandTotal.abs().toStringAsFixed(2)),
                  transactionType: 'RETURN_CREDIT',
                  note: 'ลดยอดหนี้จากบิลคืนสินค้า #$orderId',
                  orderId: orderId,
                );
                updatedDebtBalance = bal.toDouble();
              }
              if (companyGrandTotal < -0.01) {
                final bal = await _debtorRepo.transactDebt(
                  customerId: currentCustomer.id,
                  amountChange:
                      -Decimal.parse(companyGrandTotal.abs().toStringAsFixed(2)),
                  transactionType: 'RETURN_CREDIT',
                  note: 'ลดยอดหนี้จากบิลคืนสินค้า #$companyOrderId',
                  orderId: companyOrderId,
                );
                updatedDebtBalance = bal.toDouble();
              }
            }
          } else if (debtAmt > 0.01 &&
              currentCustomer != null &&
              currentCustomer.id != 0) {
            final Decimal balanceAfterDecimal = await _debtorRepo.transactDebt(
              customerId: currentCustomer.id,
              amountChange: Decimal.parse(debtAmt.toStringAsFixed(2)),
              transactionType: 'CREDIT_SALE',
              note: 'ซื้อเชื่อ (Credit Sales)',
              orderId: orderId,
            );
            updatedDebtBalance = balanceAfterDecimal.toDouble();
          } else if (grandTotal < -0.01 &&
              hasCreditPayment &&
              currentCustomer != null &&
              currentCustomer.id != 0) {
            final Decimal refundCreditAmt =
                Decimal.parse(grandTotal.abs().toStringAsFixed(2));
            final Decimal balanceAfterDecimal = await _debtorRepo.transactDebt(
              customerId: currentCustomer.id,
              amountChange: -refundCreditAmt,
              transactionType: 'RETURN_CREDIT',
              note: 'ลดยอดหนี้จากบิลคืนสินค้า #$orderId',
              orderId: orderId,
            );
            updatedDebtBalance = balanceAfterDecimal.toDouble();
          }

          // 7. Update Customer Points & Spending
          final loyaltyResult = (split.isMixed && companyOrderId != null)
              ? await () async {
                  final primaryLoyalty = await _processCustomerLoyaltyAndPoints(
                    orderId: orderId,
                    operationKey: operationKey,
                    currentCustomer: currentCustomer,
                    grandTotal: primaryGrandTotal,
                    fullyPaid:
                        primaryStatus == 'COMPLETED' && !hasCreditPayment,
                    pointsUsed: pointsUsed,
                    currentTier: currentTier,
                    activePromotions: activePromotions,
                  );
                  final companyLoyalty = await _processCustomerLoyaltyAndPoints(
                    orderId: companyOrderId!,
                    operationKey: '$operationKey:COMPANY',
                    currentCustomer: currentCustomer,
                    grandTotal: companyGrandTotal,
                    fullyPaid:
                        companyStatus == 'COMPLETED' && !hasCreditPayment,
                    pointsUsed: 0,
                    currentTier: currentTier,
                  );
                  final totalEarned = primaryLoyalty.finalEarnedPoints +
                      companyLoyalty.finalEarnedPoints;
                  return (
                    finalEarnedPoints: totalEarned,
                    newTotalPoints: (currentCustomer?.currentPoints ?? 0) +
                        totalEarned -
                        pointsUsed,
                  );
                }()
              : await _processCustomerLoyaltyAndPoints(
                  orderId: orderId,
                  operationKey: operationKey,
                  currentCustomer: currentCustomer,
                  grandTotal: grandTotal,
                  fullyPaid: fullyPaid,
                  pointsUsed: pointsUsed,
                  currentTier: currentTier,
                  activePromotions: activePromotions,
                );
          final int finalEarnedPoints = loyaltyResult.finalEarnedPoints;
          final int newTotalPoints = loyaltyResult.newTotalPoints;

          await _dbService.execute('COMMIT;');

          // Notification & Background Tasks
          _dispatchSaleNotifications(
            orderId: orderId,
            grandTotal: grandTotal,
            received: received,
            paymentMethodStr: paymentMethodStr,
            deliveryType: deliveryType,
            debtAmt: debtAmt,
            updatedDebtBalance: updatedDebtBalance,
            hasCreditPayment: hasCreditPayment,
            currentCustomer: currentCustomer,
            filteredCart: filteredCart,
            finalEarnedPoints: finalEarnedPoints,
            newTotalPoints: newTotalPoints,
          );

          // Image upload is now handled only within DeliveryIntegrationService
          // if (billPdfData != null) {
          //   _uploadBillImageInBackground(orderId, billPdfData);
          // }

          return orderId;
        } catch (e) {
          try {
            await _dbService.execute('ROLLBACK;');
          } catch (_) {
            // Reconciliation happens after the exclusive scope is released.
          }
          rethrow;
        }
      });
    } catch (e) {
      final previous = await reconcile();
      if (previous != null) return previous;
      debugPrint('Error processing order: $e');
      rethrow;
    }
  }
}
