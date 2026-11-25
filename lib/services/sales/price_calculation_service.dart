import 'dart:math' as math;
import 'package:decimal/decimal.dart';
import '../../models/order_item.dart';
import '../../models/customer.dart';
import '../../models/member_tier.dart';
import '../../models/product.dart';
import '../../models/product_price_tier.dart';
import '../../models/promotion.dart';

/// Breakdown of a single promotion applied in the cart.
class AppliedPromotionDetail {
  final Promotion promotion;
  final Decimal discountAmount;
  final double fulfilledGiftQty;
  final double missingGiftQty;

  const AppliedPromotionDetail({
    required this.promotion,
    required this.discountAmount,
    this.fulfilledGiftQty = 0.0,
    this.missingGiftQty = 0.0,
  });
}

/// ผลลัพธ์โปรโมชั่นที่ apply แล้ว
class PromotionResult {
  final Decimal discountAmount;
  final Promotion? appliedPromotion; // โปรหลักตัวแรก (backward compatible)
  final List<Promotion> appliedPromotions; // โปรทั้งหมดที่ apply ร่วมกันได้ในบิล
  final List<AppliedPromotionDetail> appliedDetails;
  final List<FreeItemRequest> freeItems; // รายการแถมฟรีที่ยังขาดในตะกร้า

  PromotionResult({
    Decimal? discountAmount,
    this.appliedPromotion,
    List<Promotion>? appliedPromotions,
    this.appliedDetails = const [],
    this.freeItems = const [],
  })  : discountAmount = discountAmount ?? Decimal.zero,
        appliedPromotions = appliedPromotions ??
            (appliedPromotion != null ? [appliedPromotion] : const []);
}

/// รายการโปรแถมฟรีที่ยังขาด (ต้องยิง/เลือกเพิ่มในบิล)
class FreeItemRequest {
  final int productId;
  final List<int> eligibleProductIds;
  final double quantity;
  final Promotion? promotion;
  final bool isSameItemAsCondition;

  FreeItemRequest({
    required this.productId,
    List<int>? eligibleProductIds,
    required this.quantity,
    this.promotion,
    this.isSameItemAsCondition = false,
  }) : eligibleProductIds = eligibleProductIds ??
            (productId > 0 ? [productId] : const []);
}

class _PoolEntry {
  final int cartIndex;
  final int productId;
  final double unitPrice;
  double remainingQty;

  _PoolEntry({
    required this.cartIndex,
    required this.productId,
    required this.unitPrice,
    required this.remainingQty,
  });
}

enum VatType {
  none('ไม่คิด'),
  included('Vat In'),
  excluded('Vat Out');

  final String label;
  const VatType(this.label);
}

class PriceCalculationResult {
  final Decimal totalBeforeDiscount;
  final Decimal billDiscountAmount; // Original manual discount
  final Decimal extraDiscountAmount; // New Extra Manual Discount
  final Decimal subtotalAfterBillDiscount;
  final Decimal promoDiscountAmount;
  final Decimal subtotalAfterPromo;
  final Decimal pointDiscountAmount; // ส่วนลดแต้ม
  final Decimal couponDiscountAmount; // ส่วนลดคูปอง ก่อน VAT
  final Decimal subtotalAfterPoints; // ยอดหลังหักแต้ม
  final Decimal vatAmount;
  final Decimal grandTotal;
  final Decimal netTotal; // Excludes VAT if VAT is included

  PriceCalculationResult({
    required this.totalBeforeDiscount,
    required this.billDiscountAmount,
    required this.extraDiscountAmount,
    required this.subtotalAfterBillDiscount,
    required this.promoDiscountAmount,
    required this.subtotalAfterPromo,
    required this.pointDiscountAmount,
    required this.couponDiscountAmount,
    required this.subtotalAfterPoints,
    required this.vatAmount,
    required this.grandTotal,
    required this.netTotal,
  });
}

class PriceCalculationService {
  Decimal toDecimal(double val) => Decimal.parse(val.toString());

  double _globalMemberDiscountRate = 0.0;

