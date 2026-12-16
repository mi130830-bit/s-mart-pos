part of 'stock_in_create_page.dart';

extension _StockInCreateHelpers on _StockInCreatePageState {
  Future<void> _loadInitialData() async {
    final s = await _supplierRepo.getAllSuppliers();
    final u = await _unitRepo.getAllUnits();

    if (widget.existingPoId != null) {
      await _loadPoData(widget.existingPoId!);
    }

    if (!mounted) return;
    _applyState(() {
      _suppliers = s;
      _units = u;
    });
    _updateTotals();
  }

  Future<void> _loadPoData(int poId) async {
    try {
      final items = await _stockRepo.getPurchaseOrderItems(poId);
      final header = await _stockRepo.getPurchaseOrderById(poId);

      if (header == null) return;

      if (header.isNotEmpty) {
        _selectedSupplierId = int.tryParse(header['supplierId'].toString());
        _docNoCtrl.text = header['documentNo'] ?? '';
        _supplierInvoiceNoCtrl.text = header['supplierInvoiceNo']?.toString() ?? '';
        _taxInvoiceDate = header['tax_invoice_date'] != null
            ? DateTime.tryParse(header['tax_invoice_date'].toString())
            : null;
        _isDisallowedVat = header['is_disallowed_vat'] == 1 ||
            header['is_disallowed_vat'] == true;
        _poStatus = header['status'] ?? 'NEW';
        _ownerType = (header['owner_type']?.toString() ?? 'PERSONAL_OLD').toUpperCase();
        _vatType = int.tryParse(header['vatType'].toString()) ?? 0;
        _isPaid = (int.tryParse(header['isPaid'].toString()) ?? 0) == 1;
        _creditDays = int.tryParse(header['creditDays']?.toString() ?? '') ?? 0;
        _creditDaysCtrl.text = _creditDays.toString();
        if (header['dueDate'] != null) {
          _dueDate = DateTime.tryParse(header['dueDate'].toString());
        } else {
          _dueDate = null;
        }
        final note = header['note']?.toString() ?? '';
        _isFromAi = note.contains('AI Assistant') || note.contains('เจนนี่');

        // ✅ Batch Load Products (Optimized)
        final List<int> productIds = items
            .map((e) => int.tryParse(e['productId'].toString()) ?? 0)
            .where((id) => id > 0)
            .toList();

        final Map<int, Product> productMap = {};
        if (productIds.isNotEmpty) {
          final products = await _productRepo.getProductsByIds(productIds);
          for (var p in products) {
            productMap[p.id] = p;
          }
        }

        // Load products for items
        for (var item in items) {
          final prodId = int.tryParse(item['productId'].toString()) ?? 0;
          final p = productMap[prodId];

          final double qty = double.tryParse(item['quantity'].toString()) ?? 0;
          final double received =
              double.tryParse(item['receivedQuantity'].toString()) ?? 0;

          final double? savedRetail =
              double.tryParse(item['retailPrice']?.toString() ?? '');
          final double? savedTotal =
              double.tryParse(item['total']?.toString() ?? '');

          final poItemId = int.tryParse(item['id']?.toString() ?? '');
          if (p != null) {
            final effectiveProduct = (savedRetail != null && savedRetail > 0)
                ? p.copyWith(retailPrice: savedRetail)
                : p;
            final newItem = StockInItem(
              poItemId: poItemId,
              product: effectiveProduct,
              quantity: qty,
              costPrice: double.tryParse(item['costPrice'].toString()) ?? 0,
              vatType: effectiveProduct.vatType,
              receivedQuantity: received,
              total: savedTotal,
            );
            _stockInItems.add(newItem);
            _itemControllers[p.id] = _createControllersForItem(newItem);
          } else {
            final dummyProduct = Product(
              id: prodId,
              name: 'สินค้าที่ถูกลบ (ID: ${item['productId']})',
              barcode: '',
              productType: 0,
              costPrice: 0,
              retailPrice: savedRetail ?? 0,
              stockQuantity: 0,
              points: 0,
              trackStock: false,
            );
            final newItem = StockInItem(
              poItemId: poItemId,
              product: dummyProduct,
              quantity: qty,
              costPrice: double.tryParse(item['costPrice'].toString()) ?? 0,
              vatType: 0,
              receivedQuantity: received,
              total: savedTotal,
            );
            _stockInItems.add(newItem);
            _itemControllers[dummyProduct.id] =
                _createControllersForItem(newItem);
          }
        }
      }
    } catch (e, stack) {
      debugPrint('Error loading PO Data: $e\n$stack');
    }
  }

