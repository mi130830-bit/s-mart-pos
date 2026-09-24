import 'package:flutter_test/flutter_test.dart';
import 'package:check_pieces/models/price_record.dart';
import 'package:check_pieces/services/price_calculator.dart';

void main() {
  group('PriceCalculator Tests', () {
    test('Normal price returns exact sticker price', () {
      final res = PriceCalculator.calculateEffectivePrice(
        stickerPrice: 140.0,
        promoType: 'normal',
      );
      expect(res.effectiveQty, 1.0);
      expect(res.effectivePricePerUnit, 140.0);
    });

    test('BOGO (1 แถม 1) divides price by 2', () {
      final res = PriceCalculator.calculateEffectivePrice(
        stickerPrice: 150.0,
        promoType: 'bogo',
      );
      expect(res.effectiveQty, 2.0);
      expect(res.effectivePricePerUnit, 75.0);
    });

    test('Second piece 50% discount calculates correct average', () {
      // 1st piece: 100, 2nd piece: 50 -> total 150 for 2 pieces -> 75 per piece
      final res = PriceCalculator.calculateEffectivePrice(
        stickerPrice: 100.0,
        promoType: 'second_discount',
        secondDiscountPercent: 50.0,
      );
      expect(res.effectiveQty, 2.0);
      expect(res.effectivePricePerUnit, 75.0);
    });

    test('Normalized price calculates per 100 ml correctly', () {
      final res = PriceCalculator.calculateEffectivePrice(
        stickerPrice: 140.0,
        promoType: 'normal',
        unitSize: 1400.0,
      );
      expect(res.normalizedPrice, closeTo(10.0, 0.01)); // 140 / 1400 * 100 = 10.0 บาท ต่อ 100 ml
    });

    test('analyzeProductDeals recommends correct single store and bulk promo', () {
      final records = [
        PriceRecord(
          id: '1',
          productId: 'p1',
          productName: 'น้ำยาซักผ้า 1400 มล.',
          storeId: 's1',
          storeName: "Lotus's",
          price: 150.0,
          promoType: 'bogo',
          effectiveQuantity: 2.0,
          effectivePricePerUnit: 75.0,
          recordedAt: DateTime.now(),
        ),
        PriceRecord(
          id: '2',
          productId: 'p1',
          productName: 'น้ำยาซักผ้า 1400 มล.',
          storeId: 's2',
          storeName: 'Big C',
          price: 140.0,
          promoType: 'normal',
          effectiveQuantity: 1.0,
          effectivePricePerUnit: 140.0,
          recordedAt: DateTime.now(),
        ),
      ];

      final rec = PriceCalculator.analyzeProductDeals(records);

      expect(rec.bestSingleDeal?.storeName, 'Big C');
      expect(rec.bestSingleDeal?.price, 140.0);
      expect(rec.bestBulkPromoDeal?.storeName, "Lotus's");
      expect(rec.bestBulkPromoDeal?.effectivePricePerUnit, 75.0);
      expect(rec.promoNote, contains('1 แถม 1'));
    });
  });
}