  void updateSettings({double? memberDiscountRate}) {
    if (memberDiscountRate != null) {
      _globalMemberDiscountRate = memberDiscountRate;
    }
  }

  Decimal calculateUnitPrice({
    required Product product,
    required Decimal quantity,
    Customer? customer,
    MemberTier? customerTier,
  }) {
    Decimal basePrice = product.retailPriceDecimal;

    if (customer != null) {
      if (customerTier != null) {
        if (customerTier.priceLevel == 'wholesale') {
          basePrice = product.wholesalePriceDecimal != Decimal.zero
              ? product.wholesalePriceDecimal
              : product.retailPriceDecimal;
        } else if (customerTier.priceLevel == 'member') {
          if (product.memberRetailPrice != null &&
              product.memberRetailPrice! > 0) {
            basePrice = product.memberRetailPriceDecimal;
          }
        }
      } else if (product.memberRetailPrice != null &&
          product.memberRetailPrice! > 0) {
        basePrice = product.memberRetailPriceDecimal;
      }
    }

    if (product.priceTiers != null && product.priceTiers!.isNotEmpty) {
      ProductPriceTier? bestTier;
      for (var tier in product.priceTiers!) {
        if (quantity >= toDecimal(tier.minQuantity.toDouble())) {
          if (bestTier == null || tier.minQuantity > bestTier.minQuantity) {
            bestTier = tier;
          }
        }
      }

      if (bestTier != null) {
        basePrice = toDecimal(bestTier.price);
      }
    }

    return basePrice;
  }

  /// Update item totals (price * qty - itemDiscount)
  OrderItem recalculateItemTotal(OrderItem item) {
    final rawTotal = item.price * item.quantity;
    Decimal effectiveDiscount = Decimal.zero;
    if (item.quantity > Decimal.zero) {
      effectiveDiscount = item.discount > rawTotal
          ? rawTotal
          : (item.discount < Decimal.zero ? Decimal.zero : item.discount);
    }
    final netTotal = rawTotal - effectiveDiscount;

    return item.copyWith(
      discount: effectiveDiscount,
      total: netTotal,
    );
  }

  bool _isBillSpendPromo(Promotion p) {
    final c = p.conditions;
    return c.containsKey('min_spend') &&
        !c.containsKey('buy_items') &&
        !c.containsKey('target_products') &&
        !c.containsKey('nth_item');
  }

