import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../../widgets/common/custom_text_field.dart';
import '../../models/stock_in_item.dart';

class StockInTableRow extends StatefulWidget {
  final StockInItem item;
  final int index;
  final String unitName;
  final String poStatus;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;
  final TextEditingController retailCtrl;
  final TextEditingController totalCtrl;
  final int vatType;
  final bool isFromAi;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<String> onQtyChanged;
  final ValueChanged<String> onCostChanged;
  final ValueChanged<String> onRetailChanged;
  final ValueChanged<String> onTotalChanged;

  const StockInTableRow({
    super.key,
    required this.item,
    required this.index,
    required this.unitName,
    required this.poStatus,
    required this.qtyCtrl,
    required this.costCtrl,
    required this.retailCtrl,
    required this.totalCtrl,
    required this.vatType,
    this.isFromAi = false,
    required this.onEdit,
    required this.onDelete,
    required this.onQtyChanged,
    required this.onCostChanged,
    required this.onRetailChanged,
    required this.onTotalChanged,
  });

  @override
  State<StockInTableRow> createState() => _StockInTableRowState();
}

class _StockInTableRowState extends State<StockInTableRow> {
  late FocusNode _qtyFocusNode;
  late FocusNode _costFocusNode;
  late FocusNode _retailFocusNode;

  @override
  void initState() {
    super.initState();
    _qtyFocusNode = FocusNode();
    _costFocusNode = FocusNode();
    _retailFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _qtyFocusNode.dispose();
    _costFocusNode.dispose();
    _retailFocusNode.dispose();
    super.dispose();
  }

  bool get _hasReceivedInPartial =>
      widget.poStatus == 'PARTIAL' && widget.item.receivedQuantity > 0.000001;

  bool get _isFullyReceivedInPartial =>
      _hasReceivedInPartial &&
      widget.item.receivedQuantity + 0.000001 >= widget.item.quantity;

