import 'dart:convert';
import 'dart:math' as math;
import 'package:decimal/decimal.dart';
import '../../models/order_item.dart';
import '../../models/promotion.dart';
import 'price_calculation_service.dart';

class OrderPromoUsageRecord {
  final int promotionId;
  final String promotionName;
  final String promotionType;
  final double discountAmount;
  final Promotion? snapshot;

  const OrderPromoUsageRecord({
    required this.promotionId,
    required this.promotionName,
    required this.promotionType,
    required this.discountAmount,
    this.snapshot,
  });

  factory OrderPromoUsageRecord.fromMap(Map<String, dynamic> map) {
    Promotion? snap;
    final rawSnap = map['promo_snapshot'];
    if (rawSnap != null) {
      try {
        final decoded = rawSnap is String
            ? jsonDecode(rawSnap)
            : (rawSnap is Map ? Map<String, dynamic>.from(rawSnap) : null);
        if (decoded is Map<String, dynamic>) {
          snap = Promotion.fromJson(decoded);
        } else if (decoded is Map) {
          snap = Promotion.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return OrderPromoUsageRecord(
      promotionId: int.tryParse(map['promotion_id']?.toString() ?? '0') ?? 0,
      promotionName: map['promotion_name']?.toString() ?? 'โปรโมชัน',
      promotionType: map['promotion_type']?.toString() ?? 'simple',
      discountAmount:
          double.tryParse(map['discount_amount']?.toString() ?? '0') ?? 0.0,
      snapshot: snap,
    );
  }
}

class PromoReturnLineInput {
  final int itemId;
  final int productId;
  final String productName;
  final Decimal purchasedQty;
  final Decimal unitPrice;
  final Decimal itemTotal;
  final Decimal previouslyReturnedQty;
  final Decimal previouslyRefundedTotal;
  final Decimal proRataLineRefund;

  const PromoReturnLineInput({
    required this.itemId,
    required this.productId,
    required this.productName,
    required this.purchasedQty,
    required this.unitPrice,
    required this.itemTotal,
    required this.previouslyReturnedQty,
    required this.previouslyRefundedTotal,
    required this.proRataLineRefund,
  });
}

class PromoReturnEvaluation {
  final bool hasPromotions;
  final bool isPromoBrokenByPartialReturn;
  final Decimal totalRefundThisTime;
  final Decimal proRataRefundWithoutClawback;
  final Decimal lostPromoDiscount;
  final Decimal keptPromoDiscount;
  final Map<int, Decimal> allocatedRefundByItemId;
  final Map<int, List<String>> itemPromoBadges;
  final Set<int> promoLinkedItemIds;
  final String? warningMessage;

  const PromoReturnEvaluation({
    required this.hasPromotions,
    required this.isPromoBrokenByPartialReturn,
    required this.totalRefundThisTime,
    required this.proRataRefundWithoutClawback,
    required this.lostPromoDiscount,
    required this.keptPromoDiscount,
    required this.allocatedRefundByItemId,
    required this.itemPromoBadges,
    required this.promoLinkedItemIds,
    this.warningMessage,
  });
}

class PromoReturnCalculator {
  final PriceCalculationService _priceCalc;

  PromoReturnCalculator({PriceCalculationService? priceCalc})
      : _priceCalc = priceCalc ?? PriceCalculationService();

  static double _round2(double v) => (v * 100).roundToDouble() / 100.0;
  static Decimal _dec2(double v) => Decimal.parse(_round2(v).toStringAsFixed(2));

  /// Extracts condition & gift product IDs from a Promotion.
  static ({Set<int> conditionIds, Set<int> giftIds, bool sameItemFree})
      extractProductIds(Promotion p) {
    final condIds = <int>{};
    final giftIds = <int>{};
    final c = p.conditions;
    final r = p.rewards;

    List<int> parseIds(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .map((e) => int.tryParse(e.toString()) ?? 0)
          .where((id) => id > 0)
          .toList();
    }

    if (c.containsKey('buy_items') && c['buy_items'] is List) {
      for (final entry in (c['buy_items'] as List)) {
        if (entry is Map) {
          condIds.addAll(parseIds(entry['product_ids']));
          final single = int.tryParse(entry['product_id']?.toString() ?? '0') ?? 0;
          if (single > 0) condIds.add(single);
        }
      }
    }
    if (c.containsKey('nth_item') && c['nth_item'] is Map) {
      condIds.addAll(parseIds((c['nth_item'] as Map)['product_ids']));
    }
    if (c.containsKey('target_products')) {
      condIds.addAll(parseIds(c['target_products']));
    }
    if (r.containsKey('get_items') && r['get_items'] is List) {
      for (final entry in (r['get_items'] as List)) {
        if (entry is Map) {
          final gid = int.tryParse(entry['product_id']?.toString() ?? '0') ?? 0;
          if (gid > 0) giftIds.add(gid);
        }
      }
    }

    final sameItem = r['same_item_free'] == true ||
        (condIds.isNotEmpty &&
            giftIds.isNotEmpty &&
            giftIds.every((id) => condIds.contains(id)));

    return (conditionIds: condIds, giftIds: giftIds, sameItemFree: sameItem);
  }

  /// Finds all promotions that reference [productId] as buyer or free gift (for No-Receipt warning).
  static List<Promotion> findPromotionsForProduct(
    int productId,
    List<Promotion> promotions,
  ) {
    if (productId <= 0) return const [];
    final matches = <Promotion>[];
    for (final p in promotions) {
      final ids = extractProductIds(p);
      if (ids.conditionIds.contains(productId) ||
          ids.giftIds.contains(productId)) {
        matches.add(p);
      }
    }
    return matches;
  }

  /// Evaluates exact refund for a bill with promotions:
  /// - Builds per-row cashier badges (`[🎁 ของแถมจากโปร]`, `[🎁 โปร 1 แถม 1]`, `[🏷️ ร่วมโปร]`)
  /// - Re-evaluates promotions on the items the customer KEEPS after this return
  /// - Claws back unearned promo discounts / unreturned free gifts automatically so the store never loses money
  PromoReturnEvaluation evaluate({
    required double orderBillDiscount,
    required List<PromoReturnLineInput> lines,
    required Map<int, Decimal> selectedReturnQtyByItemId,
    required List<OrderPromoUsageRecord> promoRecords,
  }) {
    final Map<int, List<String>> badges = {};
    final Set<int> promoLinkedItemIds = {};
    final List<Promotion> snapshots = [];
    double recordedPromoDiscount = 0.0;

    for (final rec in promoRecords) {
      recordedPromoDiscount += rec.discountAmount;
      if (rec.snapshot != null) {
        snapshots.add(rec.snapshot!);
      }
    }

    // Build badges per line item
    for (final line in lines) {
      final itemBadges = <String>[];
      for (final rec in promoRecords) {
        final snap = rec.snapshot;
        if (snap == null) continue;
        final ids = extractProductIds(snap);
        if (ids.sameItemFree && ids.conditionIds.contains(line.productId)) {
          itemBadges.add('🎁 โปรแถมตัวเดิม: ${rec.promotionName}');
          promoLinkedItemIds.add(line.itemId);
        } else {
          if (ids.giftIds.contains(line.productId)) {
            itemBadges.add('🎁 ของแถมจากโปร: ${rec.promotionName}');
            promoLinkedItemIds.add(line.itemId);
          } else if (ids.conditionIds.contains(line.productId)) {
            itemBadges.add('🏷️ สินค้าโปร: ${rec.promotionName}');
            promoLinkedItemIds.add(line.itemId);
          }
        }
      }
      if (itemBadges.isNotEmpty) {
        badges[line.itemId] = itemBadges;
      }
    }

    // Sum naive pro-rata refund for selected items
    Decimal proRataTotal = Decimal.zero;
    final selectedItemIds = <int>[];
    for (final line in lines) {
      final selQty = selectedReturnQtyByItemId[line.itemId] ?? Decimal.zero;
      if (selQty > Decimal.zero) {
        selectedItemIds.add(line.itemId);
        proRataTotal += line.proRataLineRefund;
      }
    }

    // If order had no promotion snapshots, keep exact existing pro-rata behavior
    if (promoRecords.isEmpty || snapshots.isEmpty) {
      final map = <int, Decimal>{
        for (final line in lines)
          if ((selectedReturnQtyByItemId[line.itemId] ?? Decimal.zero) >
              Decimal.zero)
            line.itemId: line.proRataLineRefund,
      };
      return PromoReturnEvaluation(
        hasPromotions: promoRecords.isNotEmpty,
        isPromoBrokenByPartialReturn: false,
        totalRefundThisTime: proRataTotal,
        proRataRefundWithoutClawback: proRataTotal,
        lostPromoDiscount: Decimal.zero,
        keptPromoDiscount: Decimal.zero,
        allocatedRefundByItemId: map,
        itemPromoBadges: badges,
        promoLinkedItemIds: promoLinkedItemIds,
      );
    }

    // If nothing selected yet, return badges & promo metadata ready for UI
    if (selectedItemIds.isEmpty) {
      return PromoReturnEvaluation(
        hasPromotions: true,
        isPromoBrokenByPartialReturn: false,
        totalRefundThisTime: Decimal.zero,
        proRataRefundWithoutClawback: Decimal.zero,
        lostPromoDiscount: Decimal.zero,
        keptPromoDiscount: _dec2(recordedPromoDiscount),
        allocatedRefundByItemId: const {},
        itemPromoBadges: badges,
        promoLinkedItemIds: promoLinkedItemIds,
      );
    }

    // Normalize snapshots so expiry/time/member restrictions don't disqualify items originally bought under the promo
    final normalizedPromos = snapshots
        .map((p) => Promotion(
              id: p.id,
              name: p.name,
              type: p.type,
              priority: p.priority,
              isActive: true,
              memberOnly: false,
              conditions: p.conditions,
              rewards: p.rewards,
            ))
        .toList();

    double originalGrossTotal = 0.0;
    double totalPrevRefunded = 0.0;
    double returnedGrossThisTime = 0.0;
    final List<OrderItem> keptCart = [];

    for (final line in lines) {
      final pQty = line.purchasedQty.toDouble();
      final lTot = line.itemTotal.toDouble();
      final prevQty = line.previouslyReturnedQty.toDouble();
      final prevRef = line.previouslyRefundedTotal.toDouble();
      final retQty =
          (selectedReturnQtyByItemId[line.itemId] ?? Decimal.zero).toDouble();

      originalGrossTotal += lTot;
      totalPrevRefunded += prevRef;

      final effectiveUnit = pQty > 0 ? (lTot / pQty) : line.unitPrice.toDouble();
      if (retQty > 0) {
        returnedGrossThisTime += effectiveUnit * retQty;
      }

      final keptQty = math.max(0.0, pQty - prevQty - retQty);
      if (keptQty > 0.0001) {
        final keptLineTotal = _round2(effectiveUnit * keptQty);
        keptCart.add(OrderItem(
          productId: line.productId,
          productName: line.productName,
          quantity: Decimal.parse(keptQty.toStringAsFixed(4)),
          price: Decimal.parse(effectiveUnit.toStringAsFixed(4)),
          discount: Decimal.zero,
          total: _dec2(keptLineTotal),
        ));
      }
    }

    final cappedPromoDisc = math.min(orderBillDiscount, recordedPromoDiscount);
    final manualBillDisc = math.max(0.0, orderBillDiscount - cappedPromoDisc);
    final originalNetPaid = math.max(0.0, originalGrossTotal - orderBillDiscount);

    double keptPromoDisc = 0.0;
    double keptNetPayable = 0.0;

    if (keptCart.isNotEmpty) {
      final keptSubtotal =
          keptCart.fold<double>(0.0, (s, i) => s + i.total.toDouble());
      final promoRes =
          _priceCalc.calculatePromotions(keptCart, normalizedPromos);
      keptPromoDisc = promoRes.discountAmount.toDouble();
      final keptManualDisc = originalGrossTotal > 0
          ? _round2(manualBillDisc * (keptSubtotal / originalGrossTotal))
          : 0.0;
      keptNetPayable =
          math.max(0.0, _round2(keptSubtotal - keptPromoDisc - keptManualDisc));
    }

    final allowedCumulativeRefund =
        math.max(0.0, _round2(originalNetPaid - keptNetPayable));
    final rawRefundThisTime =
        math.max(0.0, _round2(allowedCumulativeRefund - totalPrevRefunded));
    final finalRefundDouble =
        _round2(math.min(returnedGrossThisTime, rawRefundThisTime));
    final finalRefundDec = _dec2(finalRefundDouble);

    final lostPromoDouble = keptCart.isEmpty
        ? 0.0
        : math.max(0.0, _round2(cappedPromoDisc - keptPromoDisc));
    final isBroken = keptCart.isNotEmpty && lostPromoDouble > 0.009;

    // Distribute finalRefundDec across selected lines proportionally using Hamilton largest remainder
    final targetCents = (finalRefundDouble * 100).round();
    final Map<int, int> centsByItem = {};
    final List<({int id, double rem})> remainders = [];
    int distributed = 0;

    // Weight by proRataLineRefund if > 0, else by returned gross
    final weights = <int, double>{};
    double weightSum = 0.0;
    for (final line in lines) {
      final selQty =
          (selectedReturnQtyByItemId[line.itemId] ?? Decimal.zero).toDouble();
      if (selQty <= 0) continue;
      final w = line.proRataLineRefund.toDouble() > 0
          ? line.proRataLineRefund.toDouble()
          : (line.unitPrice.toDouble() * selQty);
      weights[line.itemId] = w;
      weightSum += w;
    }

    for (final itemId in selectedItemIds) {
      if (targetCents <= 0 || weightSum <= 0) {
        centsByItem[itemId] = 0;
        continue;
      }
      final exact = (weights[itemId]! / weightSum) * targetCents;
      final fl = exact.floor();
      centsByItem[itemId] = fl;
      distributed += fl;
      remainders.add((id: itemId, rem: exact - fl));
    }

    int remCents = targetCents - distributed;
    remainders.sort((a, b) {
      final c = b.rem.compareTo(a.rem);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    for (final r in remainders) {
      if (remCents <= 0) break;
      centsByItem[r.id] = (centsByItem[r.id] ?? 0) + 1;
      remCents--;
    }

    final allocatedMap = <int, Decimal>{
      for (final entry in centsByItem.entries)
        entry.key: Decimal.parse((entry.value / 100.0).toStringAsFixed(2)),
    };

    String? warn;
    if (isBroken) {
      if (finalRefundDouble <= 0.009) {
        warn =
            'คืนสินค้าไม่ครบคู่โปรโมชัน! สินค้าที่ลูกค้าเก็บไว้ต้องคิดราคาเต็ม (หักส่วนลดโปรคืน ฿${lostPromoDouble.toStringAsFixed(2)}) ทำให้ยอดเงินคืนเป็น ฿0.00 กรุณานำสินค้าของแถม/คู่โปรมาคืนพร้อมกัน';
      } else {
        warn =
            'รายการที่เหลือหลุดเงื่อนไขโปรโมชัน ระบบหักส่วนลดโปร/มูลค่าของแถมที่ลูกค้าเก็บไว้คืน ฿${lostPromoDouble.toStringAsFixed(2)} อัตโนมัติ (คงเหลือเงินคืนสุทธิ ฿${finalRefundDouble.toStringAsFixed(2)})';
      }
    }

    return PromoReturnEvaluation(
      hasPromotions: true,
      isPromoBrokenByPartialReturn: isBroken,
      totalRefundThisTime: finalRefundDec,
      proRataRefundWithoutClawback: proRataTotal,
      lostPromoDiscount: _dec2(lostPromoDouble),
      keptPromoDiscount: _dec2(keptPromoDisc),
      allocatedRefundByItemId: allocatedMap,
      itemPromoBadges: badges,
      promoLinkedItemIds: promoLinkedItemIds,
      warningMessage: warn,
    );
  }
}
