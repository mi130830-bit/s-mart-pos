import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import '../../../../services/slip_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../services/alert_service.dart';
import '../../../../models/supplier.dart';
import '../../../../widgets/common/custom_buttons.dart';
import '../../widgets/supplier_search_dialog.dart';
import '../dialogs/edit_received_qty_dialog.dart';
import '../pages/stock_in_create_page.dart';
import '../../controllers/purchase_order_history_controller.dart';
import '../../../../state/auth_provider.dart';

class PurchaseOrderHistoryTab extends ConsumerStatefulWidget {
  const PurchaseOrderHistoryTab({super.key});

  @override
  ConsumerState<PurchaseOrderHistoryTab> createState() =>
      _PurchaseOrderHistoryTabState();
}

class _PurchaseOrderHistoryTabState
    extends ConsumerState<PurchaseOrderHistoryTab> {
  Future<void> _pickSupplier(
      BuildContext context, PurchaseOrderHistoryController controller) async {
    final Supplier? selected = await showDialog<Supplier>(
      context: context,
      builder: (context) => const SupplierSearchDialog(),
    );
    if (selected != null) {
      controller.setSupplier(selected);
    }
  }

  Future<void> _pickMonthYear(
      BuildContext context, PurchaseOrderHistoryState state, PurchaseOrderHistoryController controller) async {
    final DateTime initial = state.selectedDate ?? DateTime.now();
    int selectedMonth = initial.month;
    int selectedYear = initial.year;

    final result = await showDialog<DateTime>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('เลือกเดือนและปี'),
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<int>(
                    value: selectedMonth,
                    items: List.generate(12, (index) {
                      return DropdownMenuItem(
                        value: index + 1,
                        child: Text(DateFormat('MMMM', 'th').format(DateTime(2020, index + 1))),
                      );
                    }),
                    onChanged: (val) {
                      if (val != null) setState(() => selectedMonth = val);
                    },
                  ),
                  const SizedBox(width: 16),
                  DropdownButton<int>(
                    value: selectedYear,
                    items: List.generate(10, (index) {
                      final year = DateTime.now().year - index;
                      return DropdownMenuItem(
                        value: year,
                        child: Text('${year + 543}'),
                      );
                    }),
                    onChanged: (val) {
                      if (val != null) setState(() => selectedYear = val);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ยกเลิก')),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, DateTime(selectedYear, selectedMonth, 1)),
                  child: const Text('ตกลง'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null && (state.selectedDate == null || result.month != state.selectedDate!.month || result.year != state.selectedDate!.year)) {
      controller.setDate(result);
    }
  }

  Future<void> _editReceivedOrder(BuildContext context,
      PurchaseOrderHistoryController controller, Map<String, dynamic> order) async {
    final poId = int.tryParse(order['id'].toString()) ?? 0;
    if (poId == 0) return;

    // Same-Day Guard: Allow editing only on the day of receipt
    final createdAtStr = order['createdAt']?.toString();
    final dt = createdAtStr != null ? DateTime.tryParse(createdAtStr) : null;
    final now = DateTime.now();
    final isSameDay = dt != null &&
        dt.year == now.year &&
        dt.month == now.month &&
        dt.day == now.day;

    if (!isSameDay) {
      AlertService.show(
        context: context,
        message: 'อนุญาตให้แก้ไขได้เฉพาะบิลรับเข้าภายในวันเดียวกันเท่านั้นครับ (ข้ามวันแล้วต้องใช้การปรับสต็อกหรือใบลดหนี้)',
        type: 'warning',
      );
      return;
    }

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
        
    final items = await controller.getOrderItems(poId);
    
    if (!context.mounted) return;
    Navigator.pop(context); // Close loading
    
    if (items.isEmpty) return; // Error handled in controller

    final result = await showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (ctx) => EditReceivedQtyDialog(
        poId: poId,
        orderRef: order['documentNo']?.toString() ?? '#$poId',
        items: items,
        vatType: int.tryParse(order['vatType']?.toString() ?? '0') ?? 0,
      ),
    );
    
    if (result == null || result.isEmpty) return;

    if (!context.mounted) return;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
        
    final auth = ref.read(authProvider);
    final user = auth.currentUser;
    final success = await controller.updateReceivedOrder(
      order,
      result,
      userId: user?.id,
      userName: user?.displayName ?? 'พนักงาน',
    );
    
    if (!context.mounted) return;
    Navigator.pop(context); // close loading
    
    if (success) {
      AlertService.show(
          context: context,
          message: 'แก้ไขรายการรับเข้าและปรับปรุงสต็อกเรียบร้อยแล้ว',
          type: 'success');
    }
  }

  Future<void> _deleteOrder(BuildContext context,
      PurchaseOrderHistoryController controller, Map<String, dynamic> order) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบ'),
        content: Text(
            'ต้องการลบใบรับเข้า #${order['documentNo'] ?? order['id']} และคืนสต็อกใช่หรือไม่?'),
        actions: [
          CustomButton(
              label: 'ยกเลิก',
              type: ButtonType.secondary,
              onPressed: () => Navigator.pop(ctx, false)),
          CustomButton(
              label: 'ยืนยันลบ',
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    
    if (confirm == true) {
      if (!context.mounted) return;
      showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => const Center(child: CircularProgressIndicator()));
          
      final poId = int.tryParse(order['id'].toString()) ?? 0;
      final success = await controller.deleteOrder(poId);
      
      if (!context.mounted) return;
      Navigator.pop(context); // close loading
      
      if (success) {
        AlertService.show(
            context: context,
            message: 'ลบรายการสั่งซื้อเรียบร้อยแล้ว',
            type: 'success');
      }
    }
  }

  Future<void> _togglePaymentStatus(BuildContext context,
      PurchaseOrderHistoryController controller, Map<String, dynamic> order) async {
    final isCurrentlyPaid =
        (int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 1;

    if (isCurrentlyPaid) {
      final docRef = order['documentNo']?.toString() ?? '#${order['id']}';
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
              SizedBox(width: 8),
              Text('ยืนยันยกเลิกสถานะจ่ายเงิน'),
            ],
          ),
          content: Text(
            'ต้องการเปลี่ยนสถานะบิล $docRef กลับเป็น "ค้างจ่าย" ใช่หรือไม่?\n\n* ยอดจ่ายเงินและสลิปจะถูกนำออกจากงบกระแสเงินสด',
            style: const TextStyle(fontSize: 14),
          ),
          actions: [
            CustomButton(
              label: 'ยกเลิก',
              type: ButtonType.secondary,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            CustomButton(
              label: 'ยืนยันเป็นค้างจ่าย',
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (confirm != true) return;

      await controller.togglePaymentStatus(order);
      if (context.mounted &&
          ref.read(purchaseOrderHistoryProvider).errorMessage == null) {
        AlertService.show(
          context: context,
          message: '⚠️ ทำเครื่องหมาย "ค้างจ่าย" เรียบร้อย',
          type: 'warning',
        );
      }
      return;
    }

    // เมื่อต้องการบันทึกเป็น "จ่ายแล้ว" -> ให้เลือกวันที่จ่ายจริง, ช่องทาง, และแนบสลิป
    final billDateStr = order['createdAt']?.toString();
    final billDate = billDateStr != null
        ? DateTime.tryParse(billDateStr) ?? DateTime.now()
        : DateTime.now();
    DateTime selectedDate = DateTime.now();
    String selectedMethod = 'BANK_TRANSFER';
    String bankName = 'ธ.กสิกรไทย (บจก. ส.บริการ ท่าข้าม)';
    final bankCtrl = TextEditingController(text: bankName);
    final noteCtrl = TextEditingController();
    Uint8List? attachedSlipBytes;
    String? attachedSlipName;
    bool isSaving = false;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final totalAmt =
              double.tryParse(order['totalAmount']?.toString() ?? '0') ?? 0.0;
          final docNo =
              order['documentNo']?.toString() ?? '#${order['id']}';
          final supplierName = order['supplierName']?.toString() ?? '-';

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.payment, color: Colors.green, size: 24),
                ),
                const SizedBox(width: 12),
                const Text('บันทึกการชำระเงินค่าสินค้า',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Bill Info
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('เลขที่บิล: $docNo',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold, fontSize: 14)),
                              Text('฿${NumberFormat('#,##0.00').format(totalAmt)}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: Colors.green)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text('ซัพพลายเออร์: $supplierName',
                              style: TextStyle(
                                  fontSize: 13, color: Colors.grey.shade700)),
                          Text(
                              'วันที่รับของในบิล: ${DateFormat('dd/MM/yyyy HH:mm').format(billDate)}',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade600)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Date Picker
                    const Text('1. วันที่จ่ายเงินจริง (ตามสลิปโอนเงิน):',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selectedDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setDialogState(() {
                            selectedDate = DateTime(
                              picked.year,
                              picked.month,
                              picked.day,
                              selectedDate.hour,
                              selectedDate.minute,
                            );
                          });
                        }
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          border:
                              Border.all(color: Colors.teal.shade300, width: 1.5),
                          borderRadius: BorderRadius.circular(8),
                          color: Colors.teal.shade50.withValues(alpha: 0.3),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today,
                                color: Colors.teal, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat('dd MMMM yyyy (วันEEEE)', 'th')
                                  .format(selectedDate),
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.teal),
                            ),
                            const Spacer(),
                            const Text('เปลี่ยนวันที่',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.teal,
                                    decoration: TextDecoration.underline)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          avatar:
                              const Icon(Icons.today, size: 14, color: Colors.blue),
                          label:
                              const Text('วันนี้', style: TextStyle(fontSize: 11)),
                          onPressed: () {
                            setDialogState(() => selectedDate = DateTime.now());
                          },
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.receipt_long,
                              size: 14, color: Colors.indigo),
                          label: const Text('วันเดียวกับบิล',
                              style: TextStyle(fontSize: 11)),
                          onPressed: () {
                            setDialogState(() => selectedDate = billDate);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Payment Method
                    const Text('2. ช่องทางชำระเงิน:',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('โอนผ่านธนาคาร'),
                          selected: selectedMethod == 'BANK_TRANSFER',
                          onSelected: (val) {
                            if (val) setDialogState(() => selectedMethod = 'BANK_TRANSFER');
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('เงินสด'),
                          selected: selectedMethod == 'CASH',
                          onSelected: (val) {
                            if (val) setDialogState(() => selectedMethod = 'CASH');
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('เช็ค / อื่นๆ'),
                          selected: selectedMethod == 'CHEQUE',
                          onSelected: (val) {
                            if (val) setDialogState(() => selectedMethod = 'CHEQUE');
                          },
                        ),
                      ],
                    ),
                    if (selectedMethod == 'BANK_TRANSFER') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: bankCtrl,
                        decoration: InputDecoration(
                          labelText: 'ธนาคาร / บัญชีที่ใช้โอน',
                          hintText: 'เช่น ธ.กสิกรไทย บจก. ส.บริการ ท่าข้าม',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // Slip Attachment Section
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('3. แนบสลิปโอนเงิน (หลักฐานสรรพากร):',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        if (attachedSlipBytes != null)
                          TextButton.icon(
                            icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                            label: const Text('ลบสลิป', style: TextStyle(fontSize: 11, color: Colors.red)),
                            onPressed: () {
                              setDialogState(() {
                                attachedSlipBytes = null;
                                attachedSlipName = null;
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (attachedSlipBytes != null) ...[
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.teal.shade50.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.teal.shade300),
                        ),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.memory(
                                attachedSlipBytes!,
                                width: 65,
                                height: 65,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('✅ แนบสลิปเรียบร้อย',
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
                                  Text(attachedSlipName ?? 'slip.jpg',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                      overflow: TextOverflow.ellipsis),
                                  const Text('จะถูกสำรองไว้ในเครื่องและเซิร์ฟเวอร์ถาวร',
                                      style: TextStyle(fontSize: 10, color: Colors.grey)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.paste, size: 16, color: Colors.teal),
                              label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 12)),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                side: BorderSide(color: Colors.teal.shade300),
                              ),
                              onPressed: () async {
                                final bytes = await Pasteboard.image;
                                if (bytes != null && bytes.isNotEmpty) {
                                  setDialogState(() {
                                    attachedSlipBytes = bytes;
                                    attachedSlipName = 'clipboard_slip_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                  });
                                } else {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('ไม่มีภาพใน Clipboard กรุณาคัดลอกภาพสลิปก่อน'),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.file_upload_outlined, size: 16),
                              label: const Text('เลือกไฟล์สลิป', style: TextStyle(fontSize: 12)),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                              ),
                              onPressed: () async {
                                final picked = await FilePicker.platform.pickFiles(
                                  type: FileType.custom,
                                  allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
                                );
                                if (picked != null && picked.files.isNotEmpty) {
                                  final path = picked.files.first.path;
                                  if (path != null) {
                                    final bytes = await File(path).readAsBytes();
                                    setDialogState(() {
                                      attachedSlipBytes = bytes;
                                      attachedSlipName = picked.files.first.name;
                                    });
                                  }
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),

                    // Note
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: 'หมายเหตุ / Ref สลิป (ถ้ามี)',
                        hintText: 'เช่น โอนยอดสุทธิ / Ref 12345',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              CustomButton(
                label: 'ยกเลิก',
                type: ButtonType.secondary,
                onPressed: () => Navigator.pop(ctx, null),
              ),
              CustomButton(
                label: isSaving ? 'กำลังบันทึก...' : 'บันทึกจ่ายเงิน',
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                onPressed: isSaving
                    ? null
                    : () async {
                        setDialogState(() => isSaving = true);
                        String? savedSlipUrl;
                        if (attachedSlipBytes != null) {
                          try {
                            savedSlipUrl = await SlipStorageService()
                                .processAndStoreSlip(attachedSlipBytes!, docNo);
                          } catch (_) {}
                        }
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, {
                          'paidAt': selectedDate,
                          'paymentMethod': selectedMethod,
                          'paymentBank': selectedMethod == 'BANK_TRANSFER' ? bankCtrl.text.trim() : null,
                          'slipImageUrl': savedSlipUrl,
                          'paymentNote': noteCtrl.text.trim(),
                        });
                      },
              ),
            ],
          );
        },
      ),
    );

    if (result == null) return;

    final actualPaidAt = result['paidAt'] as DateTime? ?? DateTime.now();
    await controller.togglePaymentStatus(
      order,
      paidAt: actualPaidAt,
      paymentMethod: result['paymentMethod'],
      paymentBank: result['paymentBank'],
      slipImageUrl: result['slipImageUrl'],
      paymentNote: result['paymentNote'],
    );

    if (context.mounted &&
        ref.read(purchaseOrderHistoryProvider).errorMessage == null) {
      AlertService.show(
        context: context,
        message:
            '✅ บันทึก "จ่ายแล้ว" วันที่ ${DateFormat('dd/MM/yyyy').format(actualPaidAt)} เรียบร้อย',
        type: 'success',
      );
    }
  }

  
  void _showSlipViewerDialog(BuildContext context, String slipUrl, String docNo) {
    showDialog(
      context: context,
      builder: (ctx) {
        final resolved = SlipStorageService.resolveSlipUrl(slipUrl);
        Widget imageWidget;
        if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
          imageWidget = Image.network(
            resolved,
            fit: BoxFit.contain,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : const Center(child: CircularProgressIndicator()),
            errorBuilder: (_, __, ___) => const Center(
              child: Text('ไม่สามารถโหลดภาพจากเซิร์ฟเวอร์ได้'),
            ),
          );
        } else {
          final file = File(resolved);
          if (file.existsSync()) {
            imageWidget = Image.file(file, fit: BoxFit.contain);
          } else {
            imageWidget = const Center(child: Text('ไม่พบไฟล์สลิปในเครื่อง'));
          }
        }

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            width: 550,
            height: 650,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long, color: Colors.teal),
                        const SizedBox(width: 8),
                        Text('หลักฐานสลิปโอนเงิน ($docNo)',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: Center(
                    child: InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: imageWidget,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CustomButton(
                      label: 'ปิดหน้าต่าง',
                      type: ButtonType.secondary,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAttachSlipQuickDialog(
      BuildContext context,
      PurchaseOrderHistoryController controller,
      Map<String, dynamic> order) async {
    final docNo = order['documentNo']?.toString() ?? '#${order['id']}';
    Uint8List? pickedBytes;
    String? pickedName;

    final result = await showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                const Icon(Icons.attach_file, color: Colors.teal),
                const SizedBox(width: 8),
                Text('แนบสลิปย้อนหลัง ($docNo)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('บิลนี้บันทึกจ่ายเงินแล้ว แต่ยังไม่มีสลิปหลักฐานแนบไว้:', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  if (pickedBytes != null) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.teal.shade300),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(pickedBytes!, width: 60, height: 60, fit: BoxFit.cover),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('✅ สลิปพร้อมอัปโหลด', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.teal)),
                                Text(pickedName ?? 'slip.jpg', style: TextStyle(fontSize: 11, color: Colors.grey.shade700), overflow: TextOverflow.ellipsis),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                            onPressed: () => setDialogState(() {
                              pickedBytes = null;
                              pickedName = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.paste, size: 16, color: Colors.teal),
                            label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 12)),
                            onPressed: () async {
                              final bytes = await Pasteboard.image;
                              if (bytes != null && bytes.isNotEmpty) {
                                setDialogState(() {
                                  pickedBytes = bytes;
                                  pickedName = 'clipboard_slip_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.file_upload_outlined, size: 16),
                            label: const Text('เลือกไฟล์สลิป', style: TextStyle(fontSize: 12)),
                            onPressed: () async {
                              final picked = await FilePicker.platform.pickFiles(
                                type: FileType.custom,
                                allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
                              );
                              if (picked != null && picked.files.isNotEmpty) {
                                final path = picked.files.first.path;
                                if (path != null) {
                                  final bytes = await File(path).readAsBytes();
                                  setDialogState(() {
                                    pickedBytes = bytes;
                                    pickedName = picked.files.first.name;
                                  });
                                }
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              CustomButton(
                label: 'ยกเลิก',
                type: ButtonType.secondary,
                onPressed: () => Navigator.pop(ctx, null),
              ),
              CustomButton(
                label: 'อัปโหลดสลิป',
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                onPressed: pickedBytes != null ? () => Navigator.pop(ctx, pickedBytes) : null,
              ),
            ],
          );
        },
      ),
    );

    if (result != null) {
      final savedUrl = await SlipStorageService().processAndStoreSlip(result, docNo);
      await controller.updateSlip(order, savedUrl);
      if (context.mounted) {
        AlertService.show(context: context, message: '✅ อัปโหลดและแนบสลิปเรียบร้อย', type: 'success');
      }
    }
  }
@override
  Widget build(BuildContext context) {
    final state = ref.watch(purchaseOrderHistoryProvider);
    final controller = ref.read(purchaseOrderHistoryProvider.notifier);
    
    ref.listen<PurchaseOrderHistoryState>(purchaseOrderHistoryProvider, (prev, next) {
      if (next.errorMessage != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            AlertService.show(
                context: context,
                message: next.errorMessage!,
                type: 'error');
            controller.clearError();
          }
        });
      }
    });

    if (state.isLoading && state.orders.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    
    final displayOrders = state.orders;

    return Column(
      children: [
        // 🔎 Filter Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => _pickMonthYear(context, state, controller),
                icon: const Icon(Icons.calendar_month),
                label: Text(state.selectedDate == null
                    ? 'ทุกเดือน (All Time)'
                    : 'เดือน: ${DateFormat('MMMM yyyy', 'th').format(state.selectedDate!)}'),
              ),
              if (state.selectedDate != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear, color: Colors.red),
                  tooltip: 'ล้างวันที่',
                  onPressed: () => controller.setDate(null),
                ),
              ],
              const SizedBox(width: 16),
              const VerticalDivider(),
              const SizedBox(width: 16),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickSupplier(context, controller),
                  icon: const Icon(Icons.store),
                  label: Text(
                    state.selectedSupplierId == null
                        ? 'ผู้ขาย: ทั้งหมด (All Suppliers)'
                        : 'ผู้ขาย: ${state.selectedSupplierName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              ),
              if (state.selectedSupplierId != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear, color: Colors.red),
                  tooltip: 'ล้างผู้ขาย',
                  onPressed: () => controller.clearSupplier(),
                ),
              ],
              const SizedBox(width: 12),
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade400),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: state.paymentFilter,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(
                          value: 'ALL', child: Text('สถานะการเงิน: ทั้งหมด')),
                      DropdownMenuItem(
                          value: 'UNPAID',
                          child: Text('⚠️ ค้างจ่าย',
                              style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold))),
                      DropdownMenuItem(
                          value: 'PAID',
                          child: Text('✅ จ่ายแล้ว',
                              style: TextStyle(
                                  color: Colors.green,
                                  fontWeight: FontWeight.bold))),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        controller.setPaymentFilter(val);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),

        if (displayOrders.isEmpty) ...[
          const SizedBox(height: 50),
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.history, size: 64, color: Colors.grey[300]),
                const SizedBox(height: 16),
                const Text('ไม่พบประวัติการรับเข้าตามเงื่อนไข',
                    style: TextStyle(color: Colors.grey)),
              ],
            ),
          )
        ] else ...[
          // Table Header
          Container(
            color: Colors.indigo,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: const Row(
              children: [
                SizedBox(
                    width: 50,
                    child: Text('#',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                Expanded(
                    flex: 2,
                    child: Text('วันที่',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                Expanded(
                    flex: 2,
                    child: Text('เลขที่เอกสาร',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                Expanded(
                    flex: 3,
                    child: Text('ผู้ขาย',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                Expanded(
                    flex: 1,
                    child: Text('รายการ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                Expanded(
                    flex: 1,
                    child: Text('จ่ายเงิน',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                Expanded(
                    flex: 2,
                    child: Text('ยอดรวม',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                SizedBox(width: 96),
              ],
            ),
          ),
          // List Body
          Expanded(
            child: ListView.builder(
              itemCount: displayOrders.length,
              itemBuilder: (ctx, i) {
                final order = displayOrders[i];
                final dt = DateTime.parse(order['createdAt'].toString());
                bool isNewMonth = false;
                if (i == 0) {
                  isNewMonth = true;
                } else {
                  final prevDt = DateTime.parse(
                      displayOrders[i - 1]['createdAt'].toString());
                  if (dt.month != prevDt.month || dt.year != prevDt.year) {
                    isNewMonth = true;
                  }
                }

                final itemWidget = InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                              title: Text(
                                  'รายละเอียดใบรับเข้า #${order['documentNo'] ?? order['id']}')),
                          body: StockInCreatePage(
                              existingPoId:
                                  int.tryParse(order['id'].toString())),
                        ),
                      ),
                    ).then((_) => controller.loadData());
                  },
                  child: Container(
                    color: i % 2 == 0
                        ? Colors.white
                        : Colors.indigo.withValues(alpha: 0.05),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        SizedBox(
                            width: 50,
                            child: Text('${i + 1}',
                                style: const TextStyle(color: Colors.grey))),
                        Expanded(
                          flex: 2,
                          child: Builder(builder: (context) {
                            final updatedAtRaw = order['updatedAt'];
                            final createdAtRaw = order['createdAt'];
                            bool isModified = false;
                            String modifiedDateStr = '';
                            if (updatedAtRaw != null && createdAtRaw != null) {
                              try {
                                final updatedAt = DateTime.parse(
                                    updatedAtRaw.toString());
                                final createdAt = DateTime.parse(
                                    createdAtRaw.toString());
                                isModified = updatedAt
                                        .difference(createdAt)
                                        .inSeconds
                                        .abs() >=
                                    2;
                                if (isModified) {
                                  modifiedDateStr = DateFormat('dd/MM/yy HH:mm')
                                      .format(updatedAt);
                                }
                              } catch (_) {}
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(DateFormat('dd/MM/yyyy HH:mm').format(dt)),
                                if (isModified)
                                  Tooltip(
                                    message: 'แก้ไขล่าสุด: $modifiedDateStr',
                                    child: Container(
                                      margin: const EdgeInsets.only(top: 3),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.orange
                                            .withValues(alpha: 0.15),
                                        border: Border.all(
                                            color: Colors.orange.shade400,
                                            width: 0.8),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.edit,
                                              size: 10,
                                              color: Colors.orange.shade700),
                                          const SizedBox(width: 3),
                                          Text('ถูกแก้ไข',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.orange.shade800,
                                                  fontWeight: FontWeight.w600)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          }),
                        ),
                        Expanded(
                            flex: 2,
                            child: Text(order['documentNo'] ?? '-',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))),
                        Expanded(
                            flex: 3,
                            child: Text(order['supplierName'] ?? 'ไม่ระบุ')),
                        Expanded(
                            flex: 1,
                            child: Text('${order['itemCount']}',
                                textAlign: TextAlign.center)),
                        Expanded(
                          flex: 1,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              InkWell(
                                onTap: () =>
                                    _togglePaymentStatus(context, controller, order),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: (int.tryParse(
                                                    order['isPaid'].toString()) ??
                                                0) ==
                                            1
                                        ? Colors.green.withValues(alpha: 0.1)
                                        : Colors.red.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: (int.tryParse(order['isPaid']
                                                      .toString()) ??
                                                  0) ==
                                              1
                                          ? Colors.green
                                          : Colors.red,
                                    ),
                                  ),
                                  child: Text(
                                    (int.tryParse(order['isPaid'].toString()) ??
                                                0) ==
                                            1
                                        ? 'จ่ายแล้ว'
                                        : 'ค้างจ่าย',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: (int.tryParse(
                                                      order['isPaid'].toString()) ??
                                                  0) ==
                                              1
                                          ? Colors.green
                                          : Colors.red,
                                    ),
                                  ),
                                ),
                              ),
                              if ((int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 1 &&
                                  order['paidAt'] != null) ...[
                                const SizedBox(height: 2),
                                Builder(builder: (_) {
                                  final paid = DateTime.tryParse(order['paidAt'].toString());
                                  if (paid == null) return const SizedBox.shrink();
                                  final paidStr = DateFormat('dd/MM/yy').format(paid);
                                  return Text(
                                    'จ่าย: $paidStr',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.green.shade700,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  );
                                }),
                                if (order['slipImageUrl'] != null && order['slipImageUrl'].toString().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  InkWell(
                                    onTap: () => _showSlipViewerDialog(
                                      context,
                                      order['slipImageUrl'].toString(),
                                      order['documentNo']?.toString() ?? '#${order['id']}',
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.teal.shade50,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.teal.shade300),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.receipt_long, size: 10, color: Colors.teal),
                                          SizedBox(width: 2),
                                          Text('ดูสลิป', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.teal)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  const SizedBox(height: 2),
                                  InkWell(
                                    onTap: () => _showAttachSlipQuickDialog(context, controller, order),
                                    child: const Text('⚠️ ยังไม่มีสลิป', style: TextStyle(fontSize: 9, color: Colors.orange, decoration: TextDecoration.underline)),
                                  ),
                                ],
                              ],
                              if ((int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 0 &&
                                  order['dueDate'] != null) ...[
                                const SizedBox(height: 2),
                                Builder(builder: (_) {
                                  final due = DateTime.tryParse(order['dueDate'].toString());
                                  if (due == null) return const SizedBox.shrink();
                                  final dueStr = DateFormat('dd/MM/yy').format(due);
                                  final now = DateTime.now();
                                  final today = DateTime(now.year, now.month, now.day);
                                  final isOverdue = today.isAfter(DateTime(due.year, due.month, due.day));
                                  return Text(
                                    'ครบ $dueStr',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: isOverdue ? FontWeight.bold : FontWeight.normal,
                                      color: isOverdue ? Colors.red.shade900 : Colors.orange.shade900,
                                    ),
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            NumberFormat('#,##0.00').format(double.tryParse(
                                    order['totalAmount'].toString()) ??
                                0),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Builder(builder: (context) {
                          final now = DateTime.now();
                          final isSameDay = dt.year == now.year &&
                              dt.month == now.month &&
                              dt.day == now.day;
                          return SizedBox(
                            width: 40,
                            child: IconButton(
                              icon: Icon(Icons.edit,
                                  color: isSameDay
                                      ? Colors.indigo
                                      : Colors.grey.shade400,
                                  size: 20),
                              onPressed: () =>
                                  _editReceivedOrder(context, controller, order),
                              tooltip: isSameDay
                                  ? 'แก้ไขจำนวน (ภายในวัน)'
                                  : 'แก้ไขได้เฉพาะภายในวันที่รับเข้าเท่านั้น',
                            ),
                          );
                        }),
                        SizedBox(
                          width: 40,
                          child: IconButton(
                            icon: const Icon(Icons.delete,
                                color: Colors.red, size: 20),
                            onPressed: () => _deleteOrder(context, controller, order),
                            tooltip: 'ลบและคืนสต็อก',
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                if (isNewMonth) {
                  final monthYearLabel =
                      '${DateFormat('MMMM', 'th').format(dt)} ${dt.year + 543}';
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (i > 0) const Divider(height: 1, thickness: 2),
                      Container(
                        color: Colors.indigo.shade50,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        child: Text(monthYearLabel,
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.indigo.shade800)),
                      ),
                      itemWidget,
                    ],
                  );
                }
                return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [const Divider(height: 1), itemWidget]);
              },
            ),
          ),
          // Summary Footer
          if (state.orders.isNotEmpty) ...[
            Builder(builder: (context) {
              final totalAll = state.orders.fold<double>(
                  0,
                  (s, o) =>
                      s +
                      (double.tryParse(o['totalAmount']?.toString() ?? '0') ??
                          0));
              final totalUnpaid = state.orders
                  .where((o) =>
                      (int.tryParse(o['isPaid']?.toString() ?? '0') ?? 0) == 0)
                  .fold<double>(
                      0,
                      (s, o) =>
                          s +
                          (double.tryParse(
                                  o['totalAmount']?.toString() ?? '0') ??
                              0));
              final totalPaid = totalAll - totalUnpaid;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    border: Border(
                        top: BorderSide(
                            color: Colors.indigo.shade100, width: 2))),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade300)),
                      child: Row(children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: Colors.red, size: 18),
                        const SizedBox(width: 6),
                        const Text('ค้างจ่าย: ',
                            style: TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.bold)),
                        Text(
                            '฿${NumberFormat('#,##0.00').format(totalUnpaid)}',
                            style: const TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                      ]),
                    ),
                    const SizedBox(width: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade300)),
                      child: Row(children: [
                        const Icon(Icons.check_circle,
                            color: Colors.green, size: 18),
                        const SizedBox(width: 6),
                        const Text('จ่ายแล้ว: ',
                            style: TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold)),
                        Text('฿${NumberFormat('#,##0.00').format(totalPaid)}',
                            style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                      ]),
                    ),
                    const Spacer(),
                    const Text('รวมยอดสุทธิ: ',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.indigo)),
                    Text('฿${NumberFormat('#,##0.00').format(totalAll)}',
                        style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.green)),
                    const SizedBox(width: 96),
                  ],
                ),
              );
            }),
          ],
          // Pagination
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: state.currentPage > 1
                      ? () => controller.prevPage()
                      : null,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('หน้าก่อนหน้า'),
                ),
                const SizedBox(width: 16),
                Text('หน้า ${state.currentPage}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(width: 16),
                OutlinedButton(
                  onPressed: state.hasNextPage
                      ? () => controller.nextPage()
                      : null,
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('หน้าถัดไป'),
                    SizedBox(width: 8),
                    Icon(Icons.chevron_right)
                  ]),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}