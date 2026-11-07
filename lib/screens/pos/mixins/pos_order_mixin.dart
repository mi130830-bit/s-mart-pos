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

  void _updateDisplay() {
    if (cart.isEmpty && _currentCustomer == null) {
      _hardwareService.showIdle();
    } else {
      _hardwareService.updateCart(grandTotal: grandTotal, items: cart);
    }
  }

  void updateCustomerDisplay({double received = 0.0, double change = 0.0}) {
    _hardwareService.updateCart(
        grandTotal: grandTotal,
        items: cart,
        received: received,
        change: change);
  }

  Future<void> showPaymentQr(double amount) async {
    final globalSettings = SettingsService();
    String qrData = '';

    // Check promptpay_id first, then fallback to bank_account if configured
    String promptPayId = globalSettings.promptPayId.trim();
    if (promptPayId.isEmpty) {
      promptPayId = (globalSettings.getString('bank_account') ?? '').trim();
    }

    if (promptPayId.isNotEmpty) {
      try {
        qrData = PromptPayHelper.generatePayload(promptPayId,
            amount: amount > 0 ? amount : null);
      } catch (e) {
        debugPrint('PromptPay Generate Error: $e');
      }
    }
    await _hardwareService.showQrCode(
        qrData: qrData, amount: amount, total: grandTotal, items: cart);
  }

  void resetDisplay() => _updateDisplay();

  Future<int> saveOrder({
    required List<PaymentRecord> payments,
    required String idempotencyKey,
    DeliveryType deliveryType = DeliveryType.none,
    String? note,
    int? returnReferenceOrderId,
    String billEntity = 'COMPANY',
    bool enforceCompanyStockGuard = false,
    List<OrderItem>? itemsOverride,
    double? totalOverride,
    double? discountOverride,
    double? grandTotalOverride,
    bool clearCartAfterSave = true,
  }) async {
    try {
      final effectiveItems = itemsOverride ?? cart;
      final effectiveTotal = totalOverride ?? total;
      final effectiveDiscount = discountOverride ?? discountAmount;
      final effectiveGrandTotal = grandTotalOverride ?? grandTotal;

      final orderId = await _orderService.processOrder(
        idempotencyKey: idempotencyKey,
        cart: effectiveItems,
        currentCustomer: _currentCustomer,
        payments: payments,
        total: effectiveTotal,
        discountAmount: effectiveDiscount,
        grandTotal: effectiveGrandTotal,
        deliveryType: deliveryType,
        userId: _authUser?.id,
        auditVatMode: _vatType.name,
        auditVatRate: _vatRate,
        note: note,
        returnReferenceOrderId: returnReferenceOrderId,
        pointsUsed: billEntity == 'PERSONAL_OLD' ? 0 : _pointsToRedeem,
        pointRedemptionBase: pointRedemptionBase,
        couponCode: billEntity == 'PERSONAL_OLD' ? null : _appliedCouponCode,
        couponDiscountAmount: billEntity == 'PERSONAL_OLD' ? 0.0 : _couponDiscountAmount,
        sourceOnlineOrderId: billEntity == 'PERSONAL_OLD' ? null : _sourceOnlineOrderId,
        activePromotions: _activePromotions,
        currentTier: currentTier,
        billEntity: billEntity,
        enforceCompanyStockGuard: enforceCompanyStockGuard,
      );

      final currentItems = List<OrderItem>.from(effectiveItems);
      final currentCust = _currentCustomer;
      final currentTotal = effectiveGrandTotal;
      final received = payments.fold(0.0, (sum, p) => sum + p.amount);
      final currentChange = effectiveGrandTotal < 0 ? 0.0 : (received - effectiveGrandTotal).clamp(0.0, double.infinity);
      final paymentMethodStr = payments.map((p) => p.method).join(',');

      _lastOrder = LastOrderInfo(
        orderId: orderId,
        items: currentItems,
        customer: currentCust,
        grandTotal: currentTotal,
        received: received,
        change: currentChange,
        paymentMethod: paymentMethodStr,
        discountAmount: effectiveDiscount,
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
          effectiveGrandTotal,
          received,
          effectiveDiscount,
          vatAmount,
          payments,
          manualNote: note,
        );
      }

      _hardwareService
          .openDrawer()
          .catchError((e) => debugPrint('Drawer Error: $e'));
      _hardwareService.setSuppressDisplay(true);

      if (clearCartAfterSave) {
        await clearCart(returnStock: false);
        _couponDiscountAmount = 0.0;
        _appliedCouponCode = null;
        _pointsToRedeem = 0;

        await _hardwareService.showSuccess(
          received: received,
          change: currentChange,
          total: effectiveGrandTotal,
          items: currentItems,
        );
      }
      return orderId;
    } catch (e) {
      debugPrint('Save Order Delegated Error: $e');
      rethrow;
    }
  }
}
