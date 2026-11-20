import 'package:flutter_test/flutter_test.dart';
import 'package:decimal/decimal.dart';
import 'package:pos_desktop/services/sales/price_calculation_service.dart';

import 'package:pos_desktop/models/order_item.dart';
import 'package:pos_desktop/models/product.dart';
import 'package:pos_desktop/models/promotion.dart';

void main() {
  late PriceCalculationService calcService;

  setUp(() {
    calcService = PriceCalculationService();
  });

  group('PriceCalculationService - calculateTotals', () {
    final productA = Product(
      id: 1,
      name: 'Item A',
      retailPrice: 100,
      costPrice: 80,
      productType: 1,
      trackStock: true,
      stockQuantity: 10,
      points: 0,
      barcode: '111',
    );

    // Helper to create basic items
    OrderItem createItem(double price, double qty) {
      return OrderItem(
          productId: 1,
          productName: 'Item',
          price: Decimal.parse(price.toString()),
          quantity: Decimal.parse(qty.toString()),
          total: Decimal.parse((price * qty).toString()), // Simple init
          discount: Decimal.zero,
          product: productA);
    }

    test('Basic Total - No Discount, No VAT', () {
      final cart = [
        createItem(100.0, 2.0), // 200
        createItem(50.0, 1.0), // 50
      ];
      // Total 250

      final result = calcService.calculateTotals(
          cart: cart,
          billDiscountVal: 0,
          isPercentDiscount: false,
          promoDiscountVal: 0,
          vatType: VatType.none);

      expect(result.grandTotal.toDouble(), 250.0);
      expect(result.vatAmount.toDouble(), 0.0);
    });

    test('Bill Discount - Amount', () {
      final cart = [createItem(100.0, 3.0)]; // 300

      final result = calcService.calculateTotals(
          cart: cart,
          billDiscountVal: 50.0,
          isPercentDiscount: false,
          promoDiscountVal: 0,
          vatType: VatType.none);

      expect(result.billDiscountAmount.toDouble(), 50.0);
      expect(result.grandTotal.toDouble(), 250.0);
    });

    test('Bill Discount - Percent', () {
      final cart = [createItem(100.0, 2.0)]; // 200

      final result = calcService.calculateTotals(
          cart: cart,
          billDiscountVal: 10.0, // 10%
          isPercentDiscount: true,
          promoDiscountVal: 0,
          vatType: VatType.none);

      // 10% of 200 = 20
      expect(result.billDiscountAmount.toDouble(), 20.0);
      expect(result.grandTotal.toDouble(), 180.0);
    });

    test('VAT Excluded (7%)', () {
      final cart = [createItem(100.0, 1.0)]; // 100

      final result = calcService.calculateTotals(
          cart: cart,
          billDiscountVal: 0,
          isPercentDiscount: false,
          promoDiscountVal: 0,
          vatType: VatType.excluded);

      // Price = 100
      // Vat = 100 * 0.07 = 7
      // Grand = 107
      expect(result.vatAmount.toDouble(), 7.0);
      expect(result.grandTotal.toDouble(), 107.0);
    });

    test('VAT Included (7%)', () {
      final cart = [createItem(107.0, 1.0)]; // 107 (Included VAT)

      final result = calcService.calculateTotals(
          cart: cart,
          billDiscountVal: 0,
          isPercentDiscount: false,
          promoDiscountVal: 0,
          vatType: VatType.included);

      // Grand = 107
      // Net = 107 / 1.07 = 100
      // Vat = 7
      expect(result.grandTotal.toDouble(), 107.0);
      expect(
          result.vatAmount.toDouble(),
          closeTo(
              7.0, 0.01)); // Decimal parsing might have tiny precision diffs
      expect(result.netTotal.toDouble(), closeTo(100.0, 0.01));
    });

    test('Complex: Discount then VAT', () {
      // 2 Items @ 100 = 200
      // Discount 20 baht -> 180
      // VAT Excluded -> 180 * 0.07 = 12.6
      // Grand = 192.6
      final cart = [createItem(100.0, 2.0)];

      final result = calcService.calculateTotals(
          cart: cart,
          billDiscountVal: 20.0,
          isPercentDiscount: false,
          promoDiscountVal: 0,
          vatType: VatType.excluded);

      expect(result.subtotalAfterBillDiscount.toDouble(), 180.0);
      expect(result.vatAmount.toDouble(), closeTo(12.6, 0.01));
      expect(result.grandTotal.toDouble(), closeTo(192.6, 0.01));
    });

    test('Coupon discount is applied before VAT', () {
      final result = calcService.calculateTotals(
        cart: [createItem(100.0, 1.0)],
        billDiscountVal: 0,
        isPercentDiscount: false,
        promoDiscountVal: 0,
        couponDiscountAmount: 5.0,
        vatType: VatType.excluded,
      );

      expect(result.couponDiscountAmount.toDouble(), 5.0);
      expect(result.vatAmount.toDouble(), closeTo(6.65, 0.001));
      expect(result.grandTotal.toDouble(), closeTo(101.65, 0.001));
    });
  });

  group('PriceCalculationService - Edge Cases', () {
    final productA = Product(
      id: 1,
      name: 'Item A',
      retailPrice: 100,
      costPrice: 80,
      productType: 1,
      trackStock: true,
      stockQuantity: 10,
      points: 0,
      barcode: '111',
    );

    OrderItem createItem(double price, double qty) {
      return OrderItem(
        productId: 1,
        productName: 'Item',
        price: Decimal.parse(price.toString()),
        quantity: Decimal.parse(qty.toString()),
        total: Decimal.parse((price * qty).toString()),
        discount: Decimal.zero,
        product: productA,
      );
    }

    test('Promo Discount ลดได้ถูกต้อง', () {
      // Cart 200, promo 50 → grand = 150
      final cart = [createItem(100.0, 2.0)];

      final result = calcService.calculateTotals(
        cart: cart,
        billDiscountVal: 0,
        isPercentDiscount: false,
        promoDiscountVal: 50.0,
        vatType: VatType.none,
      );

      expect(result.promoDiscountAmount.toDouble(), 50.0);
      expect(result.grandTotal.toDouble(), 150.0);
    });

    test('Bill Discount + Promo Discount ลดรวมกัน', () {
      // Cart 300, billDiscount 50 → subtotal 250, promo 30 → grand 220
      final cart = [createItem(100.0, 3.0)];

      final result = calcService.calculateTotals(
        cart: cart,
        billDiscountVal: 50.0,
        isPercentDiscount: false,
        promoDiscountVal: 30.0,
        vatType: VatType.none,
      );

      expect(result.billDiscountAmount.toDouble(), 50.0);
      expect(result.promoDiscountAmount.toDouble(), 30.0);
      expect(result.grandTotal.toDouble(), 220.0);
    });

    test('Cart ว่าง (0 items) → grand = 0, vat = 0', () {
      final result = calcService.calculateTotals(
        cart: [],
        billDiscountVal: 0,
        isPercentDiscount: false,
        promoDiscountVal: 0,
        vatType: VatType.excluded,
      );

      expect(result.grandTotal.toDouble(), 0.0);
      expect(result.vatAmount.toDouble(), 0.0);
    });

    test('Discount เกินราคาสินค้า → Grand Total ไม่ติดลบ (Clamp)', () {
      // Cart 100, discount 500 → grand ต้องไม่เป็น -400
      final cart = [createItem(100.0, 1.0)];

      final result = calcService.calculateTotals(
        cart: cart,
        billDiscountVal: 500.0,
        isPercentDiscount: false,
        promoDiscountVal: 0,
        vatType: VatType.none,
      );

      expect(result.grandTotal.toDouble(), greaterThanOrEqualTo(0.0),
          reason: 'Grand ต้องไม่ติดลบ แม้ discount เกินราคา');
    });

    test('Rounding Mode "up" → Grand Total ถูก ceil', () {
      // Cart 1 item @ 100, VAT Excluded = 100 * 1.07 = 107.0 (ไม่มีเศษ)
      // ใช้ราคาที่มีเศษทศนิยม 99.5 → VAT = 99.5 * 1.07 = 106.465 → ceil → 107
      final cart = [createItem(99.5, 1.0)];

      final result = calcService.calculateTotals(
        cart: cart,
        billDiscountVal: 0,
        isPercentDiscount: false,
        promoDiscountVal: 0,
        vatType: VatType.excluded,
        roundingMode: 'up',
      );

      // 99.5 * 1.07 = 106.465 → ceil → 107
      expect(result.grandTotal.toDouble(), 107.0,
          reason: 'roundingMode=up ต้อง ceil grand total');
    });
  });

  group('PriceCalculationService - calculatePromotions (Product-Linked Cards & Free Gifts)', () {
    OrderItem createLinkedItem(
      int productId,
      double price,
      double qty, {
      String comment = '',
    }) {
      return OrderItem(
        productId: productId,
        productName: 'Product #$productId',
        price: Decimal.parse(price.toString()),
        quantity: Decimal.parse(qty.toString()),
        total: Decimal.parse((price * qty).toString()),
        discount: Decimal.zero,
        comment: comment,
      );
    }

    test('Multi-product buy_items clumping + get_items + repeatable sets', () {
      final promoRepeatable = Promotion(
        id: 10,
        name: 'ซื้อสีคละรุ่นครบ 2 ถัง แถมกลอน 1 ชิ้น',
        type: 'simple',
        isActive: true,
        conditions: {
          'buy_items': [
            {
              'product_ids': [101, 102],
              'product_id': 101,
              'qty': 2.0,
            }
          ],
          'repeatable': true,
        },
        rewards: {
          'type': 'get_items',
          'get_items': [
            {'product_id': 5060, 'qty': 1.0}
          ],
        },
      );

      final cartTwoMixed = [
        createLinkedItem(101, 500, 1),
        createLinkedItem(102, 500, 1),
      ];
      final resOneSet = calcService.calculatePromotions(
        cartTwoMixed,
        [promoRepeatable],
      );
      expect(resOneSet.appliedPromotion?.id, 10);
      expect(resOneSet.freeItems.length, 1);
      expect(resOneSet.freeItems.first.productId, 5060);
      expect(resOneSet.freeItems.first.quantity, 1.0);

      final cartFourMixed = [
        createLinkedItem(101, 500, 2),
        createLinkedItem(102, 500, 2),
      ];
      final resTwoSets = calcService.calculatePromotions(
        cartFourMixed,
        [promoRepeatable],
      );
      expect(resTwoSets.freeItems.first.quantity, 2.0);

      final promoNonRepeatable = Promotion(
        id: 11,
        name: 'ซื้อสีคละรุ่นครบ 2 ถัง แถมสูงสุด 1 ชิ้น',
        type: 'simple',
        isActive: true,
        conditions: {
          'buy_items': [
            {
              'product_ids': [101, 102],
              'product_id': 101,
              'qty': 2.0,
            }
          ],
          'repeatable': false,
        },
        rewards: promoRepeatable.rewards,
      );
      final resClamped = calcService.calculatePromotions(
        cartFourMixed,
        [promoNonRepeatable],
      );
      expect(resClamped.freeItems.first.quantity, 1.0);
    });

    test('target_products with min_spend and pre-VAT calculation (e.g. โปรสีเบเยอร์)', () {
      final promoBeger = Promotion(
        id: 20,
        name: 'โปรสีเบเยอร์ ครบ 1,000 ลด 100',
        type: 'per_product',
        isActive: true,
        conditions: {
          'target_products': [201, 202],
          'min_spend': 1000.0,
          'min_qty': 0.0,
          'repeatable': false,
        },
        rewards: {
          'type': 'discount_amount',
          'discount_amount': 100.0,
        },
      );

      // Unrelated product 999 (500฿) + 201 (600฿) -> matchingTotal = 600 < 1000 -> no promo
      final cartBelow = [
        createLinkedItem(201, 600, 1),
        createLinkedItem(999, 500, 1),
      ];
      final resBelow = calcService.calculatePromotions(cartBelow, [promoBeger]);
      expect(resBelow.appliedPromotion, isNull);
      expect(resBelow.discountAmount, Decimal.zero);

      // Matching 201 (600฿) + 202 (500฿) -> matchingTotal = 1100 >= 1000 -> discount 100
      final cartQualify = [
        createLinkedItem(201, 600, 1),
        createLinkedItem(202, 500, 1),
      ];
      final resQualify = calcService.calculatePromotions(cartQualify, [promoBeger]);
      expect(resQualify.appliedPromotion?.id, 20);
      expect(resQualify.discountAmount.toDouble(), 100.0);

      // Verify VatType.included computes VAT after deducting 100฿ promo discount
      final totals = calcService.calculateTotals(
        cart: cartQualify,
        billDiscountVal: 0,
        isPercentDiscount: false,
        promoDiscountVal: resQualify.discountAmount.toDouble(),
        vatType: VatType.included,
      );
      expect(totals.promoDiscountAmount.toDouble(), 100.0);
      expect(totals.grandTotal.toDouble(), 1000.0);
      expect(totals.netTotal.toDouble(), closeTo(934.58, 0.01));
      expect(totals.vatAmount.toDouble(), closeTo(65.42, 0.01));
    });

    test('Excludes free gift (🎁) and return items from promotion matching', () {
      final promo = Promotion(
        id: 30,
        name: 'ซื้อครบ 2 ชิ้น ลด 50',
        type: 'per_product',
        isActive: true,
        conditions: {
          'target_products': [301],
          'min_qty': 2.0,
          'min_spend': 0.0,
          'repeatable': true,
        },
        rewards: {
          'type': 'discount_amount',
          'discount_amount': 50.0,
        },
      );

      final cart = [
        createLinkedItem(301, 100, 1), // normal paid item (1)
        createLinkedItem(301, 0, 1, comment: '🎁 แถมฟรี (โปรอื่น)'), // must ignore
        createLinkedItem(301, 100, -1), // return item, must ignore
      ];
      final res = calcService.calculatePromotions(cart, [promo]);
      expect(res.appliedPromotion, isNull);
      expect(res.discountAmount, Decimal.zero);
    });

    test('Skips dismissed promotion IDs (ปิดโปรบิลนี้)', () {
      final promo = Promotion(
        id: 40,
        name: 'ซื้อครบ 500 ลด 50',
        type: 'simple',
        isActive: true,
        conditions: {'min_spend': 500.0},
        rewards: {'type': 'discount_amount', 'discount_amount': 50.0},
      );

      final cart = [createLinkedItem(401, 600, 1)];
      final resDismissed = calcService.calculatePromotions(
        cart,
        [promo],
        dismissedPromoIds: {40},
      );
      expect(resDismissed.appliedPromotion, isNull);
      expect(resDismissed.discountAmount, Decimal.zero);
    });

    test('Promotion JSON serialization roundtrip preserves linked rules', () {
      final original = Promotion(
        id: 50,
        name: 'การ์ดโปรทดสอบ Roundtrip',
        type: 'per_product',
        memberOnly: true,
        priority: 5,
        isActive: true,
        conditions: {
          'target_products': [201, 202],
          'min_spend': 1000.0,
          'min_qty': 2.0,
          'repeatable': false,
        },
        rewards: {
          'type': 'get_items',
          'get_items': [
            {'product_id': 5060, 'qty': 1.0}
          ],
        },
      );

      final jsonMap = original.toJson();
      final decoded = Promotion.fromJson(jsonMap);

      expect(decoded.id, 50);
      expect(decoded.name, 'การ์ดโปรทดสอบ Roundtrip');
      expect(decoded.type, 'per_product');
      expect(decoded.memberOnly, true);
      expect(decoded.priority, 5);
      expect(decoded.conditions['target_products'], [201, 202]);
      expect(decoded.conditions['min_spend'], 1000.0);
      expect(decoded.conditions['min_qty'], 2.0);
      expect(decoded.conditions['repeatable'], false);
      expect(decoded.rewards['type'], 'get_items');
      expect((decoded.rewards['get_items'] as List).first['product_id'], 5060);
    });
  });
}