  Future<void> _addProductToStockIn() async {
    if (!mounted) return;

    final List<Product>? pickedList = await showDialog<List<Product>>(
      context: context,
      builder: (context) => ProductMultiSelectionDialog(
        initialSelectedIds: [],
        repo: _productRepo,
      ),
    );

    if (pickedList != null && pickedList.isNotEmpty) {
      _addOrIncrementProducts(pickedList);
    }
  }

  Future<void> _createNewProduct() async {
    final Product? newProduct = await showDialog<Product>(
      context: context,
      barrierDismissible: false,
      builder: (context) => ProductFormDialog(
        repo: _productRepo,
        disableStockInput: true,
      ),
    );

    if (newProduct != null && mounted) {
      _addOrIncrementProducts([newProduct]);
    }
  }

  /// Adds scanned, manually selected, and newly created products consistently.
  void _addOrIncrementProducts(Iterable<Product> products) {
    if (!mounted) return;
    _applyState(() {
      for (final product in products) {
        final existingIndex = _stockInItems.indexWhere(
          (item) => item.product.id == product.id,
        );
        if (existingIndex >= 0) {
          final item = _stockInItems[existingIndex];
          if (_poStatus == 'PARTIAL' &&
              item.receivedQuantity > 0.000001 &&
              item.receivedQuantity + 0.000001 >= item.quantity) {
            AlertService.show(
              context: context,
              message: '"${product.name}" รับครบแล้วในบิลนี้',
              type: 'warning',
            );
            continue;
          }
          item.quantity += 1;
          item.total = double.parse((item.quantity * item.costPrice).toStringAsFixed(2));
          _itemControllers[product.id]?['qty']?.text =
              _formatNumber(item.quantity);
          _itemControllers[product.id]?['total']?.text =
              _formatTotal(item.total);
        } else {
          final newItem = StockInItem(
            product: product,
            quantity: 1,
            costPrice: product.costPrice,
            vatType: product.vatType,
            total: product.costPrice,
          );
          _stockInItems.add(newItem);
          _itemControllers[product.id] = _createControllersForItem(newItem);
        }
      }
    });
    _updateTotals();
  }

  void _onBarcodeChanged(String _) {
    if (_ignoreBarcodeChange) return;
    _barcodeRequestId++;
    _scheduleBarcodeLookup();
  }

  void _scheduleBarcodeLookup() {
    _barcodeDebounce?.cancel();
    _barcodeDebounce = Timer(const Duration(milliseconds: 350), () {
      _handleBarcodeScan();
    });
  }

  void _submitBarcodeLookup() {
    _barcodeDebounce?.cancel();
    _barcodeRequestId++;
    _handleBarcodeScan();
  }

  Future<Product?> _resolveBarcodeProduct(String barcode) async {
    final primaryMatches = await _productRepo.getProductsByBarcodes([barcode]);
    for (final product in primaryMatches) {
      if (product.barcode == barcode) return product;
    }

    final unitBarcode = await _productRepo.findProductBarcode(barcode);
    if (unitBarcode == null) return null;
    final productId = int.tryParse(unitBarcode['productId'].toString());
    return productId == null ? null : _productRepo.getProductById(productId);
  }

  void _clearAndRefocusBarcodeInput() {
    _ignoreBarcodeChange = true;
    _barcodeCtrl.clear();
    _ignoreBarcodeChange = false;
    _barcodeFocusNode.requestFocus();
  }

  Future<void> _handleBarcodeScan() async {
    final barcode = BarcodeUtils.fixThaiInput(_barcodeCtrl.text.trim());
    if (barcode.isEmpty) return;

    if (_isBarcodeLookupInProgress) {
      _hasPendingBarcode = true;
      return;
    }

    final requestId = _barcodeRequestId;
    _applyState(() => _isBarcodeLookupInProgress = true);
    try {
      final product = await _resolveBarcodeProduct(barcode);
      if (!mounted || requestId != _barcodeRequestId) return;

      if (product == null) {
        AlertService.show(
          context: context,
          message: 'ไม่พบสินค้าสำหรับบาร์โค้ด $barcode',
          type: 'warning',
        );
        _barcodeFocusNode.requestFocus();
        return;
      }

      _addOrIncrementProducts([product]);
      _clearAndRefocusBarcodeInput();
    } catch (error, stackTrace) {
      debugPrint('Stock-in barcode lookup failed: $error\n$stackTrace');
      if (mounted && requestId == _barcodeRequestId) {
        AlertService.show(
          context: context,
          message: 'ค้นหาบาร์โค้ดไม่สำเร็จ กรุณาลองใหม่',
          type: 'error',
        );
        _barcodeFocusNode.requestFocus();
      }
    } finally {
      if (mounted) {
        _applyState(() => _isBarcodeLookupInProgress = false);
      } else {
        _isBarcodeLookupInProgress = false;
      }

      final hasPendingBarcode = _hasPendingBarcode;
      _hasPendingBarcode = false;
      if (mounted && hasPendingBarcode) {
        unawaited(_handleBarcodeScan());
      }
    }
  }

