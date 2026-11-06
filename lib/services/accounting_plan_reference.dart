import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// One-time, authorized replacement; subsequent edits survive reopening the page.
Future<List<Map<String, dynamic>>> loadAccountingPlan(
    SharedPreferences prefs) async {
  const planKey = 'tax_family_expense_items_v2';
  const marker = 'tax_plan_pages_4_5_2026_applied';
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
    saved = replacement;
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
    ('SALARY', 'พี่ติ', 'เงินเดือนกรรมการผู้จัดการ', 15000),
    ('SALARY', 'คุณกิ๊ก', 'เงินเดือนฝ่าย HR / การเงิน', 28000),
    ('SALARY', 'น้องสาว', 'เงินเดือนฝ่ายขาย', 20000),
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
  return [
    for (var i = 0; i < rows.length; i++)
      {
        'id': 'slides_2026_${i + 1}',
        'category': rows[i].$1,
        'payeeName': rows[i].$2,
        'payeeRole': 'ตามชื่อเรียกในแผน / รอยืนยันชื่อเต็ม',
        'description': rows[i].$3,
        'grossAmount': rows[i].$4,
        'whtRate': rows[i].$1 == 'RENT' ? 0.05 : 0.0,
        'whtPending': rows[i].$1 != 'RENT',
        'note': 'แผนหน้า 4-5; รอยืนยันชื่อเต็ม เลขผู้เสียภาษี บัญชี และวันจ่าย',
      }
  ];
}