  List<int> _parseIntList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => int.tryParse(e.toString()) ?? 0)
        .where((id) => id > 0)
        .toList();
  }

  /// คำนวณโปรโมชั่นแบบรองรับ:
  /// - 1 แถม 1 / ซื้อ X แถม Y (แบบ CJ: ถ้ายิงครบแล้วหักเป็นส่วนลดอัตโนมัติ, ถ้ายิงไม่ครบส่ง pending freeItems ให้แจ้งก่อนจ่าย)
  /// - ซื้อครบชุด ชิ้นที่ 2 ลดราคา / ลด % / ราคาพิเศษ (nth_item)
  /// - ลดเฉพาะรายการสินค้า (target_products)
  /// - ยอดซื้อครบทั้งบิล (min_spend — คำนวณหลังหักส่วนลดโปรอื่นแล้วเสมอ)
  /// - การซ้อนโปรโมชัน (stack_mode: exclusive / stack_all / stack_selected)
  PromotionResult calculatePromotions(
    List<OrderItem> cart,
    List<Promotion> activePromotions, {
    Set<int> dismissedPromoIds = const {},
    Set<int> declinedFreeGiftPromoIds = const {},
    Customer? customer,
  }) {
    if (activePromotions.isEmpty || cart.isEmpty) {
      return PromotionResult();
    }

    // Track legacy 🎁 rows separately so older held bills still work cleanly.
    final Map<int, double> legacyGiftQtyByProduct = {};
    final List<_PoolEntry> pool = [];
    Decimal cartTotal = Decimal.zero;

    for (int i = 0; i < cart.length; i++) {
      final item = cart[i];
      if (item.quantity <= Decimal.zero) continue;
      if (item.comment.contains('🎁')) {
        legacyGiftQtyByProduct[item.productId] =
            (legacyGiftQtyByProduct[item.productId] ?? 0.0) +
                item.quantity.toDouble();
        continue;
      }
      final qtyDouble = item.quantity.toDouble();
      final totalDouble = item.total.toDouble();
      final effectiveUnitPrice = qtyDouble > 0 ? (totalDouble / qtyDouble) : 0.0;
      pool.add(_PoolEntry(
        cartIndex: i,
        productId: item.productId,
        unitPrice: effectiveUnitPrice,
        remainingQty: qtyDouble,
      ));
      cartTotal += item.total;
    }

    if (pool.isEmpty) {
      return PromotionResult();
    }

    final candidates = activePromotions
        .where((p) =>
            p.isValid &&
            !dismissedPromoIds.contains(p.id) &&
            (!p.memberOnly || customer != null))
        .toList()
      ..sort((a, b) {
        if (b.priority != a.priority) return b.priority.compareTo(a.priority);
        return b.id.compareTo(a.id);
      });

    if (candidates.isEmpty) {
      return PromotionResult();
    }

    // Separate item-level promos from bill-level min_spend promos so item-level
    // discounts always reduce net spend BEFORE checking bill min_spend thresholds.
    // Exception: if a higher-priority exclusive bill-level promo qualifies on its own,
    // honor strict priority.
    final List<Promotion> itemPromos = [];
    final List<Promotion> billPromos = [];
    for (final p in candidates) {
      if (_isBillSpendPromo(p)) {
        billPromos.add(p);
      } else {
        itemPromos.add(p);
      }
    }

    final int topItemPriority =
        itemPromos.isNotEmpty ? itemPromos.first.priority : -999999;

    final List<Promotion> orderedCandidates = [
      ...billPromos
          .where((p) => p.stackMode == 'exclusive' && p.priority > topItemPriority),
      ...itemPromos,
      ...billPromos
          .where((p) => !(p.stackMode == 'exclusive' && p.priority > topItemPriority)),
    ];

    final List<Promotion> appliedPromos = [];
    final List<AppliedPromotionDetail> appliedDetails = [];
    final List<FreeItemRequest> pendingFreeItems = [];
    Decimal totalPromoDiscount = Decimal.zero;

    double round2(double v) => (v * 100).roundToDouble() / 100.0;

    double consumeFromPool(
      List<int> targetIds,
      double qtyToConsume, {
      bool lowestPriceFirst = false,
      double? applyPercentDiscount,
      double? applyAmountDiscountPerUnit,
      double? applySpecialPrice,
      bool fullPriceAsDiscount = false,
    }) {
      if (qtyToConsume <= 0.0001) return 0.0;

      final matching = pool.where((e) =>
          e.remainingQty > 0.0001 &&
          (targetIds.isEmpty || targetIds.contains(e.productId))).toList();
      if (lowestPriceFirst) {
        matching.sort((a, b) => a.unitPrice.compareTo(b.unitPrice));
      }

      double left = qtyToConsume;
      double totalDisc = 0.0;
      for (final entry in matching) {
        if (left <= 0.0001) break;
        final take = math.min(entry.remainingQty, left);
        entry.remainingQty -= take;
        left -= take;

        if (fullPriceAsDiscount) {
          totalDisc += entry.unitPrice * take;
        } else if (applyPercentDiscount != null) {
          totalDisc += entry.unitPrice * (applyPercentDiscount / 100.0) * take;
        } else if (applyAmountDiscountPerUnit != null) {
          totalDisc += math.min(entry.unitPrice, applyAmountDiscountPerUnit) * take;
        } else if (applySpecialPrice != null) {
          totalDisc += math.max(0.0, entry.unitPrice - applySpecialPrice) * take;
        }
      }
      return round2(totalDisc);
    }

    double availableQty(List<int> targetIds) {
      double sum = 0.0;
      for (final entry in pool) {
        if (entry.remainingQty > 0.0001 &&
            (targetIds.isEmpty || targetIds.contains(entry.productId))) {
          sum += entry.remainingQty;
        }
      }
      return sum;
    }

    double availableValue(List<int> targetIds) {
      double sum = 0.0;
      for (final entry in pool) {
        if (entry.remainingQty > 0.0001 &&
            (targetIds.isEmpty || targetIds.contains(entry.productId))) {
          sum += entry.remainingQty * entry.unitPrice;
        }
      }
      return sum;
    }

    for (final promo in orderedCandidates) {
      if (appliedPromos.any((ap) => !ap.canStackWith(promo))) {
        continue;
      }

      final conditions = promo.conditions;
      final rewards = promo.rewards;
      final bool isRepeatable = conditions['repeatable'] != false;
      final String rewardType = rewards['type']?.toString() ?? '';

      double promoDiscountDouble = 0.0;
      bool promoMatched = false;
      double fulfilledGiftQty = 0.0;
      double missingGiftQty = 0.0;

      // ── 1. ซื้อ X ชิ้น ชิ้นที่ N ลดราคา / ราคาพิเศษ (nth_item) ────────────────
      if (conditions.containsKey('nth_item')) {
        final nth = conditions['nth_item'];
        if (nth is Map) {
          final targetIds = _parseIntList(nth['product_ids']);
          final buyQty =
              double.tryParse(nth['buy_qty']?.toString() ?? '2') ?? 2.0;
          if (buyQty >= 2.0 && targetIds.isNotEmpty) {
            final availQty = availableQty(targetIds);
            int sets = (availQty / buyQty).floor();
            if (!isRepeatable && sets > 1) sets = 1;

            if (sets > 0) {
              promoMatched = true;
              // Discounted units = 1 unit per set (lowest-priced unit(s) first),
              // rest of the set is consumed at full price.
              final double discountedUnits = sets.toDouble();
              final double fullPriceUnits = sets * (buyQty - 1.0);

              if (rewardType == 'discount_percent' ||
                  rewards.containsKey('discount_percent')) {
                final pct = double.tryParse(
                        rewards['discount_percent']?.toString() ?? '0') ??
                    0.0;
                promoDiscountDouble = consumeFromPool(
                  targetIds,
                  discountedUnits,
                  lowestPriceFirst: true,
                  applyPercentDiscount: pct,
                );
              } else if (rewardType == 'special_price' ||
                  rewards.containsKey('special_price')) {
                final sp = double.tryParse(
                        rewards['special_price']?.toString() ?? '0') ??
                    0.0;
                promoDiscountDouble = consumeFromPool(
                  targetIds,
                  discountedUnits,
                  lowestPriceFirst: true,
                  applySpecialPrice: sp,
                );
              } else {
                final amt = double.tryParse(
                        rewards['discount_amount']?.toString() ?? '0') ??
                    0.0;
                promoDiscountDouble = consumeFromPool(
                  targetIds,
                  discountedUnits,
                  lowestPriceFirst: true,
                  applyAmountDiscountPerUnit: amt,
                );
              }

              consumeFromPool(targetIds, fullPriceUnits);
            }
          }
        }
      }

      // ── 2. ซื้อตามจำนวน (buy_items) -> ของแถมหรือส่วนลด ─────────────────────
      else if (conditions.containsKey('buy_items')) {
        final buyItems = conditions['buy_items'];
        if (buyItems is List && buyItems.isNotEmpty && buyItems.first is Map) {
          final req = buyItems.first as Map;
          var matchedTargetIds = _parseIntList(req['product_ids']);
          if (matchedTargetIds.isEmpty && req['product_id'] != null) {
            final legacyId = int.tryParse(req['product_id'].toString()) ?? 0;
            if (legacyId > 0) matchedTargetIds = [legacyId];
          }
          final reqQty = double.tryParse(req['qty']?.toString() ?? '0') ?? 0.0;
          final availQty = availableQty(matchedTargetIds);

          if (reqQty > 0 && availQty >= reqQty - 0.0001) {
            if (rewardType == 'get_items' || rewards.containsKey('get_items')) {
              final rawGifts = rewards['get_items'];
              final List<int> giftIds = [];
              double giftPerSet =
                  double.tryParse(rewards['gift_qty']?.toString() ?? '') ?? 0.0;
              if (rawGifts is List) {
                for (final gi in rawGifts) {
                  if (gi is Map) {
                    final gid = int.tryParse(gi['product_id'].toString()) ?? 0;
                    if (gid > 0) giftIds.add(gid);
                    if (giftPerSet <= 0) {
                      giftPerSet =
                          double.tryParse(gi['qty']?.toString() ?? '1') ?? 1.0;
                    }
                  }
                }
              }
              if (giftPerSet <= 0) giftPerSet = 1.0;

              if (giftIds.isNotEmpty) {
                promoMatched = true;
                final bool isSameItem = rewards['same_item_free'] == true ||
                    (matchedTargetIds.isNotEmpty &&
                        giftIds.every((id) => matchedTargetIds.contains(id)));

                final bool isGiftDeclined =
                    declinedFreeGiftPromoIds.contains(promo.id);

                if (isSameItem) {
                  // Total bundle size is reqQty + giftPerSet (e.g. 1+1 = 2)
                  final bundleQty = reqQty + giftPerSet;
                  int completeSets =
                      ((availQty + 0.0001) / bundleQty).floor();
                  if (!isRepeatable && completeSets > 1) completeSets = 1;

                  if (completeSets > 0) {
                    final freeUnits = completeSets * giftPerSet;
                    final paidUnits = completeSets * reqQty;
                    promoDiscountDouble += consumeFromPool(
                      matchedTargetIds,
                      freeUnits,
                      lowestPriceFirst: true,
                      fullPriceAsDiscount: true,
                    );
                    consumeFromPool(matchedTargetIds, paidUnits);
                    fulfilledGiftQty += freeUnits;
                  }

                  final double remAvail = availableQty(matchedTargetIds);
                  final bool canTriggerAnother =
                      !isGiftDeclined && (isRepeatable || completeSets == 0);
                  if (canTriggerAnother && remAvail >= reqQty - 0.0001) {
                    int extraSets = ((remAvail + 0.0001) / reqQty).floor();
                    if (!isRepeatable && extraSets > 1) extraSets = 1;
                    if (extraSets > 0) {
                      consumeFromPool(matchedTargetIds, extraSets * reqQty);
                      double neededGift = extraSets * giftPerSet;
                      // Subtract any legacy 🎁 rows already in cart
                      for (final gid in giftIds) {
                        final legacyHave = legacyGiftQtyByProduct[gid] ?? 0.0;
                        if (legacyHave > 0 && neededGift > 0) {
                          final used = math.min(legacyHave, neededGift);
                          legacyGiftQtyByProduct[gid] = legacyHave - used;
                          neededGift -= used;
                          fulfilledGiftQty += used;
                        }
                      }
                      if (neededGift > 0.0001) {
                        missingGiftQty += neededGift;
                        pendingFreeItems.add(FreeItemRequest(
                          productId: giftIds.first,
                          eligibleProductIds: giftIds,
                          quantity: neededGift,
                          promotion: promo,
                          isSameItemAsCondition: true,
                        ));
                      }
                    }
                  }

                  // If declined and zero complete bundles were formed, do not occupy promo slot
                  if (isGiftDeclined &&
                      completeSets == 0 &&
                      fulfilledGiftQty <= 0.0001) {
                    promoMatched = false;
                  }
                } else {
                  // Cross-item gift: check if gift is already in cart pool or legacy 🎁
                  int sets = ((availQty + 0.0001) / reqQty).floor();
                  if (!isRepeatable && sets > 1) sets = 1;

                  // Peek if any gift is available when declined before consuming buyer items
                  final bool anyLegacyGift = giftIds.any(
                      (gid) => (legacyGiftQtyByProduct[gid] ?? 0.0) > 0.0001);
                  if (isGiftDeclined &&
                      availableQty(giftIds) <= 0.0001 &&
                      !anyLegacyGift) {
                    promoMatched = false;
                  } else {
                    consumeFromPool(matchedTargetIds, sets * reqQty);

                    double neededGift = sets * giftPerSet;
                    final giftInPoolAvail =
                        math.min(availableQty(giftIds), neededGift);
                    if (giftInPoolAvail > 0.0001) {
                      promoDiscountDouble += consumeFromPool(
                        giftIds,
                        giftInPoolAvail,
                        lowestPriceFirst: true,
                        fullPriceAsDiscount: true,
                      );
                      neededGift -= giftInPoolAvail;
                      fulfilledGiftQty += giftInPoolAvail;
                    }

                    for (final gid in giftIds) {
                      final legacyHave = legacyGiftQtyByProduct[gid] ?? 0.0;
                      if (legacyHave > 0 && neededGift > 0) {
                        final used = math.min(legacyHave, neededGift);
                        legacyGiftQtyByProduct[gid] = legacyHave - used;
                        neededGift -= used;
                        fulfilledGiftQty += used;
                      }
                    }

                    if (!isGiftDeclined && neededGift > 0.0001) {
                      missingGiftQty += neededGift;
                      pendingFreeItems.add(FreeItemRequest(
                        productId: giftIds.first,
                        eligibleProductIds: giftIds,
                        quantity: neededGift,
                        promotion: promo,
                        isSameItemAsCondition: false,
                      ));
                    }
                  }
                }
              }
            } else {
              // buy_items with discount_amount / discount_percent
              promoMatched = true;
              int sets = ((availQty + 0.0001) / reqQty).floor();
              if (!isRepeatable && sets > 1) sets = 1;
              final matchedVal = availableValue(matchedTargetIds);
              final double qtyToConsume = isRepeatable
                  ? (sets * reqQty)
                  : math.min(availQty, reqQty);

              if (rewardType == 'discount_percent' ||
                  rewards.containsKey('discount_percent')) {
                final pct = double.tryParse(
                        rewards['discount_percent']?.toString() ?? '0') ??
                    0.0;
                promoDiscountDouble = consumeFromPool(
                  matchedTargetIds,
                  qtyToConsume,
                  applyPercentDiscount: pct,
                );
              } else {
                final amt = double.tryParse(
                        rewards['discount_amount']?.toString() ?? '0') ??
                    0.0;
                consumeFromPool(matchedTargetIds, qtyToConsume);
                promoDiscountDouble =
                    round2(math.min(matchedVal, amt * sets));
              }
            }
          }
        }
      }

      // ── 3. ลดเฉพาะสินค้าที่ร่วมรายการ (target_products) ──────────────────────
      else if (conditions.containsKey('target_products')) {
        final targetIds = _parseIntList(conditions['target_products']);
        final double availQty = availableQty(targetIds);
        final double availVal = availableValue(targetIds);
        final double minSpendVal =
            double.tryParse(conditions['min_spend']?.toString() ?? '0') ?? 0.0;
        final double minQtyVal =
            double.tryParse(conditions['min_qty']?.toString() ?? '0') ?? 0.0;

        int sets = 0;
        if (minSpendVal > 0 && availVal >= minSpendVal) {
          sets = (availVal / minSpendVal).floor();
        } else if (minQtyVal > 0 && availQty >= minQtyVal - 0.0001) {
          sets = ((availQty + 0.0001) / minQtyVal).floor();
        } else if (minSpendVal <= 0 && minQtyVal <= 0 && availQty > 0.0001) {
          sets = 1;
        }
        if (!isRepeatable && sets > 1) sets = 1;

        if (sets > 0) {
          promoMatched = true;
          if (rewardType == 'discount_percent' ||
              rewards.containsKey('discount_percent')) {
            final pct = double.tryParse(
                    rewards['discount_percent']?.toString() ?? '0') ??
                0.0;
            promoDiscountDouble = consumeFromPool(
              targetIds,
              availQty,
              applyPercentDiscount: pct,
            );
          } else {
            final amt = double.tryParse(
                    rewards['discount_amount']?.toString() ?? '0') ??
                0.0;
            final perUnit = conditions['discount_per_unit'] == true;
            if (perUnit) {
              promoDiscountDouble = consumeFromPool(
                targetIds,
                availQty,
                applyAmountDiscountPerUnit: amt,
              );
            } else {
              consumeFromPool(targetIds, availQty);
              promoDiscountDouble = round2(math.min(availVal, amt * sets));
            }
          }
        }
      }

      // ── 4. ยอดซื้อรวมขั้นต่ำทั้งบิล (min_spend — คำนวณจากยอดหลังหักโปรอื่นแล้ว) ─
      else if (conditions.containsKey('min_spend')) {
        final double minSpend =
            double.tryParse(conditions['min_spend']?.toString() ?? '0') ?? 0.0;
        final double remainingBillTotal =
            (cartTotal - totalPromoDiscount).toDouble();

        if (minSpend > 0 && remainingBillTotal >= minSpend) {
          promoMatched = true;
          final bool stepRepeat = conditions['step_repeat'] == true;
          final int sets =
              stepRepeat ? (remainingBillTotal / minSpend).floor() : 1;

          if (rewardType == 'discount_percent' ||
              rewards.containsKey('discount_percent')) {
            final pct = double.tryParse(
                    rewards['discount_percent']?.toString() ?? '0') ??
                0.0;
            promoDiscountDouble = round2(remainingBillTotal * (pct / 100.0));
          } else {
            final amt = double.tryParse(
                    rewards['discount_amount']?.toString() ?? '0') ??
                0.0;
            promoDiscountDouble =
                round2(math.min(remainingBillTotal, amt * sets));
          }
        }
      }

      if (!promoMatched) continue;

      final discDec = toDecimal(promoDiscountDouble);
      final remainingCap = cartTotal - totalPromoDiscount;
      final clampedDisc = discDec > remainingCap ? remainingCap : discDec;

      totalPromoDiscount += clampedDisc;
      appliedPromos.add(promo);
      appliedDetails.add(AppliedPromotionDetail(
        promotion: promo,
        discountAmount: clampedDisc,
        fulfilledGiftQty: fulfilledGiftQty,
        missingGiftQty: missingGiftQty,
      ));
    }

    if (appliedPromos.isEmpty) {
      return PromotionResult();
    }

    return PromotionResult(
      discountAmount: totalPromoDiscount,
      appliedPromotion: appliedPromos.first,
      appliedPromotions: appliedPromos,
      appliedDetails: appliedDetails,
      freeItems: pendingFreeItems,
    );
  }

  /// คำนวณยอดรวม, VAT, ส่วนลดทั้งหมด
  PriceCalculationResult calculateTotals({
    required List<OrderItem> cart,
    required double billDiscountVal,
    required bool isPercentDiscount,
    required double promoDiscountVal,
    double extraDiscountVal = 0.0,
    double pointDiscountAmount = 0.0,
    double couponDiscountAmount = 0.0,
    required VatType vatType,
    Customer? customer,
    MemberTier? tier,
    String? roundingMode,
    double vatRate = 7.0,
  }) {
    Decimal sumTotal = Decimal.zero;
    Decimal sumPurchases = Decimal.zero;
    for (var item in cart) {
      sumTotal += item.total;
      if (item.quantity > Decimal.zero) {
        sumPurchases += item.total;
      }
    }

    Decimal tierDiscountAmount = Decimal.zero;
    if (sumPurchases > Decimal.zero) {
      if (tier != null && tier.discountPercentage > 0) {
        final percent = (toDecimal(tier.discountPercentage) / toDecimal(100))
            .toDecimal(scaleOnInfinitePrecision: 10);
        tierDiscountAmount = sumPurchases * percent;
      } else if (customer != null && _globalMemberDiscountRate > 0) {
        final percent = (toDecimal(_globalMemberDiscountRate) / toDecimal(100))
            .toDecimal(scaleOnInfinitePrecision: 10);
        tierDiscountAmount = sumPurchases * percent;
      }
    }

    Decimal subtotalAfterTier = sumTotal - tierDiscountAmount;

    Decimal billDiscountAmount = Decimal.zero;
    if (subtotalAfterTier > Decimal.zero) {
      if (isPercentDiscount) {
        final percent = (toDecimal(billDiscountVal) / toDecimal(100))
            .toDecimal(scaleOnInfinitePrecision: 10);
        billDiscountAmount = subtotalAfterTier * percent;
      } else {
        billDiscountAmount = toDecimal(billDiscountVal);
      }
      if (billDiscountAmount > subtotalAfterTier) {
        billDiscountAmount = subtotalAfterTier;
      }
    }

    Decimal subtotalAfterBill1 = subtotalAfterTier - billDiscountAmount;

    Decimal extraDiscountAmount = Decimal.zero;
    if (subtotalAfterBill1 > Decimal.zero && extraDiscountVal > 0) {
      extraDiscountAmount = toDecimal(extraDiscountVal);
      if (extraDiscountAmount > subtotalAfterBill1) {
        extraDiscountAmount = subtotalAfterBill1;
      }
    }

    Decimal subtotalAfterBill = subtotalAfterBill1 - extraDiscountAmount;

    Decimal promoDiscount = toDecimal(promoDiscountVal);
    if (subtotalAfterBill > Decimal.zero && promoDiscount > subtotalAfterBill) {
      promoDiscount = subtotalAfterBill;
    } else if (subtotalAfterBill <= Decimal.zero) {
      promoDiscount = Decimal.zero;
    }

    Decimal subtotalAfterPromo = subtotalAfterBill - promoDiscount;

    Decimal pointDiscount = toDecimal(pointDiscountAmount);
    Decimal couponDiscount = toDecimal(couponDiscountAmount);
    Decimal subtotalAfterPts = subtotalAfterPromo;
    Decimal subtotalAfterDiscounts = subtotalAfterPromo;

    if (subtotalAfterPromo > Decimal.zero) {
      if (pointDiscount > subtotalAfterPromo) {
        pointDiscount = subtotalAfterPromo;
      }
      subtotalAfterPts = subtotalAfterPromo - pointDiscount;
      if (couponDiscount > subtotalAfterPts) {
        couponDiscount = subtotalAfterPts;
      }
      subtotalAfterDiscounts = subtotalAfterPts - couponDiscount;
    } else {
      pointDiscount = Decimal.zero;
      couponDiscount = Decimal.zero;
      subtotalAfterPts = subtotalAfterPromo;
      subtotalAfterDiscounts = subtotalAfterPromo;
    }

    Decimal vat = Decimal.zero;
    Decimal grandTotal = subtotalAfterDiscounts;
    Decimal netTotal = subtotalAfterDiscounts;

    if (vatType == VatType.excluded) {
      final vatRateDecimal = (toDecimal(vatRate) / toDecimal(100))
          .toDecimal(scaleOnInfinitePrecision: 10);
      vat = subtotalAfterDiscounts * vatRateDecimal;
      grandTotal = subtotalAfterDiscounts + vat;
    }

    Decimal roundedGrandTotal = grandTotal;
    if (roundingMode != null && roundingMode != 'none') {
      double val = grandTotal.toDouble();
      if (roundingMode == 'up') {
        val = val.ceilToDouble();
      } else if (roundingMode == 'down') {
        val = val.floorToDouble();
      } else if (roundingMode == 'auto') {
        val = val.roundToDouble();
      } else if (roundingMode == 'satang_25') {
        val = (val * 4).roundToDouble() / 4.0;
      }
      roundedGrandTotal = toDecimal(val);
    }

    if (vatType == VatType.included) {
      final vatRatio = (toDecimal(vatRate) / toDecimal(100 + vatRate))
          .toDecimal(scaleOnInfinitePrecision: 10);
      vat = roundedGrandTotal * vatRatio;
      netTotal = roundedGrandTotal - vat;
    } else if (vatType == VatType.excluded) {
      netTotal = subtotalAfterDiscounts;
    }

    return PriceCalculationResult(
      totalBeforeDiscount: sumTotal,
      billDiscountAmount: billDiscountAmount + tierDiscountAmount,
      extraDiscountAmount: extraDiscountAmount,
      subtotalAfterBillDiscount: subtotalAfterBill,
      promoDiscountAmount: promoDiscount,
      subtotalAfterPromo: subtotalAfterPromo,
      pointDiscountAmount: pointDiscount,
      couponDiscountAmount: couponDiscount,
      subtotalAfterPoints: subtotalAfterPts,
      vatAmount: vat,
      grandTotal: roundedGrandTotal,
      netTotal: netTotal,
    );
  }
}
