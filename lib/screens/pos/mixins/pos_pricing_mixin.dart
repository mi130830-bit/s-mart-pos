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

  Future<void> reloadPromotions() async {
    try {
      _activePromotions = await _promoRepo.getAllPromotions(activeOnly: true);
      _calculatePromotions();
      _invalidateCalcCache();
      _notify();
    } catch (e) {
      debugPrint('⚠️ Error reloading promotions: $e');
    }
  }

  void applyPointDiscount(int points) {
    if (isSourceCouponLocked) return;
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
    // ในโหมดแก้ไขบิลเก่า ส่วนลดโปรโมชันเดิมถูกรวมอยู่ใน _billDiscount แล้ว ห้ามคำนวณซ้ำ
    if (_editingOrderId != null) {
      _promoDiscount = Decimal.zero;
      _appliedPromotion = null;
      _appliedPromotions = const [];
      _appliedPromoDetails = const [];
      _pendingFreeItems = const [];
      return;
    }

    final result = _priceCalcService.calculatePromotions(
      cart,
      _activePromotions,
      dismissedPromoIds: _dismissedPromoIds,
      declinedFreeGiftPromoIds: _declinedFreeGiftPromoIds,
      customer: _currentCustomer,
    );
    _promoDiscount = result.discountAmount;
    _appliedPromotion = result.appliedPromotion;
    _appliedPromotions = result.appliedPromotions;
    _appliedPromoDetails = result.appliedDetails;
    _pendingFreeItems = result.freeItems;
  }

  /// Adds one free-gift item using CJ Type-A flow (regular item in cart -> promotion engine deducts full price).
  /// Returns an error string if stock is insufficient or product is missing, otherwise null.
  Future<String?> addFreeGiftProductToCart(
    int productId, {
    double quantity = 1.0,
  }) async {
    try {
      final product = await _productRepo.getProductById(productId);
      if (product == null) {
        return 'ไม่พบสินค้าของแถมรหัส #$productId ในระบบ';
      }
      await addProductToCart(product, quantity: quantity);
      _calculatePromotions();
      _invalidateCalcCache();
      _notify();
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  Future<String?> acceptPendingFreeItems() async {
    if (_pendingFreeItems.isEmpty) return null;
    final toApply = List<FreeItemRequest>.from(_pendingFreeItems);
    for (final req in toApply) {
      final err = await addFreeGiftProductToCart(
        req.productId,
        quantity: req.quantity,
      );
      if (err != null) return err;
    }
    return null;
  }

  void declinePendingFreeItems() {
    for (final req in _pendingFreeItems) {
      if (req.promotion != null) {
        _declinedFreeGiftPromoIds.add(req.promotion!.id);
      }
    }
    if (_appliedPromotion != null &&
        _pendingFreeItems.any((r) => r.promotion == null)) {
      _declinedFreeGiftPromoIds.add(_appliedPromotion!.id);
    }
    _calculatePromotions();
    _invalidateCalcCache();
    _notify();
  }

  Future<void> dismissCurrentPromotion() async {
    for (final promo in _appliedPromotions) {
      _dismissedPromoIds.add(promo.id);
    }
    if (_appliedPromotion != null) {
      _dismissedPromoIds.add(_appliedPromotion!.id);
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

  void selectCustomer(Customer? customer) {
    _currentCustomer = customer;
    _invalidateCalcCache();
    _cartService.recalculateAllPrices(customer, currentTier);
    _calculatePromotions();
    _saveCartToPrefs();
    _notify();
  }

  void clearCustomer() {
    _currentCustomer = null;
    _invalidateCalcCache();
    _cartService.recalculateAllPrices(null, null);
    _calculatePromotions();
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
