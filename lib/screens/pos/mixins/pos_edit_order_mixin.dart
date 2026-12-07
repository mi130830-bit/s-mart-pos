part of '../pos_state_manager.dart';

/// Extension สำหรับโหมดแก้ไขบิล UNPAID
/// เพิ่มเข้ามาโดยไม่แตะ Logic การขายปกติเดิม
extension PosEditOrderExtension on PosStateNotifier {
  // ── Internal state getters/setters ────────────────────────────────────────
  bool get isEditing => _editingOrderId != null;
  int? get editingOrderId => _editingOrderId;

  /// โหลดบิล UNPAID เข้าตะกร้า เพื่อเข้าสู่โหมดแก้ไข
  Future<bool> loadOrderForEditing(int orderId) async {
    try {
      final data = await _salesRepo.getOrderForEdit(orderId);
      if (data == null) return false;

      final orderMap = data['order'] as Map<String, dynamic>;
      final itemsRaw = data['items'] as List<Map<String, dynamic>>;

      // โหลดลูกค้าจากบิลเดิม (ล็อกไว้ ไม่ให้เปลี่ยน)
      final custId = int.tryParse(orderMap['customerId']?.toString() ?? '0') ?? 0;
      Customer? customer;
      if (custId > 0) {
        customer = await _custRepo.getCustomerById(custId);
      }

      // แปลงรายการสินค้าเป็น OrderItem
      final List<OrderItem> items = itemsRaw.map((row) {
        final itemCost =
            double.tryParse(row['costPrice']?.toString() ?? '') ?? 0.0;
        final fallbackCost =
            double.tryParse(row['productCostPrice']?.toString() ?? '') ?? 0.0;
        final effectiveCost = itemCost > 0 ? itemCost : fallbackCost;
        return OrderItem(
          productId: int.tryParse(row['productId'].toString()) ?? 0,
          productName: row['productName']?.toString() ?? '',
          quantity: Decimal.parse(row['quantity'].toString()),
          price: Decimal.parse(row['price'].toString()),
          discount: Decimal.parse(row['discount']?.toString() ?? '0'),
          total: Decimal.parse(row['total'].toString()),
          costPrice: Decimal.parse(effectiveCost.toStringAsFixed(4)),
          conversionFactor: double.tryParse(row['conversionFactor']?.toString() ?? '1') ?? 1.0,
        );
      }).toList();

      // ตั้ง editingOrderId ก่อน setCart เพื่อป้องกัน _calculatePromotions() คิดส่วนลดซ้ำกับบิลเดิม
      _editingOrderId = orderId;
      _cartService.setCart(items);
      _currentCustomer = customer;
      _billDiscount = double.tryParse(orderMap['discount']?.toString() ?? '0') ?? 0.0;
      _isPercentDiscount = false;
      _extraBillDiscount = 0.0;
      _editingOldStatus = orderMap['status']?.toString().toUpperCase();
      _editingOldGrandTotal = double.tryParse(orderMap['grandTotal']?.toString() ?? '0') ?? 0.0;
      final wasFullyPaid =
          _editingOldStatus == 'COMPLETED' || _editingOldStatus == 'PAID';
      // บิลที่จ่ายครบใช้ "ยอดบิลเดิม" เป็นฐานโดยตรง ไม่สนยอดธนบัตรหรือเงินทอน.
      // บิลค้างชำระเท่านั้นที่ต้องยึดเงินสุทธิที่รับไว้จริง.
      if (wasFullyPaid) {
        _editingOriginalReceived = _editingOldGrandTotal;
      } else {
        final recordedReceived =
            double.tryParse(orderMap['received']?.toString() ?? '0') ?? 0.0;
        final originalChange =
            double.tryParse(orderMap['changeAmount']?.toString() ?? '0') ??
                0.0;
        _editingOriginalReceived =
            (recordedReceived - originalChange).clamp(0.0, double.infinity);
      }

      _invalidateCalcCache();
      _notify();
      return true;
    } catch (e) {
      debugPrint('❌ [PosEditOrder] Error loading order #$orderId for edit: $e');
      return false;
    }
  }

  /// ออกจากโหมดแก้ไข และล้างตะกร้า
  Future<void> cancelOrderEditing() async {
    _editingOrderId = null;
    _editingOldStatus = null;
    _editingOldGrandTotal = 0.0;
    _editingOriginalReceived = 0.0;
    await clearCart(returnStock: false);
    _currentCustomer = null;
    _billDiscount = 0.0;
    _isPercentDiscount = false;
    _extraBillDiscount = 0.0;
    _invalidateCalcCache();
    _notify();
  }

  /// บันทึกการแก้ไขบิล (เรียกแทน saveOrder เมื่ออยู่ใน editingOrderId mode)
  Future<int> saveOrderAsEdit({required List<PaymentRecord> payments}) async {
    final oid = _editingOrderId;
    if (oid == null) throw Exception('ไม่ได้อยู่ในโหมดแก้ไขบิล');

    await _salesRepo.updateEditedOrder(
      orderId: oid,
      newItems: cart,
      newTotal: total,
      newDiscountAmount: discountAmount,
      newGrandTotal: grandTotal,
      payments: payments,
      userId: _authUser?.id,
    );

    // ✅ อัปเดตรายการใหม่ไปที่ Cloud จัดส่ง (เฉพาะบิลที่ส่งของแล้ว)
    try {
      await _deliveryService.updateDeliveryJobItems(
        orderId: oid,
        items: cart,
        grandTotal: grandTotal,
        oldStatus: _editingOldStatus,
        oldGrandTotal: _editingOldGrandTotal,
        oldReceived: _editingOriginalReceived,
        newOutstanding: (grandTotal - _editingOriginalReceived -
                payments.where((p) => p.method.toUpperCase() != 'CREDIT').fold<double>(0, (sum, p) => sum + p.amount))
            .clamp(0.0, double.infinity),
      );
    } catch (e) {
      debugPrint('❌ [PosEditOrder] Error sync update to delivery job: $e');
    }

    // รีเซ็ต editing state และล้างตะกร้า
    _editingOrderId = null;
    _editingOldStatus = null;
    _editingOldGrandTotal = 0.0;
    _editingOriginalReceived = 0.0;
    final currentItems = List<OrderItem>.from(cart);
    final currentCust = _currentCustomer;
    final currentTotal = grandTotal;

    _lastOrder = LastOrderInfo(
      orderId: oid,
      items: currentItems,
      customer: currentCust,
      grandTotal: currentTotal,
      received: 0,
      change: 0,
      paymentMethod: 'ค้างชำระ',
      discountAmount: discountAmount,
      payments: [],
      orderTime: DateTime.now(),
    );

    await clearCart(returnStock: false);
    _notify();
    return oid;
  }
}
