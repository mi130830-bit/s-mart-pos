part of '../pos_state_manager.dart';

extension PosOrderExtension on PosStateNotifier {
  Future<bool> shouldAutoPrint() async {
    final localSettings = LocalSettingsService();
    final pm = lastPaymentMethod.toUpperCase();
    if (pm.contains('CASH') || pm.contains('TRANSFER') || pm.contains('QR')) {
      return await localSettings.getBool('auto_print_receipt',
          defaultValue: false);
    }
    return await localSettings.getBool('auto_print_delivery_note',
        defaultValue: false);
  }

  String? _maskCustomerDisplayName(Customer? customer) {
    if (customer == null) return null;
    String first = customer.firstName.trim();
    String last = (customer.lastName ?? '').trim();

    if (last.isEmpty && first.contains(' ')) {
      final parts = first.split(RegExp(r'\s+'));
      first = parts.first;
      last = parts.skip(1).join(' ').trim();
    }

    if (first.isEmpty && last.isEmpty) return null;
    if (last.isEmpty) return first;

    final maskedLast = last.length > 3
        ? '${last.substring(0, 3)}xxxx'
        : '${last.substring(0, 1)}xxx';
    return '$first $maskedLast';
  }

  int? _remainingCustomerPoints(Customer? customer) {
    if (customer == null) return null;
    return (customer.currentPoints - _pointsToRedeem).clamp(0, 999999999);
  }

  String buildPromptPayQrPayload(double amount) {
    final globalSettings = SettingsService();
    String promptPayId = globalSettings.promptPayId.trim();
    if (promptPayId.isEmpty) {
      promptPayId = (globalSettings.getString('bank_account') ?? '').trim();
    }
    if (promptPayId.isEmpty) return '';
    try {
      return PromptPayHelper.generatePayload(
        promptPayId,
        amount: amount > 0 ? amount : null,
      );
    } catch (e) {
      debugPrint('PromptPay Generate Error: $e');
      return '';
    }
  }

  void _updateDisplay() {
    if (cart.isEmpty && _currentCustomer == null) {
      _hardwareService.showIdle();
    } else {
      _hardwareService.updateCart(
        grandTotal: grandTotal,
        subTotal: subtotalBeforeDiscount,
        discount: discountAmount,
        items: cart,
        customerName: _maskCustomerDisplayName(_currentCustomer),
        customerPoints: _remainingCustomerPoints(_currentCustomer),
      );
    }
  }

  void updateCustomerDisplay({double received = 0.0, double change = 0.0}) {
    _hardwareService.updateCart(
      grandTotal: grandTotal,
      subTotal: subtotalBeforeDiscount,
      discount: discountAmount,
      items: cart,
      received: received,
      change: change,
      customerName: _maskCustomerDisplayName(_currentCustomer),
      customerPoints: _remainingCustomerPoints(_currentCustomer),
    );
  }

  /// แสดงหน้าสรุปคิดเงินสไตล์ CJ + QR PromptPay เฉพาะบนจอที่ 2 (Customer Display)
  Future<void> showCheckoutOnCustomerDisplay({
    required double qrAmount,
    double received = 0.0,
    double change = 0.0,
  }) async {
    final double dueTotal = paymentDue > 0 ? paymentDue : grandTotal;
    final String qrData = buildPromptPayQrPayload(qrAmount);
    await _hardwareService.showCustomerDisplayCheckout(
      qrData: qrData,
      amount: qrAmount,
      total: dueTotal,
      subTotal: subtotalBeforeDiscount,
      discount: discountAmount,
      received: received,
      change: change,
      customerName: _maskCustomerDisplayName(_currentCustomer),
      customerPoints: _remainingCustomerPoints(_currentCustomer),
      items: cart,
    );
  }

  Future<void> showPaymentQr(double amount) async {
    final double dueTotal = paymentDue > 0 ? paymentDue : grandTotal;
    final String qrData = buildPromptPayQrPayload(amount);
    await _hardwareService.showQrCode(
      qrData: qrData,
      amount: amount,
      total: dueTotal,
      subTotal: subtotalBeforeDiscount,
      discount: discountAmount,
      customerName: _maskCustomerDisplayName(_currentCustomer),
      customerPoints: _remainingCustomerPoints(_currentCustomer),
      items: cart,
    );
  }

  void resetDisplay() => _updateDisplay();

  Future<int> saveOrder({
    required List<PaymentRecord> payments,
    required String idempotencyKey,
    DeliveryType deliveryType = DeliveryType.none,
    String? note,
    int? returnReferenceOrderId,
  }) async {
    try {
      final orderId = await _orderService.processOrder(
        idempotencyKey: idempotencyKey,
        cart: cart,
        currentCustomer: _currentCustomer,
        payments: payments,
        total: total,
        discountAmount: discountAmount,
        grandTotal: grandTotal,
        deliveryType: deliveryType,
        userId: _authUser?.id,
        auditVatMode: _vatType.name,
        auditVatRate: _vatRate,
        note: note,
        returnReferenceOrderId: returnReferenceOrderId,
        pointsUsed: _pointsToRedeem,
        pointRedemptionBase: pointRedemptionBase,
        couponCode: _appliedCouponCode,
        couponDiscountAmount: _couponDiscountAmount,
        sourceOnlineOrderId: _sourceOnlineOrderId,
        activePromotions: _activePromotions,
        appliedPromoDetails: _appliedPromoDetails,
        currentTier: currentTier,
      );

      final currentItems = List<OrderItem>.from(cart);
      final currentCust = _currentCustomer;
      final currentTotal = grandTotal;
      final currentSubTotal = subtotalBeforeDiscount;
      final currentDiscount = discountAmount;
      final remainingPoints = _remainingCustomerPoints(currentCust);
      final maskedCustomerName = _maskCustomerDisplayName(currentCust);
      final received = PaymentTotalsService.received(payments);
      final currentChange =
          PaymentTotalsService.change(grandTotal, received);
      final paymentMethodStr = payments.map((p) => p.method).join(',');

      _lastOrder = LastOrderInfo(
        orderId: orderId,
        items: currentItems,
        customer: currentCust,
        grandTotal: currentTotal,
        received: received,
        change: currentChange,
        paymentMethod: paymentMethodStr,
        discountAmount: discountAmount,
        payments: payments,
        orderTime: DateTime.now(),
      );

      if (deliveryType == DeliveryType.delivery ||
          deliveryType == DeliveryType.pickup) {
        _processDeliveryJobInBackground(
          orderId,
          deliveryType,
          currentCust,
          currentItems,
          grandTotal,
          received,
          discountAmount,
          vatAmount,
          payments,
          manualNote: note,
        );
      }

      _hardwareService
          .openDrawer()
          .catchError((e) => debugPrint('Drawer Error: $e'));
      _hardwareService.setSuppressDisplay(true);

      await clearCart(returnStock: false);
      _couponDiscountAmount = 0.0;
      _appliedCouponCode = null;
      _pointsToRedeem = 0;

      await _hardwareService.showSuccess(
        received: received,
        change: currentChange,
        total: currentTotal,
        subTotal: currentSubTotal,
        discount: currentDiscount,
        customerName: maskedCustomerName,
        customerPoints: remainingPoints,
        items: currentItems,
      );
      return orderId;
    } catch (e) {
      debugPrint('Save Order Delegated Error: $e');
      rethrow;
    }
  }
}
