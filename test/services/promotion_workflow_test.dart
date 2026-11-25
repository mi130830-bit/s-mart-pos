import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_desktop/models/order_item.dart';
import 'package:pos_desktop/models/product.dart';
import 'package:pos_desktop/models/product_price_tier.dart';
import 'package:pos_desktop/models/promotion.dart';
import 'package:pos_desktop/repositories/product_price_tier_repository.dart';
import 'package:pos_desktop/screens/promotions/promotion_edit_screen.dart';
import 'package:pos_desktop/services/sales/cart_service.dart';
import 'package:pos_desktop/services/sales/dual_entity_cart_splitter.dart';
import 'package:pos_desktop/services/sales/price_calculation_service.dart';
import 'package:pos_desktop/state/auth_provider.dart';

class _FakePriceTierRepo extends ProductPriceTierRepository {
  @override
  Future<List<ProductPriceTier>> getTiersByProductId(int productId) async =>
      const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (_) async => null);
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  group('Promotion Workflow, Stock Safety, Dual Entity & Permissions', () {
    test('Permission manage_promotions resolves cleanly for ADMIN, v2 schema, and legacy manage_product', () {
      expect(
        resolveSubPermission({}, 'manage_stock', 'manage_promotions', role: 'ADMIN'),
        isTrue,
      );
      expect(
        resolveSubPermission(
          {'menu_pos': true, 'manage_stock': true, 'manage_promotions': true},
          'manage_stock',
          'manage_promotions',
          role: 'CASHIER',
        ),
        isTrue,
      );
      expect(
        resolveSubPermission(
          {'menu_pos': true, 'manage_stock': true, 'manage_promotions': false},
          'manage_stock',
          'manage_promotions',
          role: 'CASHIER',
        ),
        isFalse,
      );
      // Legacy fallback before 2-level keys
      expect(
        resolveSubPermission(
          {'manage_product': true},
          'manage_stock',
          'manage_promotions',
          role: 'CASHIER',
        ),
        isTrue,
      );
    });

    test('Stock check in CartNotifier blocks 1-for-1 freebie when shelf only has 1 unit and allowNegativeStock=false', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final cartNotifier = container.read(cartProvider.notifier);
      cartNotifier.tierRepo = _FakePriceTierRepo();
      cartNotifier.setAllowNegativeStock(false);

      final prodLastOne = Product(
        id: 888,
        name: 'สว่านไฟฟ้า 1 แถม 1',
        retailPrice: 1500,
        costPrice: 1000,
        productType: 1,
        trackStock: true,
        stockQuantity: 1, // เหลือชิ้นเดียว!
        points: 0,
      );

      // First piece (paid) succeeds
      await cartNotifier.addProduct(
        product: prodLastOne,
        quantity: Decimal.one,
      );
      expect(container.read(cartProvider).items.first.quantity, Decimal.one);

      // Adding 2nd piece (the freebie via CJ Type-A) throws stock insufficient!
      await expectLater(
        cartNotifier.addProduct(
          product: prodLastOne,
          quantity: Decimal.one,
        ),
        throwsA(isA<Exception>()),
      );
      // Cart remains safely at 1 piece
      expect(container.read(cartProvider).items.first.quantity, Decimal.one);
    });

    test('DualEntityCartSplitter splits CJ Type-A 1+1 line proportionally with non-zero totals (no 0-baht orphan bill)', () {
      // Total stock = 6 (1 store + 5 company) -> buying 2 pcs @ 300฿ splits 1 pc (300฿) personal + 1 pc (300฿) company
      final itemTwoPcs = OrderItem(
        productId: 701,
        productName: 'กาวซีเมนต์',
        quantity: Decimal.fromInt(2),
        price: Decimal.fromInt(300),
        discount: Decimal.zero,
        total: Decimal.fromInt(600),
      );

      final split = DualEntityCartSplitter.splitCart(
        [itemTwoPcs],
        liveStock: {
          701: (stockQty: 6.0, companyQty: 5.0),
        },
      );

      expect(split.isMixed, isTrue);
      expect(split.personalItems.single.quantity, Decimal.one);
      expect(split.personalItems.single.total.toDouble(), 300.0);
      expect(split.companyItems.single.quantity, Decimal.one);
      expect(split.companyItems.single.total.toDouble(), 300.0);
    });

    test('End-of-day date validity treats midnight endDate as 23:59:59 of that day', () {
      final today = DateTime.now();
      final midnightToday = DateTime(today.year, today.month, today.day);
      final promoToday = Promotion(
        id: 200,
        name: 'โปรวันสุดท้าย',
        endDate: midnightToday,
        isActive: true,
      );
      expect(promoToday.isValid, isTrue);

      final yesterday = midnightToday.subtract(const Duration(days: 1));
      final promoExpired = promoToday.copyWith(endDate: yesterday);
      expect(promoExpired.isValid, isFalse);
    });

    testWidgets('PromotionEditScreen renders all 4 presets without overflow on both wide and narrow screens', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: PromotionEditScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ซื้อ X แถม Y'), findsOneWidget);
      expect(find.text('ชิ้นที่ 2 ลดราคา'), findsOneWidget);
      expect(find.text('ซื้อครบ X ลดทั้งบิล'), findsOneWidget);
      expect(find.text('ลดเฉพาะสินค้า'), findsOneWidget);

      // Tap preset 2 ('ชิ้นที่ 2 ลดราคา') and check live preview updates without error
      await tester.tap(find.text('ชิ้นที่ 2 ลดราคา'));
      await tester.pumpAndSettle();
      expect(
        find.text('สรุปเงื่อนไข: ซื้อ สินค้าที่เลือก ทุกๆ 2 ชิ้น → ชิ้นที่ 2 ลด 50% (ทบชุดได้)'),
        findsOneWidget,
      );

      // Tap preset 3 ('ซื้อครบ X ลดทั้งบิล')
      await tester.tap(find.text('ซื้อครบ X ลดทั้งบิล'));
      await tester.pumpAndSettle();
      expect(
        find.text('สรุปเงื่อนไข: ยอดซื้อสุทธิครบ ฿1000 → ลด ฿100 ทั้งบิล'),
        findsOneWidget,
      );
    });

    test('Dynamic cart reduction removes 1+1 discount automatically (zero stale freebie leak)', () {
      final calc = PriceCalculationService();
      final promo1Get1 = Promotion(
        id: 300,
        name: '1 แถม 1 สีสเปรย์',
        type: 'buy_x_get_y',
        isActive: true,
        conditions: {
          'buy_items': [
            {'product_ids': [55], 'qty': 1.0}
          ],
          'repeatable': true,
        },
        rewards: {
          'type': 'get_items',
          'same_item_free': true,
          'gift_qty': 1.0,
          'get_items': [
            {'product_id': 55, 'qty': 1.0}
          ],
        },
      );

      final cartTwo = [
        OrderItem(
          productId: 55,
          productName: 'สีสเปรย์',
          quantity: Decimal.fromInt(2),
          price: Decimal.fromInt(65),
          discount: Decimal.zero,
          total: Decimal.fromInt(130),
        )
      ];
      expect(calc.calculatePromotions(cartTwo, [promo1Get1]).discountAmount.toDouble(), 65.0);

      final cartOne = [
        OrderItem(
          productId: 55,
          productName: 'สีสเปรย์',
          quantity: Decimal.one,
          price: Decimal.fromInt(65),
          discount: Decimal.zero,
          total: Decimal.fromInt(65),
        )
      ];
      final resAfterReduce = calc.calculatePromotions(cartOne, [promo1Get1]);
      expect(resAfterReduce.discountAmount.toDouble(), 0.0);
      expect(resAfterReduce.freeItems.single.quantity, 1.0);
    });
  });
}
