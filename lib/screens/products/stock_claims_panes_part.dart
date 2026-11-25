part of 'stock_write_off_claims_screen.dart';

extension _StockClaimsPanes on _StockWriteOffClaimsScreenState {
  // ---------------------------------------------------------
  // 📝 Left Pane: Form
  // ---------------------------------------------------------
  Widget _buildFormPane() {
    return Container(
      color: Colors.grey.shade50,
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Category Segment
            Text(
              'เลือกหมวดการตัดสต็อก [F3]:',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<SpecialStockType>(
              segments: SpecialStockType.values.map((t) {
                return ButtonSegment<SpecialStockType>(
                  value: t,
                  icon: Icon(t.icon, size: 16),
                  label: Text(
                    t == SpecialStockType.useInternal
                        ? 'ใช้เอง'
                        : t == SpecialStockType.damageLoss
                            ? 'ชำรุด'
                            : 'รอเคลม',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                );
              }).toList(),
              selected: {_selectedType},
              onSelectionChanged: (set) {
                _applyState(() => _selectedType = set.first);
              },
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return _selectedType.color.withValues(alpha: 0.15);
                  }
                  return Colors.white;
                }),
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return _selectedType.color;
                  }
                  return Colors.grey.shade700;
                }),
              ),
            ),
            const SizedBox(height: 16),

            // Product Selector Card
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _selectedProduct != null
                      ? _selectedType.color
                      : Colors.grey.shade300,
                  width: _selectedProduct != null ? 1.5 : 1,
                ),
              ),
              child: _selectedProduct == null
                  ? Column(
                      children: [
                        Icon(Icons.qr_code_scanner_rounded,
                            size: 36, color: Colors.grey.shade400),
                        const SizedBox(height: 8),
                        const Text(
                          'ยังไม่ได้เลือกสินค้า',
                          style: TextStyle(color: Colors.grey, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        CustomButton(
                          label: 'ค้นหาสินค้า / บาร์โค้ด [F2]',
                          icon: Icons.search,
                          onPressed: _selectProduct,
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: _selectedType.color.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.inventory_2_rounded,
                                  color: _selectedType.color, size: 20),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedProduct!.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (_selectedProduct!.barcode != null)
                                    Text(
                                      'บาร์โค้ด: ${_selectedProduct!.barcode}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit, size: 18),
                              tooltip: 'เปลี่ยนสินค้า',
                              onPressed: _selectProduct,
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'สต็อกคงเหลือปัจจุบัน:',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey.shade600),
                            ),
                            Text(
                              '${_selectedProduct!.stockQuantity.toStringAsFixed(0)} ${_selectedProduct!.unit}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.blueGrey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),

            // Quantity Input
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'จำนวนที่ตัดออก',
                      suffixText: _selectedProduct?.unit ?? 'หน่วย',
                      border: const OutlineInputBorder(),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  icon: const Icon(Icons.remove),
                  onPressed: () {
                    final cur = double.tryParse(_qtyCtrl.text) ?? 1.0;
                    if (cur > 1) _qtyCtrl.text = (cur - 1).toStringAsFixed(0);
                  },
                ),
                IconButton.filledTonal(
                  icon: const Icon(Icons.add),
                  onPressed: () {
                    final cur = double.tryParse(_qtyCtrl.text) ?? 1.0;
                    _qtyCtrl.text = (cur + 1).toStringAsFixed(0);
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Quick Chips
            Text(
              'เหตุผลด่วน (แตะเลือก):',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: (_quickChips[_selectedType] ?? []).map((chip) {
                return ActionChip(
                  label: Text(chip, style: const TextStyle(fontSize: 11)),
                  backgroundColor: Colors.white,
                  side: BorderSide(color: Colors.grey.shade300),
                  onPressed: () => _applyState(() => _reasonCtrl.text = chip),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),

            // Reason Input
            TextField(
              controller: _reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'สาเหตุ / จุดนำไปใช้งาน / อาการชำรุด *',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 10),

            // Extra Expense & Note Section
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _hasExtraExpense
                    ? Colors.orange.shade50
                    : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _hasExtraExpense
                      ? Colors.orange.shade400
                      : Colors.grey.shade300,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: Colors.orange.shade800,
                    title: const Text(
                      '💰 มีค่าใช้จ่ายเพิ่มเติม (ค่าซ่อม/ค่าส่งเคลม/ค่าอะไหล่)',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    value: _hasExtraExpense,
                    onChanged: (v) =>
                        _applyState(() => _hasExtraExpense = v ?? false),
                  ),
                  if (_hasExtraExpense) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        SizedBox(
                          width: 130,
                          child: TextField(
                            controller: _expenseAmountCtrl,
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
                            controller: _expenseNoteCtrl,
                            decoration: const InputDecoration(
                              labelText: 'หมายเหตุค่าใช้จ่าย (เช่น ค่าขนส่ง/ค่าซ่อม)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Conditional Inputs for CLAIM_PENDING
            if (_selectedType == SpecialStockType.claimPending) ...[
              TextField(
                controller: _serialCtrl,
                decoration: const InputDecoration(
                  labelText: 'Serial Number / หมายเลขเครื่อง (ถ้ามี)',
                  prefixIcon: Icon(Icons.tag_rounded),
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<Supplier>(
                initialValue: _selectedSupplier,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'ซัพพลายเออร์ / ตัวแทนจำหน่าย',
                  prefixIcon: Icon(Icons.business_rounded),
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                items: _suppliers.map((s) {
                  return DropdownMenuItem<Supplier>(
                    value: s,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: (val) => _applyState(() => _selectedSupplier = val),
              ),
              const SizedBox(height: 14),
            ],

            // Image Attachment Box (With Pasteboard Ctrl+V support)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'รูปถ่ายสภาพสินค้า / หลักฐาน:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      if (_attachedImageBytes != null)
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                          tooltip: 'ลบรูป',
                          onPressed: () => _applyState(() {
                            _attachedImageBytes = null;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_attachedImageBytes != null)
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          _attachedImageBytes!,
                          height: 120,
                          fit: BoxFit.cover,
                        ),
                      ),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.paste_rounded, size: 16),
                            label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 11)),
                            onPressed: _pasteImageFromClipboard,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.folder_open, size: 16),
                            label: const Text('เลือกไฟล์', style: TextStyle(fontSize: 11)),
                            onPressed: _pickImageFile,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Submit Button
            ElevatedButton.icon(
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(
                _isSubmitting
                    ? 'กำลังบันทึก...'
                    : 'ยืนยันตัดสต็อก ${_selectedType.label} [F10]',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedType.color,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _isSubmitting ? null : _submitForm,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // 📋 Right Pane: Claims Board & Write-Off History
  // ---------------------------------------------------------
  Widget _buildBoardPane() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Bar with Mode Switcher
          Row(
            children: [
              SegmentedButton<int>(
                segments: [
                  ButtonSegment<int>(
                    value: 0,
                    icon: const Icon(Icons.dashboard_customize_rounded, size: 16),
                    label: Text(
                      'กระดานของรอเคลม (${_claims.length})',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    icon: const Icon(Icons.history_edu_rounded, size: 16),
                    label: Text(
                      'ประวัติตัดใช้เอง / ชำรุด / รอเคลม (${_historyRows.length})',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                  ),
                ],
                selected: {_rightTabIndex},
                onSelectionChanged: (s) {
                  _applyState(() => _rightTabIndex = s.first);
                  if (s.first == 0) {
                    _loadClaims();
                  } else {
                    _loadHistory();
                  }
                },
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'รีเฟรชข้อมูล',
                onPressed: () {
                  _loadClaims();
                  _loadHistory();
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_rightTabIndex == 1)
            Expanded(child: _buildHistoryPane())
          else ...[

          // Filters Row
          Row(
            children: [
              // Search Input
              Expanded(
                child: TextField(
                  controller: _boardSearchCtrl,
                  decoration: InputDecoration(
                    hintText: 'ค้นหาเลขที่เคลม, สินค้า, S/N, ซัพพลายเออร์...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _boardSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _boardSearchCtrl.clear();
                              _loadClaims();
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
                  onSubmitted: (_) => _loadClaims(),
                ),
              ),
              const SizedBox(width: 12),
              // Status Filter Chips
              Wrap(
                spacing: 6,
                children: [
                  _buildFilterChip('ทั้งหมด', 'ALL'),
                  _buildFilterChip('🟡 รอส่งโรงงาน', 'PENDING'),
                  _buildFilterChip('🔵 ส่งโรงงานแล้ว', 'SENT_SUPPLIER'),
                  _buildFilterChip('🟢 เคลมสำเร็จ', 'RESOLVED_REPLACED'),
                  _buildFilterChip('🔴 เคลมไม่ได้', 'REJECTED'),
                ],
              ),
            ],
          ),
          const Divider(height: 24),

          // Claims Content
          Expanded(
            child: _isLoadingClaims
                ? const Center(child: CircularProgressIndicator())
                : _claims.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.inventory_rounded,
                                size: 54, color: Colors.grey.shade300),
                            const SizedBox(height: 12),
                            Text(
                              'ไม่มีรายการของรอเคลมในสถานะนี้',
                              style: TextStyle(
                                  color: Colors.grey.shade500, fontSize: 14),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: _claims.length,
                        itemBuilder: (context, index) {
                          final claim = _claims[index];
                          return _buildClaimCard(claim);
                        },
                      ),
          ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // 📜 History Pane (ประวัติตัดใช้เอง / ชำรุด / รอเคลม + หมายเหตุค่าใช้จ่าย)
  // ---------------------------------------------------------
}
