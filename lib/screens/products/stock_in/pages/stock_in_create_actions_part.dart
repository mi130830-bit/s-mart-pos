part of 'stock_in_create_page.dart';

extension _StockInCreateActions on _StockInCreatePageState {
  List<Map<String, dynamic>> _buildItemsPayload() => _stockInItems
      .map((item) => {
            'poItemId': item.poItemId,
            'productId': item.product.id,
            'productName': item.product.name,
            'quantity': item.quantity,
            'costPrice': item.costPrice,
            'retailPrice': item.product.retailPrice,
            'total': item.total,
          })
      .toList();

  Future<String> _savePartialPendingItems(
      List<Map<String, dynamic>> itemsMap) =>
      _stockRepo.updatePartialPurchaseOrderPendingItems(
        poId: widget.existingPoId!,
        supplierId: _selectedSupplierId,
        totalAmount: _totalCost,
        items: itemsMap,
        documentNo: _docNoCtrl.text,
        vatType: _vatType,
        isPaid: _isPaid,
        creditDays: _creditDays,
        dueDate: _dueDate,
        ownerType: _ownerType,
        supplierInvoiceNo: _supplierInvoiceNoCtrl.text,
        taxInvoiceDate: _taxInvoiceDate,
        clearTaxInvoiceDate: _taxInvoiceDate == null,
        vatBaseAmount: _poVatBaseAmount,
        vatAmount: _poVatAmount,
        isDisallowedVat: _isDisallowedVat,
      );

