part of 'online_order_service.dart';

class OnlineOrderException implements Exception {
  const OnlineOrderException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;
}

class OnlineOrderItemInput {
  const OnlineOrderItemInput({
    required this.productId,
    required this.quantity,
    this.specNote = '',
  });

  final int productId;
  final double quantity;
  final String specNote;

  Map<String, dynamic> toCanonicalJson() => {
    'productId': productId,
    'quantity': quantity,
    if (specNote.isNotEmpty) 'specNote': specNote,
  };
}

class OnlineOrderInput {
  const OnlineOrderInput({
    required this.clientRequestId,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryType,
    required this.deliveryAddress,
    required this.gpsLocation,
    required this.notes,
    required this.couponCode,
    required this.items,
  });

  final String clientRequestId;
  final String customerName;
  final String customerPhone;
  final String deliveryType;
  final String deliveryAddress;
  final String gpsLocation;
  final String notes;
  final String? couponCode;
  final List<OnlineOrderItemInput> items;

  String payloadHash({String? lineSubject}) {
    final canonical = jsonEncode({
      'lineSubject': lineSubject ?? '',
      'customerName': customerName,
      'customerPhone': customerPhone,
      'deliveryType': deliveryType,
      'deliveryAddress': deliveryAddress,
      'gpsLocation': gpsLocation,
      'notes': notes,
      'couponCode': couponCode ?? '',
      'items': items.map((item) => item.toCanonicalJson()).toList(),
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }
}

class DeliveryEstimate {
  const DeliveryEstimate({required this.distanceKm, required this.fee});

  final double distanceKm;
  final double fee;
}

class OnlineOrderResult {
  const OnlineOrderResult({
    required this.id,
    required this.orderNumber,
    required this.totalAmount,
    required this.deliveryFee,
    required this.grandTotal,
    required this.distanceKm,
    required this.couponDiscount,
    required this.couponCode,
    required this.couponReservedUntil,
    required this.items,
    required this.deliveryType,
    required this.deliveryAddress,
    required this.gpsLocation,
    required this.notes,
    required this.isReplay,
  });

  final int id;
  final String orderNumber;
  final double totalAmount;
  final double deliveryFee;
  final double grandTotal;
  final double distanceKm;
  final double couponDiscount;
  final String? couponCode;
  final String? couponReservedUntil;
  final List<Map<String, dynamic>> items;
  final String deliveryType;
  final String deliveryAddress;
  final String gpsLocation;
  final String notes;
  final bool isReplay;
}

class OnlineOrderRules {
  static const shopLatitude = 16.160189;
  static const shopLongitude = 100.802307;
  static const allowedStatuses = {
    'PENDING',
    'CONFIRMED',
    'PREPARING',
    'READY',
    'DISPATCHED',
    'SHIPPING',
    'PAID',
    'COMPLETED',
    'CANCELLED',
    'REJECTED',
  };

  static OnlineOrderInput parseInput(Map<String, dynamic> body) {
    final requestId = validateClientRequestId(
      _requiredText(body['clientRequestId'], 36, 'clientRequestId'),
    );
    final name = _requiredText(body['customerName'], 255, 'customerName');
    final phone = _requiredText(body['customerPhone'], 50, 'customerPhone');
    if (!RegExp(r'^[0-9+().\-\s]{5,50}$').hasMatch(phone)) {
      throw const OnlineOrderException(
        400,
        'INVALID_CONTACT',
        'Invalid customer contact',
      );
    }
    final deliveryType = _requiredText(
      body['deliveryType'],
      20,
      'deliveryType',
    ).toLowerCase();
    if (deliveryType != 'pickup' && deliveryType != 'delivery') {
      throw const OnlineOrderException(
        400,
        'INVALID_DELIVERY',
        'Invalid delivery type',
      );
    }
    final rawAddress = _optionalText(body['deliveryAddress'], 2000);
    if (deliveryType == 'delivery' && rawAddress.isEmpty) {
      throw const OnlineOrderException(
        400,
        'INVALID_DELIVERY',
        'Delivery address is required',
      );
    }
    final gps = _optionalText(body['gpsLocation'], 255);
    final notes = _optionalText(body['notes'], 2000);
    final rawCoupon = _optionalText(body['couponCode'], 20).toUpperCase();
    if (rawCoupon.isNotEmpty &&
        !RegExp(r'^[A-Z0-9-]{4,20}$').hasMatch(rawCoupon)) {
      throw const OnlineOrderException(
        400,
        'INVALID_COUPON',
        'Invalid coupon code',
      );
    }
    final items = canonicalItems(body['items']);
    return OnlineOrderInput(
      clientRequestId: requestId,
      customerName: name,
      customerPhone: phone,
      deliveryType: deliveryType,
      deliveryAddress: deliveryType == 'pickup' ? 'รับเองที่ร้าน' : rawAddress,
      gpsLocation: deliveryType == 'pickup' ? '' : gps,
      notes: notes,
      couponCode: rawCoupon.isEmpty ? null : rawCoupon,
      items: items,
    );
  }

  static String validateClientRequestId(String input) {
    final value = input.trim().toLowerCase();
    if (!RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    ).hasMatch(value)) {
      throw const OnlineOrderException(
        400,
        'INVALID_CLIENT_REQUEST_ID',
        'A valid clientRequestId UUID is required',
      );
    }
    return value;
  }

  static bool isDuplicateKeyError(Object error) =>
      error is MySQLServerException && error.errorCode == 1062;

  static bool isIdempotentReplay(String? storedHash, String requestedHash) =>
      storedHash != null && storedHash == requestedHash;

  static List<OnlineOrderItemInput> canonicalItems(dynamic raw) {
    if (raw is! List || raw.isEmpty || raw.length > 100) {
      throw const OnlineOrderException(
        400,
        'INVALID_ITEMS',
        'Invalid order items',
      );
    }
    final quantities = <int, double>{};
    final specs = <int, List<String>>{};
    for (final value in raw) {
      if (value is! Map) {
        throw const OnlineOrderException(
          400,
          'INVALID_ITEMS',
          'Invalid order items',
        );
      }
      final productId = int.tryParse(value['productId']?.toString() ?? '');
      final quantity = double.tryParse(value['quantity']?.toString() ?? '');
      if (productId == null ||
          productId <= 0 ||
          quantity == null ||
          !quantity.isFinite ||
          quantity <= 0 ||
          quantity > 100000) {
        throw const OnlineOrderException(
          400,
          'INVALID_ITEMS',
          'Invalid order items',
        );
      }
      final combined = (quantities[productId] ?? 0) + quantity;
      if (!combined.isFinite || combined > 100000) {
        throw const OnlineOrderException(
          400,
          'INVALID_ITEMS',
          'Invalid order items',
        );
      }
      quantities[productId] = combined;

      final cutBreakdown = _optionalText(value['cutBreakdown'], 500);
      final colorCode = _optionalText(value['colorCode'], 100);
      final customNote = _optionalText(value['customNote'], 500);
      final specParts = <String>[
        if (colorCode.isNotEmpty) 'รหัสสี $colorCode',
        if (cutBreakdown.isNotEmpty) 'ตัด $cutBreakdown',
        if (customNote.isNotEmpty) customNote,
      ];
      if (specParts.isNotEmpty) {
        final combinedSpec = specParts.join(' · ');
        final list = specs.putIfAbsent(productId, () => <String>[]);
        if (!list.contains(combinedSpec)) {
          list.add(combinedSpec);
        }
      }
    }
    final ids = quantities.keys.toList()..sort();
    return ids
        .map(
          (id) => OnlineOrderItemInput(
            productId: id,
            quantity: quantities[id]!,
            specNote: (specs[id] ?? const <String>[]).join(' | '),
          ),
        )
        .toList();
  }

  static DeliveryEstimate deliveryEstimate({
    required String deliveryType,
    required String gpsLocation,
    required double grossProfit,
  }) {
    if (deliveryType == 'pickup') {
      return const DeliveryEstimate(distanceKm: 0, fee: 0);
    }
    final coordinates = _coordinates(gpsLocation);
    if (coordinates == null) {
      return const DeliveryEstimate(distanceKm: 0, fee: 0);
    }
    final distance = _round3(
      _haversineKm(
            shopLatitude,
            shopLongitude,
            coordinates.$1,
            coordinates.$2,
          ) *
          1.35,
    );
    double fee;
    if (distance <= 5.0) {
      fee = 50;
    } else if (distance <= 10.0) {
      fee = 100;
    } else if (distance <= 15.0) {
      fee = 150;
    } else if (distance <= 20.0) {
      fee = 200;
    } else if (distance <= 30.0) {
      fee = 300;
    } else {
      fee = (300 + ((distance - 30) * 12).round()).toDouble();
    }
    return DeliveryEstimate(distanceKm: distance, fee: fee);
  }

  static bool canTransition(String current, String target) {
    if (!allowedStatuses.contains(current) ||
        !allowedStatuses.contains(target)) {
      return false;
    }
    if (current == target) return true;
    const transitions = <String, Set<String>>{
      'PENDING': {'CONFIRMED', 'COMPLETED', 'CANCELLED', 'REJECTED'},
      'CONFIRMED': {
        'PREPARING',
        'DISPATCHED',
        'COMPLETED',
        'CANCELLED',
        'REJECTED',
      },
      'PREPARING': {'READY', 'DISPATCHED', 'COMPLETED', 'CANCELLED'},
      'READY': {'DISPATCHED', 'COMPLETED', 'CANCELLED'},
      'DISPATCHED': {'SHIPPING', 'COMPLETED', 'CANCELLED'},
      'SHIPPING': {'COMPLETED', 'CANCELLED'},
      'PAID': {'COMPLETED', 'CANCELLED'},
    };
    return transitions[current]?.contains(target) ?? false;
  }

  static bool couponReservable({
    required String status,
    required int couponCustomerId,
    required int customerId,
    required DateTime expiresAt,
    required DateTime now,
  }) =>
      status == 'ACTIVE' &&
      couponCustomerId == customerId &&
      expiresAt.isAfter(now);

  static String _requiredText(dynamic value, int maxLength, String field) {
    if (value is! String) {
      throw OnlineOrderException(400, 'INVALID_$field', 'Invalid order data');
    }
    final text = value.trim();
    if (text.isEmpty || text.length > maxLength) {
      throw OnlineOrderException(400, 'INVALID_$field', 'Invalid order data');
    }
    return text;
  }

  static String _optionalText(dynamic value, int maxLength) {
    if (value == null) return '';
    if (value is! String) {
      throw const OnlineOrderException(
        400,
        'INVALID_ORDER_DATA',
        'Invalid order data',
      );
    }
    final text = value.trim();
    if (text.length > maxLength) {
      throw const OnlineOrderException(
        400,
        'INVALID_ORDER_DATA',
        'Invalid order data',
      );
    }
    return text;
  }

  static (double, double)? _coordinates(String input) {
    final match = RegExp(
      r'(-?\d{1,2}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)',
    ).firstMatch(input);
    if (match == null) return null;
    final lat = double.tryParse(match.group(1)!);
    final lng = double.tryParse(match.group(2)!);
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return null;
    }
    return (lat, lng);
  }

  static double _haversineKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const radius = 6371.0;
    double radians(double value) => value * math.pi / 180;
    final dLat = radians(lat2 - lat1);
    final dLon = radians(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(radians(lat1)) *
            math.cos(radians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return radius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _round3(double value) => (value * 1000).round() / 1000;
}
