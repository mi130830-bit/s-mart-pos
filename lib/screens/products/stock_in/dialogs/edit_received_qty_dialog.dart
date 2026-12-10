import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../models/product.dart';
import '../../../../models/supplier.dart';
import '../../../../repositories/product_repository.dart';
import '../../../../services/alert_service.dart';
import '../../../../utils/barcode_utils.dart';
import '../../../../widgets/common/custom_buttons.dart';
import '../../../../widgets/common/thai_aware_search_field.dart';
import '../../widgets/supplier_search_dialog.dart';

class EditReceivedPoResult {
  final List<Map<String, dynamic>> items;
  final String reason;
  final int? supplierId;
  final String? documentNo;
  final String? supplierInvoiceNo;
  final DateTime? taxInvoiceDate;
  final bool clearTaxInvoiceDate;
  final bool isDisallowedVat;
  final String ownerType;
  final int vatType;
  final int creditDays;
  final DateTime? dueDate;
  final bool clearDueDate;
  final String note;

  const EditReceivedPoResult({
    required this.items,
    required this.reason,
    this.supplierId,
    this.documentNo,
    this.supplierInvoiceNo,
    this.taxInvoiceDate,
    this.clearTaxInvoiceDate = false,
    this.isDisallowedVat = false,
    this.ownerType = 'PERSONAL_OLD',
    this.vatType = 0,
    this.creditDays = 0,
    this.dueDate,
    this.clearDueDate = false,
    this.note = '',
  });
}

class EditReceivedQtyDialog extends StatefulWidget {
  final int poId;
  final String orderRef;
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic>? order;
  final int vatType;
  final bool isRetroactive;
  final Future<List<Map<String, dynamic>>> Function(
    List<Map<String, dynamic>> items,
  )? onCheckNegativeStock;

  const EditReceivedQtyDialog({
    super.key,
    required this.poId,
    required this.orderRef,
    required this.items,
    this.order,
    required this.vatType,
    this.isRetroactive = false,
    this.onCheckNegativeStock,
  });

  @override
  State<EditReceivedQtyDialog> createState() => _EditReceivedQtyDialogState();
}

class _EditablePoItemRow {
  final int id;
  int productId;
  String productName;
  final int? originalProductId;
  final String? originalProductName;
  double retailPrice;
  final bool isAdded;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;
  final TextEditingController retailCtrl;

  _EditablePoItemRow({
    required this.id,
    required this.productId,
    required this.productName,
    this.originalProductId,
    this.originalProductName,
    this.retailPrice = 0.0,
    this.isAdded = false,
    required double initialQty,
    required double initialCost,
  })  : qtyCtrl = TextEditingController(
          text: initialQty.toString().replaceAll(RegExp(r'([.]*0+)(?!\d)'), ''),
        ),
        costCtrl = TextEditingController(
          text: initialCost.toString().replaceAll(RegExp(r'([.]*0+)(?!\d)'), ''),
        ),
        retailCtrl = TextEditingController(
          text: retailPrice > 0
              ? retailPrice.toString().replaceAll(RegExp(r'([.]*0+)(?!\d)'), '')
              : '',
        );

  bool get isReplaced =>
      !isAdded && originalProductId != null && originalProductId != productId;

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
    retailCtrl.dispose();
  }
}

class _EditReceivedQtyDialogState extends State<EditReceivedQtyDialog> {
  static const List<String> _presetReasons = [
    'คีย์รายการสินค้าผิดตัว',
    'คีย์จำนวนรับเข้าผิด',
    'คีย์ราคาทุนผิด',
    'เพิ่มรายการตกหล่น',
  ];

  late List<_EditablePoItemRow> _rows;
  final TextEditingController _reasonCtrl = TextEditingController();
  late final TextEditingController _docNoCtrl;
  late final TextEditingController _supplierInvNoCtrl;
  late final TextEditingController _creditDaysCtrl;
  late final TextEditingController _noteCtrl;

