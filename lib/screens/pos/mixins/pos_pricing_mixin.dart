part of '../pos_state_manager.dart';

extension PosPricingExtension on PosStateNotifier {
  void setVatType(VatType type) {
    _vatType = type;
    _invalidateCalcCache();
    _notify();
  }

  void _invalidateCalcCache() => _calcCache = null;

  PriceCalculationResult get _calcResult {
    return _calcCache ??= _priceCalcService.calculateTotals(
      cart: cart,
      billDiscountVal: _billDiscount,
      isPercentDiscount: _isPercentDiscount,
      promoDiscountVal: _promoDiscount.toDouble(),
      extraDiscountVal: _extraBillDiscount,
      pointDiscountAmount: pointDiscountAmount,
      couponDiscountAmount: _couponDiscountAmount,
      vatType: _vatType,
      customer: _currentCustomer,
      tier: currentTier,
      roundingMode: _roundingMode,
      vatRate: _vatRate,
    );
  }

  double get vatAmount => _calcResult.vatAmount.toDouble();

  double get grandTotal => _calcResult.grandTotal.toDouble();

  /// Amount eligible for point-cap calculation: after normal/promo discounts,
  /// before point redemption and VAT.
  double get pointRedemptionBase => _calcResult.subtotalAfterPromo.toDouble();

  double get discountAmount =>
      _calcResult.billDiscountAmount.toDouble() +
      _calcResult.extraDiscountAmount.toDouble() +
      _promoDiscount.toDouble() +
      pointDiscountAmount +
      _calcResult.couponDiscountAmount.toDouble();

  double get promoDiscount => _promoDiscount.toDouble();

  void applyPointDiscount(int points) {
    if (isSourceCouponLocked) return;
    // Points and a LINE OA coupon are mutually exclusive.
    _couponDiscountAmount = 0.0;
    _appliedCouponCode = null;
    _pointsToRedeem = points;
    _invalidateCalcCache();
    _notify();
  }

  void clearPointDiscount() {
    _pointsToRedeem = 0;
    _invalidateCalcCache();
    _notify();
  }

  void applyCouponDiscount(double amount, String? couponCode) {
    // Points and a LINE OA coupon are mutually exclusive.
    _pointsToRedeem = 0;
    _couponDiscountAmount = amount;
    _appliedCouponCode = couponCode;
    _invalidateCalcCache();
    _notify();
  }

  void clearCouponDiscount() {
    if (isSourceCouponLocked) return;
    _couponDiscountAmount = 0.0;
    _appliedCouponCode = null;
    _invalidateCalcCache();
    _notify();
  }

  void _calculatePromotions() {
    final result = _priceCalcService.calculatePromotions(
      cart,
      _activePromotions,
      dismissedPromoIds: _dismissedPromoIds,
    );
    _promoDiscount = result.discountAmount;
    _appliedPromotion = result.appliedPromotion;

    final promo = result.appliedPromotion;
    if (promo != null &&
        result.freeItems.isNotEmpty &&
        !_declinedFreeGiftPromoIds.contains(promo.id)) {
      final pending = <FreeItemRequest>[];
      for (final req in result.freeItems) {
        double existingFreeQty = 0.0;
        for (final item in cart) {
          if (item.productId == req.productId && item.comment.contains('🎁')) {
            existingFreeQty += item.quantity.toDouble();
          }
        }
        final remaining = req.quantity - existingFreeQty;
        if (remaining > 0.0001) {
          pending.add(FreeItemRequest(
            productId: req.productId,
            quantity: remaining,
          ));
        }
      }
      _pendingFreeItems = pending;
    } else {
      _pendingFreeItems = const [];
    }
  }

  Future<void> acceptPendingFreeItems() async {
    if (_pendingFreeItems.isEmpty) return;
    final toApply = List<FreeItemRequest>.from(_pendingFreeItems);
    _pendingFreeItems = const [];
    await _applyFreeItems(toApply);
    _invalidateCalcCache();
    _notify();
  }

  void declinePendingFreeItems() {
    final promo = _appliedPromotion;
    if (promo != null) {
      _declinedFreeGiftPromoIds.add(promo.id);
    }
    _pendingFreeItems = const [];
    _notify();
  }

  Future<void> dismissCurrentPromotion() async {
    final promo = _appliedPromotion;
    if (promo != null) {
      _dismissedPromoIds.add(promo.id);
    }
    for (int i = cart.length - 1; i >= 0; i--) {
      if (cart[i].comment.contains('🎁')) {
        _cartService.removeItem(i);
      }
    }
    _calculatePromotions();
    _invalidateCalcCache();
    _notify();
  }

  void restoreDismissedPromotions() {
    _dismissedPromoIds.clear();
    _declinedFreeGiftPromoIds.clear();
    _calculatePromotions();
    _invalidateCalcCache();
    _notify();
  }

  Future<void> _applyFreeItems(List<FreeItemRequest> requests) async {
    for (final req in requests) {
      try {
        final product = await _productRepo.getProductById(req.productId);
        if (product == null) continue;
        final existingIdx = cart.indexWhere(
          (item) =>
              item.productId == req.productId && item.comment.contains('🎁'),
        );
        await _cartService.addProduct(
          product: product,
          quantity: Decimal.parse(req.quantity.toString()),
          overridePrice: Decimal.zero,
          overrideUnit: 'ของแถม',
          customer: _currentCustomer,
          tier: currentTier,
        );
        final targetIdx = existingIdx >= 0 ? existingIdx : cart.length - 1;
        if (targetIdx >= 0 && targetIdx < cart.length) {
          _cartService.updateItemComment(
            targetIdx,
            "🎁 แถมฟรี (${_appliedPromotion?.name ?? 'โปรโมชั่น'})",
          );
        }
      } catch (e) {
        debugPrint('⚠️ Free item error: $e');
      }
    }
  }

  void selectCustomer(Customer? customer) {
    _currentCustomer = customer;
    _invalidateCalcCache();
    _cartService.recalculateAllPrices(customer, currentTier);
    _saveCartToPrefs();
    _notify();
  }

  void clearCustomer() {
    _currentCustomer = null;
    _invalidateCalcCache();
    _cartService.recalculateAllPrices(null, null);
    _saveCartToPrefs();
    _notify();
  }

  void setBillDiscount(double value, {bool isPercent = false}) {
    _billDiscount = value;
    _isPercentDiscount = isPercent;
    _invalidateCalcCache();
    _saveCartToPrefs();
    _notify();
  }
}
