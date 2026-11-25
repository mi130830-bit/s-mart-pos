part of 'pos_return_selection_dialog.dart';

extension _PosReturnSteps on _PosReturnSelectionDialogState {
  Widget _buildStep1FindOrders(bool isDark) {
    return Column(
      children: [
        // Search & Filter Row
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'ค้นหาเลขที่บิล, ชื่อลูกค้า, หรือเบอร์โทรศัพท์...',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            _searchOrders();
                          },
                        )
                      : null,
                ),
                onSubmitted: (_) => _searchOrders(),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              icon: const Icon(Icons.search, size: 18),
              label: const Text('ค้นหา'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: _searchOrders,
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Active Filter Chips
        if (_filterProduct != null || _filterCustomerId != null)
          Row(
            children: [
              const Text('ตัวกรอง: ', style: TextStyle(fontSize: 12, color: Colors.grey)),
              if (_filterProduct != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Chip(
                    backgroundColor: Colors.blue.shade50,
                    avatar: const Icon(Icons.inventory_2, size: 14, color: Colors.blue),
                    label: Text(
                      'สินค้า: ${_filterProduct!.name}',
                      style: const TextStyle(fontSize: 12, color: Colors.blue),
                    ),
                    deleteIcon: const Icon(Icons.close, size: 14),
                    onDeleted: () {
                      _applyState(() => _filterProduct = null);
                      _searchOrders();
                    },
                  ),
                ),
              if (_filterCustomerId != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Chip(
                    backgroundColor: Colors.green.shade50,
                    avatar: const Icon(Icons.person, size: 14, color: Colors.green),
                    label: const Text(
                      'ลูกค้าปัจจุบัน',
                      style: TextStyle(fontSize: 12, color: Colors.green),
                    ),
                    deleteIcon: const Icon(Icons.close, size: 14),
                    onDeleted: () {
                      _applyState(() => _filterCustomerId = null);
                      _searchOrders();
                    },
                  ),
                ),
            ],
          ),

        const SizedBox(height: 10),

        // Order List
        Expanded(
          child: _isLoadingOrders
              ? const Center(child: CircularProgressIndicator())
              : _foundOrders.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.search_off, size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 10),
                          const Text(
                            'ไม่พบบิลขายที่ตรงกับเงื่อนไข',
                            style: TextStyle(color: Colors.grey, fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'สามารถค้นหาด้วยเลขที่บิลอื่น หรือสลับไปใช้แท็บ "คืนไม่มีบิล"',
                            style: TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      itemCount: _foundOrders.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (ctx, i) {
                        final ord = _foundOrders[i];
                        final orderId = ord['id']?.toString() ?? '';
                        final orderNum = ord['orderNumber']?.toString() ?? orderId;
                        final grandTotal =
                            double.tryParse(ord['grandTotal']?.toString() ?? '') ?? 0.0;
                        final dateStr = ord['createdAt']?.toString() ?? '';
                        final custName = '${ord['firstName'] ?? ''} ${ord['lastName'] ?? ''}'.trim();
                        final phone = ord['phone']?.toString() ?? '';
                        final pm = ord['paymentMethod']?.toString() ?? '';

                        final hasCoupon = (int.tryParse(ord['couponCount']?.toString() ?? '') ?? 0) > 0;
                        final hasPoints = (int.tryParse(ord['pointUsageCount']?.toString() ?? '') ?? 0) > 0;
                        final hasLegacy = (int.tryParse(ord['legacyReturnCount']?.toString() ?? '') ?? 0) > 0;
                        final hasPromo = (int.tryParse(ord['promoCount']?.toString() ?? '') ?? 0) > 0;
                        final promoNames = ord['promoNames']?.toString() ?? '';

                        return Container(
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey.shade900 : Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                            leading: CircleAvatar(
                              backgroundColor: Colors.blue.shade100,
                              child: Text(
                                '#$orderId',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.blue.shade900),
                              ),
                            ),
                            title: Row(
                              children: [
                                Text(
                                  'บิล #$orderNum',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  dateStr.length >= 16 ? dateStr.substring(0, 16) : dateStr,
                                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                                const SizedBox(width: 10),
                                if (hasPromo)
                                  Flexible(
                                    child: Container(
                                      margin: const EdgeInsets.only(right: 4),
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.pink.shade100,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        promoNames.isNotEmpty
                                            ? '🎁 โปร: $promoNames'
                                            : '🎁 โปรโมชัน',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.pink.shade900,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (hasCoupon)
                                  Container(
                                    margin: const EdgeInsets.only(right: 4),
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.shade100,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text('คูปอง',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.amber.shade900)),
                                  ),
                                if (hasPoints)
                                  Container(
                                    margin: const EdgeInsets.only(right: 4),
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.orange.shade100,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text('แลกแต้ม',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.orange.shade900)),
                                  ),
                                if (hasLegacy)
                                  Container(
                                    margin: const EdgeInsets.only(right: 4),
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.purple.shade100,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text('เคยคืนแล้ว',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.purple.shade900)),
                                  ),
                              ],
                            ),
                            subtitle: Row(
                              children: [
                                Icon(Icons.person, size: 14, color: Colors.grey.shade600),
                                const SizedBox(width: 4),
                                Text(
                                  custName.isNotEmpty ? custName : 'ลูกค้าทั่วไป (Walk-in)',
                                  style: const TextStyle(fontSize: 13),
                                ),
                                if (phone.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Text('($phone)', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                                ],
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.blueGrey.shade100,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(pm, style: TextStyle(fontSize: 11, color: Colors.blueGrey.shade900)),
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '฿${NumberFormat('#,##0.00').format(grandTotal)}',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.green.shade700,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                ElevatedButton.icon(
                                  icon: const Icon(Icons.arrow_forward, size: 16),
                                  label: const Text('เลือกบิลนี้'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.blueAccent,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                  onPressed: () => _selectOrder(ord),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  // --- Step 2 View: Select Return Items & Quotas ---
  // --- No-Receipt Return View (Tab "คืนไม่มีบิล") ---
  Widget _buildNoReceiptView(bool isDark) {
    final authState = ref.watch(authProvider);
    final isAdmin = authState.isAdmin;
    final currentUser = authState.currentUser;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Security Alert
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.orange.shade300),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: Colors.orange.shade900, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'การคืนสินค้าแบบไม่มีบิล (No-Receipt Return Policy)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.orange.shade900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAdmin
                            ? '✅ คุณเข้าสู่ระบบด้วยสิทธิ์ Admin (${currentUser?.username ?? 'Admin'}) ระบบจะบันทึกรหัสผู้อนุมัติอัตโนมัติ'
                            : '🔒 ต้องได้รับการยืนยันรหัสผ่านจาก Admin ก่อนบันทึกรายการลงตะกร้า',
                        style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Product Selector
          const Text('1. เลือกสินค้าที่ต้องการรับคืน:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 6),
          if (_noReceiptProduct != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey.shade900 : Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blueAccent),
              ),
              child: Row(
                children: [
                  const Icon(Icons.inventory_2, color: Colors.blueAccent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_noReceiptProduct!.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        Text('บาร์โค้ด: ${_noReceiptProduct!.barcode ?? '-'}  |  ราคาขายปกติ: ฿${NumberFormat('#,##0.00').format(_noReceiptProduct!.retailPrice)}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () => _applyState(() => _noReceiptProduct = null),
                    child: const Text('เปลี่ยนสินค้า'),
                  ),
                ],
              ),
            ),
            Builder(
              builder: (context) {
                final matchedPromos = PromoReturnCalculator.findPromotionsForProduct(
                  _noReceiptProduct!.id,
                  _allPromotions,
                );
                if (matchedPromos.isEmpty) return const SizedBox.shrink();
                final names = matchedPromos.map((p) => p.name).join(' / ');
                return Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade400, width: 1.5),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.report_problem_rounded,
                          color: Colors.red.shade800, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '🚨 ระวัง! สินค้านี้ผูกกับโปรโมชัน: "$names"\nห้ามคืนราคาเต็มโดยไม่ตรวจใบเสร็จ (อาจซื้อจากโปร 1 แถม 1 หรือได้รับเป็นของแถมฟรี) แนะนำให้กดสลับไปแท็บ "คืนอ้างอิงบิล"!',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.red.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ]
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _noReceiptSearchCtrl,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'ค้นหาด้วยชื่อสินค้า หรือ สแกนบาร์โค้ด...',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onSubmitted: _searchNoReceiptProducts,
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: () => _searchNoReceiptProducts(_noReceiptSearchCtrl.text),
                  child: const Text('ค้นหา'),
                ),
              ],
            ),
            if (_isLoadingProducts) const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())),
            if (_noReceiptProductSuggestions.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 8),
                height: 160,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView.separated(
                  itemCount: _noReceiptProductSuggestions.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final p = _noReceiptProductSuggestions[i];
                    return ListTile(
                      dense: true,
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('฿${NumberFormat('#,##0.00').format(p.retailPrice)} | สต๊อก: ${p.stockQuantity}'),
                      trailing: ElevatedButton(
                        child: const Text('เลือก'),
                        onPressed: () {
                          _applyState(() {
                            _noReceiptProduct = p;
                            _noReceiptPriceCtrl.text = NumberFormat('#.##').format(p.retailPrice);
                            _noReceiptProductSuggestions.clear();
                          });
                        },
                      ),
                    );
                  },
                ),
              ),
          ],


          const SizedBox(height: 20),

          // Qty & Price
          const Text('2. ระบุจำนวนและราคาที่รับคืน:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _noReceiptQtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'จำนวนที่รับคืน',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  controller: _noReceiptPriceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'ราคาคืนต่อหน่วย (บาท)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Reason & Note
          const Text('3. เหตุผลการรับคืน (จำเป็น):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _noReceiptReason,
            decoration: const InputDecoration(
              labelText: 'สาเหตุการคืน',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: _PosReturnSelectionDialogState._returnReasons
                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                .toList(),
            onChanged: (v) {
              if (v != null) _applyState(() => _noReceiptReason = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noReceiptNoteCtrl,
            decoration: const InputDecoration(
              labelText: 'หมายเหตุเพิ่มเติม',
              hintText: 'ระบุรายละเอียดสภาพสินค้า หรือข้อตกลงกับลูกค้า...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),

          const SizedBox(height: 24),

          // Submit Button
          Center(
            child: SizedBox(
              width: 320,
              height: 48,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.add_shopping_cart),
                label: const Text('เพิ่มรายการคืนลงตะกร้า', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade800,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _confirmNoReceiptReturn,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
