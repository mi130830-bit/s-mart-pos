part of 'purchase_order_history_tab.dart';

extension _PurchaseOrderHistoryActions on _PurchaseOrderHistoryTabState {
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

  
}
