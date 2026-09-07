import 'package:flutter/material.dart';

class FingerprintDialogs {
  static Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey),
          const SizedBox(width: 8),
          Text('$label: ', style: const TextStyle(color: Colors.grey)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  /// Dialog ยืนยันก่อนลงทะเบียน
  static Future<bool?> showEnrollConfirmation({
    required BuildContext context,
    required String name,
    required int baseSlot,
    required bool alreadyEnrolled,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.fingerprint, color: Colors.blue),
            const SizedBox(width: 8),
            Text(alreadyEnrolled ? 'ลงทะเบียนใหม่' : 'ลงทะเบียนลายนิ้วมือ'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (alreadyEnrolled)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: const Text(
                  '⚠️ พนักงานคนนี้มีลายนิ้วมือในระบบแล้ว\nการลงทะเบียนใหม่จะเขียนทับข้อมูลเดิมในฐานข้อมูล',
                  style: TextStyle(color: Colors.orange),
                ),
              ),
            _infoRow(Icons.person, 'พนักงาน', name),
            _infoRow(
              Icons.storage,
              'Slot ที่จะใช้',
              '#$baseSlot – #${baseSlot + 2} (รวม 3 slots)',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '📋 ขั้นตอนการลงทะเบียน:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 6),
                  Text('สแกนนิ้วเดียวกัน 3 มุม (มุมตรง, เอียงซ้าย, เอียงขวา)'),
                  Text('แต่ละมุมต้องแตะนิ้ว 2 ครั้ง'),
                  SizedBox(height: 4),
                  Text(
                    'รวมวางนิ้วทั้งหมด: 6 ครั้ง',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.blue,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.fingerprint),
            label: const Text('เริ่มลงทะเบียน'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
  }

  /// Dialog ยืนยันการลบ ชั้นที่ 1
  static Future<bool?> showDeleteStep1({
    required BuildContext context,
    required String name,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange),
            SizedBox(width: 8),
            Text('ลบลายนิ้วมือ'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RichText(
              text: TextSpan(
                style: DefaultTextStyle.of(ctx).style,
                children: [
                  const TextSpan(text: 'ต้องการลบลายนิ้วมือของ\n'),
                  TextSpan(
                    text: '"$name"',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const TextSpan(text: '\nออกจากระบบหรือไม่?'),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '⚠️ ผลที่จะเกิดขึ้น:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 4),
                  Text('• ลบ 4 Slots ออกจากฐานข้อมูล POS'),
                  Text('• พนักงานจะไม่สามารถสแกนเข้างานได้'),
                  Text('• ข้อมูลใน Sensor ยังอยู่จนกว่าจะ Enroll ใหม่'),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ดำเนินการต่อ'),
          ),
        ],
      ),
    );
  }

  /// Dialog ยืนยันการลบ ชั้นที่ 2
  static Future<bool?> showDeleteStep2({
    required BuildContext context,
    required String name,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_forever, color: Colors.red),
            SizedBox(width: 8),
            Text('ยืนยันการลบ', style: TextStyle(color: Colors.red)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                children: [
                  const Icon(Icons.fingerprint, size: 48, color: Colors.red),
                  const SizedBox(height: 8),
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'การลบนี้ไม่สามารถย้อนกลับได้',
                    style: TextStyle(color: Colors.red),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก ไม่ลบ'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.delete_forever),
            label: const Text('ยืนยัน ลบออกเลย'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
  }
}
