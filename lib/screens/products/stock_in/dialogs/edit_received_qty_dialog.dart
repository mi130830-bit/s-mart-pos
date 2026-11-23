import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../models/product.dart';
import '../../../../repositories/product_repository.dart';
import '../../../../services/alert_service.dart';
import '../../../../utils/barcode_utils.dart';
import '../../../../widgets/common/custom_buttons.dart';
import '../../../../widgets/common/thai_aware_search_field.dart';

class EditReceivedPoResult {
  final List<Map<String, dynamic>> items;
  final String reason;

  const EditReceivedPoResult({
    required this.items,
    required this.reason,
  });
}

class EditReceivedQtyDialog extends StatefulWidget {
  final int poId;
  final String orderRef;
  final List<Map<String, dynamic>> items;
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
        );

  bool get isReplaced =>
      !isAdded && originalProductId != null && originalProductId != productId;

  void dispose() {
    qtyCtrl.dispose();
    costCtrl.dispose();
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
  bool _hasStructuralChange = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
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
      final curCost =
          double.tryParse(row.costCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
      if (curCost <= 0 && picked.costPrice > 0) {
        row.costCtrl.text =
            picked.costPrice.toString().replaceAll(RegExp(r'([.]*0+)(?!\d)'), '');
      }
      _hasStructuralChange = true;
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
      _hasStructuralChange = true;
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
      _hasStructuralChange = true;
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;

    final List<Map<String, dynamic>> result = [];
    for (final row in _rows) {
      final qty =
          double.tryParse(row.qtyCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
      final cost =
          double.tryParse(row.costCtrl.text.trim().replaceAll(',', '')) ?? 0.0;

      if (qty < 0 || cost < 0) {
        AlertService.show(
          context: context,
          message: 'จำนวนและต้นทุนต้องมากกว่าหรือเท่ากับ 0',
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
        'retailPrice': row.retailPrice,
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
    if ((widget.isRetroactive || _hasStructuralChange) && reason.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณาระบุเหตุผลการแก้ไขใบ PO เพื่อบันทึกตรวจสอบ',
        type: 'warning',
      );
      return;
    }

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

    Navigator.pop(
      context,
      EditReceivedPoResult(items: result, reason: reason),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subtotal = _calcSubtotal();
    double vatAmount = 0.0;
    double grandTotal = subtotal;
    if (widget.vatType == 0) {
      vatAmount = subtotal * 7 / 107;
    } else if (widget.vatType == 1) {
      vatAmount = subtotal * 0.07;
      grandTotal = subtotal + vatAmount;
    }

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            widget.isRetroactive ? Icons.admin_panel_settings : Icons.edit,
            color: widget.isRetroactive ? Colors.deepOrange : Colors.indigo,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.isRetroactive
                  ? 'Admin แก้ไขบิลรับเข้าย้อนหลัง: ${widget.orderRef}'
                  : 'แก้ไขรายการรับเข้า: ${widget.orderRef}',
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
        width: 860,
        height: 600,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: widget.isRetroactive
                    ? Colors.deepOrange.shade50
                    : Colors.orange.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.isRetroactive
                      ? Colors.deepOrange.shade200
                      : Colors.orange.shade200,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: widget.isRetroactive
                        ? Colors.deepOrange.shade700
                        : Colors.orange.shade700,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.isRetroactive
                          ? 'แก้ไขย้อนหลัง (เฉพาะ Admin): ระบบจะหักสต็อกตัวเก่าที่คีย์ผิด บวกสต็อกตัวใหม่ และบันทึก Audit Log ไว้ตรวจสอบย้อนหลัง'
                          : 'การแก้ไขจะคำนวณส่วนต่าง Stock อัตโนมัติ (เปลี่ยนตัวสินค้า / เพิ่ม-ลบรายการ / แก้จำนวนและทุน)',
                      style: const TextStyle(fontSize: 12),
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
                        decoration: InputDecoration(
                          labelText: widget.isRetroactive || _hasStructuralChange
                              ? 'เหตุผลการแก้ไขใบ PO (จำเป็น) *'
                              : 'เหตุผลการแก้ไข (ถ้ามี)',
                          hintText:
                              'เช่น คีย์สินค้าผิดตัวระหว่างเหล็กกล่อง 1*1 กับ 1*2',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          prefixIcon: const Icon(Icons.fact_check_outlined, size: 18),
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
                      if (widget.vatType != 2) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              widget.vatType == 0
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
          backgroundColor:
              widget.isRetroactive ? Colors.deepOrange : Colors.indigo,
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
