part of '../pos_state_manager.dart';

extension PosCartExtension on PosStateNotifier {
  Future<void> addProductToCart(Product product,
      {double quantity = 1.0,
      double? overridePrice,
      String? overrideUnit,
      double? overrideConversionFactor,
      bool isPreOrder = false,
      DateTime? promisedDate,
      String? preOrderNote}) async {
    _hardwareService.setSuppressDisplay(false);
    Product freshProduct = product;
    if (product.id > 0 && product.trackStock) {
      try {
        final fetched = await _productRepo.getProductById(product.id);
        if (fetched != null) freshProduct = fetched;
      } catch (e, stackTrace) {
        LoggerService.error('PosCart',
            'Could not re-fetch stock for ${product.name}', e, stackTrace);
      }
    }
    await _cartService.addProduct(
        product: freshProduct,
        quantity: Decimal.parse(quantity.toString()),
        overridePrice: overridePrice != null
            ? Decimal.parse(overridePrice.toString())
            : null,
        overrideUnit: overrideUnit,
        overrideConversionFactor: overrideConversionFactor,
        customer: _currentCustomer,
        tier: currentTier,
        isPreOrder: isPreOrder,
        promisedDate: promisedDate,
        preOrderNote: preOrderNote);
  }

  Future<void> removeItem(int index) async => _cartService.removeItem(index);

  void addReturnItem(OrderItem returnItem) => _cartService.addReturnItem(returnItem);

  void addReturnItems(List<OrderItem> returnItems) =>
      _cartService.addReturnItems(returnItems);

  void replaceWithReturnItem(int index, OrderItem returnItem) =>
      _cartService.replaceWithReturnItem(index, returnItem);

  Future<void> updateItemPrice(int index, Decimal newPrice) async =>
      _cartService.updateItemPrice(index, newPrice);

  Future<void> updateItemQuantity(int index, Decimal newQuantity) async =>
      await _cartService.updateItemQuantity(
          index, newQuantity, _currentCustomer, currentTier);

  void updateItemDiscount(int index, double discountVal,
      {bool isPercent = false}) {
    _cartService.updateItemDiscount(
        index, Decimal.parse(discountVal.toString()),
        isPercent: isPercent);
  }

  void updateItemComment(int index, String comment) =>
      _cartService.updateItemComment(index, comment);

  void setItemPreOrder(
    int index, {
    required bool isPreOrder,
    DateTime? promisedDate,
    String? extraNote,
  }) =>
      _cartService.setItemPreOrder(
        index,
        isPreOrder: isPreOrder,
        promisedDate: promisedDate,
        extraNote: extraNote,
      );

  Future<void> clearCart({bool returnStock = false}) async {
    _currentCustomer = null;
    _billDiscount = 0.0;
    _isPercentDiscount = false;
    _promoDiscount = Decimal.zero;
    _appliedPromotion = null;
    _appliedPromotions = const [];
    _appliedPromoDetails = const [];
    _pendingFreeItems = const [];
    _dismissedPromoIds.clear();
    _declinedFreeGiftPromoIds.clear();
    _pointsToRedeem = 0;
    _couponDiscountAmount = 0.0;
    _appliedCouponCode = null;
    _sourceOnlineOrderId = null;
    _sourceReservedCouponCode = null;
    _cartService.clearCart();
    _invalidateCalcCache();
    _notify();
  }

  Future<ScanResult> handleBarcode(String barcode,
      {double quantity = 1.0}) async {
    if (barcode.isEmpty) {
      return ScanResult(status: ScanStatus.error, message: 'Barcode is empty');
    }
    final normalized = BarcodeUtils.fixThaiInput(barcode.trim());
    try {
      // 1. First: Try exact primary barcode match directly from database/cache
      Product? exactMatch = await _productRepo.getProductByExactBarcode(normalized);

      // 2. Second: If not found in primary barcode, try product_barcode (unit/package barcodes)
      if (exactMatch == null) {
        final match = await _productRepo.findProductBarcode(normalized);
        if (match != null) {
          try {
            final pId = match['productId'] as int;
            final baseProduct = await _productRepo.getProductById(pId);
            if (baseProduct != null) {
              final price = double.tryParse(match['price'].toString()) ?? 0.0;
              final unit = match['unitName'].toString();
              final factor =
                  double.tryParse(match['quantity'].toString()) ?? 1.0;
              await addProductToCart(baseProduct,
                  quantity: quantity,
                  overridePrice: price,
                  overrideUnit: unit,
                  overrideConversionFactor: factor);
              return ScanResult(
                  status: ScanStatus.success, product: baseProduct);
            }
          } catch (_) {}
        }
      }

      if (exactMatch != null) {
        if (isWeighingProduct(exactMatch)) {
          return ScanResult(
              status: ScanStatus.requiresWeight, product: exactMatch);
        }
        await addProductToCart(exactMatch, quantity: quantity);
        return ScanResult(status: ScanStatus.success, product: exactMatch);
      }

      // 3. Fallback: Cashier might have typed a search term (e.g. product name or partial code)
      final matches = await _productRepo.getProductsPaginated(1, 10,
          searchTerm: normalized);
      if (matches.length == 1) {
        final single = matches.first;
        if (isWeighingProduct(single)) {
          return ScanResult(status: ScanStatus.requiresWeight, product: single);
        }
        await addProductToCart(single, quantity: quantity);
        return ScanResult(status: ScanStatus.success, product: single);
      } else if (matches.length > 1) {
        return ScanResult(status: ScanStatus.multipleMatches, matches: matches);
      }

      return ScanResult(status: ScanStatus.notFound);
    } catch (e) {
      debugPrint('Scan Error: $e');
      return ScanResult(status: ScanStatus.error, message: e.toString());
    }
  }

  Future<List<Product>> searchProducts(String term) async =>
      await _productRepo.getProductsPaginated(1, 50, searchTerm: term);

  Future<int> createNewProduct(Product product) async =>
      await _productRepo.saveProduct(product);

  Future<void> addQuickSaleItem(
      {required String name,
      required double price,
      double quantity = 1.0}) async {
    final tempProduct = Product(
        id: -999,
        name: name,
        barcode: '',
        retailPrice: price,
        costPrice: 0,
        productType: 0,
        stockQuantity: 0,
        trackStock: false,
        points: 0);
    await addProductToCart(tempProduct, quantity: quantity);
  }

  bool isWeighingProduct(Product product) => false;
}
