// ignore_for_file: invalid_use_of_protected_member, library_private_types_in_public_api, use_build_context_synchronously
part of '../product_form_dialog.dart';

extension ProductFormLeftColumnExtension on _ProductFormDialogState {
  Widget _buildSectionTitle(String title) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildLeftColumnContent() {
    return Column(
      children: [
        // Image Placeholder & Basic Info Row
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image Picker Box
            InkWell(
              onTap: _pickImage,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  border: Border.all(color: Colors.grey[400]!),
                  borderRadius: BorderRadius.circular(8),
                ),
                clipBehavior: Clip.antiAlias,
                child: _buildProductImagePreview(),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                children: [
                  CustomTextField(
                    controller: _barcodeCtrl,
                    autofocus: widget.product?.barcode == null ||
                        widget
                            .product!.barcode!.isEmpty, // ✅ Auto-focus if empty
                    readOnly: widget.product?.barcode != null &&
                        widget.product!.barcode!.isNotEmpty,
                    label: 'รหัสบาร์โค้ด (Barcode)',
                    filled: widget.product?.barcode != null &&
                        widget.product!.barcode!.isNotEmpty,
                    fillColor: (widget.product?.barcode != null &&
                            widget.product!.barcode!.isNotEmpty)
                        ? Colors.grey[200]
                        : null,
                    onChanged: _schedulePrimaryBarcodeDuplicateCheck,
                    onSubmitted: (barcode) {
                      _checkPrimaryBarcodeDuplicateNow(barcode);
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: CustomTextField(
                          controller: _nameCtrl,
                          label: 'ชื่อสินค้า *',
                          validator: (v) =>
                              v == null || v.isEmpty ? 'กรุณากรอกชื่อ' : null,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'ค้นหาชื่อจากบาร์โค้ด',
                        child: IconButton.filledTonal(
                          onPressed: _showMagicSearch,
                          icon: const Icon(Icons.auto_awesome),
                          color: Colors.deepPurple,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  CustomTextField(
                    controller: _aliasCtrl,
                    label: 'ชื่อย่อ (Alias)',
                  ),
                  const SizedBox(height: 12),
                  // Product Type Searchable Dropdown
                  Row(
                    children: [
                      Expanded(
                        child: ProductTypeAutocomplete(
                          productTypes: _productTypes,
                          controller: _typeNameCtrl,
                          fieldKey: _typeFieldKey,
                          onSelected: (selection) {
                            setState(() {
                              _selectedTypeId = selection.id;
                              _typeNameCtrl.text = selection.name;
                            });
                          },
                          onChanged: (val) {
                            final match = _productTypes
                                .where((t) =>
                                    t.name.toLowerCase() == val.toLowerCase())
                                .toList();
                            if (match.isNotEmpty) {
                              setState(() {
                                _selectedTypeId = match.first.id;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _addNewProductType,
                        icon: const Icon(Icons.add_circle, color: Colors.green),
                        tooltip: 'เพิ่มประเภทสินค้าใหม่',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Unit Search Field with Add Button
                  Row(
                    children: [
                      Expanded(
                        child: UnitAutocomplete(
                          units: _units,
                          controller: _unitNameCtrl,
                          fieldKey: _unitFieldKey,
                          onSelected: (selection) {
                            setState(() {
                              _selectedUnitId = selection.id;
                              _unitNameCtrl.text = selection.name;
                            });
                          },
                          onChanged: (val) {
                            final match = _units
                                .where((u) =>
                                    u.name.toLowerCase() == val.toLowerCase())
                                .toList();
                            if (match.isNotEmpty) {
                              setState(() {
                                _selectedUnitId = match.first.id;
                              });
                            } else {
                              if (_selectedUnitId != null) {
                                setState(() => _selectedUnitId = null);
                              }
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _addNewUnit,
                        icon: const Icon(Icons.add_circle, color: Colors.green),
                        tooltip: 'เพิ่มหน่วยนับใหม่',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 16),

        // Prices Section
        _buildSectionTitle('ราคาต้นทุน & ขาย'),
        if (ref.watch(authProvider).hasPermission('view_cost')) ...[
          Row(
            children: [
              Expanded(
                child: CustomTextField(
                  controller: _costCtrl,
                  keyboardType: TextInputType.number,
                  label: '* ต้นทุนล่าสุด (Last Cost)',
                  prefixText: '฿ ',
                  selectAllOnFocus: true, // ✅ Auto-select
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                  onChanged: (val) {
                    if (widget.product == null || (double.tryParse(_avgCostCtrl.text) ?? 0) == 0) {
                      _avgCostCtrl.text = val;
                    }
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: CustomTextField(
                  controller: _avgCostCtrl,
                  keyboardType: TextInputType.number,
                  label: 'ต้นทุนเฉลี่ย (Avg Cost)',
                  prefixText: '฿ ',
                  filled: true,
                  fillColor: Colors.blue.withValues(alpha: 0.06),
                  selectAllOnFocus: true,
                  suffixIcon: const Tooltip(
                    message: 'ต้นทุนเฉลี่ยถ่วงน้ำหนัก (Moving WAC)\nคำนวณอัตโนมัติเมื่อรับสินค้าเข้าสต็อก',
                    child: Icon(Icons.info_outline, size: 18, color: Colors.blueGrey),
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: CustomTextField(
                controller: _retailPriceCtrl,
                keyboardType: TextInputType.number,
                label: '* ราคาปลีก',
                prefixText: '฿ ',
                selectAllOnFocus: true, // ✅ Auto-select
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CustomTextField(
                controller: _wholesalePriceCtrl,
                keyboardType: TextInputType.number,
                label: '* ราคาส่ง',
                prefixText: '฿ ',
                selectAllOnFocus: true, // ✅ Auto-select
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: CustomTextField(
                controller: _memberRetailPriceCtrl,
                keyboardType: TextInputType.number,
                label: 'ราคาปลีกสมาชิก',
                prefixText: '฿ ',
                selectAllOnFocus: true, // ✅ Auto-select
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CustomTextField(
                controller: _memberWholesalePriceCtrl,
                keyboardType: TextInputType.number,
                label: 'ราคาส่งสมาชิก',
                prefixText: '฿ ',
                selectAllOnFocus: true, // ✅ Auto-select
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Divider(),

        // Options
        CheckboxListTile(
          title: const Text('ไม่ตัดสต็อก'),
          value: !_trackStock, // Inverted logic for UI wording
          onChanged: (val) => setState(() => _trackStock = !val!),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),

        // ✅ Active Status Checkbox
        CheckboxListTile(
          title: const Text('ใช้งาน (Active)'),
          subtitle: const Text('หากปิด สินค้าจะไม่แสดงในหน้าจอขาย'),
          value: _isActiveProduct,
          onChanged: (val) => setState(() => _isActiveProduct = val ?? true),
          activeColor: Colors.green,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),

        // ✅ Warehouse Item Checkbox
        CheckboxListTile(
          title: const Text('สินค้าส่ง (Warehouse Item)'),
          subtitle: const Text('สินค้าชิ้นใหญ่ต้องเบิกจากโกดัง/หลังร้าน'),
          value: _isWarehouseItem,
          onChanged: (val) => setState(() => _isWarehouseItem = val ?? false),
          activeColor: Colors.deepOrange,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),

        const SizedBox(height: 16),
        // Stock Quantity Field (Restored/Added)
        CustomTextField(
          controller: _stockCtrl,
          readOnly: _components.isNotEmpty ||
              widget
                  .disableStockInput, // Lock if linked to components or disabled by PO
          label: _components.isNotEmpty
              ? 'จำนวนสต๊อก (อ้างอิงจากส่วนประกอบ)'
              : widget.disableStockInput
                  ? 'สต๊อก (จัดการผ่าน PO)'
                  : 'จำนวนสต๊อก',
          filled: _components.isNotEmpty || widget.disableStockInput,
          fillColor: (_components.isNotEmpty || widget.disableStockInput)
              ? Colors.grey[200]
              : null,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          selectAllOnFocus: true, // ✅ Auto-select
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: CustomTextField(
                controller: _reorderPointCtrl,
                label: 'จุดสั่งซื้อ (ต่ำกว่าแจ้งเตือน)',
                keyboardType: TextInputType.number,
                selectAllOnFocus: true, // ✅ Auto-select
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: ShelfAutocomplete(
                      shelves: _shelves.map((e) => e.name).toList(),
                      controller: _shelfCtrl,
                      fieldKey: _shelfFieldKey,
                      onSelected: (selection) {
                        _shelfCtrl.text = selection;
                      },
                      onChanged: (val) {
                        _shelfCtrl.text = val;
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle, color: Colors.blue),
                    onPressed: _addNewShelf,
                    tooltip: 'เพิ่มชั้นวางใหม่',
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CustomTextField(
                controller: _pointsCtrl,
                label: 'แต้มสะสม',
                keyboardType: TextInputType.number,
                selectAllOnFocus: true, // ✅ Auto-select
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<VatType>(
                initialValue: _selectedVat, // Use initialValue instead of value
                decoration: const InputDecoration(
                  labelText: 'VAT',
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                ),
                isExpanded: true,
                items: VatType.values
                    .map((v) => DropdownMenuItem(
                          value: v,
                          child: Text(v.label, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedVat = val);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CustomTextField(
                controller: _supplierNameCtrl,
                readOnly: true,
                label: 'ผู้ขาย',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: _openSupplierSearch,
                ),
                onTap: _openSupplierSearch,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _notesCtrl,
          minLines: 3,
          maxLines: 5,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            labelText: 'หมายเหตุ / บันทึกช่วยจำ (Notes)',
            hintText: 'เขียนข้อความเตือนความจำสำหรับสินค้านี้ เช่น แหล่งซื้อ, สินค้าทดแทน, ข้อควรระวัง...',
            alignLabelWithHint: true,
            border: const OutlineInputBorder(),
            filled: true,
            fillColor: Colors.amber.withValues(alpha: 0.05),
            prefixIcon: const Padding(
              padding: EdgeInsets.only(bottom: 36),
              child: Icon(Icons.sticky_note_2_outlined, color: Colors.amber),
            ),
          ),
        ),
        if (widget.product != null &&
            (_components.isNotEmpty || _parentLinks.isNotEmpty)) ...[
          const SizedBox(height: 16),
          _buildLeftLinkageSummaryBanner(),
        ],
      ],
    );
  }

  Widget _buildLeftLinkageSummaryBanner() {
    final hasInactiveLink = _components.any((c) => c.childIsActive == false) ||
        _parentLinks.any((p) => p.parentIsActive == false);
    final bgColor = hasInactiveLink ? Colors.orange.shade50 : Colors.purple.shade50;
    final borderColor =
        hasInactiveLink ? Colors.orange.shade300 : Colors.purple.shade200;
    final accentColor =
        hasInactiveLink ? Colors.orange.shade900 : Colors.purple.shade900;

    return InkWell(
      onTap: () => setState(() => _activeTab = 0),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(
              hasInactiveLink ? Icons.warning_amber_rounded : Icons.link,
              color: accentColor,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'สถานะการผูกสินค้า (product_components)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: accentColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (_components.isNotEmpty)
                        'ใช้ส่วนประกอบลูก ${_components.length} รายการ',
                      if (_parentLinks.isNotEmpty)
                        'ถูกสินค้าตัวแม่ผูกใช้ ${_parentLinks.length} รายการ',
                      if (hasInactiveLink) 'พบรายการปิดขายค้างผูกอยู่',
                    ].join(' • '),
                    style: TextStyle(fontSize: 12, color: accentColor),
                  ),
                ],
              ),
            ),
            Text(
              'ดู/จัดการ >',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: accentColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProductImagePreview() {
    if (_pickedImage != null) {
      return Image.file(
        File(_pickedImage!.path),
        width: 120,
        height: 120,
        fit: BoxFit.cover,
      );
    }
    final rawUrl = widget.product?.imageUrl;
    if (rawUrl != null && rawUrl.trim().isNotEmpty) {
      final provider = ProductImageHelper.getImageProvider(rawUrl);
      if (provider != null) {
        return Image(
          image: provider,
          width: 120,
          height: 120,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return _buildEmptyImagePlaceholder();
          },
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
        );
      }
    }
    return _buildEmptyImagePlaceholder();
  }

  Widget _buildEmptyImagePlaceholder() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: const [
        Icon(Icons.add_a_photo, size: 32, color: Colors.grey),
        SizedBox(height: 4),
        Text('เลือกรูป', style: TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }
}

