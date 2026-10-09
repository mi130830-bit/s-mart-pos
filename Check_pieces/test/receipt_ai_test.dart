import 'package:flutter_test/flutter_test.dart';
import 'package:check_pieces/models/receipt_data.dart';
import 'package:check_pieces/services/receipt_ai_service.dart';

void main() {
  group('Receipt AI & Model Tests', () {
    test('Mock Receipt Data has valid items and bottom promotions', () {
      final data = ReceiptAiService.getMockReceiptData();

      expect(data.storeName, contains("Lotus's"));
      expect(data.items.length, greaterThanOrEqualTo(4));
      expect(data.bottomPromotions.length, greaterThanOrEqualTo(2));

      // ตรวจสอบข้อมูลสินค้า
      final mamaItem = data.items.firstWhere((i) => i.name.contains('มาม่า'));
      expect(mamaItem.price, 7.00);
      expect(mamaItem.quantity, 3);
      expect(mamaItem.promoNote, isNotNull);

      // ตรวจสอบโปรโมชันท้ายบิล
      final coupon = data.bottomPromotions.firstWhere((p) => p.title.contains('คูปอง'));
      expect(coupon.expiryDate, isNotNull);
      expect(coupon.couponCode, isNotNull);
    });

    test('ReceiptParsedItem toMap and fromMap conversion works', () {
      final item = ReceiptParsedItem(
        name: 'เป๊ปซี่ 1 ลิตร',
        price: 29.0,
        quantity: 2,
        unit: 'ขวด',
        promoNote: 'ลด 3 บ.',
      );

      final map = item.toMap();
      final reconstructed = ReceiptParsedItem.fromMap(map);

      expect(reconstructed.name, 'เป๊ปซี่ 1 ลิตร');
      expect(reconstructed.price, 29.0);
      expect(reconstructed.quantity, 2);
      expect(reconstructed.unit, 'ขวด');
      expect(reconstructed.promoNote, 'ลด 3 บ.');
      expect(reconstructed.isSelected, true);
    });

    test('ReceiptPromoBottom toMap and fromMap conversion works', () {
      final promo = ReceiptPromoBottom(
        title: 'คูปองท้ายบิล 50 บาท',
        description: 'ซื้อขั้นต่ำ 300 บาท',
        expiryDate: '2026-10-20',
        couponCode: 'PROMO50',
      );

      final map = promo.toMap();
      final reconstructed = ReceiptPromoBottom.fromMap(map);

      expect(reconstructed.title, 'คูปองท้ายบิล 50 บาท');
      expect(reconstructed.description, 'ซื้อขั้นต่ำ 300 บาท');
      expect(reconstructed.expiryDate, '2026-10-20');
      expect(reconstructed.couponCode, 'PROMO50');
    });
  });
}