  Future<void> _editProductDetail(StockInItem item) async {
    final Product? updatedProduct = await showDialog<Product>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          ProductFormDialog(repo: _productRepo, product: item.product),
    );

    if (updatedProduct != null && mounted) {
      _applyState(() {
        final oldId = item.product.id;
        final newId = updatedProduct.id;

        for (var i = 0; i < _stockInItems.length; i++) {
          if (_stockInItems[i].product.id == oldId) {
            final oldItem = _stockInItems[i];
            final updatedCost = updatedProduct.costPrice > 0
                ? updatedProduct.costPrice
                : oldItem.costPrice;
            final updatedTotal = double.parse((oldItem.quantity * updatedCost).toStringAsFixed(2));
            _stockInItems[i] = StockInItem(
              product: updatedProduct,
              quantity: oldItem.quantity,
              costPrice: updatedCost,
              vatType: updatedProduct.vatType,
              receivedQuantity: oldItem.receivedQuantity,
              total: updatedTotal,
            );
            if (oldId != newId) {
              final controllers = _itemControllers.remove(oldId);
              if (controllers != null) {
                _itemControllers[newId] = controllers;
              }
            }
            final ctrls = _itemControllers[newId];
            if (ctrls != null) {
              ctrls['retail']?.text = _formatNumber(updatedProduct.retailPrice);
              ctrls['cost']?.text = _formatNumber(updatedCost);
              ctrls['total']?.text = _formatTotal(_stockInItems[i].total);
            }
          }
        }
      });
      _updateTotals();
    }
  }

  Future<bool> _checkAndHandleMissingBarcodes(
      {List<StockInItem>? specificItems}) async {
    final itemsToCheck = specificItems ?? _stockInItems;
    final missing = itemsToCheck
        .where((i) => (i.product.barcode ?? '').trim().isEmpty)
        .toList();

    if (missing.isEmpty) return true;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.qr_code_scanner, color: Colors.orange, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'พบสินค้ายังไม่มีบาร์โค้ด (${missing.length} รายการ)',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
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
              Text(
                'มีสินค้า ${missing.length} รายการที่ยังไม่ได้ระบุบาร์โค้ด หากต้องการรับเข้าทันที ระบบสามารถสร้างบาร์โค้ดอัตโนมัติ (8 หลัก) ให้ได้ครับ:',
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: missing.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final item = missing[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 6, horizontal: 4),
                        child: Row(
                          children: [
                            Text('${i + 1}. ',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.grey)),
                            Expanded(
                              child: Text(
                                item.product.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.orange.shade100,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'ไม่มีบาร์โค้ด',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.orange.shade900,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '• เลือก "สร้างบาร์โค้ดอัตโนมัติ & รับเข้า": เพื่อให้ระบบสร้างบาร์โค้ดและดำเนินการรับเข้าสินค้าทันที\n'
                '• เลือก "กลับไปใส่บาร์โค้ด": เพื่อกลับไปสแกนหรือพิมพ์บาร์โค้ดด้วยตนเอง',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('กลับไปใส่บาร์โค้ด'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: const Text('สร้างบาร์โค้ดอัตโนมัติ & รับเข้า'),
          ),
        ],
      ),
    );

    if (result != true) return false;

    // User chose to auto-generate barcodes!
    _applyState(() => _isLoading = true);
    try {
      for (final item in missing) {
        final autoBarcode = await _productRepo.generateUniqueBarcode();
        final updatedProduct = item.product.copyWith(barcode: autoBarcode);
        await _productRepo.saveProduct(updatedProduct);
        item.product = updatedProduct;
      }
      _applyState(() {});
      return true;
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาดในการสร้างบาร์โค้ดอัตโนมัติ: $e',
          type: 'error',
        );
      }
      return false;
    } finally {
      if (mounted) _applyState(() => _isLoading = false);
    }
  }

}
