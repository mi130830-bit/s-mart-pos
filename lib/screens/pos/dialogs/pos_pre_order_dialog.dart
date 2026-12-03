import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../services/sales/pre_order_service.dart';
import '../../../widgets/common/custom_buttons.dart';
import '../../../widgets/common/custom_text_field.dart';

class PosPreOrderResult {
  final DateTime promisedDate;
  final String note;

  const PosPreOrderResult({required this.promisedDate, required this.note});
}

/// Dialog เลือกวันนัดรับ/นัดส่งสำหรับรายการ Pre-Order / รอของ
class PosPreOrderDialog {
  static Future<PosPreOrderResult?> show(
    BuildContext context, {
    required String productName,
    required double quantity,
    DateTime? initialDate,
    String initialNote = '',
  }) async {
    DateTime selectedDate =
        initialDate ?? DateTime.now().add(const Duration(days: 3));
    final noteCtrl = TextEditingController(
      text: PreOrderService.stripPreOrderComment(initialNote),
    );

    final result = await showDialog<PosPreOrderResult>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (c, st) {
          final preview = PreOrderService.formatPromisedLabel(selectedDate);
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);

          Widget quickChip(String label, int days) {
            final target = today.add(Duration(days: days));
            final isSel = selectedDate.year == target.year &&
                selectedDate.month == target.month &&
                selectedDate.day == target.day;
            return ChoiceChip(
              label: Text(label),
              selected: isSel,
              selectedColor: Colors.orange.shade100,
              onSelected: (_) => st(() => selectedDate = target),
            );
          }

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                Icon(Icons.event_available,
                    color: Colors.orange.shade700, size: 28),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('รับเป็น Pre-Order / รอของ',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'สินค้า: $productName (จำนวน ${NumberFormat('#,##0.##').format(quantity)})',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 12),
                  const Text('เลือกวันนัดรับ / นัดส่ง:',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      quickChip('พรุ่งนี้', 1),
                      quickChip('อีก 3 วัน', 3),
                      quickChip('อีก 7 วัน', 7),
                      quickChip('อีก 14 วัน', 14),
                      ActionChip(
                        avatar: const Icon(Icons.calendar_today, size: 16),
                        label: const Text('เลือกปฏิทิน'),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: selectedDate.isBefore(today)
                                ? today
                                : selectedDate,
                            firstDate: today,
                            lastDate: today.add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            st(() => selectedDate = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange.shade300),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.receipt_long,
                            color: Colors.orange.shade800, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'ข้อความบนสลิป: $preview',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.orange.shade900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  CustomTextField(
                    controller: noteCtrl,
                    label: 'หมายเหตุเพิ่มเติม (ถ้ามี)',
                    hint: 'เช่น สั่งทำเสา 4 เมตร / นัดส่งช่วงบ่าย',
                  ),
                ],
              ),
            ),
            actions: [
              CustomButton(
                label: 'ยกเลิก',
                type: ButtonType.secondary,
                onPressed: () => Navigator.pop(ctx),
              ),
              CustomButton(
                label: 'ยืนยัน Pre-Order',
                icon: Icons.check_circle,
                backgroundColor: Colors.orange.shade700,
                onPressed: () => Navigator.pop(
                  ctx,
                  PosPreOrderResult(
                    promisedDate: selectedDate,
                    note: noteCtrl.text.trim(),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    noteCtrl.dispose();
    return result;
  }

  /// ถามเมื่อสต็อกไม่พอ (กรณีเปิด allowNegativeStock ไว้): จะรับเป็น Pre-Order หรือขายปกติ
  static Future<({String action, PosPreOrderResult? preOrder})>
      askOutOfStockAction(
    BuildContext context, {
    required String productName,
    required double currentStock,
    required double requestedQty,
  }) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.inventory_2_outlined,
                color: Colors.orange.shade700, size: 28),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('สต็อกสินค้าไม่พอในคลัง',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ),
          ],
        ),
        content: Text(
          'สินค้า "$productName"\n'
          'คงเหลือในระบบ: ${NumberFormat('#,##0.##').format(currentStock)} | ต้องการขาย: ${NumberFormat('#,##0.##').format(requestedQty)}\n\n'
          'ต้องการบันทึกเป็น "Pre-Order / รอของ" เพื่อนัดวันรับและติดตามคิวหรือไม่?',
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('ยกเลิก', style: TextStyle(color: Colors.grey)),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'normal'),
            child: const Text('ขายปกติ (ตัดติดลบ)'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'preorder'),
            icon: const Icon(Icons.event_available, size: 18),
            label: const Text('รับเป็น Pre-Order'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (choice == 'preorder' && context.mounted) {
      final res = await show(
        context,
        productName: productName,
        quantity: requestedQty,
      );
      if (res != null) {
        return (action: 'preorder', preOrder: res);
      }
      return (action: 'cancel', preOrder: null);
    }
    return (action: choice ?? 'cancel', preOrder: null);
  }
}