  int? _supplierId;
  String _supplierName = 'ไม่ระบุผู้ขาย';
  late String _ownerType;
  late int _vatType;
  DateTime? _taxInvoiceDate;
  bool _isDisallowedVat = false;
  DateTime? _dueDate;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final o = widget.order ?? const <String, dynamic>{};
    _supplierId = int.tryParse(o['supplierId']?.toString() ?? '');
    _supplierName = o['supplierName']?.toString().trim().isNotEmpty == true
        ? o['supplierName'].toString().trim()
        : 'ไม่ระบุผู้ขาย';
    _docNoCtrl = TextEditingController(text: o['documentNo']?.toString() ?? widget.orderRef);
    _supplierInvNoCtrl = TextEditingController(text: o['supplierInvoiceNo']?.toString() ?? '');
    final credit = int.tryParse(o['creditDays']?.toString() ?? '0') ?? 0;
    _creditDaysCtrl = TextEditingController(text: '$credit');
    _noteCtrl = TextEditingController(text: o['note']?.toString() ?? '');
    _ownerType = (o['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
    if (_ownerType != 'COMPANY') _ownerType = 'PERSONAL_OLD';
    _vatType = int.tryParse(o['vatType']?.toString() ?? '') ?? widget.vatType;
    _taxInvoiceDate = o['tax_invoice_date'] != null
        ? DateTime.tryParse(o['tax_invoice_date'].toString())
        : null;
    _isDisallowedVat = (int.tryParse(o['is_disallowed_vat']?.toString() ?? '0') ?? 0) == 1;
    _dueDate = o['dueDate'] != null ? DateTime.tryParse(o['dueDate'].toString()) : null;

    _rows = widget.items.map((item) {
      final pid = int.tryParse(item['productId']?.toString() ?? '0') ?? 0;
      final pname = item['productName']?.toString() ?? '-';
      final qty = double.tryParse(item['quantity']?.toString() ?? '0') ?? 0.0;
      final cost = double.tryParse(item['costPrice']?.toString() ?? '0') ?? 0.0;
      final retail =
          double.tryParse(item['retailPrice']?.toString() ?? '0') ?? 0.0;
      return _EditablePoItemRow(
        id: int.tryParse(item['id']?.toString() ?? '0') ?? 0,
        productId: pid,
        productName: pname,
        originalProductId: pid,
        originalProductName: pname,
        retailPrice: retail,
        initialQty: qty,
        initialCost: cost,
      );
    }).toList();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    _reasonCtrl.dispose();
    _docNoCtrl.dispose();
    _supplierInvNoCtrl.dispose();
    _creditDaysCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  double _calcSubtotal() {
    double total = 0.0;
    for (final r in _rows) {
      final qty = double.tryParse(r.qtyCtrl.text.replaceAll(',', '')) ?? 0.0;
      final cost = double.tryParse(r.costCtrl.text.replaceAll(',', '')) ?? 0.0;
      total += qty * cost;
    }
    return total;
  }

  Future<void> _replaceProduct(int index) async {
    final picked = await showDialog<Product>(
      context: context,
      builder: (_) => const _SingleProductPickerDialog(
        title: 'เลือกสินค้าที่ถูกต้องมาแทน',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final row = _rows[index];
      row.productId = picked.id;
      row.productName = picked.name;
      row.retailPrice = picked.retailPrice;
      row.retailCtrl.text = picked.retailPrice > 0
          ? picked.retailPrice.toString().replaceAll(RegExp(r'([.]*0+)(?!\d)'), '')
          : '';
      final curCost =
          double.tryParse(row.costCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
      if (curCost <= 0 && picked.costPrice > 0) {
        row.costCtrl.text =
            picked.costPrice.toString().replaceAll(RegExp(r'([.]*0+)(?!\d)'), '');
      }
      if (_reasonCtrl.text.trim().isEmpty) {
        _reasonCtrl.text = 'คีย์รายการสินค้าผิดตัว';
      }
    });
  }

  Future<void> _addProduct() async {
    final picked = await showDialog<Product>(
      context: context,
      builder: (_) => const _SingleProductPickerDialog(
        title: 'เลือกสินค้าเพิ่มเข้าใบ PO',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _rows.add(
        _EditablePoItemRow(
          id: 0,
          productId: picked.id,
          productName: picked.name,
          retailPrice: picked.retailPrice,
          isAdded: true,
          initialQty: 1.0,
          initialCost: picked.costPrice > 0 ? picked.costPrice : 0.0,
        ),
      );
      if (_reasonCtrl.text.trim().isEmpty) {
        _reasonCtrl.text = 'เพิ่มรายการตกหล่น';
      }
    });
  }

  void _removeRow(int index) {
    if (_rows.length <= 1) {
      AlertService.show(
        context: context,
        message: 'ต้องเหลือรายการสินค้าอย่างน้อย 1 รายการในใบรับเข้า',
        type: 'warning',
      );
      return;
    }
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _pickSupplier() async {
    final Supplier? picked = await showDialog<Supplier>(
      context: context,
      builder: (_) => const SupplierSearchDialog(),
    );
    if (picked != null && mounted) {
      setState(() {
        _supplierId = picked.id;
        _supplierName = picked.name;
      });
    }
  }

  Future<void> _pickDate({
    required DateTime? initial,
    required ValueChanged<DateTime> onPicked,
  }) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) {
      setState(() => onPicked(picked));
    }
  }

  Future<void> _submit() async {
    if (_isSaving) return;

    final List<Map<String, dynamic>> result = [];
    for (final row in _rows) {
      final qty =
          double.tryParse(row.qtyCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
      final cost =
          double.tryParse(row.costCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
      final retail =
          double.tryParse(row.retailCtrl.text.trim().replaceAll(',', '')) ??
              row.retailPrice;

      if (qty < 0 || cost < 0 || retail < 0) {
        AlertService.show(
          context: context,
          message: 'จำนวน ต้นทุน และราคาขายต้องมากกว่าหรือเท่ากับ 0',
          type: 'warning',
        );
        return;
      }

      result.add({
        'id': row.id,
        'productId': row.productId,
        'productName': row.productName,
        'quantity': qty,
        'costPrice': cost,
        'retailPrice': retail,
      });
    }

    if (result.every(
        (r) => (double.tryParse(r['quantity'].toString()) ?? 0.0) <= 0)) {
      AlertService.show(
        context: context,
        message: 'จำนวนรับเข้าต้องมากกว่า 0 อย่างน้อย 1 รายการ',
        type: 'warning',
      );
      return;
    }

    final reason = _reasonCtrl.text.trim();

    if (widget.onCheckNegativeStock != null) {
      setState(() => _isSaving = true);
      List<Map<String, dynamic>> negativeImpacts = const [];
      try {
        negativeImpacts = await widget.onCheckNegativeStock!(result);
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
      if (!mounted) return;
      if (negativeImpacts.isNotEmpty) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'แจ้งเตือน: สต็อกคงเหลือจะติดลบหลังหักคืน',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'รายการที่ถูกหักคืนต่อไปนี้มีสต็อกคงเหลือในร้านน้อยกว่ายอดที่เคยรับเข้า (อาจมีการขายออกไปแล้ว) หากยืนยันระบบจะหักคืนตามจริง:',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: negativeImpacts.map((imp) {
                          final cur = (imp['currentStock'] as num).toDouble();
                          final deduct = (imp['deductQty'] as num).toDouble();
                          final res = (imp['resultingStock'] as num).toDouble();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    imp['productName']?.toString() ?? '',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                                Text(
                                  'เดิม ${NumberFormat('#,##0.##').format(cur)} | หัก ${NumberFormat('#,##0.##').format(deduct)} → ${NumberFormat('#,##0.##').format(res)}',
                                  style: TextStyle(
                                    color: Colors.red.shade900,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              CustomButton(
                label: 'กลับไปแก้ไข',
                type: ButtonType.secondary,
                onPressed: () => Navigator.pop(ctx, false),
              ),
              CustomButton(
                label: 'ยืนยันปรับสต็อกตามจริง',
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
        );
        if (confirm != true || !mounted) return;
      }
    }

    final creditDays =
        int.tryParse(_creditDaysCtrl.text.trim().replaceAll(',', '')) ?? 0;

    Navigator.pop(
      context,
      EditReceivedPoResult(
        items: result,
        reason: reason,
        supplierId: _supplierId,
        documentNo: _docNoCtrl.text.trim(),
        supplierInvoiceNo: _supplierInvNoCtrl.text.trim(),
        taxInvoiceDate: _taxInvoiceDate,
        clearTaxInvoiceDate: _taxInvoiceDate == null,
        isDisallowedVat: _isDisallowedVat,
        ownerType: _ownerType,
        vatType: _vatType,
        creditDays: creditDays,
        dueDate: creditDays > 0 ? _dueDate : null,
        clearDueDate: creditDays <= 0 || _dueDate == null,
        note: _noteCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtotal = _calcSubtotal();
    double vatAmount = 0.0;
    double grandTotal = subtotal;
    if (_vatType == 0) {
      vatAmount = subtotal * 7 / 107;
    } else if (_vatType == 1) {
      vatAmount = subtotal * 0.07;
      grandTotal = subtotal + vatAmount;
    }

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.edit, color: Colors.indigo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'แก้ไขบิลรับเข้า: ${widget.orderRef}',
              style: const TextStyle(fontSize: 16),
            ),
          ),
          OutlinedButton.icon(
            onPressed: _addProduct,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('เพิ่มสินค้าเข้าบิล'),
          ),
        ],
      ),
      content: SizedBox(
        width: 960,
        height: 660,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0,
              color: Colors.blueGrey.shade50,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Colors.blueGrey.shade200),
              ),
              child: ExpansionTile(
                dense: true,
                initiallyExpanded: false,
                title: Row(
                  children: [
                    const Icon(Icons.receipt_long, size: 18, color: Colors.indigo),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ข้อมูลหัวบิล: $_supplierName | เลขที่บิลผู้ขาย: ${_supplierInvNoCtrl.text.trim().isEmpty ? "-" : _supplierInvNoCtrl.text.trim()} | ${_ownerType == "COMPANY" ? "บริษัทใหม่" : "ร้านเดิม"}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: InkWell(
                          onTap: _pickSupplier,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'ผู้ขาย (Supplier)',
                              border: OutlineInputBorder(),
                              isDense: true,
                              suffixIcon: Icon(Icons.search, size: 18),
                            ),
                            child: Text(_supplierName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _docNoCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: 'เลขที่เอกสาร (PO)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _supplierInvNoCtrl,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: 'เลขที่บิลผู้ขาย / ใบกำกับ',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: _ownerType,
                          isDense: true,
                          decoration: const InputDecoration(
                            labelText: 'คลัง/เจ้าของบิล',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'PERSONAL_OLD', child: Text('ร้านเดิม', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 'COMPANY', child: Text('บริษัทใหม่', style: TextStyle(fontSize: 13))),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _ownerType = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<int>(
                          initialValue: _vatType,
                          isDense: true,
                          decoration: const InputDecoration(
                            labelText: 'ประเภท VAT',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('รวม VAT (7%)', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 1, child: Text('แยก VAT (+7%)', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 2, child: Text('ไม่มี VAT', style: TextStyle(fontSize: 13))),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _vatType = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: InkWell(
                          onTap: () => _pickDate(
                            initial: _taxInvoiceDate,
                            onPicked: (d) => _taxInvoiceDate = d,
                          ),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'วันที่ใบกำกับภาษี',
                              border: const OutlineInputBorder(),
                              isDense: true,
                              suffixIcon: _taxInvoiceDate != null
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 16),
                                      onPressed: () => setState(() => _taxInvoiceDate = null),
                                    )
                                  : const Icon(Icons.calendar_today, size: 16),
                            ),
                            child: Text(
                              _taxInvoiceDate != null
                                  ? DateFormat('dd/MM/yyyy').format(_taxInvoiceDate!)
                                  : '-',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: _creditDaysCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            labelText: 'เครดิต (วัน)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (val) {
                            final days = int.tryParse(val.trim()) ?? 0;
                            setState(() {
                              _dueDate = days > 0
                                  ? DateTime.now().add(Duration(days: days))
                                  : null;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: InkWell(
                          onTap: () => _pickDate(
                            initial: _dueDate,
                            onPicked: (d) => _dueDate = d,
                          ),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'วันครบกำหนด',
                              border: const OutlineInputBorder(),
                              isDense: true,
                              suffixIcon: _dueDate != null
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 16),
                                      onPressed: () => setState(() => _dueDate = null),
                                    )
                                  : const Icon(Icons.calendar_today, size: 16),
                            ),
                            child: Text(
                              _dueDate != null
                                  ? DateFormat('dd/MM/yyyy').format(_dueDate!)
                                  : '-',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _isDisallowedVat,
                            onChanged: (v) => setState(() => _isDisallowedVat = v ?? false),
                          ),
                          const Text('ภาษีซื้อต้องห้าม', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      labelText: 'หมายเหตุบิล',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.indigo.shade700,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      'สินค้า',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'จำนวน',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'ต้นทุน/หน่วย',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'ราคาขาย',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'รวม',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  SizedBox(width: 84),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: ListView.separated(
                itemCount: _rows.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, color: Color(0xFFEEEEEE)),
                itemBuilder: (context, index) {
                  final row = _rows[index];
                  final qty = double.tryParse(
                          row.qtyCtrl.text.trim().replaceAll(',', '')) ??
                      0.0;
                  final cost = double.tryParse(
                          row.costCtrl.text.trim().replaceAll(',', '')) ??
                      0.0;
                  return Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.productName,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w500),
                              ),
                              if (row.isAdded)
                                Container(
                                  margin: const EdgeInsets.only(top: 2),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                    border:
                                        Border.all(color: Colors.green.shade300),
                                  ),
                                  child: Text(
                                    'เพิ่มรายการใหม่ (+)',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.green.shade800),
                                  ),
                                )
                              else if (row.isReplaced)
                                Container(
                                  margin: const EdgeInsets.only(top: 2),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.orange.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: Colors.orange.shade300),
                                  ),
                                  child: Text(
                                    'เปลี่ยนจาก: ${row.originalProductName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.orange.shade900),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: row.qtyCtrl,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 8),
                              border: const OutlineInputBorder(),
                              isDense: true,
                              focusedBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                    color: Colors.indigo.shade400, width: 1.5),
                              ),
                              hintText: '0',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: row.costCtrl,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 8),
                              border: const OutlineInputBorder(),
                              isDense: true,
                              focusedBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                    color: Colors.indigo.shade400, width: 1.5),
                              ),
                              hintText: '0.00',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: row.retailCtrl,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 8),
                              border: const OutlineInputBorder(),
                              isDense: true,
                              focusedBorder: OutlineInputBorder(
                                borderSide: BorderSide(
                                    color: Colors.teal.shade400, width: 1.5),
                              ),
                              hintText: '0.00',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: Text(
                            NumberFormat('#,##0.00').format(qty * cost),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: Colors.indigo,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: IconButton(
                            icon: const Icon(Icons.swap_horiz,
                                color: Colors.blue, size: 20),
                            tooltip: 'เปลี่ยนตัวสินค้า',
                            onPressed: () => _replaceProduct(index),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: IconButton(
                            icon: const Icon(Icons.delete_outline,
                                color: Colors.red, size: 20),
                            tooltip: 'ลบรายการนี้',
                            onPressed: () => _removeRow(index),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const Divider(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: _presetReasons.map((preset) {
                          return ActionChip(
                            label: Text(preset,
                                style: const TextStyle(fontSize: 11)),
                            onPressed: () =>
                                setState(() => _reasonCtrl.text = preset),
                            visualDensity: VisualDensity.compact,
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _reasonCtrl,
                        decoration: const InputDecoration(
                          labelText: 'เหตุผลการแก้ไข (ถ้ามี)',
                          hintText:
                              'เช่น คีย์สินค้าผิดตัวระหว่างเหล็กกล่อง 1*1 กับ 1*2',
                          border: OutlineInputBorder(),
                          isDense: true,
                          prefixIcon: Icon(Icons.fact_check_outlined, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (_vatType != 2) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              _vatType == 0
                                  ? 'ยอดรวม (รวม VAT):'
                                  : 'ยอดรวมก่อนภาษี:',
                              style: const TextStyle(fontSize: 13),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              NumberFormat('#,##0.00').format(subtotal),
                              style: const TextStyle(fontSize: 13),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text('ภาษีมูลค่าเพิ่ม (7%):',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey.shade600)),
                            const SizedBox(width: 8),
                            Text(NumberFormat('#,##0.00').format(vatAmount),
                                style: TextStyle(
                                    fontSize: 12, color: Colors.grey.shade600)),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Text('ยอดรวมสุทธิ:',
                              style: TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          Text(
                            '฿${NumberFormat('#,##0.00').format(grandTotal)}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.indigo,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        CustomButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          label: 'ยกเลิก',
          type: ButtonType.secondary,
        ),
        CustomButton(
          onPressed: _isSaving ? null : _submit,
          label: _isSaving ? 'กำลังตรวจสอบสต็อก...' : 'บันทึกการแก้ไข',
          icon: Icons.save,
          backgroundColor: Colors.indigo,
          foregroundColor: Colors.white,
        ),
      ],
    );
  }
}

class _SingleProductPickerDialog extends StatefulWidget {
  final String title;

  const _SingleProductPickerDialog({required this.title});

  @override
  State<_SingleProductPickerDialog> createState() =>
      _SingleProductPickerDialogState();
}

class _SingleProductPickerDialogState
    extends State<_SingleProductPickerDialog> {
  final ProductRepository _repo = ProductRepository();
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<Product> _products = [];
  Timer? _debounce;
  bool _isLoading = false;
  bool _hasMore = true;
  int _page = 1;
  static const int _pageSize = 40;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 150 &&
        !_isLoading &&
        _hasMore) {
      _load();
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_isLoading) return;
    if (reset) {
      _page = 1;
      _hasMore = true;
      _products.clear();
    }
    setState(() => _isLoading = true);
    try {
      var list = await _repo.getProductsPaginatedLight(
        _page,
        _pageSize,
        searchTerm: _query,
      );
      if (list.isEmpty &&
          _query.isNotEmpty &&
          BarcodeUtils.isThaiInput(_query)) {
        final fixed = BarcodeUtils.fixThaiInput(_query);
        if (fixed != _query) {
          list = await _repo.getProductsPaginatedLight(
            _page,
            _pageSize,
            searchTerm: fixed,
          );
        }
      }
      if (mounted) {
        setState(() {
          if (list.isEmpty) {
            _hasMore = false;
          } else {
            _products.addAll(list);
            _page++;
            if (list.length < _pageSize) _hasMore = false;
          }
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: SizedBox(
        width: 560,
        height: 540,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ThaiAwareSearchField(
                controller: _searchCtrl,
                label: 'ค้นหาชื่อสินค้า หรือ บาร์โค้ด',
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), () {
                    if (!mounted) return;
                    setState(() => _query = v.trim());
                    _load(reset: true);
                  });
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _products.isEmpty && !_isLoading
                  ? const Center(child: Text('ไม่พบสินค้าที่ค้นหา'))
                  : ListView.separated(
                      controller: _scrollCtrl,
                      itemCount: _products.length + (_hasMore ? 1 : 0),
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (ctx, i) {
                        if (i >= _products.length) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final p = _products[i];
                        return ListTile(
                          dense: true,
                          title: Text(p.name,
                              style: const TextStyle(fontWeight: FontWeight.w500)),
                          subtitle: Text(
                            'บาร์โค้ด: ${p.barcode ?? "-"} | ทุน: ${NumberFormat("#,##0.##").format(p.costPrice)} ฿ | คงเหลือ: ${NumberFormat("#,##0.##").format(p.stockQuantity)}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.pop(context, p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
