import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/receipt_data.dart';

class MissingApiKeyException implements Exception {
  final String message;
  MissingApiKeyException([this.message = 'ยังไม่ได้ตั้งค่า Gemini API Key']);

  @override
  String toString() => message;
}

class ReceiptAiService {
  static const String _prefApiKey = 'gemini_api_key';
  static const String defaultApiKey = 'AQ.Ab8RN6KabknsOIdsFV8h0uPK3Mcgbd4RO-aCAADSJHCkWthjJA';

  /// ดึง API Key จาก SharedPreferences หรือใช้ Default Key
  static Future<String?> getApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getString(_prefApiKey)?.trim();
    if (key != null && key.isNotEmpty) return key;
    return defaultApiKey;
  }

  /// บันทึก API Key
  static Future<void> saveApiKey(String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefApiKey, apiKey.trim());
  }

  /// สแกนภาพใบเสร็จด้วย Gemini Vision AI
  static Future<ReceiptData> parseReceiptImage(String imagePath) async {
    final apiKey = await getApiKey();
    if (apiKey == null || apiKey.isEmpty) {
      throw MissingApiKeyException(
        'กรุณาใส่ Gemini API Key ก่อนใช้งานระบบอ่านใบเสร็จด้วย AI',
      );
    }

    final file = File(imagePath);
    if (!await file.exists()) {
      throw Exception('ไม่พบไฟล์ภาพใบเสร็จ');
    }

    final bytes = await file.readAsBytes();
    final base64Image = base64Encode(bytes);
    final mimeType = imagePath.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';

    const promptText = '''
คุณคือ AI ผู้เชี่ยวชาญการถอดข้อมูลใบเสร็จรับเงินร้านค้าและห้างสรรพสินค้าในประเทศไทย (เช่น Lotus's, Big C, CJ MORE, 7-Eleven, Makro, Tops ฯลฯ)
วิเคราะห์ภาพใบเสร็จที่แนบมา และถอดข้อมูลออกมาเป็น JSON Object ในโครงสร้างนี้เท่านั้น (ห้ามใส่ Markdown ครอบ):
{
  "store_name": "ชื่อห้างหรือร้าน เช่น Lotus's Go Fresh, CJ MORE, 7-Eleven, Big C mini (ถ้าไม่แน่ใจให้เดาจากโลโก้หรือหัวบิล)",
  "store_branch": "ชื่อหรือเลขสาขา เช่น ท่าข้าม หรือ null",
  "receipt_date": "YYYY-MM-DD เช่น 2026-10-09 (ถ้ามี พ.ศ. ให้แปลงเป็น ค.ศ.)",
  "total_amount": 150.00,
  "items": [
    {
      "name": "ชื่อสินค้าชัดเจนและสะกดถูกต้อง (ขยายคำย่อให้อ่านเข้าใจง่าย เช่น MM T-YUM 60G -> มาม่าต้มยำกุ้ง 60ก, นมเมจิ 830มล)",
      "quantity": 1,
      "price": 7.00,
      "unit": "ซอง/ขวด/แพ็ค/ชิ้น",
      "original_price": null,
      "promo_note": "ถ้ามีโปรโมชั่นของสินค้านี้ เช่น ลด 3 บาท, ซื้อ 1 แถม 1, ชิ้นที่สอง 1 บาท"
    }
  ],
  "bottom_promotions": [
    {
      "title": "หัวข้อโปรโมชั่นหรือคูปองท้ายบิล เช่น คูปองส่วนลด 50 บาท, สิทธิ์แลกซื้อแก้วน้ำ, แต้มสะสม",
      "description": "รายละเอียดหรือเงื่อนไข เช่น เมื่อซื้อขั้นต่ำ 300 บาท ในครั้งถัดไป",
      "expiry_date": "วันหมดอายุคูปอง เช่น 20/10/2026 หรือ null",
      "coupon_code": "รหัสคูปองท้ายบิลถ้ามี หรือ null"
    }
  ]
}

กฎเหล็กสำคัญ:
1. กรองเอาเฉพาะรายการสินค้าที่ซื้อจริง บรรทัดที่เป็นภาษีมูลค่าเพิ่ม (VAT), ถุงหิ้วพลาสติก, ยอดเงินทอน, หรือยอดรวม ห้ามนำมาใส่ใน items
2. ราคาใน items ต้องเป็นราคาต่อหน่วยหรือราคาแถวนั้นสุทธิที่จ่ายจริง
3. ส่วนลดท้ายบิล, คูปองท้ายบิล, สิทธิ์แลกซื้อ, หรือแต้มสมาชิก ให้ดึงใส่ใน bottom_promotions ให้ครบถ้วน
''';

    final payload = {
      'contents': [
        {
          'parts': [
            {'text': promptText},
            {
              'inline_data': {
                'mime_type': mimeType,
                'data': base64Image,
              }
            }
          ]
        }
      ],
      'generationConfig': {
        'temperature': 0.1,
        'response_mime_type': 'application/json',
      }
    };

    // ลำดับโมเดลที่รองรับ
    final models = [
      'gemini-3.8-flash',
      'gemini-flash-latest',
      'gemini-3.5-flash',
      'gemini-3.6-flash',
      'gemini-2.5-flash',
    ];

    String? lastError;
    for (final model in models) {
      final endpoint = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
      );

      try {
        final response = await http.post(
          endpoint,
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode(payload),
        ).timeout(const Duration(seconds: 45));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final candidates = data['candidates'] as List?;
          if (candidates != null && candidates.isNotEmpty) {
            final content = candidates[0]['content'] as Map<String, dynamic>?;
            final parts = content?['parts'] as List?;
            if (parts != null && parts.isNotEmpty) {
              String rawText = parts[0]['text']?.toString() ?? '';
              rawText = rawText.trim();
              if (rawText.startsWith('```json')) {
                rawText = rawText.substring(7);
              }
              if (rawText.startsWith('```')) {
                rawText = rawText.substring(3);
              }
              if (rawText.endsWith('```')) {
                rawText = rawText.substring(0, rawText.length - 3);
              }
              rawText = rawText.trim();

              final jsonResult = jsonDecode(rawText) as Map<String, dynamic>;
              return _parseJsonToReceiptData(jsonResult, rawText);
            }
          }
        } else {
          lastError = 'HTTP ${response.statusCode}: ${response.body}';
          debugPrint('Gemini Error with $model: $lastError');
        }
      } catch (e) {
        lastError = e.toString();
        debugPrint('Gemini Exception with $model: $e');
      }
    }

    throw Exception('ไม่สามารถอ่านข้อมูลใบเสร็จได้ ($lastError)');
  }

  static ReceiptData _parseJsonToReceiptData(Map<String, dynamic> json, String rawText) {
    final storeName = json['store_name']?.toString() ?? 'ร้านค้าทั่วไป';
    final storeBranch = json['store_branch']?.toString();
    final totalAmount = (json['total_amount'] as num?)?.toDouble();

    DateTime? receiptDate;
    if (json['receipt_date'] != null) {
      try {
        final dateStr = json['receipt_date'].toString().trim();
        receiptDate = DateTime.tryParse(dateStr);
      } catch (_) {}
    }
    receiptDate ??= DateTime.now();

    final List<ReceiptParsedItem> items = [];
    final rawItems = json['items'] as List?;
    if (rawItems != null) {
      for (final itemMap in rawItems) {
        if (itemMap is Map<String, dynamic>) {
          final name = itemMap['name']?.toString() ?? '';
          if (name.trim().isNotEmpty) {
            items.add(ReceiptParsedItem.fromMap(itemMap));
          }
        }
      }
    }

    final List<ReceiptPromoBottom> bottomPromos = [];
    final rawPromos = json['bottom_promotions'] as List?;
    if (rawPromos != null) {
      for (final pMap in rawPromos) {
        if (pMap is Map<String, dynamic>) {
          final title = pMap['title']?.toString() ?? '';
          if (title.trim().isNotEmpty) {
            bottomPromos.add(ReceiptPromoBottom.fromMap(pMap));
          }
        }
      }
    }

    return ReceiptData(
      storeName: storeName,
      storeBranch: storeBranch,
      receiptDate: receiptDate,
      totalAmount: totalAmount,
      items: items,
      bottomPromotions: bottomPromos,
      rawText: rawText,
    );
  }

  /// สร้างชุดข้อมูลจำลองสำหรับทดสอบ (Demo Mock Data)
  static ReceiptData getMockReceiptData() {
    return ReceiptData(
      storeName: "Lotus's Go Fresh",
      storeBranch: 'สาขาท่าข้าม',
      receiptDate: DateTime.now(),
      totalAmount: 184.00,
      items: [
        ReceiptParsedItem(
          name: 'มาม่า บะหมี่กึ่งสำเร็จรูป รสต้มยำกุ้ง 60 กรัม',
          price: 7.00,
          quantity: 3,
          unit: 'ซอง',
          promoNote: 'ซื้อ 3 ซอง 20.-',
        ),
        ReceiptParsedItem(
          name: 'นมเมจิ พาสเจอร์ไรส์ รสจืด 830 มล.',
          price: 48.00,
          quantity: 1,
          unit: 'ขวด',
          originalPrice: 52.00,
          promoNote: 'ลดทันที 4 บาท',
        ),
        ReceiptParsedItem(
          name: 'เลย์ มันฝรั่งแท้ทอดกรอบ รสคลาสสิค 42 กรัม',
          price: 24.00,
          quantity: 2,
          unit: 'ซอง',
          promoNote: 'ชิ้นที่ 2 ลด 50%',
        ),
        ReceiptParsedItem(
          name: 'ไข่ไก่สด เบอร์ 3 แพ็ค 10 ฟอง',
          price: 52.00,
          quantity: 1,
          unit: 'แพ็ค',
          promoNote: 'ราคาพิเศษประจำสัปดาห์',
        ),
      ],
      bottomPromotions: [
        ReceiptPromoBottom(
          title: '🎟️ คูปองท้ายบิล 30 บาท',
          description: 'ใช้เป็นส่วนลดเมื่อซื้อสินค้าครบ 250 บาทขึ้นไป ในครั้งถัดไป',
          expiryDate: '16/10/2026',
          couponCode: 'LT889421',
        ),
        ReceiptPromoBottom(
          title: '⭐ สิทธิ์แลกซื้อกล่องอาหารอเนกประสงค์',
          description: 'แลกซื้อในราคาพิเศษเพียง 49 บาท (จากปกติ 99 บาท)',
          expiryDate: '31/10/2026',
        ),
      ],
    );
  }
}
