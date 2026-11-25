part of 'pos_return_selection_dialog.dart';

extension _PosReturnLogic on _PosReturnSelectionDialogState {
  Future<void> _searchOrders() async {
    _applyState(() => _isLoadingOrders = true);
    try {
      final results = await _salesRepo.findEligibleOrdersForReturn(
        customerId: _filterCustomerId,
        productId: _filterProduct?.id,
        query: _searchCtrl.text.trim(),
        limit: 40,
      );
      if (mounted) {
        _applyState(() {
          _foundOrders = results;
          _isLoadingOrders = false;
        });
      }
    } catch (e) {
      if (mounted) _applyState(() => _isLoadingOrders = false);
    }
  }

  // --- Step 2: เลือกบิลและคำนวณโควตา/ส่วนลดเฉลี่ย ---
  Future<void> _selectOrder(Map<String, dynamic> order) async {
    _clearRowQtyCtrls();
    _applyState(() {
      _isLoadingItems = true;
      _selectedOrder = order;
      _currentStep = 2;
      _itemSelected.clear();
      _itemReturnQty.clear();
      _allocatedDiscounts.clear();
      _maxReturnableQuotas.clear();
      _netUnitRefunds.clear();
      _originalPurchasedQtys.clear();
      _previouslyReturnedQtys.clear();
      _previouslyRefundedTotals.clear();
      _netItemTotals.clear();
      _promoRecords = const [];
      _hasPromotion = false;
    });

    final orderId = int.tryParse(order['id']?.toString() ?? '') ?? 0;
    final details = await _salesRepo.getOrderReturnQuotaDetails(orderId);

    if (details == null || !mounted) {
      _applyState(() => _isLoadingItems = false);
      return;
    }

    final rawItems = List<Map<String, dynamic>>.from(details['items'] as List);
    final returnedQtyMap = Map<int, double>.from(details['returnedQtyMap'] as Map);
    final refundedTotalMap = Map<int, double>.from((details['refundedTotalMap'] as Map?) ?? {});

    final couponCount = int.tryParse(order['couponCount']?.toString() ?? '') ?? 0;
    final pointCount = int.tryParse(order['pointUsageCount']?.toString() ?? '') ?? 0;

    _hasCouponOrPoints = (couponCount > 0) || (pointCount > 0);

    final rawPromoUsages = (details['promoUsages'] as List?) ?? const [];
    _promoRecords = rawPromoUsages
        .whereType<Map>()
        .map((m) => OrderPromoUsageRecord.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    _hasPromotion = _promoRecords.isNotEmpty;

    // ตรวจสอบประวัติ unlinked return ของลูกค้า
    final custId = int.tryParse(order['customerId']?.toString() ?? '');
    if (custId != null && custId > 0 && _filterProduct != null) {
      _hasUnlinkedProductReturnHistory = await _salesRepo
          .checkCustomerUnlinkedReturnHistory(
              customerId: custId, productId: _filterProduct!.id);
    } else {
      _hasUnlinkedProductReturnHistory = false;
    }

    // --- กติกาจัดสรรส่วนลดเฉลี่ยท้ายบิล (Hamilton / Largest Remainder) ---
    final double billDiscount =
        double.tryParse(order['discount']?.toString() ?? '') ?? 0.0;
    
    // 1. หาผลรวมเฉพาะรายการที่มีสิทธิ์รับส่วนลด (เฉพาะรายการซื้อบวกที่มีมูลค่า ไม่รวมรายการติดลบ/ของแถม 0)
    double eligibleItemsSubtotal = 0.0;
    for (var it in rawItems) {
      final q = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
      final t = double.tryParse(it['total']?.toString() ?? '') ?? 0.0;
      if (q > 0 && t > 0) {
        eligibleItemsSubtotal += t;
      }
    }

    final totalDiscountCents = (billDiscount * 100).round();
    int distributedCents = 0;
    final Map<int, int> itemDiscountCents = {};
    final List<Map<String, dynamic>> remainderList = [];

    for (var it in rawItems) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final q = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
      final itemTotal = double.tryParse(it['total']?.toString() ?? '') ?? 0.0;

      // จัดสรรส่วนลดเฉพาะรายการที่มีสิทธิ์ (q > 0 && itemTotal > 0)
      if (eligibleItemsSubtotal > 0 && billDiscount > 0 && q > 0 && itemTotal > 0) {
        final exactShareCents =
            (itemTotal / eligibleItemsSubtotal) * totalDiscountCents;
        final flooredCents = exactShareCents.floor();
        itemDiscountCents[itemId] = flooredCents;
        distributedCents += flooredCents;
        remainderList.add({
          'id': itemId,
          'remainder': exactShareCents - flooredCents,
        });
      } else {
        itemDiscountCents[itemId] = 0;
      }
    }

    // แจกเศษสตางค์ให้รายการที่มีเศษสูงสุด (Tie-breaker: orderitem.id ASC)
    int remainingCents = totalDiscountCents - distributedCents;
    remainderList.sort((a, b) {
      final remCmp = (b['remainder'] as double).compareTo(a['remainder'] as double);
      if (remCmp != 0) return remCmp;
      return (a['id'] as int).compareTo(b['id'] as int); // Tie-breaker ASC
    });

    for (var r in remainderList) {
      if (remainingCents <= 0) break;
      final itemId = r['id'] as int;
      itemDiscountCents[itemId] = (itemDiscountCents[itemId] ?? 0) + 1;
      remainingCents--;
    }

    // บันทึก quota และข้อมูลสะสม
    for (var it in rawItems) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
      final purchasedQty = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
      final itemPrice = double.tryParse(it['price']?.toString() ?? '') ?? 0.0;
      final itemTotal = double.tryParse(it['total']?.toString() ?? '') ?? 0.0;
      final alreadyReturned = returnedQtyMap[itemId] ?? returnedQtyMap[pid] ?? 0.0;
      final alreadyRefunded = refundedTotalMap[itemId] ?? refundedTotalMap[pid] ?? 0.0;

      final quota = math.max(0.0, purchasedQty - alreadyReturned);
      _maxReturnableQuotas[itemId] = Decimal.parse(quota.toString());

      final allocatedDisc = Decimal.parse(
          ((itemDiscountCents[itemId] ?? 0) / 100.0).toStringAsFixed(2));
      _allocatedDiscounts[itemId] = allocatedDisc;

      final origQtyDec = Decimal.parse(purchasedQty.toString());
      final prevQtyDec = Decimal.parse(alreadyReturned.toString());
      final prevRefDec = Decimal.parse(alreadyRefunded.toString());
      final netItemTotal = Decimal.parse(itemTotal.toString()) - allocatedDisc;

      _originalPurchasedQtys[itemId] = origQtyDec;
      _previouslyReturnedQtys[itemId] = prevQtyDec;
      _previouslyRefundedTotals[itemId] = prevRefDec;
      _netItemTotals[itemId] = netItemTotal;

      if (purchasedQty > 0) {
        final netUnit = (netItemTotal / Decimal.parse(purchasedQty.toString()))
            .toDecimal(scaleOnInfinitePrecision: 10);
        _netUnitRefunds[itemId] = netUnit;
      } else {
        _netUnitRefunds[itemId] = Decimal.parse(itemPrice.toString());
      }

      // Default: ไม่เลือกจนกว่าผู้ใช้จะติ๊ก
      _itemSelected[itemId] = false;
      _itemReturnQty[itemId] = quota > 0 ? Decimal.one : Decimal.zero;
    }

