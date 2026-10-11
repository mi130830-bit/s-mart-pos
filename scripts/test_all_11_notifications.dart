import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final hubUrl = Uri.parse('http://192.168.1.205:5678/webhook/pos-notify');
  
  stdout.writeln('===============================================================');
  stdout.writeln('🚀 เริ่มต้นยิงทดสอบระบบแจ้งเตือน Telegram ผ่าน n8n Hub (LXC 105)');
  stdout.writeln('===============================================================');

  final testCases = <Map<String, dynamic>>[
    {
      'name': '1. เปิดแอปพลิเคชัน (app_open)',
      'room': 'POS notfy',
      'payload': {
        'event': 'app_open',
        'data': {
          'machine': 'POS-MAIN-01 (เครื่องแคชเชียร์ 1)',
          'version': '1.9.7',
        }
      }
    },
    {
      'name': '2. คิดเงินบิลขายปกติ (payment)',
      'room': 'POS notfy',
      'payload': {
        'event': 'payment',
        'data': {
          'orderId': 'POS-20260930-001',
          'grandTotal': 1450.00,
          'paymentMethod': 'โอนเงิน PromptPay',
          'customerName': 'คุณสมชาย ก่อสร้างดี',
        }
      }
    },
    {
      'name': '3. ลูกค้าลงบัญชี / ซื้อเชื่อ (credit_sale)',
      'room': 'POS notfy',
      'payload': {
        'event': 'credit_sale',
        'data': {
          'customerName': 'ช่างต้อม ท่าข้าม',
          'amount': 3800.00,
          'remainingDebt': 15200.00,
          'cashier': 'มณีรัตน์',
        }
      }
    },
    {
      'name': '4. รับชำระหนี้ / ตัดหนี้ (debt_payment)',
      'room': 'POS notfy',
      'payload': {
        'event': 'debt_payment',
        'data': {
          'customerName': 'ผู้รับเหมาวิชัย',
          'amount': 10000.00,
          'remainingDebt': 5500.00,
          'cashier': 'มณีรัตน์',
        }
      }
    },
    {
      'name': '5. ยกเลิกบิล / ลบบิล (delete_bill)',
      'room': 'POS notfy',
      'payload': {
        'event': 'delete_bill',
        'data': {
          'orderId': 'POS-20260930-002',
          'totalAmount': 850.00,
          'cashier': 'แคชเชียร์ A',
          'reason': 'ลูกค้าขอเปลี่ยนเป็นซื้อเงินเชื่อลงบัญชีแทน',
        }
      }
    },
    {
      'name': '6. แก้ไขบิล (edit_bill)',
      'room': 'POS notfy',
      'payload': {
        'event': 'edit_bill',
        'data': {
          'orderId': 'POS-20260930-003',
          'oldAmount': 1200.00,
          'newAmount': 950.00,
          'cashier': 'แคชเชียร์ A',
          'reason': 'ลูกค้าขอลดจำนวนปูนเสือจาก 10 ถุง เหลือ 7 ถุง',
        }
      }
    },
    {
      'name': '7. ปรับสต็อกสินค้า (stock_adjust)',
      'room': 'POS notfy',
      'payload': {
        'event': 'stock_adjust',
        'data': {
          'productName': 'ปูนช้าง ปอร์ตแลนด์ ประเภท 1 (ถุง 50 กก.)',
          'changeQuantity': -5,
          'remainingQuantity': 195,
          'reason': 'ตรวจนับสต็อกประจำวันพบถุงฉีกขาด 5 ถุง',
          'user': 'ฝ่ายคลังสินค้า',
        }
      }
    },
    {
      'name': '8. ลบสินค้าออกจากระบบ (delete_product)',
      'room': 'POS notfy',
      'payload': {
        'event': 'delete_product',
        'data': {
          'productName': 'สีทาฝ้าเพดาน SuperGuard สีขาว (เลิกผลิต)',
          'barcode': '8851234567890',
          'user': 'แอดมิน มิติ',
        }
      }
    },
    {
      'name': '9. ปิดกะลิ้นชักหน้าร้าน (shift_close)',
      'room': 'POS notfy',
      'payload': {
        'event': 'shift_close',
        'data': {
          'shiftId': 'SH-20260930-01',
          'cashier': 'มณีรัตน์',
          'totalSales': 45280.00,
          'expectedCash': 21500.00,
          'actualCash': 21500.00,
        }
      }
    },
    {
      'name': '10. สำรองฐานข้อมูลประจำวัน (backup)',
      'room': 'POS notfy',
      'payload': {
        'event': 'backup',
        'data': {
          'status': 'SUCCESS',
          'filename': 'smartpos_backup_20260930_064500.sql.gz',
          'size': '48.5 MB',
        }
      }
    },
    {
      'name': '11. งานจัดส่งสินค้า: ปล่อยรถ (delivery_departure)',
      'room': 'PosGPS (เฉพาะห้องรถเท่านั้น)',
      'payload': {
        'event': 'delivery_departure',
        'data': {
          'orderId': 'DLV-20260930-101',
          'customerName': 'คุณปรีชา ท่าข้ามการช่าง',
          'customerPhone': '089-123-4567',
          'address': 'หมู่บ้านสวนธน ซอย 4 ท่าข้าม พระราม 2',
          'driver': 'ลุงหมาย (คนขับรถเครน)',
          'vehicle': 'รถสิบล้อติดเครน (70-9999)',
          'totalAmount': 18500.00,
          'collectedCod': 18500.00,
          'destinationUrl': 'https://maps.google.com/?q=13.6285,100.4350',
          'trackingUrl': 'https://api.namecheap.work/track/DLV-101',
        }
      }
    },
    {
      'name': '12. งานจัดส่งสินค้า: ส่งของเสร็จสิ้น (delivery_completed)',
      'room': 'PosGPS (เฉพาะห้องรถเท่านั้น)',
      'payload': {
        'event': 'delivery_completed',
        'data': {
          'orderId': 'DLV-20260930-101',
          'customerName': 'คุณปรีชา ท่าข้ามการช่าง',
          'driver': 'ลุงหมาย (คนขับรถเครน)',
          'vehicle': 'รถสิบล้อติดเครน (70-9999)',
          'collectedCod': 18500.00,
          'locationUrl': 'https://maps.google.com/?q=13.6285,100.4350',
        }
      }
    },
  ];

  for (int i = 0; i < testCases.length; i++) {
    final tc = testCases[i];
    final title = tc['name'] as String;
    final room = tc['room'] as String;
    final payload = tc['payload'] as Map<String, dynamic>;

    stdout.writeln('\n---------------------------------------------------------------');
    stdout.writeln('[$title] -> ส่งเข้าห้อง [$room]');
    
    try {
      final res = await http.post(
        hubUrl,
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(payload),
      );
      stdout.writeln('ผลลัพธ์: HTTP ${res.statusCode} | ข้อความ: ${res.body}');
    } catch (e) {
      stdout.writeln('เกิดข้อผิดพลาด: $e');
    }

    // เว้นระยะห่าง 1.2 วินาทีเพื่อให้ Telegram ไม่ติด rate limit และดูสบายตา
    await Future.delayed(const Duration(milliseconds: 1200));
  }

  // ทดสอบการเรียก Webhook ราคาน้ำมัน (PosGPS)
  stdout.writeln('\n---------------------------------------------------------------');
  stdout.writeln('[13. ทดสอบแจ้งเตือนราคาน้ำมันบางจาก (force=true)] -> ส่งเข้าห้อง [PosGPS]');
  try {
    final oilUrl = Uri.parse('http://192.168.1.205:5678/webhook/check-oil-price?force=true');
    final res = await http.get(oilUrl);
    stdout.writeln('ผลลัพธ์: HTTP ${res.statusCode}');
  } catch (e) {
    stdout.writeln('เกิดข้อผิดพลาดราคาน้ำมัน: $e');
  }

  stdout.writeln('\n===============================================================');
  stdout.writeln('✅ ยิงทดสอบครบทั้ง 12+1 รายการเสร็จสิ้นเรียบร้อยแล้ว!');
  stdout.writeln('===============================================================');
}
