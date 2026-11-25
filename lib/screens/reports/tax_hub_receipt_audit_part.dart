part of 'tax_document_hub_screen.dart';

extension _TaxHubReceiptAudit on _TaxDocumentHubScreenState {
  Widget _buildSubstituteReceiptCard(String periodTitle) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child:
                  const Icon(Icons.receipt_long, color: Colors.amber, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. ใบรับรองแทนใบเสร็จรับเงิน (บช.111 / ร่าง)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ใช้สำหรับรายจ่ายเบ็ดเตล็ดหน้าร้าน / ค่าแรงรายวัน / ค่าขนถ่ายของ ที่ร้านค้าหรือผู้รับจ้างไม่สามารถออกใบเสร็จรับเงินได้ ตามระเบียบราชการ',
                    style:
                        TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('➕ สร้างและพิมพ์ใบแทนใบเสร็จ (บช.111)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber.shade800,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _showSubstituteReceiptDialog(),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 💵 2.1 การ์ด: ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildWeeklyPayrollVoucherCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.payments_outlined,
                  color: Colors.indigo, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2.1 ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ดึงรายชื่อพนักงานรายวัน 7 คนอัตโนมัติ พร้อมช่องเลขบัตรประชาชน ยอดรับสุทธิ และช่องให้ลูกน้องเซ็นรับเงินสดทุกสัปดาห์สำหรับแนบส่งบัญชี',
                    style:
                        TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('ดูตัวอย่าง'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.indigo,
                side: const BorderSide(color: Colors.indigo),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => quickPreviewWeeklyPayrollVoucher(context),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              icon: const Icon(Icons.edit_document, size: 18),
              label: const Text('สร้าง / แก้ไข & พิมพ์'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.indigo,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => showWeeklyPayrollVoucherDialog(context),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🚚 3. การ์ด: ตรวจสอบสลิปการจ่ายเงิน PO (PO Payment Slip Audit Hub)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildPOSlipAuditCard(
      double totalPaidAmount, int paidWithSlip, int paidWithoutSlip) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.fact_check_outlined,
                        color: Colors.teal, size: 26),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '3. ศูนย์ตรวจสลิปจ่ายเงิน PO (PO Payment Slip Audit Hub)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        Text(
                          'บิลจ่ายแล้ว ${_paidOrders.length} บิล | รวม ${_f(totalPaidAmount)} บาท',
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildSummaryCard(
                    'มีลิงก์หลักฐานการชำระ',
                    paidWithSlip.toDouble(),
                    Colors.green,
                    Icons.check_circle_outline,
                    subtitle: 'แนบสลิปโอนเงินเรียบร้อย',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildSummaryCard(
                    'ขาดสลิป (ต้องติดตาม)',
                    paidWithoutSlip.toDouble(),
                    paidWithoutSlip > 0 ? Colors.orange.shade800 : Colors.grey,
                    Icons.warning_amber_rounded,
                    subtitle: paidWithoutSlip > 0
                        ? 'สรรพากรอาจตัดเป็นรายจ่ายต้องห้าม'
                        : 'เอกสารการเงินสมบูรณ์ 100%',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (_paidOrders.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('ไม่พบบิลซื้อที่มีสถานะจ่ายเงินในเดือนนี้'),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _paidOrders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final po = _paidOrders[index];
                  final docNo = po['documentNo']?.toString() ?? '-';
                  final supplier =
                      po['supplierName']?.toString() ?? 'ไม่ระบุซัพพลายเออร์';
                  final amount = double.tryParse(
                          po['totalAmount']?.toString() ?? '0') ??
                      0.0;
                  final hasSlip = (po['slipImageUrl']?.toString() ?? '')
                      .trim()
                      .isNotEmpty;
                  final slipUrl = po['slipImageUrl']?.toString() ?? '';
                  final poId = int.tryParse(po['id']?.toString() ?? '');

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    leading: Icon(
                      hasSlip ? Icons.image : Icons.image_not_supported,
                      color: hasSlip ? Colors.green : Colors.red.shade400,
                      size: 28,
                    ),
                    title: Text('$docNo - $supplier',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text('ยอดเงิน: ${_f(amount)} บาท',
                        style: TextStyle(
                            color: Colors.grey.shade700, fontSize: 12)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasSlip)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal.shade50,
                              foregroundColor: Colors.teal.shade800,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            icon: const Icon(Icons.remove_red_eye, size: 16),
                            label: const Text('ดูสลิป',
                                style: TextStyle(fontSize: 12)),
                            onPressed: () => _showFullSlipImage(docNo, slipUrl),
                          )
                        else
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade50,
                              foregroundColor: Colors.orange.shade800,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            icon: const Icon(Icons.upload_file, size: 16),
                            label: Text(
                                poId == null ? 'รหัสบิลไม่ถูกต้อง' : 'แนบสลิป',
                                style: const TextStyle(fontSize: 12)),
                            onPressed: poId == null
                                ? null
                                : () => _attachSlipDialog(docNo, poId),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(
      String title, double value, Color color, IconData icon,
      {String? subtitle}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style:
                        TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                Text(
                  '${value.toInt()} รายการ',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold, color: color),
                ),
                if (subtitle != null)
                  Text(subtitle,
                      style:
                          TextStyle(color: Colors.grey.shade500, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📝 Dialog บช.111
  // ══════════════════════════════════════════════════════════════════════════
  void _showSubstituteReceiptDialog() {
    final docNoCtrl = TextEditingController(
        text: 'บช111-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}');
    final payerCtrl = TextEditingController(text: 'นายมิติ สิริอารีย์');
    final payerPositionCtrl =
        TextEditingController(text: 'กรรมการผู้จัดการ');
    final reasonCtrl = TextEditingController(
        text: 'ผู้รับเงินเป็นบุคคลธรรมดา ไม่สามารถออกใบเสร็จรับเงินได้');

    List<Map<String, dynamic>> items = [
      {'desc': TextEditingController(), 'amount': TextEditingController()},
    ];

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          double total = 0.0;
          for (var itm in items) {
            total += double.tryParse(
                    (itm['amount'] as TextEditingController).text) ??
                0.0;
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.description, color: Colors.amber),
                SizedBox(width: 10),
                Text('สร้างใบรับรองแทนใบเสร็จรับเงิน (บช.111)'),
              ],
            ),
            content: SizedBox(
              width: 550,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: docNoCtrl,
                      decoration: const InputDecoration(
                          labelText: 'เลขที่เอกสาร',
                          isDense: true,
                          border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: payerCtrl,
                            decoration: const InputDecoration(
                                labelText: 'ชื่อผู้ขอเบิกเงิน (พนักงาน/กรรมการ)',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: payerPositionCtrl,
                            decoration: const InputDecoration(
                                labelText: 'ตำแหน่ง',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                          labelText: 'เหตุผลที่ไม่สามารถเรียกใบเสร็จได้',
                          isDense: true,
                          border: OutlineInputBorder()),
                    ),
                    const Divider(height: 24),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('รายการค่าใช้จ่ายที่จ่ายจริง:',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...items.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final itm = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller:
                                    itm['desc'] as TextEditingController,
                                decoration: InputDecoration(
                                    labelText: 'รายการที่ ${idx + 1}',
                                    hintText: 'เช่น ค่าจ้างขนถ่ายปูน, ค่าอาหารช่าง',
                                    isDense: true,
                                    border: const OutlineInputBorder()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller:
                                    itm['amount'] as TextEditingController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: const InputDecoration(
                                    labelText: 'จำนวนเงิน (บาท)',
                                    isDense: true,
                                    border: OutlineInputBorder()),
                                onChanged: (_) => setDlgState(() {}),
                              ),
                            ),
                            if (items.length > 1)
                              IconButton(
                                icon: const Icon(Icons.remove_circle,
                                    color: Colors.red),
                                onPressed: () {
                                  setDlgState(() => items.removeAt(idx));
                                },
                              ),
                          ],
                        ),
                      );
                    }),
                    TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('เพิ่มแถวรายการ'),
                      onPressed: () {
                        setDlgState(() {
                          items.add({
                            'desc': TextEditingController(),
                            'amount': TextEditingController(),
                          });
                        });
                      },
                    ),
                    const Divider(),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'ยอดรวมทั้งสิ้น: ${_f(total)} บาท',
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.amber),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('ยกเลิก')),
              ElevatedButton.icon(
                icon: const Icon(Icons.print),
                label: const Text('พิมพ์เอกสาร บช.111'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber.shade800,
                    foregroundColor: Colors.white),
                onPressed: () {
                  final validItems = items
                      .where((i) =>
                          (i['desc'] as TextEditingController)
                              .text
                              .trim()
                              .isNotEmpty &&
                          (double.tryParse((i['amount']
                                      as TextEditingController)
                                  .text) ??
                              0.0) >
                              0)
                      .map((i) => SubstituteReceiptItem(
                            date: DateTime.now(),
                            description: (i['desc'] as TextEditingController)
                                .text
                                .trim(),
                            amount: double.parse(
                                (i['amount'] as TextEditingController).text),
                            reasonNoReceipt: reasonCtrl.text.trim().isNotEmpty
                                ? reasonCtrl.text.trim()
                                : 'ไม่มีใบเสร็จรับเงิน',
                          ))
                      .toList();

                  if (validItems.isEmpty) {
                    AlertService.show(
                        context: context,
                        message: 'กรุณากรอกรายการและจำนวนเงินที่ถูกต้อง',
                        type: 'warning');
                    return;
                  }

                  Navigator.pop(ctx);
                  _printSubstituteReceiptPdf(
                    docNo: docNoCtrl.text.trim(),
                    payerName: payerCtrl.text.trim(),
                    payerPosition: payerPositionCtrl.text.trim(),
                    reason: reasonCtrl.text.trim(),
                    items: validItems,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _printSubstituteReceiptPdf({
    required String docNo,
    required String payerName,
    required String payerPosition,
    required String reason,
    required List<SubstituteReceiptItem> items,
  }) async {
    try {
      final pdfBytes = await SubstituteReceiptPdfGenerator().generate(
        documentNo: docNo,
        date: DateTime.now(),
        claimantName: payerName,
        claimantPosition: payerPosition,
        items: items,
        note: reason,
        approverName: 'นายมิติ สิริอารีย์ (กรรมการผู้จัดการ)',
      );

      await Printing.layoutPdf(
        name: 'ใบรับรองแทนใบเสร็จ_$docNo.pdf',
        onLayout: (_) => pdfBytes,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(
            context: context,
            message: 'พิมพ์เอกสารไม่สำเร็จ: $e',
            type: 'error');
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🖼️ สลิปการโอนเงิน PO
  // ══════════════════════════════════════════════════════════════════════════
  void _showFullSlipImage(String docNo, String slipImageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text('สลิปการโอนเงิน บิล: $docNo'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx))
              ],
            ),
            Container(
              constraints: const BoxConstraints(maxHeight: 600, maxWidth: 500),
              padding: const EdgeInsets.all(16),
              child: Image.file(
                File(slipImageUrl),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Center(
                    child: Text('ไม่สามารถโหลดภาพสลิปได้ (ไฟล์อาจถูกย้าย)')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _attachSlipDialog(String docNo, int purchaseOrderId) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('แนบสลิปการจ่ายเงิน: $docNo'),
        children: [
          SimpleDialogOption(
            onPressed: () async {
              final res =
                  await SlipAttachmentHelper.pasteFromClipboard(ctx);
              if (!ctx.mounted) return;
              if (res != null) {
                Navigator.pop(ctx);
                _processSlipAttachment(purchaseOrderId, docNo, res.bytes);
              }
            },
            child: const Row(
              children: [
                Icon(Icons.content_paste, color: Colors.blue),
                SizedBox(width: 10),
                Text('วางจากคลิปบอร์ด (Paste/Ctrl+V)'),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () async {
              final res = await SlipAttachmentHelper.pickSlipFile();
              if (!ctx.mounted) return;
              if (res != null) {
                Navigator.pop(ctx);
                _processSlipAttachment(purchaseOrderId, docNo, res.bytes);
              }
            },
            child: const Row(
              children: [
                Icon(Icons.folder_open, color: Colors.amber),
                SizedBox(width: 10),
                Text('เลือกไฟล์จากเครื่อง...'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _processSlipAttachment(
      int poId, String docNo, Uint8List bytes) async {
    try {
      final savedPath = await SlipStorageService().processAndStoreSlip(bytes, docNo);
      await _purchaseRepo.updatePOSlip(poId, savedPath);
      _loadData();
      if (mounted) {
        AlertService.show(
            context: context,
            message: 'บันทึกสลิปเรียบร้อยแล้ว',
            type: 'success');
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
            context: context, message: 'แนบสลิปไม่สำเร็จ: $e', type: 'error');
      }
    }
  }
}