  void _processAction(String targetStatus) async {
    if (_stockInItems.isEmpty) return;

    if (_selectedSupplierId == null || _selectedSupplierId == 0) {
      AlertService.show(
        context: context,
        message: 'กรุณาเลือกผู้ขายก่อน',
        type: 'warning',
      );
      return;
    }

    for (final item in _stockInItems) {
      if (_poStatus == 'PARTIAL' &&
          item.receivedQuantity > 0.000001 &&
          item.quantity + 0.000001 < item.receivedQuantity) {
        AlertService.show(
          context: context,
          message:
              'จำนวนสั่งของ "${item.product.name}" ต้องไม่น้อยกว่าที่รับแล้ว (${item.receivedQuantity})',
          type: 'warning',
        );
        return;
      }
    }

    if (targetStatus == 'RECEIVED') {
      final barcodeOk = await _checkAndHandleMissingBarcodes();
      if (!barcodeOk || !mounted) return;
    }

    final pendingItems = _stockInItems.where((i) => i.product.id <= 0).toList();
    if (pendingItems.isNotEmpty) {
      _applyState(() => _isLoading = true);

      try {
        for (var item in pendingItems) {
          final oldId = item.product.id;
          int newId = await _productRepo.saveProduct(item.product);
          if (newId > 0) {
            _applyState(() {
              item.product = item.product.copyWith(id: newId);
              if (oldId != newId) {
                final controllers = _itemControllers.remove(oldId);
                if (controllers != null) {
                  _itemControllers[newId] = controllers;
                }
              }
            });
          } else {
            throw Exception(
                'ไม่สามารถบันทึกสินค้า "${item.product.name}" ลงฐานข้อมูลได้');
          }
        }
        if (mounted) _applyState(() => _isLoading = false);
      } catch (e) {
        if (mounted) {
          _applyState(() => _isLoading = false);
          AlertService.show(
            context: context,
            message: 'Error saving new products: $e',
            type: 'error',
          );
        }
        return;
      }
    }

    if (widget.existingPoId != null &&
        (_poStatus == 'ORDERED' ||
            _poStatus == 'PARTIAL' ||
            _poStatus == 'DRAFT') &&
        targetStatus == 'RECEIVED') {
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('ยืนยันการรับสินค้า'),
          content: const Text('เลือกรูปแบบการรับสินค้า:\n\n'
              '• รับทั้งหมด: รับสินค้าครบทุกรายการตามใบสั่งซื้อ\n'
              '• รับบางส่วน: เลือกรับเฉพาะรายการที่มาถึง (รายการที่เหลือจะค้างอยู่ใน PO เดิม)'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'CANCEL'),
              child: const Text('ยกเลิก', style: TextStyle(color: Colors.grey)),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'PARTIAL'),
              child: const Text('รับบางส่วน'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, 'FULL'),
              child: const Text('รับทั้งหมด'),
            ),
          ],
        ),
      );

      if (choice == 'CANCEL' || choice == null) return;
      if (choice == 'PARTIAL') {
        await _handlePartialReceive();
        return;
      }
      if (choice == 'FULL') {
        await _handleFullReceive();
        return;
      }
    }

    if (!mounted) return;

    final bool isEditingReceived =
        widget.existingPoId != null && _poStatus == 'RECEIVED';
    final bool isEditingPartialOnly = widget.existingPoId != null &&
        _poStatus == 'PARTIAL' &&
        targetStatus == 'ORDERED';
    final bool partialBecomesCompleted = isEditingPartialOnly &&
        _stockInItems
            .any((i) => i.receivedQuantity > 0.000001) &&
        _stockInItems
            .every((i) => i.receivedQuantity + 0.000001 >= i.quantity);

    final bool? confirm = await ConfirmDialog.show(
      context,
      title: targetStatus == 'RECEIVED'
          ? (isEditingReceived
              ? 'ยืนยันการแก้ไขข้อมูลรับเข้า?'
              : 'ยืนยันการรับเข้าสินค้า?')
          : (isEditingPartialOnly
              ? 'บันทึกการแก้ไขรายการค้างรับ?'
              : 'บันทึกใบสั่งซื้อ?'),
      content: targetStatus == 'RECEIVED'
          ? (isEditingReceived
              ? 'ระบบจะทำการหักลบยอดเดิมออกทั้งหมด และบันทึกยอดใหม่เข้าไปแทน\n(สต็อกจะถูกปรับให้ตรงกับยอดใหม่)'
              : 'สินค้าจะถูกเพิ่มเข้าสต็อกทันทีและราคาทุนจะถูกอัปเดต')
          : (partialBecomesCompleted
              ? 'ไม่มีรายการค้างรับเหลือแล้ว ระบบจะปิดบิลนี้เป็นเสร็จสิ้น (RECEIVED) โดยไม่กระทบสต็อกที่รับไปแล้ว'
              : (isEditingPartialOnly
                  ? 'ระบบจะบันทึกเฉพาะรายการที่ยังไม่รับและหัวบิล โดยไม่กระทบสต็อกที่รับเข้าแล้ว'
                  : 'บันทึกเป็นใบสั่งซื้อ (ยังไม่เข้าสต็อก)')),
      confirmText: 'ยืนยัน',
      cancelText: 'ยกเลิก',
    );

    if (confirm != true) return;
    if (!mounted) return;

    _applyState(() => _isLoading = true);

    try {
      _calculateTotals();
      final itemsMap = _buildItemsPayload();

      String resultStatus = targetStatus;
      if (widget.existingPoId != null && isEditingPartialOnly) {
        resultStatus = await _savePartialPendingItems(itemsMap);
      } else if (widget.existingPoId != null) {
        await _stockRepo.updatePurchaseOrder(
          poId: widget.existingPoId!,
          supplierId: _selectedSupplierId,
          totalAmount: _totalCost,
          items: itemsMap,
          documentNo: _docNoCtrl.text,
          status: targetStatus,
          vatType: _vatType,
          isPaid: _isPaid,
          creditDays: _creditDays,
          dueDate: _dueDate,
          ownerType: _ownerType,
          supplierInvoiceNo: _supplierInvoiceNoCtrl.text,
          taxInvoiceDate: _taxInvoiceDate,
          clearTaxInvoiceDate: _taxInvoiceDate == null,
          vatBaseAmount: _poVatBaseAmount,
          vatAmount: _poVatAmount,
          isDisallowedVat: _isDisallowedVat,
        );
      } else {
        final poId = await _stockRepo.createPurchaseOrder(
          idempotencyKey: _purchaseOrderIdempotencyKey,
          supplierId: _selectedSupplierId!,
          totalAmount: _totalCost,
          items: itemsMap,
          documentNo: _docNoCtrl.text,
          status: targetStatus == 'RECEIVED' ? 'ORDERED' : targetStatus,
          vatType: _vatType,
          isPaid: _isPaid,
          creditDays: _creditDays,
          dueDate: _dueDate,
          ownerType: _ownerType,
          supplierInvoiceNo: _supplierInvoiceNoCtrl.text,
          taxInvoiceDate: _taxInvoiceDate,
          vatBaseAmount: _poVatBaseAmount,
          vatAmount: _poVatAmount,
          isDisallowedVat: _isDisallowedVat,
        );
        if (targetStatus == 'RECEIVED') {
          _newReceiptOperationKey ??= const Uuid().v4();
          await _stockRepo.receiveRemainingPurchaseOrder(
            poId: poId,
            operationKey: _newReceiptOperationKey!,
          );
          _newReceiptOperationKey = null;
        }
      }

      final resolvedShortages = await _resolveShortagesAndPromptSimilar(
        _stockInItems
            .map((e) => (productId: e.product.id, name: e.product.name))
            .toList(),
      );

      if (mounted) {
        _applyState(() => _isLoading = false);
        final shortageNotice = resolvedShortages.isNotEmpty
            ? '\n(ออโต้ตัดของขาดให้แล้ว ${resolvedShortages.length} รายการ: ${resolvedShortages.join(', ')})'
            : '';
        AlertService.show(
          context: context,
          message:
              'บันทึก ${targetStatus == 'ORDERED' ? 'ใบสั่งซื้อ' : 'รับสินค้า'} เรียบร้อยแล้ว$shortageNotice',
          type: 'success',
        );
        Navigator.pop(context, resultStatus);
      }
    } catch (e) {
      if (mounted) {
        _applyState(() => _isLoading = false);
        AlertService.show(
          context: context,
          message: 'Error: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _handleFullReceive() async {
    if (widget.existingPoId == null || !mounted) return;
    final barcodeOk = await _checkAndHandleMissingBarcodes();
    if (!barcodeOk || !mounted) return;
    final bool? confirm = await ConfirmDialog.show(
      context,
      title: 'ยืนยันการรับสินค้าคงเหลือทั้งหมด?',
      content: 'ระบบจะรับเข้าเฉพาะจำนวนที่ยังค้างอยู่ในใบสั่งซื้อนี้ '
          'โดยไม่ย้อนหรือลบสต็อกที่รับไปแล้ว',
      confirmText: 'รับสินค้าคงเหลือ',
      cancelText: 'ยกเลิก',
    );
    if (confirm != true || !mounted) return;
    _applyState(() => _isLoading = true);
    try {
      _calculateTotals();
      final itemsMap = _buildItemsPayload();

      final bool hasPartialReceipts = _poStatus == 'PARTIAL' ||
          _stockInItems.any((i) => i.receivedQuantity > 0);
      if (hasPartialReceipts) {
        final nextStatus = await _savePartialPendingItems(itemsMap);
        if (nextStatus == 'RECEIVED') {
          if (!mounted) return;
          _applyState(() => _isLoading = false);
          AlertService.show(
            context: context,
            message: '✅ บันทึกและปิดบิลเรียบร้อยแล้ว (ไม่มีรายการค้างรับเหลือ)',
            type: 'success',
          );
          Navigator.of(context).pop('RECEIVED');
          return;
        }
      } else {
        await _stockRepo.updatePurchaseOrder(
          poId: widget.existingPoId!,
          supplierId: _selectedSupplierId,
          totalAmount: _totalCost,
          items: itemsMap,
          documentNo: _docNoCtrl.text,
          status: 'ORDERED',
          vatType: _vatType,
          isPaid: _isPaid,
          creditDays: _creditDays,
          dueDate: _dueDate,
          ownerType: _ownerType,
          supplierInvoiceNo: _supplierInvoiceNoCtrl.text,
          taxInvoiceDate: _taxInvoiceDate,
          clearTaxInvoiceDate: _taxInvoiceDate == null,
          vatBaseAmount: _poVatBaseAmount,
          vatAmount: _poVatAmount,
          isDisallowedVat: _isDisallowedVat,
        );
      }

      _fullReceiptOperationKey ??= const Uuid().v4();
      await _stockRepo.receiveRemainingPurchaseOrder(
        poId: widget.existingPoId!,
        operationKey: _fullReceiptOperationKey!,
      );
      _fullReceiptOperationKey = null;

      final resolvedShortages = await _resolveShortagesAndPromptSimilar(
        _stockInItems
            .map((e) => (productId: e.product.id, name: e.product.name))
            .toList(),
      );

      if (!mounted) return;
      _applyState(() => _isLoading = false);
      final shortageNotice = resolvedShortages.isNotEmpty
          ? '\n(ออโต้ตัดของขาดให้แล้ว ${resolvedShortages.length} รายการ: ${resolvedShortages.join(', ')})'
          : '';
      AlertService.show(
        context: context,
        message: '✅ รับสินค้าคงเหลือเข้าสต็อกเรียบร้อยแล้ว$shortageNotice',
        type: 'success',
      );
      Navigator.of(context).pop('RECEIVED');
    } catch (e) {
      if (!mounted) return;
      _applyState(() => _isLoading = false);
      AlertService.show(
          context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
    }
  }

  Future<void> _handlePartialReceive() async {
    _calculateTotals();

    final List<Map<String, dynamic>>? selectedItems =
        await showDialog<List<Map<String, dynamic>>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PartialReceiveDialog(items: _stockInItems),
    );

    if (selectedItems == null || selectedItems.isEmpty) return;
    if (!mounted) return;

    final selectedProductIds = selectedItems
        .map((e) => int.tryParse(e['productId'].toString()) ?? 0)
        .toSet();
    final itemsToReceive = _stockInItems
        .where((i) => selectedProductIds.contains(i.product.id))
        .toList();
    final barcodeOk =
        await _checkAndHandleMissingBarcodes(specificItems: itemsToReceive);
    if (!barcodeOk || !mounted) return;

    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    _applyState(() => _isLoading = true);

    try {
      final itemsMap = _buildItemsPayload();
      final bool hasPartialReceipts = _poStatus == 'PARTIAL' ||
          _stockInItems.any((i) => i.receivedQuantity > 0);
      if (hasPartialReceipts) {
        final nextStatus = await _savePartialPendingItems(itemsMap);
        if (nextStatus == 'RECEIVED') {
          if (!mounted) return;
          _applyState(() => _isLoading = false);
          AlertService.show(
            context: context,
            message: '✅ บันทึกและปิดบิลเรียบร้อยแล้ว (ไม่มีรายการค้างรับเหลือ)',
            type: 'success',
          );
          Navigator.of(context).pop('RECEIVED');
          return;
        }
      } else {
        await _stockRepo.updatePurchaseOrder(
          poId: widget.existingPoId!,
          supplierId: _selectedSupplierId,
          totalAmount: _totalCost,
          items: itemsMap,
          documentNo: _docNoCtrl.text,
          status: 'ORDERED',
          vatType: _vatType,
          isPaid: _isPaid,
          creditDays: _creditDays,
          dueDate: _dueDate,
          ownerType: _ownerType,
          supplierInvoiceNo: _supplierInvoiceNoCtrl.text,
          taxInvoiceDate: _taxInvoiceDate,
          clearTaxInvoiceDate: _taxInvoiceDate == null,
          vatBaseAmount: _poVatBaseAmount,
          vatAmount: _poVatAmount,
          isDisallowedVat: _isDisallowedVat,
        );
      }

      _partialReceiptOperationKey ??= const Uuid().v4();
      await _stockRepo.receivePartialPurchaseOrder(
        originalPoId: widget.existingPoId!,
        receivedItems: selectedItems,
        operationKey: _partialReceiptOperationKey!,
      );
      _partialReceiptOperationKey = null;

      final resolvedShortages = await _resolveShortagesAndPromptSimilar(
        selectedItems
            .map((e) => (
                  productId: int.tryParse(e['productId']?.toString() ?? '0') ?? 0,
                  name: e['productName']?.toString() ?? '',
                ))
            .where((e) => e.productId > 0 || e.name.isNotEmpty)
            .toList(),
      );

      if (mounted) {
        _applyState(() => _isLoading = false);
        final shortageNotice = resolvedShortages.isNotEmpty
            ? '\n(ออโต้ตัดของขาดให้แล้ว ${resolvedShortages.length} รายการ: ${resolvedShortages.join(', ')})'
            : '';
        AlertService.show(
          context: context,
          message: '✅ บันทึกยอดรับสินค้าเรียบร้อยแล้ว (Updated Received Qty)$shortageNotice',
          type: 'success',
        );

        await Future.delayed(const Duration(milliseconds: 100));

        if (mounted) {
          Navigator.of(context).pop('RECEIVED');
        }
      }
    } catch (e) {
      if (mounted) {
        _applyState(() => _isLoading = false);
        AlertService.show(
            context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
      }
    }
  }

  Future<List<String>> _resolveShortagesAndPromptSimilar(
    List<({int productId, String name})> poItems,
  ) async {
    final resolvedShortages = <String>[];
    if (poItems.isEmpty) return resolvedShortages;

    final repo = ShortageRepository();
    final names = poItems.map((e) => e.name).where((n) => n.isNotEmpty).toList();
    final ids = poItems.map((e) => e.productId).where((id) => id > 0).toList();

    try {
      final autoResolved =
          await repo.autoMarkShortagesAsOrdered(names, productIds: ids);
      resolvedShortages.addAll(autoResolved);
      _refreshShortageProvider();

      if (!mounted) return resolvedShortages;
      final similarMatches = await repo.findSimilarOpenShortages(
        productNames: names,
        productIds: ids,
      );
      if (similarMatches.isNotEmpty && mounted) {
        _applyState(() => _isLoading = false);
        final selectedIds =
            await SimilarShortageConfirmDialog.show(context, similarMatches);
        if (selectedIds != null && selectedIds.isNotEmpty) {
          await repo.markMultipleAsOrdered(selectedIds);
          final selectedSet = selectedIds.toSet();
          resolvedShortages.addAll(
            similarMatches
                .where((m) => selectedSet.contains(m.alert.id))
                .map((m) => m.alert.itemName),
          );
          _refreshShortageProvider();
        }
      }
    } catch (e) {
      debugPrint('Non-fatal error auto-marking shortages: $e');
    }
    return resolvedShortages;
  }

  void _refreshShortageProvider() {
    if (!mounted) return;
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(shortageProvider.notifier)
          .loadShortages(silent: true);
    } catch (_) {}
  }
}
