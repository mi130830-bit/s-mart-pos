part of 'tax_document_hub_screen.dart';

extension _TaxHubExpenseDialogs on _TaxDocumentHubScreenState {
  Future<void> _showAddEditExpenseDialog({
    required String category,
    TaxExpenseItem? existingItem,
    required double defaultWhtRate,
  }) async {
    final isEdit = existingItem != null;

    String selectedPersonKey = '';
    final nameCtrl =
        TextEditingController(text: existingItem?.payeeName ?? '');
    final roleCtrl =
        TextEditingController(text: existingItem?.payeeRole ?? '');
    final idCardCtrl =
        TextEditingController(text: existingItem?.payeeIdCard ?? '');
    final addressCtrl =
        TextEditingController(text: existingItem?.payeeAddress ?? '');
    final bankNameCtrl =
        TextEditingController(text: existingItem?.bankName ?? '');
    final bankAccCtrl =
        TextEditingController(text: existingItem?.bankAccountNo ?? '');
    final descCtrl =
        TextEditingController(text: existingItem?.description ?? '');
    final amountCtrl = TextEditingController(
        text: existingItem != null ? existingItem.grossAmount.toStringAsFixed(2) : '');
    final noteCtrl = TextEditingController(text: existingItem?.note ?? '');

    double currentWhtRate = existingItem?.whtRate ?? defaultWhtRate;
    bool currentWhtPending = existingItem?.whtPending ??
        (category == 'SALARY' || category == 'COMPENSATION' || category == 'CONSULTING');

    // หาว่าชื่อตรงกับ Master Person คนไหนหรือไม่
    for (var p in _familyMasterPersons) {
      if (p['name'] == existingItem?.payeeName) {
        selectedPersonKey = p['name']!;
        break;
      }
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final parsedAmount = double.tryParse(amountCtrl.text) ?? 0.0;
          final calcWht = parsedAmount * currentWhtRate;
          final calcNet = parsedAmount - calcWht;

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                Icon(isEdit ? Icons.edit : Icons.add_circle_outline,
                    color: Colors.indigo),
                const SizedBox(width: 8),
                Text(
                  isEdit ? 'แก้ไขรายการค่าใช้จ่าย' : 'เพิ่มรายการค่าใช้จ่ายใหม่',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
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
                    // ตัวเลือก Auto-fill รายชื่อคนในครอบครัว
                    const Text('เลือกบุคคล (ดึงข้อมูลอัตโนมัติ):',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.indigo.shade50.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.indigo.shade200),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: selectedPersonKey.isNotEmpty
                              ? selectedPersonKey
                              : null,
                          hint: const Text('แตะเพื่อเลือกรายชื่อคนในครอบครัว (Auto-Fill)'),
                          items: [
                            ..._familyMasterPersons.map((p) => DropdownMenuItem(
                                  value: p['name'],
                                  child: Text('${p['name']} — ${p['role']}'),
                                )),
                            const DropdownMenuItem(
                              value: 'CUSTOM',
                              child: Text('➕ ระบุชื่อบุคคลอื่น...'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val == null) return;
                            setDlgState(() {
                              selectedPersonKey = val;
                              if (val == 'CUSTOM') {
                                nameCtrl.clear();
                                roleCtrl.clear();
                                idCardCtrl.clear();
                                addressCtrl.clear();
                                bankNameCtrl.clear();
                                bankAccCtrl.clear();
                              } else {
                                final matched = _familyMasterPersons
                                    .firstWhere((p) => p['name'] == val);
                                nameCtrl.text = matched['name']!;
                                roleCtrl.text = matched['role']!;
                                idCardCtrl.text = matched['idCard']!;
                                addressCtrl.text = matched['address']!;
                                bankNameCtrl.text = matched['bankName']!;
                                bankAccCtrl.text = matched['bankAccountNo']!;
                              }
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ช่องชื่อและบทบาท
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'ชื่อ-นามสกุล ผู้รับเงิน *',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: roleCtrl,
                            decoration: const InputDecoration(
                              labelText: 'บทบาท / ความสัมพันธ์',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // รายละเอียดสัญญา / รายการ
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                        labelText: 'รายละเอียดรายการ / สัญญา *',
                        hintText: 'เช่น ค่าเช่าที่ดินโกดัง, ค่าที่ปรึกษาจัดซื้อ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ยอดเงิน และ มาตราภาษีหัก ณ ที่จ่าย
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'ยอดเงินได้ตามสัญญา (บาท) *',
                              isDense: true,
                              border: OutlineInputBorder(),
                              prefixText: '฿ ',
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.grey.shade400),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<double>(
                                isExpanded: true,
                                value: currentWhtRate,
                                items: const [
                                  DropdownMenuItem(
                                      value: 0.05,
                                      child: Text('หัก 5% (ม.40(5) เช่า)')),
                                  DropdownMenuItem(
                                      value: 0.03,
                                      child: Text('หัก 3% (หลังตรวจประเภทเงินได้)')),
                                  DropdownMenuItem(
                                      value: 0.01,
                                      child: Text('หัก 1% (ม.40(8) ขนส่ง)')),
                                  DropdownMenuItem(
                                      value: 0.0,
                                      child: Text('0% (เมื่อคำนวณ/ตรวจสิทธิแล้ว)')),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setDlgState(() => currentWhtRate = v);
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    CheckboxListTile(
                      title: const Text('ภาษียังรอคำนวณ / ตรวจสอบโดยบัญชี'),
                      value: currentWhtPending,
                      onChanged: (value) => setDlgState(() => currentWhtPending = value ?? true),
                    ),
                    // กล่องคำนวณภาษี Real-time จากคุณแอริค
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade300),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('ภาษีหัก ณ ที่จ่าย (WHT):',
                                  style: TextStyle(
                                      fontSize: 11, color: Colors.black54)),
                              Text(
                                currentWhtPending ? 'รอคำนวณ' : '฿${_f(calcWht)}',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: Colors.amber.shade900),
                              ),
                            ],
                          ),
                          Container(
                              height: 30,
                              width: 1,
                              color: Colors.amber.shade300),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('ยอดจ่ายจริงสุทธิ (Net Pay):',
                                  style: TextStyle(
                                      fontSize: 11, color: Colors.black54)),
                              Text(
                                currentWhtPending ? 'รอคำนวณ' : '฿${_f(calcNet)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: Colors.green),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // บัตร ปชช. และ บัญชีธนาคาร
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: idCardCtrl,
                            decoration: const InputDecoration(
                              labelText: 'เลขบัตรประชาชน (13 หลัก)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: bankAccCtrl,
                            decoration: InputDecoration(
                              labelText: 'เลขที่บัญชีธนาคาร',
                              hintText: bankNameCtrl.text.isNotEmpty
                                  ? bankNameCtrl.text
                                  : 'เลขบัญชี',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // ที่อยู่
                    TextField(
                      controller: addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ที่อยู่ตามบัตรประชาชน',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // หมายเหตุ
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'หมายเหตุเพิ่มเติม (แสดงในใบสำคัญ)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ยกเลิก'),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.check, size: 16),
                label: const Text('บันทึกข้อมูล'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final desc = descCtrl.text.trim();
                  final amount = double.tryParse(amountCtrl.text) ?? 0.0;

                  if (name.isEmpty || desc.isEmpty || amount <= 0) {
                    AlertService.show(
                      context: context,
                      message: 'กรุณากรอกชื่อ รายละเอียด และยอดเงินให้ถูกต้อง',
                      type: 'warning',
                    );
                    return;
                  }

                  if (isEdit) {
                    _applyState(() {
                      existingItem.payeeName = name;
                      existingItem.payeeRole = roleCtrl.text.trim();
                      existingItem.payeeIdCard = idCardCtrl.text.trim();
                      existingItem.payeeAddress = addressCtrl.text.trim();
                      existingItem.bankName = bankNameCtrl.text.trim();
                      existingItem.bankAccountNo = bankAccCtrl.text.trim();
                      existingItem.description = desc;
                      existingItem.grossAmount = amount;
                      existingItem.whtRate = currentWhtRate;
                      existingItem.whtPending = currentWhtPending;
                      existingItem.note = noteCtrl.text.trim();
                    });
                  } else {
                    _applyState(() {
                      _expenseItems.add(TaxExpenseItem(
                        id: '${category.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}',
                        category: category,
                        payeeName: name,
                        payeeRole: roleCtrl.text.trim(),
                        payeeIdCard: idCardCtrl.text.trim(),
                        payeeAddress: addressCtrl.text.trim(),
                        bankName: bankNameCtrl.text.trim(),
                        bankAccountNo: bankAccCtrl.text.trim(),
                        description: desc,
                        grossAmount: amount,
                        whtRate: currentWhtRate,
                        whtPending: currentWhtPending,
                        note: noteCtrl.text.trim(),
                      ));
                    });
                  }

                  _saveExpenseItems();
                  Navigator.pop(ctx);
                  AlertService.show(
                    context: context,
                    message: 'บันทึกรายการเรียบร้อยแล้ว',
                    type: 'success',
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _deleteExpenseItem(TaxExpenseItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบรายการ'),
        content: Text('คุณต้องการลบรายการ "${item.description}" ของ ${item.payeeName} ใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
              _applyState(() => _expenseItems.removeWhere((i) => i.id == item.id));
              _saveExpenseItems();
              Navigator.pop(ctx);
            },
            child: const Text('ลบรายการ'),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🖨️ การพิมพ์ใบสำคัญจ่าย / แผนรวมทุกหมวด
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _printSingleExpenseVoucher(TaxExpenseItem item) async {
    await _previewExpensePlan(_expenseItems.where((row) => row.payeeName == item.payeeName).toList(),
        'ข้อมูลเงินเดือน / ค่าตอบแทน / ค่าเช่า: ${item.payeeName}');
  }

  Future<void> _previewExpensePlan(List<TaxExpenseItem> items, String title) async {
    File? workbook;
    try {
      final start = DateTime(_selectedYear, _selectedMonth, 1);
      final end = DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59);
      final company = await loadAccountingCompany();
      workbook = await AccountingExportService(companyProfile: company).buildExpensePlanReportPublic(start, end,
          items.map((row) => row.toJson()).toList());
      if (workbook == null) throw StateError('สร้างรายละเอียดผู้รับเงินไม่สำเร็จ');
      final bytes = await AccountingPackPdf().generate(
          [Excel.decodeBytes(await workbook.readAsBytes())], start: start, end: end);
      if (!mounted) return;
      await showAccountingPackPreview(context, bytes: bytes,
          title: title, workbook: workbook);
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'สร้างเอกสารไม่สำเร็จ: $e', type: 'error');
      }
    } finally {
      if (workbook != null) {
        try { await workbook.delete(); } catch (_) {}
      }
    }
  }
  Future<void> _printMasterFamilyPack() async {
    if (_creatingAccountingPack) return;
    _applyState(() => _creatingAccountingPack = true);
    try {
      final options = await showAccountingPackOptions(context);
      if (options == null || !mounted) return;
      final service = AccountingExportService(companyProfile: options.company);
      final zip = await service.exportMonthlyAccountingPack(
        DateTime(_selectedYear, _selectedMonth, 1),
        DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59),
        includePreview: true,
        expensePlan: _expenseItems.map((e) => e.toJson()).toList(),
        bankStatements: options.statements,
      );
      if (zip == null) throw StateError(service.lastError ?? 'สร้างชุดเอกสารไม่ครบ');
      final bytes = await File(service.lastPreviewPath!).readAsBytes();
      if (!mounted) return;
      await showAccountingPackPreview(context, bytes: bytes,
          title: 'ชุดข้อมูลบัญชี $_selectedMonth/$_selectedYear', archive: zip);
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'สร้างชุดเอกสารไม่สำเร็จ: $e', type: 'error');
      }
    } finally {
      if (mounted) _applyState(() => _creatingAccountingPack = false);
    }
  }
  // ══════════════════════════════════════════════════════════════════════════
  // 📝 2. การ์ด: ใบรับรองแทนใบเสร็จรับเงิน (บช.111)
  // ══════════════════════════════════════════════════════════════════════════
}
