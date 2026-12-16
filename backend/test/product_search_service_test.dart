import 'package:test/test.dart';
import 'package:backend/services/product_search_service.dart';

void main() {
  group('ProductSearchService (POS parity + legacy product_barcode)', () {
    final sampleProducts = <Map<String, dynamic>>[
      {
        'id': 6054,
        'barcode': '20000001',
        'name': 'ตาข่ายพลาสติกดำ17mm. ม้วน',
        'alias': '',
        'stockQuantity': 2.43,
        'retailPrice': 675.0,
      },
      {
        'id': 6001,
        'barcode': '20000028',
        'name': 'หัวฉีดเล็กปลายแหลม 5-7มม.374-S 10 ตัว',
        'alias': '',
        'stockQuantity': 20.0,
        'retailPrice': 6.0,
      },
      {
        'id': 9991,
        'barcode': '200000010',
        'name': 'สินค้าทดสอบที่มี 00001 ในบาร์โค้ด',
        'alias': '',
        'stockQuantity': 10.0,
        'retailPrice': 100.0,
      },
      {
        'id': 6421,
        'barcode': '75582167',
        'name': 'ทินเนอร์ ขวด',
        'alias': '',
        'stockQuantity': 15.0,
        'retailPrice': 55.0,
      },
      {
        'id': 6422,
        'barcode': '8850001122334',
        'name': 'ทินเนอร์ ยูริเทน M-44 1กล.',
        'alias': '',
        'stockQuantity': 20.0,
        'retailPrice': 350.0,
      },
      {
        'id': 6028,
        'barcode': '20000012',
        'name': 'เชือกแบน คละสี 1กก.',
        'alias': '',
        'stockQuantity': 17.57,
        'retailPrice': 260.0,
      },
    ];

    final extraBarcodes = <int, List<Map<String, dynamic>>>{
      6054: [
        {
          'barcode': '00001',
          'unitName': 'ม้วน',
          'price': 675.0,
          'quantity': 1.0,
        },
      ],
      6001: [
        {
          'barcode': '00028',
          'unitName': 'ถุง',
          'price': 6.0,
          'quantity': 1.0,
        },
      ],
      6421: [
        {
          'barcode': '0001479',
          'unitName': 'ขวด',
          'price': 55.0,
          'quantity': 1.0,
        },
      ],
    };

    test('exact legacy 000xx barcode in product_barcode ranks #1', () {
      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: '00001',
      );
      expect(results, isNotEmpty);
      expect(results.first['row']['id'], 6054);
      expect(results.first['row']['barcode'], '20000001');
      expect(results.first['matchedBarcode'], '00001');
    });

    test('exact new 8-digit barcode 20000001 ranks #1', () {
      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: '20000001',
      );
      expect(results, isNotEmpty);
      expect(results.first['row']['id'], 6054);
      expect(results.first['matchedBarcode'], isNull);
    });

    test('Thai keyboard scanner layout for 00001 (จจจจๅ) resolves to 00001', () {
      expect(ProductSearchService.fixThaiBarcodeIfNumeric('จจจจๅ'), '00001');
      expect(ProductSearchService.fixThaiBarcodeIfNumeric('ทินเนอร์'), isNull);

      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: 'จจจจๅ',
      );
      expect(results, isNotEmpty);
      expect(results.first['row']['id'], 6054);
      expect(results.first['matchedBarcode'], '00001');
    });

    test('smart thinner grouping ranks general thinner above M-44 specialty', () {
      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: 'ทินเนอร์',
      );
      expect(results.length, 2);
      expect(results.first['row']['id'], 6421);
      expect(results.last['row']['id'], 6422);
    });

    test('multi-word search matches split tokens ("ตาข่าย 17")', () {
      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: 'ตาข่าย 17',
      );
      expect(results.length, 1);
      expect(results.first['row']['id'], 6054);
    });

    test('fuzzy similarity fallback matches minor typo ("หัวฉีดปลายแหลม")', () {
      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: 'หัวฉีดปลายแหลม',
      );
      expect(results, isNotEmpty);
      expect(results.first['row']['id'], 6001);
    });

    test('deleted/unknown 5+ digit barcode scan returns empty instead of noisy fuzzy hits', () {
      final results = ProductSearchService.searchAndRank(
        products: sampleProducts,
        extraBarcodesByProductId: extraBarcodes,
        rawQuery: '84120007',
      );
      expect(results, isEmpty);
    });
  });
}
