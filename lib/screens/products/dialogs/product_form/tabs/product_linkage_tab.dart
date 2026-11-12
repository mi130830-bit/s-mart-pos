// ignore_for_file: invalid_use_of_protected_member, library_private_types_in_public_api, use_build_context_synchronously
part of '../product_form_dialog.dart';

extension ProductLinkageTabExtension on _ProductFormDialogState {
  Widget _buildLinkageContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Search & Add
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue[50],
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue[100]!),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'เชื่อมโยงส่วนประกอบลูก (สินค้านี้เป็นตัวแม่/แพ็คชุด)',
                  style: TextStyle(
                      color: Colors.blue[900], fontWeight: FontWeight.w600),
                ),
              ),
              CustomButton(
                onPressed: _addComponent,
                icon: Icons.search,
                label: 'ค้นหาสินค้าเชื่อมโยง',
                type: ButtonType.primary,
                backgroundColor: Colors.blue[700],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          color: Colors.grey[800],
          child: const Row(
            children: [
              Expanded(
                  flex: 4,
                  child: Text('ชื่อสินค้า (ส่วนประกอบลูก)',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold))),
              Expanded(
                  flex: 2,
                  child: Text('ต้นทุน/หน่วย',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold))),
              Expanded(
                  flex: 2,
                  child: Text('สัดส่วน (Qty)',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold))),
              SizedBox(
                  width: 40,
                  child: Text('ลบ',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center)),
            ],
          ),
        ),

        // Child Components List
        Expanded(
          flex: _parentLinks.isEmpty ? 3 : 2,
          child: _components.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.link_off,
                          size: _parentLinks.isEmpty ? 56 : 36,
                          color: Colors.grey[300]),
                      const SizedBox(height: 8),
                      Text('ไม่มีส่วนประกอบลูกที่ผูกอยู่',
                          style:
                              TextStyle(color: Colors.grey[500], fontSize: 14)),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: _components.length,
                  separatorBuilder: (ctx, i) => const Divider(height: 1),
                  itemBuilder: (ctx, index) {
                    final comp = _components[index];
                    return ComponentRow(
                      key: ValueKey(comp.childProductId),
                      component: comp,
                      index: index,
                      onQuantityChanged: (val) {
                        setState(() {
                          _components[index] = ProductComponent(
                            id: comp.id,
                            parentProductId: comp.parentProductId,
                            childProductId: comp.childProductId,
                            quantity: val,
                            childProductName: comp.childProductName,
                            childProductBarcode: comp.childProductBarcode,
                            childProductCost: comp.childProductCost,
                            childProductUnit: comp.childProductUnit,
                            childProductStock: comp.childProductStock,
                            childIsActive: comp.childIsActive,
                          );
                          _calculateCostAndStockFromComponents();
                        });
                      },
                      onDelete: () {
                        setState(() {
                          _components.removeAt(index);
                          _calculateCostAndStockFromComponents();
                        });
                      },
                    );
                  },
                ),
        ),

        // Summary Footer
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: Colors.grey[100],
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('รวมต้นทุนจากส่วนประกอบ:',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              Text(
                '${_calculateTotalCostValue().toStringAsFixed(2)} บาท',
                style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Colors.blue),
              ),
            ],
          ),
        ),

        if (widget.product != null) ...[
          const SizedBox(height: 12),
          _buildParentLinksSection(),
        ],
      ],
    );
  }

  Widget _buildParentLinksSection() {
    return Expanded(
      flex: _components.isEmpty ? 3 : 2,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: Colors.deepPurple.shade100),
          borderRadius: BorderRadius.circular(8),
          color: Colors.deepPurple.shade50.withValues(alpha: 0.25),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.deepPurple.shade50,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(7),
                  topRight: Radius.circular(7),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.account_tree_outlined,
                      size: 18, color: Colors.deepPurple.shade800),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'สินค้าตัวแม่ที่ผูกใช้สินค้านี้อยู่ (${_parentLinks.length} รายการ)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.deepPurple.shade900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _parentLinks.isEmpty
                  ? Center(
                      child: Text(
                        'ไม่มีสินค้าตัวแม่ผูกใช้งานรายการนี้',
                        style: TextStyle(color: Colors.grey[600], fontSize: 13),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: _parentLinks.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (ctx, index) {
                        final link = _parentLinks[index];
                        final isInactive = link.parentIsActive == false;
                        final qtyLabel = link.quantity
                            .toStringAsFixed(4)
                            .replaceFirst(RegExp(r'\.?0+$'), '');
                        final stockLabel = (link.parentProductStock ?? 0)
                            .toStringAsFixed(2)
                            .replaceFirst(RegExp(r'\.?0+$'), '');
                        return ListTile(
                          dense: true,
                          tileColor: isInactive
                              ? Colors.orange.shade50.withValues(alpha: 0.7)
                              : Colors.white,
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  link.parentProductName ??
                                      'สินค้า #${link.parentProductId}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isInactive
                                        ? Colors.grey[700]
                                        : Colors.black87,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isInactive
                                      ? Colors.red.shade50
                                      : Colors.green.shade50,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: isInactive
                                        ? Colors.red.shade300
                                        : Colors.green.shade300,
                                  ),
                                ),
                                child: Text(
                                  isInactive ? 'ปิดขาย (Inactive)' : 'Active',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isInactive
                                        ? Colors.red.shade700
                                        : Colors.green.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            'ID #${link.parentProductId}'
                            '${(link.parentProductBarcode ?? '').isNotEmpty ? ' • ${link.parentProductBarcode}' : ''}'
                            ' • ใช้สัดส่วน $qtyLabel'
                            ' • สต๊อกตัวแม่: $stockLabel ${link.parentProductUnit ?? ''}',
                            style: TextStyle(
                                fontSize: 12, color: Colors.grey[700]),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'เปิดดูสินค้าตัวแม่',
                                icon: const Icon(Icons.open_in_new,
                                    size: 18, color: Colors.blue),
                                onPressed: () =>
                                    _openLinkedProduct(link.parentProductId),
                              ),
                              IconButton(
                                tooltip: 'ยกเลิกการผูก',
                                icon: const Icon(Icons.link_off,
                                    size: 18, color: Colors.red),
                                onPressed: () => _unlinkParentLink(link),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  double _calculateTotalCostValue() {
    double total = 0;
    for (var comp in _components) {
      total += (comp.childProductCost ?? 0) * comp.quantity;
    }
    return total;
  }

  // --- ฟังก์ชัน BOM ---
  Future<void> _addComponent() async {
    final selectedProduct = await showDialog<Product>(
      context: context,
      builder: (ctx) =>
          ProductSearchDialogForSelect(repo: widget.repo), // Pass repo here
    );

    if (selectedProduct != null) {
      if (_components.any((c) => c.childProductId == selectedProduct.id)) {
        if (!mounted) return;
        AlertService.show(
          context: context,
          message: 'สินค้านี้ถูกเพิ่มไปแล้ว',
          type: 'warning',
        );
        return;
      }

      if (widget.product != null && selectedProduct.id == widget.product!.id) {
        if (!mounted) return;
        AlertService.show(
          context: context,
          message: 'ไม่สามารถเลือกตัวเองเป็นส่วนประกอบได้',
          type: 'warning',
        );
        return;
      }

      // Find unit name
      String unitName = 'หน่วย';
      if (selectedProduct.unitId != null) {
        final foundUnit = _units.firstWhere(
          (u) => u.id == selectedProduct.unitId,
          orElse: () => Unit(id: 0, name: 'หน่วย'),
        );
        unitName = foundUnit.name;
      }

      setState(() {
        _components.add(ProductComponent(
          id: 0,
          parentProductId: widget.product?.id ?? 0,
          childProductId: selectedProduct.id,
          quantity: 1.0,
          childProductName: selectedProduct.name,
          childProductBarcode: selectedProduct.barcode,
          childProductCost: selectedProduct.costPrice,
          childProductUnit: unitName,
          childProductStock: selectedProduct.stockQuantity, // Added stock
          childIsActive: selectedProduct.isActive,
        ));
      });
      _calculateCostAndStockFromComponents(); // Update immediately
    }
  }

  void _calculateCostAndStockFromComponents() {
    double totalCost = 0;
    double maxPossibleStock = double.infinity;
    bool hasComponents = false;

    for (var comp in _components) {
      double childCost = comp.childProductCost ?? 0;
      totalCost += childCost * comp.quantity;

      // Stock Calculation
      if (comp.quantity > 0) {
        hasComponents = true;
        double childStock = comp.childProductStock ?? 0;
        double possible = childStock / comp.quantity;
        if (possible < maxPossibleStock) {
          maxPossibleStock = possible;
        }
      }
    }

    setState(() {
      _costCtrl.text = totalCost.toStringAsFixed(2);
      if (hasComponents && maxPossibleStock != double.infinity) {
        _stockCtrl.text = maxPossibleStock.floor().toString();
      }
    });

    AlertService.show(
      context: context,
      message:
          'คำนวณต้นทุน: $totalCost, สต็อกสูงสุด: ${hasComponents && maxPossibleStock != double.infinity ? maxPossibleStock.floor() : "N/A"}',
      type: 'info',
    );
  }
}
