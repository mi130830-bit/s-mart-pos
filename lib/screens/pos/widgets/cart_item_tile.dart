import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';
import '../../../models/order_item.dart';
import '../../../repositories/sales_repository.dart';
import '../../../services/settings_service.dart';
import 'pos_cart_constants.dart';

class CartItemTile extends StatefulWidget {
  final int index;
  final OrderItem item;
  final Function(int) onEdit;
  final Function(int) onDelete;
  final Function(int, Decimal) onUpdateQuantity;
  final Function(int, Decimal) onUpdatePrice;
  final Function(int, Decimal)? onUpdateDiscount;
  final Function(int)? onReturnTap; // ✅ รองรับการเปิด Dialog รับคืนสินค้า (F6)
  final int? customerId; // ✅ รองรับการเช็คราคาเดิมของลูกค้า

  const CartItemTile({
    super.key,
    required this.index,
    required this.item,
    required this.onEdit,
    required this.onDelete,
    required this.onUpdateQuantity,
    required this.onUpdatePrice,
    this.onUpdateDiscount,
    this.onReturnTap,
    this.customerId,
  });


  @override
  State<CartItemTile> createState() => _CartItemTileState();
}

class _CartItemTileState extends State<CartItemTile> {
  late TextEditingController _qtyCtrl;
  late TextEditingController _priceCtrl;
  late TextEditingController _discountCtrl;
  final FocusNode _qtyFocus = FocusNode();
  final FocusNode _priceFocus = FocusNode();
  final FocusNode _discountFocus = FocusNode();

  double _getDisplayDiscount(OrderItem item) {
    if (item.discount <= Decimal.zero) return 0.0;
    final String mode = SettingsService().itemDiscountMode;
    if (mode == 'per_piece' && item.quantity > Decimal.zero) {
      return (item.discount / item.quantity).toDouble();
    }
    return item.discount.toDouble();
  }

  @override
  void initState() {
    super.initState();
    _qtyCtrl = TextEditingController(
        text: NumberFormat('#.##').format(widget.item.quantity.abs().toDouble()));
    _priceCtrl = TextEditingController(
        text: NumberFormat('#.##').format(widget.item.price.toDouble()));
    _discountCtrl = TextEditingController(
        text: NumberFormat('#.##').format(_getDisplayDiscount(widget.item)));

    _qtyFocus.addListener(_onQtyFocusChange);
    _priceFocus.addListener(_onPriceFocusChange);
    _discountFocus.addListener(_onDiscountFocusChange);
  }

  void _onQtyFocusChange() {
    if (!_qtyFocus.hasFocus) {
      _submitQty();
    }
  }

  void _onPriceFocusChange() {
    if (!_priceFocus.hasFocus) {
      _submitPrice();
    }
  }

  void _onDiscountFocusChange() {
    if (!_discountFocus.hasFocus) {
      _submitDiscount();
    }
  }