  @override
  Widget build(BuildContext context) {
    final bool lockFullyReceived = _isFullyReceivedInPartial;
    final bool lockDelete = _hasReceivedInPartial;

    return Container(
      decoration: BoxDecoration(
        color: lockFullyReceived
            ? Colors.green.withValues(alpha: 0.05)
            : (widget.index % 2 == 0
                ? Colors.white
                : Colors.indigo.withValues(alpha: 0.05)),
        border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Row(
        children: [
          SizedBox(width: 40, child: Text('${widget.index + 1}')),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.item.product.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (widget.isFromAi) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: Colors.purple.shade100,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '🤖 AI',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.purple.shade900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    // ✏️ Edit Product Button
                    InkWell(
                      onTap: widget.onEdit,
                      child: const Icon(Icons.edit_note,
                          color: Colors.blue, size: 20),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Flexible(
                      child: InkWell(
                        onTap: (widget.item.product.barcode ?? '').trim().isEmpty
                            ? widget.onEdit
                            : null,
                        child: Text(
                          (widget.item.product.barcode ?? '').trim().isEmpty
                              ? 'รอใส่บาร์โค้ด • กดเพื่อเพิ่ม'
                              : widget.item.product.barcode!,
                          style: TextStyle(
                            fontSize: 13,
                            color: (widget.item.product.barcode ?? '').trim().isEmpty
                                ? Colors.orange.shade800
                                : Colors.grey,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '| ขาย: ${NumberFormat('#,##0.00').format(widget.item.product.retailPrice)}',
                      style: const TextStyle(
                          fontSize: 13,
                          color: Colors.green,
                          fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: lockFullyReceived
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          NumberFormat('#,##0.##').format(widget.item.quantity),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const Text(
                          'รับครบแล้ว',
                          style: TextStyle(
                              fontSize: 11,
                              color: Colors.green,
                              fontWeight: FontWeight.bold),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomTextField(
                          controller: widget.qtyCtrl,
                          focusNode: _qtyFocusNode,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                          onChanged: (val) {
                            setState(() {
                              widget.item.quantity =
                                  double.tryParse(val.replaceAll(',', '')) ??
                                      0.0;
                            });
                            widget.onQtyChanged(val);
                          },
                          onSubmitted: (_) {
                            widget.onQtyChanged(widget.qtyCtrl.text);
                          },
                          selectAllOnFocus: true,
                          enabled: true,
                        ),
                        if (_hasReceivedInPartial)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'รับแล้ว ${NumberFormat('#,##0.##').format(widget.item.receivedQuantity)}',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.orange.shade800,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          Expanded(
              flex: 1,
              child: Text(widget.unitName, textAlign: TextAlign.center)),
          Expanded(
            flex: 2,
            child: IgnorePointer(
              ignoring: lockFullyReceived,
              child: Transform.translate(
                offset: const Offset(0, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: CustomTextField(
                            controller: widget.costCtrl,
                            focusNode: _costFocusNode,
                            enabled: !lockFullyReceived,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                            onChanged: (val) {
                              setState(() {
                                widget.item.costPrice =
                                    double.tryParse(val.replaceAll(',', '')) ??
                                        0.0;
                              });
                              widget.onCostChanged(val);
                            },
                            onSubmitted: (_) {
                              widget.onCostChanged(widget.costCtrl.text);
                            },
                            selectAllOnFocus: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    _buildRecommendedPriceSection(),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Transform.translate(
              offset: const Offset(0, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: CustomTextField(
                      controller: widget.retailCtrl,
                      focusNode: _retailFocusNode,
                      enabled: !lockFullyReceived,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                      onChanged: (val) {
                        setState(() {});
                        widget.onRetailChanged(val);
                      },
                      onSubmitted: (_) =>
                          widget.onRetailChanged(widget.retailCtrl.text),
                      selectAllOnFocus: true,
                    ),
                  ),
                  const SizedBox(height: 2),
                  _buildMarginIndicator(),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: CustomTextField(
                controller: widget.totalCtrl,
                enabled: !lockFullyReceived,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Colors.indigo,
                ),
                onChanged: widget.onTotalChanged,
                onSubmitted: (_) =>
                    widget.onTotalChanged(widget.totalCtrl.text),
                selectAllOnFocus: true,
              ),
            ),
          ),
          SizedBox(
            width: 50,
            child: lockDelete
                ? Tooltip(
                    message: 'รับเข้าสต็อกแล้ว แก้ไข/ลบไม่ได้ในหน้านี้',
                    child: Icon(Icons.lock_outline, color: Colors.grey.shade400),
                  )
                : IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: widget.onDelete,
                  ),
          ),
        ],
      ),
    );
  }

  double _getVatMultiplier() => widget.vatType == 1 ? 1.07 : 1.0;

  double _calculateMarkupPrice(double markupPct) {
    final cost = widget.item.costPrice;
    final vatMult = _getVatMultiplier();
    return cost * (1.0 + markupPct) * vatMult;
  }

  void _applyMarkupPrice(double markupPct) {
    final price = _calculateMarkupPrice(markupPct);
    final formatted = price.toStringAsFixed(2);
    widget.retailCtrl.text = formatted;
    widget.onRetailChanged(formatted);
    setState(() {});
  }

  Widget _buildRecommendedPriceSection() {
    final primaryMultiplier = widget.vatType == 1 ? 1.391 : 1.3;
    final primaryPrice = widget.item.costPrice * primaryMultiplier;

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Tooltip(
          message: 'คลิกเพื่อใช้ราคาแนะนำหลัก 1.3 (+30%${widget.vatType == 1 ? ' + VAT 7%' : ''}) ทันที',
          child: InkWell(
            onTap: widget.item.costPrice > 0 ? () => _applyMarkupPrice(0.30) : null,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.touch_app, size: 12, color: Colors.indigo.shade600),
                  const SizedBox(width: 2),
                  Text(
                    'แนะนำ: ฿${NumberFormat('#,##0.00').format(primaryPrice)} (${widget.vatType == 1 ? '×1.391' : '×1.3'})',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo.shade700,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _buildPresetPopupMenu(primaryPrice),
      ],
    );
  }

  Widget _buildPresetPopupMenu(double primaryPrice) {
    final vatLabel = widget.vatType == 1 ? '1.391' : '1.3';
    final vatMult = _getVatMultiplier();
    final cost = widget.item.costPrice;

    // Check existing product margin
    double? oldMarkup;
    if (widget.item.product.costPrice > 0 && widget.item.product.retailPrice > 0) {
      final oldBaseCost = widget.item.product.costPrice * vatMult;
      if (oldBaseCost > 0) {
        oldMarkup = (widget.item.product.retailPrice - oldBaseCost) / oldBaseCost;
      }
    }

    final presets = <Map<String, dynamic>>[
      {
        'label': '⭐ กำไร 30% (หลัก)',
        'markup': 0.30,
        'note': 'ทุน × $vatLabel',
      },
      {
        'label': 'กำไร 5% (ปูน/เหล็ก)',
        'markup': 0.05,
        'note': 'ทุน × ${(1.05 * vatMult).toStringAsFixed(4)}',
      },
      {
        'label': 'กำไร 10% (ทราย/หิน)',
        'markup': 0.10,
        'note': 'ทุน × ${(1.10 * vatMult).toStringAsFixed(4)}',
      },
      {
        'label': 'กำไร 15% (สี/ฝ้า/ท่อ)',
        'markup': 0.15,
        'note': 'ทุน × ${(1.15 * vatMult).toStringAsFixed(4)}',
      },
      {
        'label': 'กำไร 20% (ช่าง/ไฟฟ้า)',
        'markup': 0.20,
        'note': 'ทุน × ${(1.20 * vatMult).toStringAsFixed(4)}',
      },
      {
        'label': 'กำไร 50% (น็อต/ข้อต่อ)',
        'markup': 0.50,
        'note': 'ทุน × ${(1.50 * vatMult).toStringAsFixed(4)}',
      },
    ];

    if (oldMarkup != null && (oldMarkup - 0.30).abs() > 0.02) {
      final oldPctStr = (oldMarkup * 100).toStringAsFixed(1);
      presets.add({
        'label': '🔄 กำไรเดิม ($oldPctStr%)',
        'markup': oldMarkup,
        'note': 'อิงสัดส่วนเดิม',
      });
    }

    return SizedBox(
      width: 20,
      height: 18,
      child: PopupMenuButton<double>(
        icon: const Icon(Icons.arrow_drop_down, size: 18, color: Colors.indigo),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        tooltip: 'เลือกเปอร์เซ็นต์กำไรอื่นๆ',
        onSelected: _applyMarkupPrice,
        itemBuilder: (ctx) => presets.map((p) {
          final m = p['markup'] as double;
          final calcPrice = cost * (1.0 + m) * vatMult;
          return PopupMenuItem<double>(
            value: m,
            height: 36,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(p['label'] as String,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                Text(
                  '฿${NumberFormat('#,##0.00').format(calcPrice)}',
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.green.shade800,
                      fontWeight: FontWeight.bold),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildMarginIndicator() {
    final retail =
        double.tryParse(widget.retailCtrl.text.replaceAll(',', '')) ?? 0.0;
    final cost = widget.item.costPrice;
    final vatMult = _getVatMultiplier();
    final effectiveCost = cost * vatMult;

    if (retail <= 0 || effectiveCost <= 0) {
      return const SizedBox(height: 14);
    }

    final profit = retail - effectiveCost;
    final marginPct = (profit / effectiveCost) * 100;
    final isPositive = profit >= 0;

    return Padding(
      padding: const EdgeInsets.only(right: 4.0),
      child: Text(
        'กำไร: ${isPositive ? '+' : ''}${marginPct.toStringAsFixed(1)}% (${isPositive ? '+' : ''}฿${NumberFormat('#,##0.00').format(profit)})',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: isPositive ? Colors.green.shade700 : Colors.red.shade700,
        ),
      ),
    );
  }
}
