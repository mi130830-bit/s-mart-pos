import 'dart:convert';
import 'package:http/http.dart' as http;

class ProductLookupResult {
  final String productName;
  final String? category;
  final double? unitSize;
  final String? unitType; // ml, g, ชิ้น
  final String source;

  ProductLookupResult({
    required this.productName,
    this.category,
    this.unitSize,
    this.unitType,
    required this.source,
  });
}

class ProductLookupService {
  /// ค้นหาชื่อสินค้าและรายละเอียดจากบาร์โค้ดผ่านแหล่งข้อมูลออนไลน์
  static Future<ProductLookupResult?> lookup(String barcode) async {
    final cleanBarcode = barcode.trim();
    if (cleanBarcode.isEmpty) return null;

    // 1. ค้นหาจาก Open Food Facts (ฐานข้อมูลบาร์โค้ดสากลและสินค้าอุปโภคบริโภคไทย)
    try {
      final offResult = await _lookupOpenFoodFacts(cleanBarcode);
      if (offResult != null && offResult.productName.trim().isNotEmpty) {
        return offResult;
      }
    } catch (_) {}

    // 2. ค้นหาจากฐานข้อมูลแคตตาล็อกระบบ POS ร้าน ส.บริการ ท่าข้าม (LXC 101/Cloudflare)
    try {
      final posResult = await _lookupPosCatalog(cleanBarcode);
      if (posResult != null && posResult.productName.trim().isNotEmpty) {
        return posResult;
      }
    } catch (_) {}

    return null;
  }

  static Future<ProductLookupResult?> _lookupOpenFoodFacts(String barcode) async {
    final uri = Uri.parse('https://world.openfoodfacts.org/api/v2/product/$barcode.json');
    final response = await http.get(
      uri,
      headers: {
        'User-Agent': 'CheckRakhaApp - Flutter/1.0 (SmartPOS)',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 4));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      if (data['status'] == 1 && data['product'] != null) {
        final p = data['product'] as Map<String, dynamic>;
        
        // ดึงชื่อภาษาไทยเป็นอันดับแรก ถ้าไม่มีดึง product_name ทั่วไป
        String name = (p['product_name_th'] as String?)?.trim() ?? '';
        if (name.isEmpty) {
          name = (p['product_name'] as String?)?.trim() ?? '';
        }

        final brand = (p['brands'] as String?)?.trim() ?? '';
        if (name.isNotEmpty && brand.isNotEmpty && !name.toLowerCase().contains(brand.toLowerCase())) {
          name = '$brand $name';
        }

        if (name.isEmpty) return null;

        // แกะขนาดบรรจุ เช่น "1400 ml", "600g"
        final quantityStr = (p['quantity'] as String?) ?? '';
        final parsedSize = _parseQuantity(quantityStr);

        return ProductLookupResult(
          productName: name,
          category: (p['categories'] as String?)?.split(',').first.trim(),
          unitSize: parsedSize.size,
          unitType: parsedSize.type,
          source: 'Open Food Facts',
        );
      }
    }
    return null;
  }

  static Future<ProductLookupResult?> _lookupPosCatalog(String barcode) async {
    // ดึงจาก API Cloudflare หรือ LAN LXC 101 ของร้านเรา
    final urls = [
      'https://api.namecheap.work/api/v1/products/barcode/$barcode',
      'http://192.168.1.202:8080/api/v1/products/barcode/$barcode',
    ];

    for (var url in urls) {
      try {
        final uri = Uri.parse(url);
        final response = await http.get(uri).timeout(const Duration(seconds: 2));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data['data'] != null && data['data']['name'] != null) {
            final name = data['data']['name'] as String;
            return ProductLookupResult(
              productName: name,
              category: data['data']['category'] as String?,
              source: 'POS ส.บริการ ท่าข้าม',
            );
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// แกะตัวเลขและหน่วยจากข้อความ เช่น "1400 ml" -> size: 1400, type: 'ml'
  static ({double? size, String? type}) _parseQuantity(String raw) {
    if (raw.isEmpty) return (size: null, type: null);
    final clean = raw.toLowerCase().trim();

    final match = RegExp(r'([\d.]+)\s*(ml|มล|g|กรัม|l|ลิตร|kg|กก)').firstMatch(clean);
    if (match != null) {
      final numVal = double.tryParse(match.group(1)!);
      final rawUnit = match.group(2)!;
      String unit = 'ชิ้น';
      double? finalSize = numVal;

      if (rawUnit == 'ml' || rawUnit == 'มล') {
        unit = 'ml';
      } else if (rawUnit == 'l' || rawUnit == 'ลิตร') {
        unit = 'ml';
        if (finalSize != null) finalSize *= 1000.0;
      } else if (rawUnit == 'g' || rawUnit == 'กรัม') {
        unit = 'g';
      } else if (rawUnit == 'kg' || rawUnit == 'กก') {
        unit = 'g';
        if (finalSize != null) finalSize *= 1000.0;
      }

      return (size: finalSize, type: unit);
    }

    return (size: null, type: null);
  }
}