  @override
  void didUpdateWidget(covariant CartItemTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_qtyFocus.hasFocus &&
        widget.item.quantity != oldWidget.item.quantity) {
      _qtyCtrl.text =
          NumberFormat('#.##').format(widget.item.quantity.abs().toDouble());
    }
    if (!_priceFocus.hasFocus && widget.item.price != oldWidget.item.price) {
      _priceCtrl.text =
          NumberFormat('#.##').format(widget.item.price.toDouble());
    }
    if (!_discountFocus.hasFocus && widget.item.discount != oldWidget.item.discount) {
      _discountCtrl.text =
          NumberFormat('#.##').format(_getDisplayDiscount(widget.item));
    }
  }

  @override
  void dispose() {
    _qtyFocus.removeListener(_onQtyFocusChange);
    _priceFocus.removeListener(_onPriceFocusChange);
    _discountFocus.removeListener(_onDiscountFocusChange);
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _discountCtrl.dispose();
    _qtyFocus.dispose();
    _priceFocus.dispose();
    _discountFocus.dispose();
    super.dispose();
  }

  void _submitQty() {
    final val = Decimal.tryParse(_qtyCtrl.text.trim());
    if (val != null && val > Decimal.zero) {
      final targetQty = widget.item.isReturn ? -val : val;
      if (targetQty != widget.item.quantity) {
        widget.onUpdateQuantity(widget.index, targetQty);
      }
    } else {
      // Revert if invalid or <= 0
      _qtyCtrl.text =
          NumberFormat('#.##').format(widget.item.quantity.abs().toDouble());
    }
  }

  void _submitPrice() {
    final val = Decimal.tryParse(_priceCtrl.text.trim());
    if (val != null && val >= Decimal.zero) {
      if (val != widget.item.price) {
        widget.onUpdatePrice(widget.index, val);
      }
    } else {
      // Revert
      _priceCtrl.text =
          NumberFormat('#.##').format(widget.item.price.toDouble());
    }
  }

  void _submitDiscount() {
    final val = Decimal.tryParse(_discountCtrl.text.trim());
    if (val != null && val >= Decimal.zero) {
      final currentDiscount = Decimal.parse(_getDisplayDiscount(widget.item).toString());
      if (val != currentDiscount) {
        widget.onUpdateDiscount?.call(widget.index, val);
      }
    } else {
      _discountCtrl.text =
          NumberFormat('#.##').format(_getDisplayDiscount(widget.item));
    }
  }

  void _incrementQty() {
    final currentAbs = (Decimal.tryParse(_qtyCtrl.text.trim()) ?? widget.item.quantity.abs()).abs();
    final newAbs = currentAbs + Decimal.fromInt(1);
    widget.onUpdateQuantity(widget.index, widget.item.isReturn ? -newAbs : newAbs);
  }

  void _decrementQty() {
    final currentAbs = (Decimal.tryParse(_qtyCtrl.text.trim()) ?? widget.item.quantity.abs()).abs();
    final newAbs = currentAbs - Decimal.fromInt(1);
    if (newAbs > Decimal.zero) {
      widget.onUpdateQuantity(widget.index, widget.item.isReturn ? -newAbs : newAbs);
    }
  }

  void _toggleReturnMode() {
    // สลับเครื่องหมาย quantity (+ <-> -)
    widget.onUpdateQuantity(widget.index, -widget.item.quantity);
  }

  Future<void> _showCustomerLastPriceDialog() async {
    if (widget.customerId == null || widget.customerId! <= 0) return;
    final salesRepo = SalesRepository();
    final history = await salesRepo.getCustomerLastPrices(
      customerId: widget.customerId!,
      productId: widget.item.productId,
      limit: 3,
    );

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(Icons.history_rounded, color: Colors.blueAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ประวัติราคาเดิม: ${widget.item.productName}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: history.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24.0),
                    child: Center(
                      child: Text(
                        'ไม่พบประวัติการซื้อสินค้านี้ของลูกค้ารายนี้',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ราคาที่ลูกค้ารายนี้เคยซื้อล่าสุด (คลิกเพื่อใช้ราคานี้ทันที):',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                      const SizedBox(height: 12),
                      ...history.map((record) {
                        final price = double.tryParse(record['price'].toString()) ?? 0.0;
                        final qty = double.tryParse(record['quantity'].toString()) ?? 0.0;
                        final dateStr = record['createdAt']?.toString() ?? '';
                        final orderId = record['orderId']?.toString() ?? '';
                        final double currentCost = widget.item.costPrice.toDouble();
                        final bool isBelowCost = currentCost > 0 && price < currentCost;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(10),
                            color: isBelowCost ? Colors.red.shade50 : Colors.grey.shade50,
                          ),
                          child: ListTile(
                            dense: true,
                            title: Row(
                              children: [
                                Text(
                                  '฿${NumberFormat('#,##0.00').format(price)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: isBelowCost ? Colors.red.shade800 : Colors.green.shade800,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '(ซื้อ ${NumberFormat('#.##').format(qty)} ชิ้น)',
                                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                                if (isBelowCost) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.red.shade100,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      'ต่ำกว่าทุนปัจจุบัน',
                                      style: TextStyle(fontSize: 10, color: Colors.red, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            subtitle: Text('บิล #$orderId  •  $dateStr', style: const TextStyle(fontSize: 11)),
                            trailing: ElevatedButton.icon(
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('ใช้ราคานี้'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isBelowCost ? Colors.orange.shade800 : Colors.blueAccent,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                              onPressed: () {
                                widget.onUpdatePrice(widget.index, Decimal.parse(price.toString()));
                                Navigator.of(ctx).pop();
                              },
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('ปิด'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isReturnItem = widget.item.isReturn;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isReturnItem
            ? (isDark ? const Color(0xFF3E1B1D) : const Color(0xFFFFF1F0))
            : Colors.transparent,
        border: isReturnItem
            ? Border.all(color: Colors.red.shade300, width: 1)
            : null,
        borderRadius: BorderRadius.circular(6),
      ),
      child: InkWell(
        onTap: () => widget.onEdit(widget.index),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 8.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 1. Sequence & Return Toggle
              SizedBox(
                width: PosCartConstants.colSequence,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    InkWell(
                      onTap: () {
                        if (widget.onReturnTap != null) {
                          widget.onReturnTap!(widget.index);
                        } else {
                          _toggleReturnMode();
                        }
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
                        child: Tooltip(
                          message: isReturnItem
                              ? 'จัดการรายการคืนสินค้า'
                              : 'ค้นหาบิลเพื่อรับคืนสินค้า (F6)',
                          child: Icon(
                            isReturnItem
                                ? Icons.assignment_return
                                : Icons.swap_horiz,
                            size: 16,
                            color: isReturnItem
                                ? Colors.red.shade700
                                : Colors.grey.shade500,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '${widget.index + 1}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: isReturnItem ? Colors.red.shade700 : Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
              // 1.5 Product Code (Barcode)
              Expanded(
                flex: PosCartConstants.flexCode,
                child: Text(
                  widget.item.product?.barcode ?? widget.item.productId.toString(),
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // 2. Item Name
              Expanded(
                flex: PosCartConstants.flexItem,
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (isReturnItem)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: Colors.red.shade700,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              (widget.item.originalOrderNumber != null &&
                                      widget.item.originalOrderNumber!.isNotEmpty)
                                  ? 'คืน #${widget.item.originalOrderNumber}'
                                  : (widget.item.originalOrderId != null
                                      ? 'คืน #${widget.item.originalOrderId}'
                                      : 'คืนไม่มีบิล'),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      if (isReturnItem &&
                          widget.item.returnReason != null &&
                          widget.item.returnReason!.isNotEmpty)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              border: Border.all(color: Colors.orange.shade400, width: 0.5),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              widget.item.returnReason!,
                              style: TextStyle(
                                color: Colors.orange.shade900,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ),

                      TextSpan(
                        text: widget.item.productName,
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: isReturnItem
                                ? Colors.red.shade900
                                : Theme.of(context).textTheme.bodyLarge?.color),
                      ),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Builder(
                          builder: (_) {
                            final p = widget.item.product;
                            final isCompany = p?.isCompanyProduct ?? false;
                            final compStock = p?.companyStockQty ?? 0.0;
                            final persStock = p?.personalStockQty ?? 0.0;
                            final reqQty = widget.item.quantity.toDouble() * widget.item.conversionFactor;
                            final isTransitionPersonalMode = !SettingsService().shopName.contains('บริษัท');
                            final isEatingIntoCompanyStock = isTransitionPersonalMode &&
                                compStock > 0 &&
                                !isReturnItem &&
                                reqQty > persStock + 0.0001;
                            final isStockLow = isCompany && !isReturnItem && reqQty > compStock;
                            final isDanger = isEatingIntoCompanyStock || (!isTransitionPersonalMode && isStockLow);
                            return Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: isDanger
                                    ? Colors.red.shade50
                                    : (isCompany ? Colors.blue.shade50 : Colors.orange.shade50),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: isDanger
                                      ? Colors.red.shade500
                                      : (isCompany ? Colors.blue.shade300 : Colors.orange.shade400),
                                  width: isDanger ? 1.2 : 0.8,
                                ),
                              ),
                              child: Text(
                                isEatingIntoCompanyStock
                                    ? '🚨 สต๊อกบุคคลหมด! (เหลือ ${NumberFormat('#.##').format(persStock)}) กำลังกินสต๊อกบริษัท (${NumberFormat('#.##').format(compStock)})!'
                                    : (isCompany
                                        ? (isTransitionPersonalMode
                                            ? '🏢 มีของบริษัทแยกไว้ ${NumberFormat('#.##').format(compStock)} (🏠 สต๊อกบุคคลเหลือ ${NumberFormat('#.##').format(persStock)})'
                                            : (isStockLow
                                                ? '⚠️ บริษัท (สต๊อกบัญชี ${NumberFormat('#.##').format(compStock)} ไม่พอ!)'
                                                : '🏢 กอง A บริษัท (${NumberFormat('#.##').format(compStock)})'))
                                        : '🏠 สต๊อกบุคคล (${NumberFormat('#.##').format(persStock)})'),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: isDanger
                                      ? Colors.red.shade900
                                      : (isCompany ? Colors.blue.shade800 : Colors.orange.shade900),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      if (widget.item.comment.isNotEmpty)
                        TextSpan(
                          text: ' (${widget.item.comment})',
                          style: const TextStyle(
                              fontWeight: FontWeight.normal,
                              color: Colors.blueAccent,
                              fontSize: 14),
                        ),
                    ],
                  ),
                  softWrap: true,
                ),
              ),
              // 3. Quantity (Editable with +/-)
              Expanded(
                flex: PosCartConstants.flexQty,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Decrement Button
                    SizedBox(
                      width: 30, // Small button width
                      child: IconButton(
                        icon: const Icon(Icons.remove_circle_outline,
                            color: Colors.red),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: _decrementQty,
                        tooltip: isReturnItem ? 'ลดจำนวนคืน' : 'ลดจำนวน',
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Quantity Field
                    Padding(
                      padding: const EdgeInsets.only(
                          top:
                              3.0), // 👈 ปรับตำแหน่งกล่องขึ้น-ลง ตรงนี้ได้เลยครับ (Adjust Y position)
                      child: SizedBox(
                        width: 50, // Slightly reduced width for input to fit
                        height: 35,
                        child: TextField(
                          controller: _qtyCtrl,
                          focusNode: _qtyFocus,
                          textAlign: TextAlign.center,
                          textAlignVertical:
                              TextAlignVertical.center, // ✅ Fix floating text
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            contentPadding: EdgeInsets.zero,
                            border: const OutlineInputBorder(),
                            isDense: true,
                            fillColor: isReturnItem ? Colors.red.shade50 : null,
                            filled: isReturnItem,
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isReturnItem ? Colors.red.shade900 : null,
                          ),
                          onTap: () {
                            // ✅ Auto-select text on click
                            _qtyCtrl.selection = TextSelection(
                                baseOffset: 0,
                                extentOffset: _qtyCtrl.text.length);
                          },
                          onSubmitted: (_) => _submitQty(),
                          onTapOutside: (_) => _qtyFocus.unfocus(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    // Increment Button
                    SizedBox(
                      width: 30, // Small button width
                      child: IconButton(
                        icon: const Icon(Icons.add_circle_outline,
                            color: Colors.green),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: _incrementQty,
                        tooltip: isReturnItem ? 'เพิ่มจำนวนคืน' : 'เพิ่มจำนวน',
                      ),
                    ),
                  ],
                ),
              ),
              // 4. Price (Editable) + Quick Customer Last Price
              Expanded(
                flex: PosCartConstants.flexPrice,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.customerId != null && widget.customerId! > 0)
                        IconButton(
                          icon: const Icon(Icons.history_rounded,
                              size: 18, color: Colors.blueAccent),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: 'เช็คราคาเดิมที่เคยขายลูกค้ารายนี้',
                          onPressed: _showCustomerLastPriceDialog,
                        ),
                      if (widget.customerId != null && widget.customerId! > 0)
                        const SizedBox(width: 4),
                      SizedBox(
                        width: 70,
                        height: 35,
                        child: TextField(
                          controller: _priceCtrl,
                          focusNode: _priceFocus,
                          textAlign: TextAlign.right,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            contentPadding: EdgeInsets.symmetric(horizontal: 4),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                          onTap: () {
                            // ✅ Auto-select text on click
                            _priceCtrl.selection = TextSelection(
                                baseOffset: 0, extentOffset: _priceCtrl.text.length);
                          },
                          onSubmitted: (_) => _submitPrice(),
                          onTapOutside: (_) => _priceFocus.unfocus(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // 4.5 Discount (Editable)
              Expanded(
                flex: PosCartConstants.flexDiscount,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: 55,
                    height: 35,
                    child: TextField(
                      controller: _discountCtrl,
                      focusNode: _discountFocus,
                      textAlign: TextAlign.right,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        contentPadding: EdgeInsets.symmetric(horizontal: 4),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
                      onTap: () {
                        _discountCtrl.selection = TextSelection(
                            baseOffset: 0, extentOffset: _discountCtrl.text.length);
                      },
                      onSubmitted: (_) => _submitDiscount(),
                      onTapOutside: (_) => _discountFocus.unfocus(),
                    ),
                  ),
                ),
              ),
              // 5. Total
              Expanded(
                flex: PosCartConstants.flexTotal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      NumberFormat('#,##0.00')
                          .format(widget.item.total.toDouble()),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: isReturnItem ? Colors.red.shade700 : null,
                      ),
                    ),
                  ],
                ),
              ),
              // 6. Delete
              SizedBox(
                width: PosCartConstants.colAction,
                child: IconButton(
                  icon: const Icon(Icons.close, size: 18, color: Colors.red),
                  onPressed: () => widget.onDelete(widget.index),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
}
