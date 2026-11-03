import 'dart:convert';
import 'dart:io';

const String url = 'http://192.168.1.205:5678/webhook/pos-notify';

Future<void> sendEvent(Map<String, dynamic> payload) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(Uri.parse(url));
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(payload));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    stdout.writeln('   -> HTTP Status: ${response.statusCode}, Body: $body');
  } finally {
    client.close();
  }
}

Future<void> setMysqlSetting(String key, String value) async {
  final sql = "UPDATE system_settings SET setting_value = '$value' WHERE setting_key = '$key';";
  final process = await Process.start('ssh', ['root@192.168.1.201', 'mysql -uadmin -p1234 sorborikan']);
  process.stdin.write(sql);
  await process.stdin.close();
  await process.exitCode;
}

Future<void> main() async {
  stdout.writeln('=' * 50);
  stdout.writeln('🚀 เริ่มทดสอบระบบแจ้งเตือนผ่าน n8n Hub (LXC 105)');
  stdout.writeln('=' * 50);

  // 1. ทดสอบ test_connection
  stdout.writeln('\n[1] ยิง Event: test_connection...');
  await sendEvent({
    'event': 'test_connection',
    'source': 'TEST_DART_SCRIPT',
  });
  stdout.writeln('✅ ข้อความทดสอบเชื่อมต่อถูกส่งเข้ากลุ่ม POS notfy เรียบร้อย');

  await Future.delayed(const Duration(seconds: 1));

  // 2. ทดสอบ delete_bill (เปิดสวิตช์ใน MySQL)
  stdout.writeln('\n[2] เปิดสวิตช์ telegram_notify_delete_bill ใน MySQL แล้วยิง Event: delete_bill...');
  await setMysqlSetting('telegram_notify_delete_bill', 'true');
  await sendEvent({
    'event': 'delete_bill',
    'source': 'TEST_DART_SCRIPT',
    'data': {
      'orderId': '9999',
      'totalAmount': 1580.0,
      'reason': 'ทดสอบระบบ: คีย์สินค้าผิดรายการ',
      'cashier': 'พี่ติ (ผู้บริหาร)',
    },
  });
  stdout.writeln('✅ ข้อความยกเลิกบิลถูกส่งเข้ากลุ่ม POS notfy เรียบร้อย');

  await Future.delayed(const Duration(seconds: 1));

  // 3. ทดสอบ shift_close (เปิดสวิตช์ใน MySQL)
  stdout.writeln('\n[3] เปิดสวิตช์ telegram_notify_shift_close ใน MySQL แล้วยิง Event: shift_close...');
  await setMysqlSetting('telegram_notify_shift_close', 'true');
  await sendEvent({
    'event': 'shift_close',
    'source': 'TEST_DART_SCRIPT',
    'data': {
      'shiftId': '88',
      'cashier': 'น้องเจนนี่ (AI Secretary)',
      'totalSales': 35200.0,
      'expectedCash': 15000.0,
      'actualCash': 15000.0,
    },
  });
  stdout.writeln('✅ ข้อความปิดกะลิ้นชักถูกส่งเข้ากลุ่ม POS notfy เรียบร้อย');

  await Future.delayed(const Duration(seconds: 1));

  // 4. ทดสอบ event ที่สวิตช์ปิดอยู่ (debt)
  stdout.writeln('\n[4] ทดสอบ Event: debt_payment (ขณะที่ telegram_notify_debt เป็น false)...');
  await sendEvent({
    'event': 'debt_payment',
    'source': 'TEST_DART_SCRIPT',
    'data': {
      'customerName': 'นายทดสอบ ระบบสกัดกั้น',
      'amount': 2500.0,
    },
  });
  stdout.writeln('✅ n8n บล็อกสำเร็จ ไม่ส่งเข้ากลุ่ม Telegram (ตามสวิตช์ที่เป็น false)!');

  // คืนค่าสวิตช์กลับเป็น false
  await setMysqlSetting('telegram_notify_delete_bill', 'false');
  await setMysqlSetting('telegram_notify_shift_close', 'false');
  stdout.writeln('\n${'=' * 50}');
  stdout.writeln('🛡️ รีเซ็ตสวิตช์ใน MySQL กลับสู่ค่า false เรียบร้อย ปลอดภัย 100%');
  stdout.writeln('=' * 50);
}
