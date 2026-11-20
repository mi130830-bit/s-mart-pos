import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// One-time, authorized replacement; subsequent edits survive reopening the page.
Future<List<Map<String, dynamic>>> loadAccountingPlan(
    SharedPreferences prefs) async {
  const planKey = 'tax_family_expense_items_v2';
  const marker = 'tax_plan_pages_4_5_2026_applied';
  const cat3Marker = 'tax_cat3_director_2026_v1';
  var saved = prefs.getString(planKey);
  if (prefs.getBool(marker) != true) {
    const backup = 'tax_plan_before_pages_4_5_2026';
    if (saved != null &&
        prefs.getString(backup) == null &&
        !await prefs.setString(backup, saved)) {
      throw StateError('สำรองแผนเดิมไม่สำเร็จ');
    }
    final replacement = jsonEncode(accountingPlanReference2026());
    if (!await prefs.setString(planKey, replacement)) {
      throw StateError('บันทึกแผนหน้า 4-5 ไม่สำเร็จ');
    }
    if (!await prefs.setBool(marker, true)) {
      throw StateError('บันทึกสถานะแผนไม่สำเร็จ');
    }
    await prefs.setBool(cat3Marker, true);
    saved = replacement;
  } else if (prefs.getBool(cat3Marker) != true && saved != null) {
    // อัปเดตเฉพาะหมวดที่ 3 (กรรมการบริหาร ไม่หัก ปกส. + ภ.ง.ด.1 รายเดือน) โดยคงรายการอื่นไว้ครบ
    final list = (jsonDecode(saved) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final updates = <String, Map<String, dynamic>>{
      'slides_2026_4': {
        'payeeName': 'นายมิติ สิริอารีย์',
        'payeeRole': 'กรรมการบริหาร (กรรมการผู้จัดการ)',
        'description': 'เงินเดือนกรรมการบริหาร (ไม่ต้องหัก ปกส.)',
        'grossAmount': 5000.0,
        'whtRate': 0.0,
        'fixedWhtAmount': 0.0,
        'whtPending': false,
        'note': 'ภ.ง.ด.1 = 0 บ. (ไม่ถึงเกณฑ์เสียภาษี), ปกส. = 0 บ. (กรรมการบริหารไม่ใช่ลูกจ้าง)',
      },
      'slides_2026_5': {
        'payeeName': 'นางสาวอรพรรณ ยิ้มเปีย',
        'payeeRole': 'กรรมการบริหาร (ฝ่าย HR / การเงิน)',
        'description': 'เงินเดือนกรรมการบริหาร (ไม่ต้องหัก ปกส.)',
        'grossAmount': 25000.0,
        'whtRate': 0.0,
        'fixedWhtAmount': 0.0,
        'whtPending': false,
        'note': 'ภ.ง.ด.1 = 0 บ. (300,000 - เหมา 100,000 - ส่วนตัว 60,000 = 140,000 ยกเว้น 150,000 แรก), ปกส. = 0 บ.',
      },
      'slides_2026_6': {
        'payeeName': 'นางสาวณภัทร สิริอารีย์',
        'payeeRole': 'กรรมการบริหาร (ฝ่ายขาย / จัดซื้อ)',
        'description': 'เงินเดือนกรรมการบริหาร (ไม่ต้องหัก ปกส.)',
        'grossAmount': 40000.0,
        'whtRate': 0.0,
        'fixedWhtAmount': 791.67,
        'whtPending': false,
        'note': 'ภ.ง.ด.1 = 791.67 บ./ด. (9,500 บ./ปี จากเงินได้สุทธิ 320,000 บ.), ปกส. = 0 บ.',
      },
    };
    for (final item in list) {
      final patch = updates[item['id']];
      if (patch != null) {
        item.addAll(patch);
      }
    }
    final updated = jsonEncode(list);
    await prefs.setString(planKey, updated);
    await prefs.setBool(cat3Marker, true);
    saved = updated;
  }
  return (jsonDecode(saved ?? '[]') as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

/// Amounts transcribed from tax_strategy_slides_2026.html, displayed pages 4-5.
/// The source is a plan, not evidence of payment or verified tax treatment.
List<Map<String, dynamic>> accountingPlanReference2026() {
  final rows = <(String, String, String, double)>[
    ('RENT', 'คุณพ่อ', 'ค่าเช่าโกดัง', 25000),
    ('COMPENSATION', 'คุณพ่อ', 'ค่าตอบแทนกรรมการผู้ก่อตั้ง', 20000),
    ('COMPENSATION', 'คุณแม่', 'ค่าตอบแทนกรรมการผู้ก่อตั้ง', 25000),
    ('SALARY', 'นายมิติ สิริอารีย์', 'เงินเดือนกรรมการบริหาร (ไม่ต้องหัก ปกส.)', 5000),
    ('SALARY', 'นางสาวอรพรรณ ยิ้มเปีย', 'เงินเดือนกรรมการบริหาร (ไม่ต้องหัก ปกส.)', 25000),
    ('SALARY', 'นางสาวณภัทร สิริอารีย์', 'เงินเดือนกรรมการบริหาร (ไม่ต้องหัก ปกส.)', 40000),
    ('RENT', 'พี่ติ', 'ค่าเช่าดั้มเล็ก ทะเบียน 81-2812', 5000),
    ('RENT', 'พี่ติ', 'ค่าเช่าดั้มใหญ่ ทะเบียน 81-3250', 5000),
    ('RENT', 'พี่ติ', 'ค่าเช่ารถเครนส่งปูน ทะเบียน 82-0686', 5000),
    (
      'RENT',
      'พี่ติ',
      'ค่าเช่า AION Hyptec HT (ยังไม่มีทะเบียนในแหล่งข้อมูล)',
      14500
    ),
    (
      'RENT',
      'น้องสาว',
      'ค่าเช่ารถผ่อน 2 ปี (ยังไม่มีทะเบียนในแหล่งข้อมูล)',
      25000
    ),
  ];
  final roleOverrides = <int, (String, double?)>{
    3: ('กรรมการบริหาร (กรรมการผู้จัดการ)', 0.0),
    4: ('กรรมการบริหาร (ฝ่าย HR / การเงิน)', 0.0),
    5: ('กรรมการบริหาร (ฝ่ายขาย / จัดซื้อ)', 791.67),
  };
  return [
    for (var i = 0; i < rows.length; i++)
      {
        'id': 'slides_2026_${i + 1}',
        'category': rows[i].$1,
        'payeeName': rows[i].$2,
        'payeeRole': roleOverrides[i]?.$1 ?? 'ตามชื่อเรียกในแผน / รอยืนยันชื่อเต็ม',
        'description': rows[i].$3,
        'grossAmount': rows[i].$4,
        'whtRate': rows[i].$1 == 'RENT' ? 0.05 : 0.0,
        if (roleOverrides[i]?.$2 != null) 'fixedWhtAmount': roleOverrides[i]!.$2,
        'whtPending': rows[i].$1 != 'RENT' && rows[i].$1 != 'SALARY',
        'note': rows[i].$1 == 'SALARY'
            ? 'กรรมการบริหาร: ไม่หัก ปกส. (0 บ.) ยื่น ภ.ง.ด.1 รายเดือน'
            : 'แผนหน้า 4-5; รอยืนยันชื่อเต็ม เลขผู้เสียภาษี บัญชี และวันจ่าย',
      }
  ];
}
