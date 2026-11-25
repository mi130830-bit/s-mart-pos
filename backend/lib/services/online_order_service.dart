import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:mysql_client_plus/exception.dart';
import 'package:mysql_client_plus/mysql_client_plus.dart';

import '../db_config.dart';
import 'line_identity_service.dart';
import 'member_tier_service.dart';

part 'online_order_rules.dart';

class OnlineOrderService {
  final MemberTierService _memberTierService = MemberTierService();

  Future<OnlineOrderResult> create({
    required OnlineOrderInput input,
    required LineIdentity? identity,
  }) async {
    // InnoDB can deadlock two first-time requests on the missing UUID gap.
    // _createOnce rolls back before retry; the original UUID prevents duplicates.
    for (var attempt = 0; ; attempt++) {
      try {
        return await _createOnce(input: input, identity: identity);
      } on MySQLServerException catch (error) {
        if (error.errorCode != 1213 || attempt >= 2) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 40 * (attempt + 1)));
      }
    }
  }

  Future<OnlineOrderResult> _createOnce({
    required OnlineOrderInput input,
    required LineIdentity? identity,
  }) async {
    final hash = input.payloadHash(lineSubject: identity?.subject);
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final prior = await _findByClientRequestId(
        conn,
        input.clientRequestId,
        forUpdate: true,
      );
      if (prior != null) {
        if (!OnlineOrderRules.isIdempotentReplay(prior['payloadHash'], hash)) {
          throw const OnlineOrderException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'clientRequestId was already used for different order data',
          );
        }
        final existingResult = _resultFromRow(prior, isReplay: true);
        await conn.execute('COMMIT');
        return existingResult;
      }

      var customerId = identity == null
          ? null
          : await _memberTierService.resolveCustomerId(
              conn,
              identity.subject,
              authenticatedCustomerId: identity.customerId,
            );
      if (customerId != null) {
        final activeCustomer = await conn.execute(
          '''SELECT id FROM customer WHERE id = :id
             AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 1 FOR UPDATE''',
          {'id': customerId},
        );
        if (activeCustomer.rows.isEmpty) customerId = null;
      }
      if (input.couponCode != null &&
          (identity == null || customerId == null)) {
        throw const OnlineOrderException(
          403,
          'MEMBER_REQUIRED',
          'Verified membership is required for a coupon',
        );
      }
      final calculated = await _loadProducts(conn, input.items);
      final subtotal = _round2(
        calculated.fold<double>(
          0,
          (sum, item) => sum + _double(item['subtotal']),
        ),
      );
      final grossProfit = calculated.fold<double>(
        0,
        (sum, item) => sum + _double(item['grossProfit']),
      );
      final delivery = OnlineOrderRules.deliveryEstimate(
        deliveryType: input.deliveryType,
        gpsLocation: input.gpsLocation,
        grossProfit: grossProfit,
      );

      Map<String, String?>? coupon;
      var couponDiscount = 0.0;
      DateTime? reservedUntil;
      if (input.couponCode != null) {
        coupon = await _lockCoupon(conn, input.couponCode!, customerId!);
        final value = _double(coupon['discount_value']);
        couponDiscount = _round2(math.min(value, subtotal));
        final expiresAt = DateTime.parse(coupon['expires_at']!);
        final twentyFourHours = DateTime.now().add(const Duration(hours: 24));
        reservedUntil = expiresAt.isBefore(twentyFourHours)
            ? expiresAt
            : twentyFourHours;
      }
      final grandTotal = _round2(
        math.max(0, subtotal - couponDiscount) + delivery.fee,
      );
      final orderNumber = _orderNumber(input.clientRequestId);
      final itemsJson = jsonEncode(
        calculated
            .map(
              (item) => Map<String, dynamic>.from(item)..remove('grossProfit'),
            )
            .toList(),
      );
      final inserted = await conn.execute(
        '''INSERT INTO online_orders
           (orderNumber, customerId, customerName, customerPhone, lineUserId,
            lineDisplayName, deliveryType, deliveryAddress, gpsLocation,
            distanceKm, deliveryFee, totalAmount, grandTotal, itemsJson, notes,
            status, clientRequestId, payloadHash, couponCode, couponDiscount,
            couponReservedUntil, createdAt)
           VALUES
           (:orderNumber, :customerId, :customerName, :customerPhone, :lineUserId,
            :lineDisplayName, :deliveryType, :deliveryAddress, :gpsLocation,
            :distanceKm, :deliveryFee, :subtotal, :grandTotal, :itemsJson, :notes,
            'PENDING', :requestId, :payloadHash, :couponCode, :couponDiscount,
            :reservedUntil, NOW())''',
        {
          'orderNumber': orderNumber,
          'customerId': customerId,
          'customerName': input.customerName,
          'customerPhone': input.customerPhone,
          'lineUserId': identity?.customerId == null ? identity?.subject : null,
          'lineDisplayName': identity?.displayName ?? '',
          'deliveryType': input.deliveryType,
          'deliveryAddress': input.deliveryAddress,
          'gpsLocation': input.gpsLocation,
          'distanceKm': delivery.distanceKm,
          'deliveryFee': delivery.fee,
          'subtotal': subtotal,
          'grandTotal': grandTotal,
          'itemsJson': itemsJson,
          'notes': input.notes,
          'requestId': input.clientRequestId,
          'payloadHash': hash,
          'couponCode': input.couponCode,
          'couponDiscount': couponDiscount,
          'reservedUntil': reservedUntil == null
              ? null
              : _databaseDate(reservedUntil),
        },
      );
      final orderId = inserted.lastInsertID.toInt();

      // ── ซิงค์ที่อยู่จัดส่งและระยะทางกลับไปยังตาราง customer ใน MySQL อัตโนมัติ ──
      if (customerId != null &&
          customerId > 0 &&
          input.deliveryType == 'delivery') {
        try {
          final effectiveAddr = input.deliveryAddress.trim();
          final effectiveGps = input.gpsLocation.trim();
          final targetAddress = effectiveAddr.isNotEmpty
              ? effectiveAddr
              : effectiveGps;
          if (targetAddress.isNotEmpty) {
            await conn.execute(
              '''UPDATE customer
                 SET shippingAddress = :shipAddr,
                     distanceKm = CASE WHEN :distanceKm > 0 THEN :distanceKm ELSE distanceKm END
                 WHERE id = :customerId
                   AND (shippingAddress IS NULL OR shippingAddress = '' OR :overrideShip = 1)''',
              {
                'shipAddr': targetAddress,
                'distanceKm': delivery.distanceKm,
                'customerId': customerId,
                'overrideShip': effectiveAddr.isNotEmpty ? 1 : 0,
              },
            );
          }
        } catch (_) {}
      }

      if (coupon != null) {
        final reserved = await conn.execute(
          '''UPDATE reward_coupon
             SET status = 'RESERVED', reserved_online_order_id = :orderId,
                 reserved_until = :reservedUntil
             WHERE id = :couponId AND customer_id = :customerId
               AND status = 'ACTIVE' AND expires_at > NOW()''',
          {
            'orderId': orderId,
            'reservedUntil': _databaseDate(reservedUntil!),
            'couponId': coupon['id'],
            'customerId': customerId,
          },
        );
        if (reserved.affectedRows != BigInt.one) {
          throw const OnlineOrderException(
            409,
            'COUPON_UNAVAILABLE',
            'Coupon is unavailable',
          );
        }
      }
      final createdResult = OnlineOrderResult(
        id: orderId,
        orderNumber: orderNumber,
        totalAmount: subtotal,
        deliveryFee: delivery.fee,
        grandTotal: grandTotal,
        distanceKm: delivery.distanceKm,
        couponDiscount: couponDiscount,
        couponCode: input.couponCode,
        couponReservedUntil: reservedUntil == null
            ? null
            : _databaseDate(reservedUntil),
        items: calculated
            .map(
              (item) => Map<String, dynamic>.from(item)..remove('grossProfit'),
            )
            .toList(),
        deliveryType: input.deliveryType,
        deliveryAddress: input.deliveryAddress,
        gpsLocation: input.gpsLocation,
        notes: input.notes,
        isReplay: false,
      );
      await conn.execute('COMMIT');
      return createdResult;
    } catch (error) {
      await conn.execute('ROLLBACK');
      if (OnlineOrderRules.isDuplicateKeyError(error)) {
        // A concurrent request may commit the same UUID before this insert.
        final winner = await _findByClientRequestId(
          conn,
          input.clientRequestId,
          forUpdate: false,
        );
        if (winner == null) rethrow;
        if (!OnlineOrderRules.isIdempotentReplay(winner['payloadHash'], hash)) {
          throw const OnlineOrderException(
            409,
            'IDEMPOTENCY_CONFLICT',
            'clientRequestId was already used for different order data',
          );
        }
        return _resultFromRow(winner, isReplay: true);
      }
      rethrow;
    }
  }

  Future<Map<String, String?>?> _findByClientRequestId(
    MySQLConnection conn,
    String requestId, {
    required bool forUpdate,
  }) async {
    final result = await conn.execute(
      '''SELECT id, orderNumber, totalAmount, deliveryFee, grandTotal,
                distanceKm, couponCode, couponDiscount, couponReservedUntil,
                itemsJson, deliveryType, deliveryAddress, gpsLocation, notes,
                payloadHash
         FROM online_orders WHERE clientRequestId = :requestId
         LIMIT 1${forUpdate ? ' FOR UPDATE' : ''}''',
      {'requestId': requestId},
    );
    return result.rows.isEmpty ? null : result.rows.first.assoc();
  }

  Future<Map<String, dynamic>> updateStatus({
    required int orderId,
    required String targetStatus,
    required String actor,
  }) async {
    final target = targetStatus.trim().toUpperCase();
    if (!OnlineOrderRules.allowedStatuses.contains(target)) {
      throw const OnlineOrderException(
        400,
        'INVALID_STATUS',
        'Invalid order status',
      );
    }
    final conn = await DbConfig().connection;
    await conn.execute('START TRANSACTION');
    try {
      final order = await conn.execute(
        'SELECT status FROM online_orders WHERE id = :id LIMIT 1 FOR UPDATE',
        {'id': orderId},
      );
      if (order.rows.isEmpty) {
        throw const OnlineOrderException(
          404,
          'ORDER_NOT_FOUND',
          'Order not found',
        );
      }
      final current = order.rows.first.assoc()['status']?.toUpperCase() ?? '';
      if (!OnlineOrderRules.canTransition(current, target)) {
        throw const OnlineOrderException(
          409,
          'INVALID_STATUS_TRANSITION',
          'Order status transition is not allowed',
        );
      }
      await conn.execute(
        '''UPDATE online_orders SET status = :status, confirmedBy = :actor,
             updatedAt = NOW() WHERE id = :id''',
        {'status': target, 'actor': actor, 'id': orderId},
      );
      if (target == 'CANCELLED' || target == 'REJECTED') {
        await conn.execute(
          '''UPDATE reward_coupon
             SET status = CASE WHEN expires_at > NOW() THEN 'ACTIVE' ELSE 'EXPIRED' END,
                 reserved_online_order_id = NULL, reserved_until = NULL
             WHERE reserved_online_order_id = :id AND status = 'RESERVED' ''',
          {'id': orderId},
        );
      }
      await conn.execute('COMMIT');
      return {'status': target, 'previousStatus': current};
    } catch (_) {
      await conn.execute('ROLLBACK');
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> _loadProducts(
    MySQLConnection conn,
    List<OnlineOrderItemInput> requested,
  ) async {
    final placeholders = <String>[];
    final params = <String, dynamic>{};
    for (var i = 0; i < requested.length; i++) {
      final key = 'product$i';
      placeholders.add(':$key');
      params[key] = requested[i].productId;
    }
    final result = await conn.execute(
      '''SELECT id, name, retailPrice, costPrice, stockQuantity FROM product
         WHERE id IN (${placeholders.join(',')}) AND isActive = 1 FOR UPDATE''',
      params,
    );
    final products = {
      for (final row in result.rows) int.parse(row.assoc()['id']!): row.assoc(),
    };
    if (products.length != requested.length) {
      throw const OnlineOrderException(
        409,
        'PRODUCT_UNAVAILABLE',
        'One or more products are unavailable',
      );
    }
    return requested.map((request) {
      final product = products[request.productId]!;
      final price = _double(product['retailPrice']);
      final cost = _double(product['costPrice']);
      final stock = _double(product['stockQuantity']);
      if (!price.isFinite || price < 0 || !cost.isFinite || cost < 0) {
        throw const OnlineOrderException(
          409,
          'PRODUCT_UNAVAILABLE',
          'One or more products are unavailable',
        );
      }
      if (!stock.isFinite || stock < request.quantity) {
        throw const OnlineOrderException(
          409,
          'OUT_OF_STOCK',
          'One or more products are out of stock',
        );
      }
      final baseName = product['name']?.toString().trim() ?? 'สินค้า';
      final displayName = request.specNote.isNotEmpty
          ? '$baseName [${request.specNote}]'
          : baseName;
      return <String, dynamic>{
        'productId': request.productId,
        'name': displayName,
        'quantity': request.quantity,
        'price': _round2(price),
        'subtotal': _round2(price * request.quantity),
        'grossProfit': math.max(0.0, (price - cost) * request.quantity),
      };
    }).toList();
  }

  Future<Map<String, String?>> _lockCoupon(
    MySQLConnection conn,
    String code,
    int customerId,
  ) async {
    await conn.execute(
      '''UPDATE reward_coupon
         SET status = CASE WHEN expires_at > NOW() THEN 'ACTIVE' ELSE 'EXPIRED' END,
             reserved_online_order_id = NULL, reserved_until = NULL
         WHERE coupon_code = :code AND status = 'RESERVED'
           AND (reserved_until IS NULL OR reserved_until <= NOW())''',
      {'code': code},
    );
    final result = await conn.execute(
      '''SELECT id, customer_id, discount_value, expires_at, status
         FROM reward_coupon WHERE coupon_code = :code LIMIT 1 FOR UPDATE''',
      {'code': code},
    );
    if (result.rows.isEmpty) {
      throw const OnlineOrderException(
        409,
        'COUPON_UNAVAILABLE',
        'Coupon is unavailable',
      );
    }
    final coupon = result.rows.first.assoc();
    final owner = int.tryParse(coupon['customer_id'] ?? '');
    final expiry = DateTime.tryParse(coupon['expires_at'] ?? '');
    final discount = _double(coupon['discount_value']);
    if (owner == null ||
        expiry == null ||
        !discount.isFinite ||
        discount <= 0 ||
        !OnlineOrderRules.couponReservable(
          status: coupon['status'] ?? '',
          couponCustomerId: owner,
          customerId: customerId,
          expiresAt: expiry,
          now: DateTime.now(),
        )) {
      throw const OnlineOrderException(
        409,
        'COUPON_UNAVAILABLE',
        'Coupon is unavailable',
      );
    }
    return coupon;
  }

  OnlineOrderResult _resultFromRow(
    Map<String, String?> row, {
    required bool isReplay,
  }) {
    var items = <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(row['itemsJson'] ?? '[]');
      if (decoded is List) {
        items = decoded
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      }
    } catch (_) {}
    return OnlineOrderResult(
      id: int.parse(row['id']!),
      orderNumber: row['orderNumber'] ?? '',
      totalAmount: _double(row['totalAmount']),
      deliveryFee: _double(row['deliveryFee']),
      grandTotal: _double(row['grandTotal']),
      distanceKm: _double(row['distanceKm']),
      couponDiscount: _double(row['couponDiscount']),
      couponCode: row['couponCode'],
      couponReservedUntil: row['couponReservedUntil'],
      items: items,
      deliveryType: row['deliveryType'] ?? 'pickup',
      deliveryAddress: row['deliveryAddress'] ?? '',
      gpsLocation: row['gpsLocation'] ?? '',
      notes: row['notes'] ?? '',
      isReplay: isReplay,
    );
  }

  static String _orderNumber(String requestId) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'ON-${now.year}${two(now.month)}${two(now.day)}-${requestId.substring(0, 8).toUpperCase()}';
  }

  static String _databaseDate(DateTime value) {
    String two(int part) => part.toString().padLeft(2, '0');
    return '${value.year.toString().padLeft(4, '0')}-${two(value.month)}-${two(value.day)} '
        '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
  }

  static double _double(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? 0;

  static double _round2(num value) => (value * 100).round() / 100;
}
