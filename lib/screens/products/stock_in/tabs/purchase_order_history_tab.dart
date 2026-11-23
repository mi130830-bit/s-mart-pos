import 'dart:io';
import 'package:excel/excel.dart' as xl;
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
import '../../../../widgets/dialogs/admin_pin_dialog.dart';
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
  final Set<int> _selectedOrderIds = {};

  void _toggleSelectAllUnpaid(List<Map<String, dynamic>> orders) {
    final unpaidIds = orders
        .where((o) => (int.tryParse(o['isPaid']?.toString() ?? '0') ?? 0) == 0)
        .map((o) => int.tryParse(o['id']?.toString() ?? '0') ?? 0)
        .where((id) => id > 0)
        .toSet();

    if (unpaidIds.isEmpty) return;

    setState(() {
      final allSelected = unpaidIds.every((id) => _selectedOrderIds.contains(id));
      if (allSelected) {
        _selectedOrderIds.removeAll(unpaidIds);
      } else {
        _selectedOrderIds.addAll(unpaidIds);
      }
    });
  }

  void _toggleSelectOrder(int poId) {
    setState(() {
      if (_selectedOrderIds.contains(poId)) {
        _selectedOrderIds.remove(poId);
      } else {
        _selectedOrderIds.add(poId);
      }
    });
  }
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

    // Same-Day vs Retroactive Admin Guard
    final createdAtStr = order['createdAt']?.toString();
    final dt = createdAtStr != null ? DateTime.tryParse(createdAtStr) : null;
    final now = DateTime.now();
    final isSameDay = dt != null &&
        dt.year == now.year &&
        dt.month == now.month &&
        dt.day == now.day;

    final auth = ref.read(authProvider);
    final user = auth.currentUser;
    final isAdminRole = (user?.role.toUpperCase() ?? '') == 'ADMIN';
    bool allowRetroactiveAdmin = false;
    String effectiveUserName = user?.displayName ?? 'พนักงาน';

    if (!isSameDay) {
      if (isAdminRole) {
        allowRetroactiveAdmin = true;
      } else {
        final dateLabel = dt != null ? DateFormat('dd/MM/yyyy').format(dt) : '-';
        final authorized = await AdminPinDialog.show(
          context,
          title: '🔐 สิทธิ์ Admin แก้ไขใบ PO ย้อนหลัง',
          message:
              'บิลรับเข้าวันที่ $dateLabel เป็นบิลข้ามวัน อนุญาตให้เฉพาะ Admin แก้ไขเท่านั้น\nกรุณากรอกรหัสผ่าน Admin เพื่อยืนยัน',
        );
        if (!authorized || !context.mounted) return;
        allowRetroactiveAdmin = true;
        effectiveUserName = '${user?.displayName ?? "พนักงาน"} (อนุมัติด้วย Admin PIN)';
      }
    }

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
        
    final items = await controller.getOrderItems(poId);
    
    if (!context.mounted) return;
    Navigator.pop(context); // Close loading
    
    if (items.isEmpty) return; // Error handled in controller

    final result = await showDialog<EditReceivedPoResult>(
      context: context,
      builder: (ctx) => EditReceivedQtyDialog(
        poId: poId,
        orderRef: order['documentNo']?.toString() ?? '#$poId',
        items: items,
        vatType: int.tryParse(order['vatType']?.toString() ?? '0') ?? 0,
        isRetroactive: !isSameDay,
        onCheckNegativeStock: (newItems) =>
            controller.previewEditNegativeStock(poId, newItems),
      ),
    );
    
    if (result == null || result.items.isEmpty) return;

    if (!context.mounted) return;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
        
    final success = await controller.updateReceivedOrder(
      order,
      result.items,
      userId: user?.id,
      userName: effectiveUserName,
      allowRetroactiveAdmin: allowRetroactiveAdmin,
      editReason: result.reason,
    );
    
    if (!context.mounted) return;
    Navigator.pop(context); // close loading
    
    if (success) {
      AlertService.show(
          context: context,
          message: isSameDay
              ? 'แก้ไขรายการรับเข้าและปรับปรุงสต็อกเรียบร้อยแล้ว'
              : 'Admin แก้ไขบิลรับเข้าย้อนหลัง ปรับสต็อก และบันทึก Audit Log เรียบร้อยแล้ว',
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

  
  Future<void> _openBatchPaymentDialog(
    BuildContext context,
    PurchaseOrderHistoryController controller,
    List<Map<String, dynamic>> allOrders,
  ) async {
    final selectedOrders = allOrders
        .where((o) => _selectedOrderIds.contains(int.tryParse(o['id']?.toString() ?? '0')))
        .toList();
    if (selectedOrders.isEmpty) return;

    final systemTotal = selectedOrders.fold<double>(
        0.0,
        (s, o) => s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));

    DateTime selectedDate = DateTime.now();
    String selectedMethod = 'BANK_TRANSFER';
    final bankCtrl = TextEditingController(text: 'ธ.กสิกรไทย (บจก. ส.บริการ ท่าข้าม)');
    final chequeNoCtrl = TextEditingController();
    DateTime chequeDate = DateTime.now();
    final actualPaidAmountCtrl = TextEditingController(
      text: NumberFormat('0.00').format(systemTotal),
    );
    final noteCtrl = TextEditingController();
    Uint8List? attachedSlipBytes;
    String? attachedSlipName;
    bool isSaving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final actualPaid = double.tryParse(
                  actualPaidAmountCtrl.text.replaceAll(',', '').trim()) ??
              systemTotal;
          final diff = actualPaid - systemTotal;
          final isMismatch = diff.abs() > 0.01;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.teal.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.payments_outlined, color: Colors.teal, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'บันทึกจ่ายเงินรวม (${selectedOrders.length} รายการ)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      Text(
                        'รวมเช็ค/สลิปใบเดียว เคลียร์สถานะหลายบิลพร้อมกัน',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Summary of Selected Bills
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'บิลที่เลือก (${selectedOrders.length} ใบ):',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              Text(
                                'รวมในระบบ: ฿${NumberFormat('#,##0.00').format(systemTotal)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: Colors.teal,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 12),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 120),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: selectedOrders.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final o = selectedOrders[idx];
                                final amt = double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: Row(
                                    children: [
                                      Text(
                                        '#${o['documentNo'] ?? o['id']}',
                                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '(${o['supplierName'] ?? 'ไม่ระบุ'})',
                                          style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      Text(
                                        '฿${NumberFormat('#,##0.00').format(amt)}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Actual Paid Amount & Incomplete Items Alert
                    const Text(
                      '1. ยอดเงินที่ชำระจริงตามเช็ค / สลิปโอนเงิน (บาท):',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: actualPaidAmountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isMismatch ? Colors.orange.shade900 : Colors.teal.shade800,
                      ),
                      decoration: InputDecoration(
                        prefixText: '฿ ',
                        prefixStyle: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: isMismatch ? Colors.orange.shade900 : Colors.teal.shade800,
                        ),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.refresh, size: 20),
                          tooltip: 'รีเซ็ตเป็นยอดรวมในระบบ',
                          onPressed: () {
                            setDialogState(() {
                              actualPaidAmountCtrl.text = NumberFormat('0.00').format(systemTotal);
                            });
                          },
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: isMismatch ? Colors.orange.shade800 : Colors.teal,
                            width: 2,
                          ),
                        ),
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),

                    // Warning Alert for Incomplete Items / Mismatched Amount
                    if (isMismatch) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade700, width: 1.5),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.warning_amber_rounded, color: Colors.orange.shade900, size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '⚠️ แจ้งเตือน: ยอดเงินไม่ตรงกับบิลในระบบ (รายการไม่ครบ)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.orange.shade900,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '• ยอดรวมบิลในระบบ: ฿${NumberFormat('#,##0.00').format(systemTotal)}\n'
                              '• ยอดชำระจริง: ฿${NumberFormat('#,##0.00').format(actualPaid)}\n'
                              '• ผลต่าง: ฿${NumberFormat('#,##0.00').format(diff.abs())} (${diff > 0 ? 'จ่ายมากกว่าบิลในระบบ - มีบิลเก่าที่ไม่ได้คีย์' : 'จ่ายขาด/จ่ายบางส่วน'})\n\n'
                              'ℹ️ ระบบอนุญาตให้บันทึกได้ โดยจะแนบหลักฐานนี้ลงในทุกบิลที่เลือก พร้อมบันทึกหมายเหตุให้อัตโนมัติครับ',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // Payment Date
                    const Text('2. วันที่ชำระเงินจริง:',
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
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.teal.shade300, width: 1.5),
                          borderRadius: BorderRadius.circular(8),
                          color: Colors.teal.shade50.withValues(alpha: 0.3),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today, color: Colors.teal, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              DateFormat('dd MMMM yyyy (วันEEEE)', 'th').format(selectedDate),
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.teal),
                            ),
                            const Spacer(),
                            const Text('เปลี่ยนวันที่',
                                style: TextStyle(fontSize: 11, color: Colors.teal, decoration: TextDecoration.underline)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Payment Method
                    const Text('3. ช่องทางชำระเงิน:',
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
                          label: const Text('จ่ายเช็คธนาคาร'),
                          selected: selectedMethod == 'CHEQUE',
                          onSelected: (val) {
                            if (val) setDialogState(() => selectedMethod = 'CHEQUE');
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
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (selectedMethod == 'BANK_TRANSFER') ...[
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
                    ] else if (selectedMethod == 'CHEQUE') ...[
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: bankCtrl,
                              decoration: InputDecoration(
                                labelText: 'ธนาคารหน้าเช็ค',
                                hintText: 'เช่น ธ.กสิกรไทย',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: chequeNoCtrl,
                              decoration: InputDecoration(
                                labelText: 'เลขที่เช็ค',
                                hintText: 'เช่น 1049281',
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: chequeDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) {
                                setDialogState(() => chequeDate = picked);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.grey.shade400),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.event, size: 16, color: Colors.teal),
                                  const SizedBox(width: 4),
                                  Text(
                                    DateFormat('dd/MM/yy').format(chequeDate),
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),

                    // Cheque / Slip Photo
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          selectedMethod == 'CHEQUE'
                              ? '4. แนบรูปถ่ายหน้าเช็ค (หลักฐาน):'
                              : '4. แนบสลิปโอนเงิน (หลักฐาน):',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        if (attachedSlipBytes != null)
                          TextButton.icon(
                            icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                            label: const Text('ลบรูป', style: TextStyle(fontSize: 11, color: Colors.red)),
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
                                  const Text('✅ แนบหลักฐานเรียบร้อย',
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
                                  Text(attachedSlipName ?? 'slip.jpg',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                      overflow: TextOverflow.ellipsis),
                                  const Text('จะถูกนำไปผูกกับบิลทุกใบที่เลือกโดยอัตโนมัติ',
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
                                        content: Text('ไม่มีภาพใน Clipboard กรุณาคัดลอกภาพก่อน'),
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
                              label: const Text('เลือกไฟล์รูป', style: TextStyle(fontSize: 12)),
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

                    // Payment Note
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: 'หมายเหตุเพิ่มเติม (ถ้ามี)',
                        hintText: 'เช่น เช็คล่วงหน้า / รวมบิลเก่าที่ไม่ได้คีย์',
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
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
              ),
              CustomButton(
                label: isSaving ? 'กำลังบันทึก...' : 'บันทึกจ่ายเงินรวม (${selectedOrders.length} บิล)',
                backgroundColor: isMismatch ? Colors.orange.shade800 : Colors.teal,
                foregroundColor: Colors.white,
                onPressed: isSaving
                    ? null
                    : () async {
                        if (isMismatch) {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              title: const Row(
                                children: [
                                  Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
                                  SizedBox(width: 8),
                                  Text('ยืนยันบันทึกจ่ายเงิน (รายการไม่ครบ)'),
                                ],
                              ),
                              content: Text(
                                '⚠️ ยอดเงินที่ชำระ (฿${NumberFormat('#,##0.00').format(actualPaid)}) '
                                'ไม่ตรงกับยอดบิลในระบบ (฿${NumberFormat('#,##0.00').format(systemTotal)})\n\n'
                                'ผลต่าง: ฿${NumberFormat('#,##0.00').format(diff.abs())}\n\n'
                                'ต้องการยืนยันบันทึกจ่ายเงินรวมทั้ง ${selectedOrders.length} บิลใช่หรือไม่?',
                                style: const TextStyle(fontSize: 14),
                              ),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('กลับไปแก้ไข')),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.orange.shade800,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('ยืนยันบันทึก'),
                                ),
                              ],
                            ),
                          );
                          if (confirm != true) return;
                        }

                        setDialogState(() => isSaving = true);

                        String? savedSlipUrl;
                        if (attachedSlipBytes != null) {
                          try {
                            final firstDoc = selectedOrders.first['documentNo']?.toString() ?? 'BATCH';
                            savedSlipUrl = await SlipStorageService().processAndStoreSlip(
                              attachedSlipBytes!,
                              'BATCH_${firstDoc}_${selectedOrders.length}',
                            );
                          } catch (_) {}
                        }

                        final List<int> poIds = selectedOrders
                            .map((o) => int.tryParse(o['id']?.toString() ?? '0') ?? 0)
                            .where((id) => id > 0)
                            .toList();

                        // Construct Payment Note
                        final userNote = noteCtrl.text.trim();
                        String bankInfo = bankCtrl.text.trim();
                        if (selectedMethod == 'CHEQUE') {
                          final cNum = chequeNoCtrl.text.trim();
                          final cDateStr = DateFormat('dd/MM/yyyy').format(chequeDate);
                          bankInfo = cNum.isNotEmpty
                              ? '$bankInfo [เช็ค #$cNum ลงวันที่ $cDateStr]'
                              : '$bankInfo [เช็ค ลงวันที่ $cDateStr]';
                        }

                        String finalNote;
                        if (isMismatch) {
                          finalNote = '[จ่ายรวม ${poIds.length} บิล (รายการไม่ครบ) จ่ายจริง ฿${NumberFormat('#,##0.00').format(actualPaid)} / ในระบบ ฿${NumberFormat('#,##0.00').format(systemTotal)}]';
                        } else {
                          finalNote = '[จ่ายรวม ${poIds.length} บิล ยอด ฿${NumberFormat('#,##0.00').format(systemTotal)}]';
                        }
                        if (userNote.isNotEmpty) {
                          finalNote = '$finalNote $userNote';
                        }

                        final success = await controller.updateBatchPaymentStatus(
                          poIds,
                          isPaid: true,
                          paidAt: selectedDate,
                          paymentMethod: selectedMethod,
                          paymentBank: bankInfo.isNotEmpty ? bankInfo : null,
                          slipImageUrl: savedSlipUrl,
                          paymentNote: finalNote,
                        );

                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);

                        if (success) {
                          setState(() {
                            _selectedOrderIds.clear();
                          });
                          if (context.mounted) {
                            AlertService.show(
                              context: context,
                              message: isMismatch
                                  ? '✅ บันทึกจ่ายเงินรวม ${poIds.length} บิลเรียบร้อย (แจ้งเตือนรายการไม่ครบ)'
                                  : '✅ บันทึกจ่ายเงินรวม ${poIds.length} บิลเรียบร้อย',
                              type: 'success',
                            );
                          }
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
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
    final unpaidOrders = displayOrders
        .where((o) => (int.tryParse(o['isPaid']?.toString() ?? '0') ?? 0) == 0)
        .toList();
    final bool isAllUnpaidSelected = unpaidOrders.isNotEmpty &&
        unpaidOrders.every((o) => _selectedOrderIds.contains(int.tryParse(o['id']?.toString() ?? '0')));
    final bool isSomeSelected = _selectedOrderIds.isNotEmpty && !isAllUnpaidSelected;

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
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () =>
                    _showMonthlySummaryDialog(context, state, controller),
                icon: const Icon(Icons.bar_chart, size: 18),
                label: const Text('สรุปรายเดือน'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ],
          ),
        ),

        _buildSummaryStrip(state),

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
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 65,
                  child: Row(
                    children: [
                      Tooltip(
                        message: isAllUnpaidSelected
                            ? 'ยกเลิกการเลือกทั้งหมด'
                            : 'เลือกบิลค้างจ่ายทั้งหมดในหน้านี้',
                        child: Theme(
                          data: ThemeData(
                            unselectedWidgetColor: Colors.white70,
                          ),
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: isAllUnpaidSelected
                                  ? true
                                  : (isSomeSelected ? null : false),
                              tristate: true,
                              activeColor: Colors.tealAccent.shade400,
                              checkColor: Colors.black87,
                              onChanged: (_) => _toggleSelectAllUnpaid(displayOrders),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text('#',
                          style: TextStyle(
                              color: Colors.white, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const Expanded(
                    flex: 2,
                    child: Text('วันที่',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 2,
                    child: Text('เลขที่เอกสาร',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 3,
                    child: Text('ผู้ขาย',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 1,
                    child: Text('รายการ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 1,
                    child: Text('จ่ายเงิน',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 2,
                    child: Text('ยอดรวม',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const SizedBox(width: 96),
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

                final poId = int.tryParse(order['id']?.toString() ?? '0') ?? 0;
                final isSelected = _selectedOrderIds.contains(poId);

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
                    color: isSelected
                        ? Colors.teal.shade50.withValues(alpha: 0.7)
                        : (i % 2 == 0
                            ? Colors.white
                            : Colors.indigo.withValues(alpha: 0.05)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 65,
                          child: Row(
                            children: [
                              SizedBox(
                                width: 24,
                                height: 24,
                                child: Checkbox(
                                  value: isSelected,
                                  activeColor: Colors.teal,
                                  onChanged: (_) => _toggleSelectOrder(poId),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text('${i + 1}',
                                  style: const TextStyle(color: Colors.grey)),
                            ],
                          ),
                        ),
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
                                if (order['paymentNote'] != null &&
                                    (order['paymentNote'].toString().contains('รายการไม่ครบ') ||
                                     order['paymentNote'].toString().contains('ยอดไม่ตรง'))) ...[
                                  const SizedBox(height: 2),
                                  Tooltip(
                                    message: order['paymentNote'].toString(),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade100,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.orange.shade700, width: 0.6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.warning_amber_rounded, size: 8, color: Colors.orange.shade900),
                                          const SizedBox(width: 2),
                                          Text(
                                            'รายการไม่ครบ',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.orange.shade900,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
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
                              icon: Icon(
                                isSameDay ? Icons.edit : Icons.edit_note,
                                color: isSameDay
                                    ? Colors.indigo
                                    : Colors.deepOrange.shade600,
                                size: 20,
                              ),
                              onPressed: () =>
                                  _editReceivedOrder(context, controller, order),
                              tooltip: isSameDay
                                  ? 'แก้ไขรายการ (ภายในวัน)'
                                  : 'แก้ไขบิลย้อนหลัง (เฉพาะ Admin)',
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
          // Batch Payment Action Bar
          if (_selectedOrderIds.isNotEmpty) ...[
            Builder(builder: (context) {
              final selectedOrders = displayOrders
                  .where((o) => _selectedOrderIds.contains(int.tryParse(o['id']?.toString() ?? '0')))
                  .toList();
              final selectedTotalAmt = selectedOrders.fold<double>(
                  0.0,
                  (s, o) =>
                      s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));
              final supplierNames = selectedOrders
                  .map((o) => o['supplierName']?.toString() ?? 'ไม่ระบุ')
                  .toSet()
                  .toList();
              final supplierSummary = supplierNames.length <= 2
                  ? supplierNames.join(', ')
                  : '${supplierNames.take(2).join(', ')} และอื่นๆ อีก ${supplierNames.length - 2} ราย';

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.teal.shade800, const Color(0xFF00382E)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.playlist_add_check, color: Colors.tealAccent, size: 28),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'เลือกแล้ว ${_selectedOrderIds.length} รายการ (ผู้ขาย: $supplierSummary)',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'ยอดรวมบิลที่เลือก: ฿${NumberFormat('#,##0.00').format(selectedTotalAmt)}',
                          style: TextStyle(
                            color: Colors.tealAccent.shade100,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.close, color: Colors.white70, size: 16),
                      label: const Text('ยกเลิกที่เลือก', style: TextStyle(color: Colors.white70)),
                      onPressed: () => setState(() => _selectedOrderIds.clear()),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade400,
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        elevation: 4,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.payments, size: 20, color: Colors.black87),
                      label: Text(
                        '💳 บันทึกจ่ายเงินรวม (${_selectedOrderIds.length} รายการ)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      onPressed: () => _openBatchPaymentDialog(context, controller, displayOrders),
                    ),
                  ],
                ),
              );
            }),
          ],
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

  Widget _buildSummaryStrip(PurchaseOrderHistoryState state) {
    final moneyFmt = NumberFormat('#,##0.00');
    final scopeParts = <String>[
      state.selectedDate == null
          ? 'ทุกเดือน'
          : 'เดือน ${DateFormat('MMMM yyyy', 'th').format(state.selectedDate!)}',
      if (state.selectedSupplierName != null) state.selectedSupplierName!,
      if (state.paymentFilter == 'UNPAID') 'ค้างจ่าย',
      if (state.paymentFilter == 'PAID') 'จ่ายแล้ว',
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.indigo.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.indigo.shade100),
      ),
      child: Row(
        children: [
          Icon(Icons.summarize_outlined, size: 20, color: Colors.indigo.shade700),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'สรุปตามตัวกรอง (${scopeParts.join(' • ')})',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Colors.indigo.shade900,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _buildSummaryChip(
            label: 'จำนวนบิล',
            value: '${NumberFormat('#,##0').format(state.summaryBillCount)} บิล',
            color: Colors.indigo.shade800,
          ),
          const SizedBox(width: 16),
          _buildSummaryChip(
            label: 'ยอดรับเข้ารวม',
            value: '฿${moneyFmt.format(state.summaryTotalAmount)}',
            color: Colors.blue.shade900,
          ),
          const SizedBox(width: 16),
          _buildSummaryChip(
            label: 'จ่ายแล้ว',
            value: '฿${moneyFmt.format(state.summaryPaidAmount)}',
            color: Colors.green.shade800,
          ),
          const SizedBox(width: 16),
          _buildSummaryChip(
            label: 'ค้างจ่าย',
            value: '฿${moneyFmt.format(state.summaryUnpaidAmount)}',
            color: Colors.red.shade700,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryChip({
    required String label,
    required String value,
    required Color color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label: ', style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  String _formatThaiMonthYear(String ym) {
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final y = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    if (y == 0 || m < 1 || m > 12) return ym;
    final monthName = DateFormat('MMMM', 'th').format(DateTime(y, m));
    return '$monthName ${y + 543}';
  }

  Future<void> _showMonthlySummaryDialog(
    BuildContext context,
    PurchaseOrderHistoryState state,
    PurchaseOrderHistoryController controller,
  ) async {
    final moneyFmt = NumberFormat('#,##0.00');
    final intFmt = NumberFormat('#,##0');
    final future = controller.getMonthlySummary();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: SizedBox(
            width: 820,
            height: 580,
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snapshot) {
                final rows = snapshot.data ?? [];
                int totalBills = 0;
                double totalAmt = 0;
                double totalPaid = 0;
                double totalUnpaid = 0;
                for (final r in rows) {
                  totalBills += int.tryParse(r['billCount']?.toString() ?? '0') ?? 0;
                  totalAmt += double.tryParse(r['totalAmount']?.toString() ?? '0') ?? 0.0;
                  totalPaid += double.tryParse(r['paidAmount']?.toString() ?? '0') ?? 0.0;
                  totalUnpaid += double.tryParse(r['unpaidAmount']?.toString() ?? '0') ?? 0.0;
                }

                return Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      decoration: const BoxDecoration(
                        color: Colors.indigo,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.bar_chart, color: Colors.white),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'สรุปยอดรับเข้าเป็นรายเดือน (สถานะรับเข้าแล้ว)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (state.selectedSupplierName != null ||
                                    state.paymentFilter != 'ALL')
                                  Text(
                                    [
                                      if (state.selectedSupplierName != null)
                                        'ผู้ขาย: ${state.selectedSupplierName}',
                                      if (state.paymentFilter == 'UNPAID') 'เฉพาะค้างจ่าย',
                                      if (state.paymentFilter == 'PAID') 'เฉพาะจ่ายแล้ว',
                                    ].join(' • '),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (rows.isNotEmpty)
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _exportMonthlySummaryExcel(context, rows, state),
                              icon: const Icon(Icons.download, size: 18),
                              label: const Text('Export Excel'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green.shade600,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: snapshot.connectionState == ConnectionState.waiting
                          ? const Center(child: CircularProgressIndicator())
                          : snapshot.hasError
                              ? Center(
                                  child: Text(
                                    'เกิดข้อผิดพลาด: ${snapshot.error}',
                                    style: const TextStyle(color: Colors.red),
                                  ),
                                )
                              : rows.isEmpty
                                  ? const Center(child: Text('ไม่พบข้อมูลรับเข้า'))
                                  : Column(
                                      children: [
                                        Container(
                                          color: Colors.grey.shade200,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 10),
                                          child: const Row(
                                            children: [
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('เดือน/ปี',
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 2,
                                                  child: Text('จำนวนบิล',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('ยอดรับเข้ารวม (฿)',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('จ่ายแล้ว (฿)',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                              Expanded(
                                                  flex: 3,
                                                  child: Text('ค้างจ่าย (฿)',
                                                      textAlign: TextAlign.right,
                                                      style: TextStyle(
                                                          fontWeight: FontWeight.bold))),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: ListView.separated(
                                            itemCount: rows.length,
                                            separatorBuilder: (_, __) =>
                                                const Divider(height: 1),
                                            itemBuilder: (_, idx) {
                                              final r = rows[idx];
                                              final ym = r['ym']?.toString() ?? '';
                                              final bills = int.tryParse(
                                                      r['billCount']?.toString() ??
                                                          '0') ??
                                                  0;
                                              final amt = double.tryParse(
                                                      r['totalAmount']?.toString() ??
                                                          '0') ??
                                                  0.0;
                                              final paid = double.tryParse(
                                                      r['paidAmount']?.toString() ??
                                                          '0') ??
                                                  0.0;
                                              final unpaid = double.tryParse(
                                                      r['unpaidAmount']?.toString() ??
                                                          '0') ??
                                                  0.0;

                                              return InkWell(
                                                onTap: () {
                                                  final parts = ym.split('-');
                                                  if (parts.length == 2) {
                                                    final y = int.tryParse(parts[0]);
                                                    final m = int.tryParse(parts[1]);
                                                    if (y != null && m != null) {
                                                      controller
                                                          .setDate(DateTime(y, m, 1));
                                                      Navigator.pop(ctx);
                                                    }
                                                  }
                                                },
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 16, vertical: 10),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          '${_formatThaiMonthYear(ym)} ($ym)',
                                                          style: const TextStyle(
                                                              fontWeight:
                                                                  FontWeight.w600),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 2,
                                                        child: Text(
                                                          intFmt.format(bills),
                                                          textAlign: TextAlign.right,
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          moneyFmt.format(amt),
                                                          textAlign: TextAlign.right,
                                                          style: const TextStyle(
                                                              fontWeight:
                                                                  FontWeight.bold),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          moneyFmt.format(paid),
                                                          textAlign: TextAlign.right,
                                                          style: TextStyle(
                                                              color:
                                                                  Colors.green.shade700),
                                                        ),
                                                      ),
                                                      Expanded(
                                                        flex: 3,
                                                        child: Text(
                                                          moneyFmt.format(unpaid),
                                                          textAlign: TextAlign.right,
                                                          style: TextStyle(
                                                            color: unpaid > 0
                                                                ? Colors.red.shade700
                                                                : Colors.grey,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                        Container(
                                          color: Colors.indigo.shade50,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 12),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  'รวมทั้งหมด (${rows.length} เดือน)',
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 2,
                                                child: Text(
                                                  intFmt.format(totalBills),
                                                  textAlign: TextAlign.right,
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  moneyFmt.format(totalAmt),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.indigo.shade900,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  moneyFmt.format(totalPaid),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.green.shade800,
                                                  ),
                                                ),
                                              ),
                                              Expanded(
                                                flex: 3,
                                                child: Text(
                                                  moneyFmt.format(totalUnpaid),
                                                  textAlign: TextAlign.right,
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.red.shade700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportMonthlySummaryExcel(
    BuildContext context,
    List<Map<String, dynamic>> rows,
    PurchaseOrderHistoryState state,
  ) async {
    try {
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'บันทึกไฟล์สรุปยอดรับเข้าเป็นรายเดือน',
        fileName:
            'สรุปยอดรับเข้ารายเดือน_${DateFormat('yyyyMMdd').format(DateTime.now())}.xlsx',
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
      if (savePath == null || savePath.isEmpty) return;

      final excel = xl.Excel.createExcel();
      final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
      const sheetName = 'สรุปรับเข้ารายเดือน';
      if (defaultSheet != sheetName) {
        excel.rename(defaultSheet, sheetName);
      }
      final sheet = excel[sheetName];

      final headers = [
        'เดือน (YYYY-MM)',
        'เดือน/ปี (พ.ศ.)',
        'จำนวนบิล',
        'ยอดรับเข้ารวม (บาท)',
        'จ่ายแล้ว (บาท)',
        'ค้างจ่าย (บาท)',
      ];
      for (int c = 0; c < headers.length; c++) {
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .value = xl.TextCellValue(headers[c]);
      }

      int totalBills = 0;
      double totalAmt = 0;
      double totalPaid = 0;
      double totalUnpaid = 0;

      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        final ym = r['ym']?.toString() ?? '';
        final bills = int.tryParse(r['billCount']?.toString() ?? '0') ?? 0;
        final amt = double.tryParse(r['totalAmount']?.toString() ?? '0') ?? 0.0;
        final paid = double.tryParse(r['paidAmount']?.toString() ?? '0') ?? 0.0;
        final unpaid = double.tryParse(r['unpaidAmount']?.toString() ?? '0') ?? 0.0;

        totalBills += bills;
        totalAmt += amt;
        totalPaid += paid;
        totalUnpaid += unpaid;

        final rowIdx = i + 1;
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIdx)).value =
            xl.TextCellValue(ym);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIdx)).value =
            xl.TextCellValue(_formatThaiMonthYear(ym));
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIdx)).value =
            xl.IntCellValue(bills);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIdx)).value =
            xl.DoubleCellValue(amt);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIdx)).value =
            xl.DoubleCellValue(paid);
        sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIdx)).value =
            xl.DoubleCellValue(unpaid);
      }

      final totRow = rows.length + 1;
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totRow)).value =
          xl.TextCellValue('รวมทั้งหมด');
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: totRow)).value =
          xl.TextCellValue('${rows.length} เดือน');
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: totRow)).value =
          xl.IntCellValue(totalBills);
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: totRow)).value =
          xl.DoubleCellValue(totalAmt);
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: totRow)).value =
          xl.DoubleCellValue(totalPaid);
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: totRow)).value =
          xl.DoubleCellValue(totalUnpaid);

      final bytes = excel.save();
      if (bytes != null) {
        final finalPath = savePath.toLowerCase().endsWith('.xlsx')
            ? savePath
            : '$savePath.xlsx';
        await File(finalPath).writeAsBytes(bytes, flush: true);
        if (context.mounted) {
          AlertService.show(
            context: context,
            message: 'บันทึกไฟล์ Excel เรียบร้อยแล้ว',
            type: 'success',
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        AlertService.show(
          context: context,
          message: 'Export Excel ไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }
}