part of 'pos_return_selection_dialog.dart';

extension _PosReturnItems on _PosReturnSelectionDialogState {
  Widget _buildStep2SelectItems(bool isDark) {
    if (_isLoadingItems) {
      return const Center(child: CircularProgressIndicator());
    }

    final orderNum = _selectedOrder?['orderNumber'] ?? _selectedOrder?['id'] ?? '';
    final custName = '${_selectedOrder?['firstName'] ?? ''} ${_selectedOrder?['lastName'] ?? ''}'.trim();
    final grandTotal = double.tryParse(_selectedOrder?['grandTotal']?.toString() ?? '') ?? 0.0;
    final billDiscount = double.tryParse(_selectedOrder?['discount']?.toString() ?? '') ?? 0.0;
    final promoEval = _buildPromoEvaluation();
    final totalRefund = promoEval.totalRefundThisTime;

    return Column(
      children: [
        // Subheader: Back Button & Selected Order Info
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.shade900 : Colors.blue.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('เลือกบิลอื่น'),
                onPressed: () => _applyState(() => _currentStep = 1),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'บิล #$orderNum',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(width: 10),
                        Text('ลูกค้า: ${custName.isNotEmpty ? custName : 'Walk-in'}',
                            style: const TextStyle(fontSize: 13, color: Colors.grey)),
                        const Spacer(),
                        Text(
                          'ยอดรวมบิล: ฿${NumberFormat('#,##0.00').format(grandTotal)}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (billDiscount > 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            '(ส่วนลดท้ายบิล: ฿${NumberFormat('#,##0.00').format(billDiscount)})',
                            style: const TextStyle(fontSize: 12, color: Colors.red),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Hard Stop / Audit Warnings
        if (_hasPromotion)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: promoEval.isPromoBrokenByPartialReturn
                  ? Colors.red.shade50
                  : Colors.pink.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: promoEval.isPromoBrokenByPartialReturn
                    ? Colors.red.shade400
                    : Colors.pink.shade300,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      promoEval.isPromoBrokenByPartialReturn
                          ? Icons.gpp_maybe_rounded
                          : Icons.card_giftcard,
                      color: promoEval.isPromoBrokenByPartialReturn
                          ? Colors.red.shade800
                          : Colors.pink.shade800,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🎁 บิลนี้ใช้โปรโมชัน: ${_promoRecords.map((r) => r.promotionName).join(' + ')} (ต้องอนุมัติโดย Admin ก่อนรับคืน)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: promoEval.isPromoBrokenByPartialReturn
                              ? Colors.red.shade900
                              : Colors.pink.shade900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _selectAllPromoItems(promoEval.promoLinkedItemIds),
                      icon: const Icon(Icons.done_all, size: 15),
                      label: const Text('เลือกคืนครบชุดโปรโมชัน',
                          style: TextStyle(fontSize: 11.5)),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: Colors.pink.shade900,
                        side: BorderSide(color: Colors.pink.shade400),
                      ),
                    ),
                  ],
                ),
                if (promoEval.warningMessage != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '⚠️ ${promoEval.warningMessage}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.red.shade800,
                    ),
                  ),
                ],
              ],
            ),
          ),

        if (_hasCouponOrPoints)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.shade400),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '⚠️ บิลนี้มีการใช้คูปองหรือแต้มสะสม: ต้องได้รับการอนุมัติโดย Admin เท่านั้นก่อนบันทึกรับคืน',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                  ),
                ),
              ],
            ),
          ),

        if (_hasUnlinkedProductReturnHistory)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.purple.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.purple.shade300),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: Colors.purple.shade800, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ℹ️ ลูกค้ารายนี้เคยมีประวัติคืนสินค้านี้จากบิลอื่น กรุณาตรวจสอบให้แน่ใจว่าไม่ใช่การคืนซ้ำ',
                    style: TextStyle(fontSize: 12, color: Colors.purple.shade900),
                  ),
                ),
              ],
            ),
          ),

        const SizedBox(height: 10),

        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Row(
            children: [
              SizedBox(width: 36, child: Text('เลือก', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              Expanded(flex: 3, child: Text('รายการสินค้า', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 70, child: Text('ซื้อ', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 70, child: Text('คืนแล้ว', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 70, child: Text('คืนได้', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 80, child: Text('ราคาเดิม', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 90, child: Text('หักลดบิล/ชิ้น', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 90, child: Text('คืนสุทธิ/ชิ้น', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 140, child: Text('จำนวนที่คืน', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 90, child: Text('รวมเงินคืน', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            ],
          ),
        ),

        // Items List
        Expanded(
          child: ListView.separated(
            itemCount: _orderItems.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final it = _orderItems[i];
              final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
              final pName = it['productName']?.toString() ?? '';
              final barcode = it['barcode']?.toString() ?? '';
              final purchasedQty = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
              final maxQuota = _maxReturnableQuotas[itemId] ?? Decimal.zero;
              final isZeroQuota = maxQuota <= Decimal.zero;

              final price = double.tryParse(it['price']?.toString() ?? '') ?? 0.0;
              final allocatedDisc = _allocatedDiscounts[itemId] ?? Decimal.zero;
              final netUnitRefund = _netUnitRefunds[itemId] ?? Decimal.zero;

              final isSelected = _itemSelected[itemId] ?? false;
              final currentReturnQty = _itemReturnQty[itemId] ?? Decimal.zero;

              // คำนวณ line total สำหรับแถวนี้ (ตามสูตรสะสม)
              final origQty = _originalPurchasedQtys[itemId] ?? Decimal.zero;
              final netTotal = _netItemTotals[itemId] ?? Decimal.zero;
              final prevQty = _previouslyReturnedQtys[itemId] ?? Decimal.zero;
              final prevRef = _previouslyRefundedTotals[itemId] ?? Decimal.zero;

              final lineRefund = promoEval.hasPromotions
                  ? (promoEval.allocatedRefundByItemId[itemId] ?? Decimal.zero)
                  : OrderItem.calculateCumulativeRefund(
                      originalPurchasedQty: origQty,
                      netItemTotal: netTotal,
                      previouslyReturnedQty: prevQty,
                      previouslyRefundedTotal: prevRef,
                      returnQtyThisTime: currentReturnQty,
                    );
              final rowBadges = promoEval.itemPromoBadges[itemId] ?? const [];

              final alreadyReturned = math.max(0.0, purchasedQty - maxQuota.toDouble());

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: isSelected
                    ? (isDark ? const Color(0xFF2A1517) : const Color(0xFFFFF0F0))
                    : (isZeroQuota ? (isDark ? Colors.grey.shade900 : Colors.grey.shade100) : Colors.transparent),
                child: Row(
                  children: [
                    // Checkbox
                    SizedBox(
                      width: 36,
                      child: Checkbox(
                        value: isSelected,
                        onChanged: isZeroQuota
                            ? null
                            : (v) {
                                _applyState(() {
                                  _itemSelected[itemId] = v ?? false;
                                  if (v == true && currentReturnQty <= Decimal.zero) {
                                    _itemReturnQty[itemId] = Decimal.one;
                                  }
                                });
                              },
                      ),
                    ),
                    // Product Name
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isZeroQuota ? Colors.grey : null,
                            ),
                          ),
                          if (barcode.isNotEmpty)
                            Text(barcode, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          if (rowBadges.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 4,
                              runSpacing: 2,
                              children: rowBadges.map((b) {
                                final isGift = b.startsWith('🎁');
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: isGift
                                        ? Colors.pink.shade50
                                        : Colors.indigo.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: isGift
                                          ? Colors.pink.shade300
                                          : Colors.indigo.shade200,
                                    ),
                                  ),
                                  child: Text(
                                    b,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: isGift
                                          ? Colors.pink.shade900
                                          : Colors.indigo.shade900,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Purchased Qty
                    SizedBox(
                      width: 70,
                      child: Text(
                        NumberFormat('#.##').format(purchasedQty),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    // Already Returned Qty
                    SizedBox(
                      width: 70,
                      child: Text(
                        alreadyReturned > 0 ? NumberFormat('#.##').format(alreadyReturned) : '-',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: alreadyReturned > 0 ? Colors.red.shade700 : Colors.grey,
                          fontWeight: alreadyReturned > 0 ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                    // Available Quota
                    SizedBox(
                      width: 70,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isZeroQuota ? Colors.grey.shade300 : Colors.green.shade100,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isZeroQuota ? 'หมด' : NumberFormat('#.##').format(maxQuota.toDouble()),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isZeroQuota ? Colors.grey.shade700 : Colors.green.shade900,
                          ),
                        ),
                      ),
                    ),
                    // Price
                    SizedBox(
                      width: 80,
                      child: Text(
                        '฿${NumberFormat('#,##0.00').format(price)}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    // Allocated Discount per item
                    SizedBox(
                      width: 90,
                      child: Text(
                        allocatedDisc > Decimal.zero
                            ? '-฿${allocatedDisc.toStringAsFixed(2)}'
                            : '-',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          color: allocatedDisc > Decimal.zero ? Colors.red.shade700 : Colors.grey,
                        ),
                      ),
                    ),
                    // Net Unit Refund
                    SizedBox(
                      width: 90,
                      child: Text(
                        '฿${NumberFormat('#,##0.00').format(netUnitRefund.toDouble())}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue.shade800,
                        ),
                      ),
                    ),
                    // Return Qty Stepper
                    SizedBox(
                      width: 140,
                      child: isZeroQuota
                          ? const Center(
                              child: Text('คืนครบแล้ว', style: TextStyle(fontSize: 11, color: Colors.grey)))
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: isSelected && currentReturnQty > Decimal.one
                                      ? () {
                                          _applyState(() {
                                            _itemReturnQty[itemId] = currentReturnQty - Decimal.one;
                                          });
                                        }
                                      : null,
                                ),
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: 42,
                                  height: 28,
                                  child: TextField(
                                    enabled: isSelected,
                                    textAlign: TextAlign.center,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                    decoration: const InputDecoration(
                                      contentPadding: EdgeInsets.zero,
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    controller: _qtyControllerFor(
                                        itemId, currentReturnQty),
                                    onSubmitted: (v) {
                                      final parsed = Decimal.tryParse(v.trim());
                                      if (parsed != null && parsed > Decimal.zero) {
                                        final clamped = parsed > maxQuota ? maxQuota : parsed;
                                        _applyState(() => _itemReturnQty[itemId] = clamped);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: isSelected && currentReturnQty < maxQuota
                                      ? () {
                                          _applyState(() {
                                            _itemReturnQty[itemId] = currentReturnQty + Decimal.one;
                                          });
                                        }
                                      : null,
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: isSelected
                                      ? () => _applyState(() => _itemReturnQty[itemId] = maxQuota)
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.blueAccent, width: 0.8),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: const Text('ทั้งหมด', style: TextStyle(fontSize: 9, color: Colors.blueAccent)),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    // Line Refund Total
                    SizedBox(
                      width: 90,
                      child: Text(
                        isSelected ? '฿${NumberFormat('#,##0.00').format(lineRefund.toDouble())}' : '-',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? Colors.green.shade800 : Colors.grey,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        const Divider(height: 16),

        // Footer: Reason, Summary & Action
        Row(
          children: [
            // Reason Dropdown
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _returnReason,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'เหตุผลการคืน',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: _PosReturnSelectionDialogState._returnReasons
                    .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: (v) {
                  if (v != null) _applyState(() => _returnReason = v);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  hintText: 'หมายเหตุเพิ่มเติม (ถ้ามี)...',
                  isDense: true,
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ),
            const SizedBox(width: 16),
            // Total Refund Badge
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('ยอดเงินคืนสุทธิ:', style: TextStyle(fontSize: 12, color: Colors.grey)),
                Text(
                  '฿${NumberFormat('#,##0.00').format(totalRefund.toDouble())}',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade800,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.add_shopping_cart, size: 18),
              label: const Text('เพิ่มลงตะกร้า'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade800,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: totalRefund > Decimal.zero ? _confirmLinkedReturn : null,
            ),
          ],
        ),
      ],
    );
  }

}