    // ถ้ามี preselected product ให้เลือกตัวนั้นอัตโนมัติ
    if (_filterProduct != null) {
      for (var it in rawItems) {
        final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
        final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
        if (pid == _filterProduct!.id && (_maxReturnableQuotas[itemId] ?? Decimal.zero) > Decimal.zero) {
          _itemSelected[itemId] = true;
          break;
        }
      }
    }

    _applyState(() {
      _orderItems = rawItems;
      _isLoadingItems = false;
    });
  }

  PromoReturnEvaluation _buildPromoEvaluation() {
    final billDiscount =
        double.tryParse(_selectedOrder?['discount']?.toString() ?? '') ?? 0.0;
    final lines = <PromoReturnLineInput>[];
    final selectedMap = <int, Decimal>{};

    for (final it in _orderItems) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
      final pName = it['productName']?.toString() ?? '';
      final origQty = _originalPurchasedQtys[itemId] ?? Decimal.zero;
      final unitPrice = Decimal.tryParse(it['price']?.toString() ?? '0') ?? Decimal.zero;
      final itemTotal = Decimal.tryParse(it['total']?.toString() ?? '0') ?? Decimal.zero;
      final prevQty = _previouslyReturnedQtys[itemId] ?? Decimal.zero;
      final prevRef = _previouslyRefundedTotals[itemId] ?? Decimal.zero;
      final netTotal = _netItemTotals[itemId] ?? Decimal.zero;

      final isSel = _itemSelected[itemId] == true;
      final selQty = isSel ? (_itemReturnQty[itemId] ?? Decimal.zero) : Decimal.zero;
      if (selQty > Decimal.zero) {
        selectedMap[itemId] = selQty;
      }

      final proRata = selQty > Decimal.zero
          ? OrderItem.calculateCumulativeRefund(
              originalPurchasedQty: origQty,
              netItemTotal: netTotal,
              previouslyReturnedQty: prevQty,
              previouslyRefundedTotal: prevRef,
              returnQtyThisTime: selQty,
            )
          : Decimal.zero;

      lines.add(PromoReturnLineInput(
        itemId: itemId,
        productId: pid,
        productName: pName,
        purchasedQty: origQty,
        unitPrice: unitPrice,
        itemTotal: itemTotal,
        previouslyReturnedQty: prevQty,
        previouslyRefundedTotal: prevRef,
        proRataLineRefund: proRata,
      ));
    }

    return _promoReturnCalc.evaluate(
      orderBillDiscount: billDiscount,
      lines: lines,
      selectedReturnQtyByItemId: selectedMap,
      promoRecords: _promoRecords,
    );
  }

  void _selectAllPromoItems(Set<int> promoItemIds) {
    _applyState(() {
      for (final it in _orderItems) {
        final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
        final quota = _maxReturnableQuotas[itemId] ?? Decimal.zero;
        if (quota <= Decimal.zero) continue;
        if (promoItemIds.isEmpty || promoItemIds.contains(itemId)) {
          _itemSelected[itemId] = true;
          _itemReturnQty[itemId] = quota;
        }
      }
    });
  }

  // --- ยืนยันการเพิ่มรายการคืนลงตะกร้า (Step 2) ---
  Future<void> _confirmLinkedReturn() async {
    final authState = ref.read(authProvider);
    final currentUser = authState.currentUser;

    // ตรวจสอบ Hard Stop: คูปอง / แต้ม / บิลติดโปรโมชัน (ต้องให้ Admin อนุมัติ)
    if (_hasCouponOrPoints || _hasPromotion) {
      if (!authState.isAdmin) {
        final approved = await AdminAuthDialog.show(context);
        if (!approved || !mounted) return;
      }
    }

    if (!mounted) return;

    final selectedRows = _orderItems.where((it) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      return _itemSelected[itemId] == true &&
          (_itemReturnQty[itemId] ?? Decimal.zero) > Decimal.zero;
    }).toList();

    if (selectedRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('กรุณาเลือกรายการสินค้าและระบุจำนวนที่ต้องการคืนอย่างน้อย 1 รายการ'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final promoEval = _buildPromoEvaluation();
    final List<OrderItem> returnOrderItems = [];
    final orderId = int.tryParse(_selectedOrder?['id']?.toString() ?? '') ?? 0;
    final orderNum = _selectedOrder?['orderNumber']?.toString() ?? '$orderId';

    for (var it in selectedRows) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
      final pName = it['productName']?.toString() ?? '';
      final qty = _itemReturnQty[itemId] ?? Decimal.one;
      final maxQuota = _maxReturnableQuotas[itemId] ?? Decimal.zero;
      final cost = Decimal.parse(it['costPrice']?.toString() ?? '0');
      final factor = double.tryParse(it['conversionFactor']?.toString() ?? '') ?? 1.0;
      final allocatedDisc = _allocatedDiscounts[itemId] ?? Decimal.zero;

      final origQty = _originalPurchasedQtys[itemId] ?? Decimal.zero;
      final netTotal = _netItemTotals[itemId] ?? Decimal.zero;
      final prevQty = _previouslyReturnedQtys[itemId] ?? Decimal.zero;
      final prevRef = _previouslyRefundedTotals[itemId] ?? Decimal.zero;

      final netLineRefund = promoEval.hasPromotions
          ? (promoEval.allocatedRefundByItemId[itemId] ?? Decimal.zero)
          : OrderItem.calculateCumulativeRefund(
              originalPurchasedQty: origQty,
              netItemTotal: netTotal,
              previouslyReturnedQty: prevQty,
              previouslyRefundedTotal: prevRef,
              returnQtyThisTime: qty,
            );

      final effectiveUnitPrice = qty > Decimal.zero
          ? (netLineRefund / qty).toDecimal(scaleOnInfinitePrecision: 10)
          : Decimal.zero;

      // สร้าง OrderItem เป็นจำนวนติดลบ (สำหรับบิลโปรโมชัน ล็อกโควตาและราคาตามที่คำนวณหักสิทธิ์โปรแล้ว)
      final returnItem = OrderItem(
        productId: pid,
        productName: pName,
        quantity: -qty,
        price: effectiveUnitPrice,
        discount: Decimal.zero,
        total: -netLineRefund,
        costPrice: cost,
        conversionFactor: factor,
        comment: _noteCtrl.text.trim(),
        originalOrderItemId: itemId,
        originalOrderId: orderId,
        originalOrderNumber: orderNum,
        maxReturnableQty: promoEval.hasPromotions ? qty : maxQuota,
        allocatedBillDiscount: promoEval.hasPromotions ? Decimal.zero : allocatedDisc,
        originalPurchasedQty: promoEval.hasPromotions ? null : origQty,
        previouslyReturnedQty: promoEval.hasPromotions ? null : prevQty,
        previouslyRefundedTotal: promoEval.hasPromotions ? null : prevRef,
        netItemTotal: promoEval.hasPromotions ? null : netTotal,
        returnReason: _returnReason,
        returnApprovedBy: currentUser?.id,
      );

      returnOrderItems.add(returnItem);
    }

    // เพิ่มรายการคืนลงในตะกร้า POS
    widget.posState.addReturnItems(returnOrderItems);

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ เพิ่มรายการคืนสินค้าจากบิล #$orderNum (${returnOrderItems.length} รายการ) ลงในตะกร้าแล้ว'),
          backgroundColor: Colors.green.shade800,
        ),
      );
    }
  }

  // --- ยืนยันการคืนแบบไม่มีบิล ---
  Future<void> _confirmNoReceiptReturn() async {
    final authState = ref.read(authProvider);
    final currentUser = authState.currentUser;

    if (!authState.isAdmin) {
      final approved = await AdminAuthDialog.show(context);
      if (!approved || !mounted) return;
    }

    if (!mounted) return;

    if (_noReceiptProduct == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('กรุณาเลือกสินค้าที่ต้องการรับคืน'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final qty = Decimal.tryParse(_noReceiptQtyCtrl.text.trim()) ?? Decimal.zero;
    if (qty <= Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('จำนวนคืนต้องมากกว่า 0'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final price = Decimal.tryParse(_noReceiptPriceCtrl.text.trim()) ?? Decimal.zero;
    final totalRefund = price * qty;

    final returnItem = OrderItem(
      productId: _noReceiptProduct!.id,
      productName: _noReceiptProduct!.name,
      quantity: -qty,
      price: price,
      discount: Decimal.zero,
      total: -totalRefund,
      costPrice: _noReceiptProduct!.costPriceDecimal,
      conversionFactor: 1.0,
      comment: _noReceiptNoteCtrl.text.trim(),
      returnReason: _noReceiptReason,
      returnApprovedBy: currentUser?.id,
    );

    widget.posState.addReturnItem(returnItem);

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ เพิ่มรายการคืนแบบไม่มีบิล: ${_noReceiptProduct!.name} ลงในตะกร้าแล้ว'),
          backgroundColor: Colors.green.shade800,
        ),
      );
    }
  }

  // --- ค้นหาสินค้าสำหรับคืนไม่มีบิล ---
  Future<void> _searchNoReceiptProducts(String q) async {
    if (q.trim().isEmpty) return;
    _applyState(() => _isLoadingProducts = true);
    try {
      final list = await _productRepo.getProductsPaginated(1, 20, searchTerm: q.trim());
      if (mounted) {
        _applyState(() {
          _noReceiptProductSuggestions = list;
          _isLoadingProducts = false;
        });
      }
    } catch (_) {
      if (mounted) _applyState(() => _isLoadingProducts = false);
    }
  }
}
