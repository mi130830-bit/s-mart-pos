part of 'stock_write_off_claims_screen.dart';

extension _StockClaimsHistory on _StockWriteOffClaimsScreenState {
  Widget _buildHistoryPane() {
    double totalCostVal = 0.0;
    int expenseCount = 0;
    for (final r in _historyRows) {
      final qty = (double.tryParse((r['quantityChange'] ?? r['changeAmount'])?.toString() ?? '0') ?? 0.0).abs();
      final cost = double.tryParse(r['costPrice']?.toString() ?? '0') ?? 0.0;
      final type = r['transactionType']?.toString() ?? '';
      if (type != 'CLAIM_RESOLVED') {
        totalCostVal += qty * cost;
      }
      final note = r['note']?.toString() ?? '';
      if (note.contains('มีค่าใช้จ่าย')) {
        expenseCount++;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Summary strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.indigo.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.indigo.shade100),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('รายการทั้งหมด: ${_historyRows.length} รายการ',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(
                'รายการที่มีค่าใช้จ่าย: $expenseCount รายการ',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.orange.shade900),
              ),
              Text(
                'มูลค่าต้นทุนสินค้าที่ตัดรวม: ฿${totalCostVal.toStringAsFixed(2)}',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.indigo.shade900),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Filters + Search
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _historySearchCtrl,
                decoration: InputDecoration(
                  hintText: 'ค้นหาชื่อสินค้า, สาเหตุ, หมายเหตุค่าใช้จ่าย...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _historySearchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _historySearchCtrl.clear();
                            _loadHistory();
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onSubmitted: (_) => _loadHistory(),
              ),
            ),
            const SizedBox(width: 10),
            Wrap(
              spacing: 6,
              children: [
                _buildHistoryTypeChip('ทั้งหมด', 'ALL'),
                _buildHistoryTypeChip('🏢 ใช้เอง', 'USE_INTERNAL'),
                _buildHistoryTypeChip('⚠️ ชำรุด', 'DAMAGE_LOSS'),
                _buildHistoryTypeChip('🔧 รอเคลม', 'CLAIM_PENDING'),
                FilterChip(
                  label: const Text('💰 มีค่าใช้จ่าย',
                      style: TextStyle(fontSize: 11)),
                  selected: _onlyWithExpenseFilter,
                  selectedColor: Colors.orange.shade100,
                  onSelected: (val) {
                    _applyState(() => _onlyWithExpenseFilter = val);
                    _loadHistory();
                  },
                ),
              ],
            ),
          ],
        ),
        const Divider(height: 20),

        Expanded(
          child: _isLoadingHistory
              ? const Center(child: CircularProgressIndicator())
              : _historyRows.isEmpty
                  ? Center(
                      child: Text(
                        'ไม่พบประวัติการตัดสต็อกในตัวกรองนี้',
                        style: TextStyle(
                            color: Colors.grey.shade500, fontSize: 14),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _historyRows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) =>
                          _buildHistoryCard(_historyRows[idx]),
                    ),
        ),
      ],
    );
  }

  Widget _buildHistoryTypeChip(String label, String typeCode) {
    final isSelected = _historyTypeFilter == typeCode;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: isSelected,
      onSelected: (val) {
        if (val) {
          _applyState(() => _historyTypeFilter = typeCode);
          _loadHistory();
        }
      },
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> row) {
    final int id = int.tryParse(row['id']?.toString() ?? '0') ?? 0;
    final String type = row['transactionType']?.toString() ?? '';
    final String productName = row['productName']?.toString() ?? '-';
    final double changeAmt =
        double.tryParse((row['quantityChange'] ?? row['changeAmount'])?.toString() ?? '0') ?? 0.0;
    final double cost =
        double.tryParse(row['costPrice']?.toString() ?? '0') ?? 0.0;
    final String note = row['note']?.toString() ?? '-';
    final String createdAt =
        row['createdAt']?.toString().substring(0, 16) ?? '-';
    final bool hasExpense = note.contains('มีค่าใช้จ่าย');

    Color badgeColor = Colors.blueGrey;
    String typeLabel = type;
    IconData icon = Icons.inventory_2_outlined;
    if (type == 'USE_INTERNAL') {
      badgeColor = Colors.teal.shade700;
      typeLabel = '🏢 เบิกใช้เองในร้าน';
      icon = Icons.storefront_rounded;
    } else if (type == 'DAMAGE_LOSS') {
      badgeColor = Colors.red.shade700;
      typeLabel = '⚠️ ของชำรุดเสียหาย';
      icon = Icons.broken_image_outlined;
    } else if (type == 'CLAIM_PENDING') {
      badgeColor = Colors.orange.shade800;
      typeLabel = '🔧 ของรอเคลมโรงงาน';
      icon = Icons.build_circle_outlined;
    } else if (type == 'CLAIM_RESOLVED') {
      badgeColor = Colors.green.shade700;
      typeLabel = '🟢 เคลมสำเร็จ (รับคืนสต็อก)';
      icon = Icons.check_circle_outline;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: hasExpense ? Colors.orange.shade50.withValues(alpha: 0.4) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasExpense ? Colors.orange.shade300 : Colors.grey.shade200,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: badgeColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        typeLabel,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: badgeColor),
                      ),
                    ),
                    if (hasExpense) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade800,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '💰 มีค่าใช้จ่าย',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white),
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text(createdAt,
                        style: TextStyle(
                            fontSize: 11, color: Colors.grey.shade600)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  productName,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 3),
                Text(
                  'สาเหตุ / หมายเหตุ: $note',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade800),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${changeAmt > 0 ? "+" : ""}${changeAmt.toStringAsFixed(0)} ชิ้น',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: changeAmt < 0 ? Colors.red.shade700 : Colors.green.shade700,
                ),
              ),
              if (cost > 0)
                Text(
                  'ทุนรวม ฿${(changeAmt.abs() * cost).toStringAsFixed(2)}',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                icon: const Icon(Icons.edit_note, size: 15),
                label: const Text('หมายเหตุ/ค่าใช้จ่าย',
                    style: TextStyle(fontSize: 11)),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                onPressed: () =>
                    _showEditHistoryNoteDialog(id, productName, note),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showEditHistoryNoteDialog(
      int ledgerId, String productName, String currentNote) {
    final noteCtrl = TextEditingController(text: currentNote);
    final expAmtCtrl = TextEditingController();
    final expDetailCtrl = TextEditingController();
    bool addExpenseTag = currentNote.contains('มีค่าใช้จ่าย');

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.edit_note, color: Colors.indigo),
                SizedBox(width: 8),
                Text('แก้ไขหมายเหตุ / บันทึกค่าใช้จ่าย'),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('สินค้า: $productName',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'สาเหตุ / หมายเหตุหลัก',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                        '💰 แนบป้าย "มีค่าใช้จ่าย" เพิ่มเติมในรายการนี้'),
                    value: addExpenseTag,
                    onChanged: (v) =>
                        setModalState(() => addExpenseTag = v ?? false),
                  ),
                  if (addExpenseTag) ...[
                    Row(
                      children: [
                        SizedBox(
                          width: 140,
                          child: TextField(
                            controller: expAmtCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'จำนวนเงิน (฿)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: expDetailCtrl,
                            decoration: const InputDecoration(
                              labelText: 'รายละเอียดค่าใช้จ่าย (เช่น ค่าซ่อม/ค่าส่ง)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ยกเลิก'),
              ),
              ElevatedButton(
                onPressed: () async {
                  String updated = noteCtrl.text.trim();
                  if (addExpenseTag && !updated.contains('[มีค่าใช้จ่าย')) {
                    final amt = double.tryParse(expAmtCtrl.text.trim()) ?? 0.0;
                    final det = expDetailCtrl.text.trim();
                    final amtStr =
                        amt > 0 ? '฿${amt.toStringAsFixed(2)}' : 'มีค่าใช้จ่าย';
                    final detStr = det.isNotEmpty ? ' - $det' : '';
                    updated = '$updated [มีค่าใช้จ่าย: $amtStr$detStr]';
                  }
                  Navigator.pop(ctx);
                  final ok = await _stockRepo.updateSpecialStockLedgerNote(
                    ledgerId: ledgerId,
                    note: updated,
                  );
                  if (ok) {
                    _loadHistory();
                    if (mounted) {
                      AlertService.show(
                        context: this.context,
                        message: 'อัปเดตหมายเหตุเรียบร้อยแล้ว',
                        type: 'success',
                      );
                    }
                  }
                },
                child: const Text('บันทึก'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFilterChip(String label, String statusCode) {
    final isSelected = _selectedStatusFilter == statusCode;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: isSelected,
      onSelected: (val) {
        if (val) {
          _applyState(() => _selectedStatusFilter = statusCode);
          _loadClaims();
        }
      },
    );
  }

  Widget _buildClaimCard(StockClaim claim) {
    return Card(
      elevation: 1.5,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: claim.isOverdue ? Colors.red.shade400 : Colors.grey.shade200,
          width: claim.isOverdue ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Claim No & Status Badge & SLA
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    claim.claimNo,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Colors.indigo.shade800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: claim.status.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      Icon(claim.status.icon,
                          size: 14, color: claim.status.color),
                      const SizedBox(width: 4),
                      Text(
                        claim.status.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: claim.status.color,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                // SLA Tag
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: claim.slaColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: claim.slaColor.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_rounded,
                          size: 13, color: claim.slaColor),
                      const SizedBox(width: 4),
                      Text(
                        '⏱️ ${claim.slaLabel} ${claim.isOverdue ? "(ตามเซลส์ด่วน!)" : ""}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: claim.slaColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Product Details
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        claim.productName,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'จำนวน: ${claim.quantity.toStringAsFixed(0)} ${claim.unit}'
                        '${claim.serialNumber != null && claim.serialNumber!.isNotEmpty ? " | S/N: ${claim.serialNumber}" : ""}'
                        '${claim.supplierName != null && claim.supplierName!.isNotEmpty ? " | ซัพพลายเออร์: ${claim.supplierName}" : ""}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'สาเหตุ: ${claim.reason}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.blueGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                // Actions Toolbar
                Row(
                  children: [
                    // พิมพ์สลิป 80mm
                    IconButton(
                      icon: const Icon(Icons.print_outlined, size: 20),
                      tooltip: 'พิมพ์สลิปเคลม 80mm (เก็บที่ร้าน/แปะเครื่อง)',
                      onPressed: () {
                        _executePrint(
                          type: SpecialStockType.claimPending,
                          productName: claim.productName,
                          quantity: claim.quantity,
                          unit: claim.unit,
                          reason: claim.reason,
                          claimNo: claim.claimNo,
                          staffName: claim.createdByName ?? 'แคชเชียร์',
                          claim: claim,
                        );
                      },
                    ),
                    // พิมพ์ฟอร์มมาตรฐาน A4
                    IconButton(
                      icon: const Icon(Icons.description_outlined, size: 20),
                      tooltip: 'พิมพ์ใบเคลมมาตรฐาน A4 (แนบกล่อง)',
                      onPressed: () {
                        _executePrint(
                          type: SpecialStockType.claimPending,
                          productName: claim.productName,
                          quantity: claim.quantity,
                          unit: claim.unit,
                          reason: claim.reason,
                          claimNo: claim.claimNo,
                          staffName: claim.createdByName ?? 'แคชเชียร์',
                          useA4: true,
                          claim: claim,
                        );
                      },
                    ),
                    // ปุ่มเปลี่ยนสถานะเป็นส่งโรงงาน
                    if (claim.status == StockClaimStatus.pending)
                      ElevatedButton.icon(
                        icon: const Icon(Icons.local_shipping_rounded, size: 14),
                        label: const Text('ส่งโรงงานแล้ว', style: TextStyle(fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: () => _updateClaimStatus(claim, 'SENT_SUPPLIER'),
                      ),
                    // ปุ่มปิดงานเคลม & ยกเลิก
                    if (claim.status == StockClaimStatus.pending ||
                        claim.status == StockClaimStatus.sentSupplier) ...[
                      const SizedBox(width: 6),
                      ElevatedButton.icon(
                        icon: const Icon(Icons.check_circle_rounded, size: 14),
                        label: const Text('ปิดงานเคลม', style: TextStyle(fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: () => _showResolveClaimDialog(claim),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.cancel_outlined, size: 14),
                        label: const Text('ยกเลิก', style: TextStyle(fontSize: 11)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red.shade700,
                          side: BorderSide(color: Colors.red.shade300),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: () => _showCancelClaimDialog(claim),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
