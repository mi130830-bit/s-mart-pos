import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/models/promotion.dart';
import 'package:pos_desktop/services/sales/promo_return_calculator.dart';

void main() {
  late PromoReturnCalculator calc;

  setUp(() {
    calc = PromoReturnCalculator();
  });

  PromoReturnLineInput makeLine({
    required int itemId,
    required int productId,
    required String name,
    required double qty,
    required double price,
    double prevReturned = 0.0,
    double prevRefunded = 0.0,
    double proRataLineRefund = 0.0,
  }) {
    return PromoReturnLineInput(
      itemId: itemId,
      productId: productId,
      productName: name,
      purchasedQty: Decimal.parse(qty.toString()),
      unitPrice: Decimal.parse(price.toString()),
      itemTotal: Decimal.parse((qty * price).toString()),
      previouslyReturnedQty: Decimal.parse(prevReturned.toString()),
      previouslyRefundedTotal: Decimal.parse(prevRefunded.toString()),
      proRataLineRefund: Decimal.parse(proRataLineRefund.toString()),
    );
  }

  group('PromoReturnCalculator - Mode 1+2 Return Protection & Clawback', () {
    test('1-for-1 (300x2 = 600, paid 300): returning 1 pc gives 0฿ refund (must return pair); returning both gives 300฿', () {
      final promo1Get1 = Promotion(
        id: 10,
        name: 'โปร 1 แถม 1 กาวซีเมนต์',
        type: 'buy_x_get_y',
        isActive: false, // Even if deactivated later, snapshot must still evaluate!
        endDate: DateTime(2020, 1, 1), // Even if expired!
        memberOnly: true, // Even if memberOnly!
        conditions: {
          'buy_items': [
            {'product_ids': [701], 'qty': 1.0}
          ],
          'repeatable': true,
        },
        rewards: {
          'type': 'get_items',
          'same_item_free': true,
          'gift_qty': 1.0,
          'get_items': [
            {'product_id': 701, 'qty': 1.0}
          ],
        },
      );

      final rec = OrderPromoUsageRecord(
        promotionId: 10,
        promotionName: promo1Get1.name,
        promotionType: promo1Get1.type,
        discountAmount: 300.0,
        snapshot: promo1Get1,
      );

      // Partial return of 1 pc -> customer keeps 1 pc (worth 300฿ full price) -> refund 0฿!
      final evalOne = calc.evaluate(
        orderBillDiscount: 300.0,
        lines: [
          makeLine(
            itemId: 1,
            productId: 701,
            name: 'กาวซีเมนต์',
            qty: 2,
            price: 300,
            proRataLineRefund: 150,
          )
        ],
        selectedReturnQtyByItemId: {1: Decimal.one},
        promoRecords: [rec],
      );
      expect(evalOne.isPromoBrokenByPartialReturn, isTrue);
      expect(evalOne.lostPromoDiscount.toDouble(), 300.0);
      expect(evalOne.totalRefundThisTime.toDouble(), 0.0);
      expect(evalOne.itemPromoBadges[1], contains('🎁 โปรแถมตัวเดิม: โปร 1 แถม 1 กาวซีเมนต์'));

      // Returning both 2 pcs -> full 300฿ paid is refunded!
      final evalBoth = calc.evaluate(
        orderBillDiscount: 300.0,
        lines: [
          makeLine(
            itemId: 1,
            productId: 701,
            name: 'กาวซีเมนต์',
            qty: 2,
            price: 300,
            proRataLineRefund: 300,
          )
        ],
        selectedReturnQtyByItemId: {1: Decimal.fromInt(2)},
        promoRecords: [rec],
      );
      expect(evalBoth.isPromoBrokenByPartialReturn, isFalse);
      expect(evalBoth.totalRefundThisTime.toDouble(), 300.0);
      expect(evalBoth.allocatedRefundByItemId[1]?.toDouble(), 300.0);
    });

    test('Cross-item Buy 2 Paint (1,000฿) Get 1 Brush (100฿): blocks free-gift cashout, claws back brush when returning 1 paint, and refunds 100฿ if brush returned later', () {
      final promoPaint = Promotion(
        id: 20,
        name: 'ซื้อสี 2 ถัง แถมแปรงทาสี',
        type: 'buy_x_get_y',
        conditions: {
          'buy_items': [
            {'product_ids': [101], 'qty': 2.0}
          ],
          'repeatable': true,
        },
        rewards: {
          'type': 'get_items',
          'same_item_free': false,
          'gift_qty': 1.0,
          'get_items': [
            {'product_id': 801, 'qty': 1.0}
          ],
        },
      );
      final rec = OrderPromoUsageRecord(
        promotionId: 20,
        promotionName: promoPaint.name,
        promotionType: promoPaint.type,
        discountAmount: 100.0,
        snapshot: promoPaint,
      );

      final baseLines = [
        makeLine(itemId: 1, productId: 101, name: 'สีทาบ้าน', qty: 2, price: 500, proRataLineRefund: 454.55),
        makeLine(itemId: 2, productId: 801, name: 'แปรงทาสี', qty: 1, price: 100, proRataLineRefund: 90.90),
      ];

      // 1) Customer tries to return ONLY the free brush -> 0฿ refund!
      final evalOnlyBrush = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: baseLines,
        selectedReturnQtyByItemId: {2: Decimal.one},
        promoRecords: [rec],
      );
      expect(evalOnlyBrush.totalRefundThisTime.toDouble(), 0.0);
      expect(evalOnlyBrush.itemPromoBadges[1], contains('🏷️ สินค้าโปร: ซื้อสี 2 ถัง แถมแปรงทาสี'));
      expect(evalOnlyBrush.itemPromoBadges[2], contains('🎁 ของแถมจากโปร: ซื้อสี 2 ถัง แถมแปรงทาสี'));

      // 2) Customer returns 1 Paint WITHOUT returning the Brush -> claws back 100฿ brush -> refunds 400฿!
      final evalOnePaintNoBrush = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: baseLines,
        selectedReturnQtyByItemId: {1: Decimal.one},
        promoRecords: [rec],
      );
      expect(evalOnePaintNoBrush.isPromoBrokenByPartialReturn, isTrue);
      expect(evalOnePaintNoBrush.lostPromoDiscount.toDouble(), 100.0);
      expect(evalOnePaintNoBrush.totalRefundThisTime.toDouble(), 400.0);

      // 3) Next day, customer brings back the Brush too (prevReturned paint=1, prevRefunded=400) -> gets the clawed-back 100฿!
      final evalBrushSecondTrip = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: [
          makeLine(itemId: 1, productId: 101, name: 'สีทาบ้าน', qty: 2, price: 500, prevReturned: 1, prevRefunded: 400),
          makeLine(itemId: 2, productId: 801, name: 'แปรงทาสี', qty: 1, price: 100, proRataLineRefund: 90.90),
        ],
        selectedReturnQtyByItemId: {2: Decimal.one},
        promoRecords: [rec],
      );
      expect(evalBrushSecondTrip.totalRefundThisTime.toDouble(), 100.0);

      // 4) Or if customer returned 1 Paint + 1 Brush together on day 1 -> gets full 500฿!
      final evalPaintAndBrushTogether = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: baseLines,
        selectedReturnQtyByItemId: {1: Decimal.one, 2: Decimal.one},
        promoRecords: [rec],
      );
      expect(evalPaintAndBrushTogether.totalRefundThisTime.toDouble(), 500.0);
    });

    test('2nd item 50% off & Spend 1,000 get 100 off: claws back only when kept items drop below threshold', () {
      // A) 2nd item 50% off: 200 x 2 = 400, discount 100, paid 300 -> return 1 pc -> refund 100฿ (not 150฿)
      final promo2nd = Promotion(
        id: 30,
        name: 'ชิ้นที่ 2 ลด 50%',
        type: 'nth_item',
        conditions: {
          'nth_item': {
            'product_ids': [301],
            'buy_qty': 2.0,
          },
          'repeatable': true,
        },
        rewards: {'type': 'discount_percent', 'discount_percent': 50.0},
      );
      final eval2nd = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: [makeLine(itemId: 1, productId: 301, name: 'หลอดไฟ', qty: 2, price: 200, proRataLineRefund: 150)],
        selectedReturnQtyByItemId: {1: Decimal.one},
        promoRecords: [
          OrderPromoUsageRecord(
            promotionId: 30,
            promotionName: promo2nd.name,
            promotionType: promo2nd.type,
            discountAmount: 100.0,
            snapshot: promo2nd,
          )
        ],
      );
      expect(eval2nd.isPromoBrokenByPartialReturn, isTrue);
      expect(eval2nd.totalRefundThisTime.toDouble(), 100.0);

      // B) Spend 1,000 get 100 off: bought 1,000 + 500 = 1,500 (paid 1,400).
      // Returning the 500 item leaves 1,000 (>= 1,000 threshold -> promo STILL valid!) -> full 500฿ refunded!
      final promoBill = Promotion(
        id: 40,
        name: 'ซื้อครบ 1,000 ลด 100',
        type: 'simple',
        conditions: {'min_spend': 1000.0},
        rewards: {'type': 'discount_amount', 'discount_amount': 100.0},
      );
      final recBill = OrderPromoUsageRecord(
        promotionId: 40,
        promotionName: promoBill.name,
        promotionType: promoBill.type,
        discountAmount: 100.0,
        snapshot: promoBill,
      );
      final evalStillQualifies = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: [
          makeLine(itemId: 1, productId: 401, name: 'ปูน', qty: 1, price: 1000),
          makeLine(itemId: 2, productId: 402, name: 'เกรียง', qty: 1, price: 500, proRataLineRefund: 466.67),
        ],
        selectedReturnQtyByItemId: {2: Decimal.one},
        promoRecords: [recBill],
      );
      expect(evalStillQualifies.isPromoBrokenByPartialReturn, isFalse);
      expect(evalStillQualifies.totalRefundThisTime.toDouble(), 500.0);

      // Now if they return the 1,000 item instead (leaving 500 < 1,000 -> promo lost!) -> claws back 100 -> refunds 900฿!
      final evalDropsBelow = calc.evaluate(
        orderBillDiscount: 100.0,
        lines: [
          makeLine(itemId: 1, productId: 401, name: 'ปูน', qty: 1, price: 1000, proRataLineRefund: 933.33),
          makeLine(itemId: 2, productId: 402, name: 'เกรียง', qty: 1, price: 500),
        ],
        selectedReturnQtyByItemId: {1: Decimal.one},
        promoRecords: [recBill],
      );
      expect(evalDropsBelow.isPromoBrokenByPartialReturn, isTrue);
      expect(evalDropsBelow.lostPromoDiscount.toDouble(), 100.0);
      expect(evalDropsBelow.totalRefundThisTime.toDouble(), 900.0);
    });

    test('findPromotionsForProduct detects both condition and gift products for No-Receipt return warning', () {
      final p = Promotion(
        id: 50,
        name: 'ซื้อท่อแถมกาว',
        type: 'buy_x_get_y',
        conditions: {
          'buy_items': [
            {'product_ids': [11, 12], 'qty': 5.0}
          ]
        },
        rewards: {
          'type': 'get_items',
          'get_items': [
            {'product_id': 99, 'qty': 1.0}
          ]
        },
      );
      expect(PromoReturnCalculator.findPromotionsForProduct(11, [p]).single.id, 50);
      expect(PromoReturnCalculator.findPromotionsForProduct(99, [p]).single.id, 50);
      expect(PromoReturnCalculator.findPromotionsForProduct(777, [p]), isEmpty);
    });
  });
}
