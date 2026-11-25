import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart'; // âœ… Import Decimal
import 'package:uuid/uuid.dart';
import '../../repositories/purchase_repository.dart';
import '../../repositories/product_repository.dart';
import '../../models/supplier.dart';
import '../../models/product.dart';
import '../products/widgets/product_search_dialog_for_select.dart';
import '../../services/alert_service.dart';
import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/custom_buttons.dart';
import '../products/widgets/supplier_search_dialog.dart';

class CreatePurchaseOrderScreen extends StatefulWidget {
  const CreatePurchaseOrderScreen({super.key});

  @override
  State<CreatePurchaseOrderScreen> createState() =>
      _CreatePurchaseOrderScreenState();
}

class _CreatePurchaseOrderScreenState extends State<CreatePurchaseOrderScreen> {
  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final String _createOperationKey = const Uuid().v4();

  Supplier? _selectedSupplier;
  final List<Map<String, dynamic>> _orderItems = [];

  bool _isLoading = false;
  String? _note;
  // [TAX-PHASE1] เลขที่ใบกำกับภาษีจากผู้ขาย ม.87(2)
  final TextEditingController _supplierInvoiceNoCtrl = TextEditingController();
  String _ownerType = 'PERSONAL_OLD'; // ✅ แยกกองสต๊อกรับเข้า: 'PERSONAL_OLD' (ร้านเดิม) vs 'COMPANY' (บริษัทใหม่)

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _supplierInvoiceNoCtrl.dispose();
    super.dispose();
  }

  void _addItem(Product product) {
    setState(() {
      // Check if already exists
      final index =
          _orderItems.indexWhere((item) => item['productId'] == product.id);

      // âœ… Use Decimal for internal values
      final Decimal cost = Decimal.parse(product.costPrice.toString());

      if (index >= 0) {
        // Increment quantity
        Decimal currentQty = _orderItems[index]['quantity'] as Decimal;
        Decimal newQty = currentQty + Decimal.one;
        Decimal currentCost = _orderItems[index]['costPrice'] as Decimal;

        _orderItems[index]['quantity'] = newQty;
        _orderItems[index]['total'] = newQty * currentCost;
      } else {
        _orderItems.add({
          'productId': product.id,
          'productName': product.name,
          'quantity': Decimal.one, // âœ… 1.0 -> Decimal
          'costPrice': cost,
          'total': cost, // 1 * cost
        });
      }
    });
  }

  // âœ… Computed property using Decimal
  Decimal get _totalAmount => _orderItems.fold(
      Decimal.zero, (sum, item) => sum + (item['total'] as Decimal));

  Future<void> _savePO() async {
    if (_selectedSupplier == null) {
      AlertService.show(
        context: context,
        message: 'à¸à¸£à¸¸à¸“à¸²à¹€à¸¥à¸·à¸­à¸à¸œà¸¹à¹‰à¸ˆà¸³à¸«à¸™à¹ˆà¸²à¸¢',
        type: 'warning',
      );
      return;
    }
    if (_orderItems.isEmpty) {
      AlertService.show(
        context: context,
        message: 'à¸à¸£à¸¸à¸“à¸²à¹€à¸žà¸´à¹ˆà¸¡à¸£à¸²à¸¢à¸à¸²à¸£à¸ªà¸´à¸™à¸„à¹‰à¸²',
        type: 'warning',
      );
      return;
    }

    setState(() => _isLoading = true);

    // âœ… Convert items back to double for Repository (API Contract)
    final List<Map<String, dynamic>> itemsForRepo = _orderItems.map((item) {
      return {
        'productId': item['productId'],
        'productName': item['productName'],
        'quantity': (item['quantity'] as Decimal).toDouble(),
        'costPrice': (item['costPrice'] as Decimal).toDouble(),
        'total': (item['total'] as Decimal).toDouble(),
      };
    }).toList();

    final poId = await _purchaseRepo.createPO(
      idempotencyKey: _createOperationKey,
      supplierId: _selectedSupplier!.id,
      branchId: 1, // Default. Future: Get from global state
      userId: null, // Future: Pass operator ID
      totalAmount:
          _totalAmount.toDouble(), // âœ… Convert Decimal to Double for Repo
      note: _note,
      supplierInvoiceNo: _supplierInvoiceNoCtrl.text.trim().isEmpty
          ? null
          : _supplierInvoiceNoCtrl.text.trim(),
      ownerType: _ownerType,
      items: itemsForRepo,
    );

    if (poId > 0 && mounted) {
      Navigator.pop(context, true);
    } else {
      setState(() => _isLoading = false);
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­',
          type: 'error',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final nf = NumberFormat('#,##0.00');

    return Scaffold(
      appBar: AppBar(
        title: const Text('à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¹ƒà¸«à¸¡à¹ˆ'),
        actions: [
          CustomButton(
            onPressed: _isLoading ? null : _savePO,
            icon: Icons.save,
            label: 'à¸šà¸±à¸™à¸—à¸¶à¸ PO',
            type: ButtonType.primary,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  // 1. Supplier Selection
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final Supplier? s = await showDialog(
                              context: context,
                              builder: (ctx) => const SupplierSearchDialog(),
                            );
                            if (s != null) {
                              setState(() {
                                _selectedSupplier = s;
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'à¸œà¸¹à¹‰à¸ˆà¸³à¸«à¸™à¹ˆà¸²à¸¢ (Supplier)',
                              border: OutlineInputBorder(),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _selectedSupplier?.name ??
                                      'à¸„à¸¥à¸´à¸à¹€à¸žà¸·à¹ˆà¸­à¹€à¸¥à¸·à¸­à¸à¸œà¸¹à¹‰à¸ˆà¸³à¸«à¸™à¹ˆà¸²à¸¢',
                                  style: TextStyle(
                                    color: _selectedSupplier == null
                                        ? Colors.grey
                                        : Colors.black,
                                    fontSize: 16,
                                  ),
                                ),
                                const Icon(Icons.search),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 1b. [TAX-PHASE1] เลขที่ใบกำกับภาษีจากผู้ขาย (บังคับตาม ม.87(2) สำหรับ Input VAT)
                  TextField(
                    controller: _supplierInvoiceNoCtrl,
                    decoration: InputDecoration(
                      labelText: 'เลขที่ใบกำกับภาษีผู้ขาย (ม.87)',
                      hintText: 'เช่น INV-2026-0001 (ระบุเพื่อใช้ในรายงานภาษีซื้อ)',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.receipt_long, color: Colors.indigo),
                      helperText: 'ข้อมูลนี้จะใช้ใน Excel ภาษีซื้อที่ส่งสำนักงานบัญชีทุกเดือน',
                      helperStyle: TextStyle(color: Colors.grey.shade600),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.domain_verification_rounded, size: 18, color: Colors.orange),
                      const SizedBox(width: 6),
                      const Text('กองสต๊อกที่รับเข้า:', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(width: 10),
                      ChoiceChip(
                        label: const Text('🏠 กอง B: ร้านเดิม (PERSONAL_OLD - ค่าเริ่มต้น)'),
                        selected: _ownerType == 'PERSONAL_OLD',
                        selectedColor: Colors.orange.shade100,
                        onSelected: (v) {
                          if (v) setState(() => _ownerType = 'PERSONAL_OLD');
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('🏢 กอง A: บริษัทใหม่ (COMPANY)'),
                        selected: _ownerType == 'COMPANY',
                        selectedColor: Colors.blue.shade100,
                        onSelected: (v) {
                          if (v) setState(() => _ownerType = 'COMPANY');
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 2. Search & Add Product
                  Row(
                    children: [
                      Expanded(
                        child: CustomButton(
                          onPressed: () async {
                            final Product? p = await showDialog(
                              context: context,
                              builder: (ctx) => ProductSearchDialogForSelect(
                                repo: ProductRepository(),
                              ),
                            );
                            if (p != null) _addItem(p);
                          },
                          icon: Icons.search,
                          label: 'à¸„à¹‰à¸™à¸«à¸²à¹à¸¥à¸°à¹€à¸žà¸´à¹ˆà¸¡à¸ªà¸´à¸™à¸„à¹‰à¸²',
                          type: ButtonType.primary,
                          backgroundColor: Colors.indigo,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 3. Items List
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(8)),
                      child: _orderItems.isEmpty
                          ? const Center(
                              child: Text('à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸¡à¸µà¸ªà¸´à¸™à¸„à¹‰à¸²à¹ƒà¸™à¸£à¸²à¸¢à¸à¸²à¸£',
                                  style: TextStyle(color: Colors.grey)))
                          : ListView.separated(
                              itemCount: _orderItems.length,
                              separatorBuilder: (context, i) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final item = _orderItems[i];
                                // âœ… Extract as Decimals
                                final Decimal qty = item['quantity'] as Decimal;
                                final Decimal cost =
                                    item['costPrice'] as Decimal;

                                return ListTile(
                                  title: Text(item['productName']),
                                  subtitle: Row(
                                    children: [
                                      const Text('à¸ˆà¸³à¸™à¸§à¸™: '),
                                      SizedBox(
                                        width: 60,
                                        child: CustomTextField(
                                          initialValue: qty
                                              .toString(), // Decimal.toString is clean (no .0 if int)
                                          keyboardType: TextInputType.number,
                                          onChanged: (val) {
                                            setState(() {
                                              // âœ… Parse new qty
                                              final newQty =
                                                  Decimal.tryParse(val) ??
                                                      Decimal.zero;
                                              item['quantity'] = newQty;
                                              item['total'] = newQty *
                                                  (item['costPrice']
                                                      as Decimal);
                                            });
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      const Text('à¸•à¹‰à¸™à¸—à¸¸à¸™: '),
                                      SizedBox(
                                        width: 80,
                                        child: CustomTextField(
                                          initialValue: cost.toString(),
                                          keyboardType: TextInputType.number,
                                          onChanged: (val) {
                                            setState(() {
                                              // âœ… Parse new cost
                                              final newCost =
                                                  Decimal.tryParse(val) ??
                                                      Decimal.zero;
                                              item['costPrice'] = newCost;
                                              item['total'] = (item['quantity']
                                                      as Decimal) *
                                                  newCost;
                                            });
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                          '${nf.format((item['total'] as Decimal).toDouble())} à¸¿',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold)),
                                      IconButton(
                                        icon: const Icon(Icons.delete,
                                            color: Colors.red),
                                        onPressed: () => setState(
                                            () => _orderItems.removeAt(i)),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 4. Totals
                  Card(
                    color: Colors.indigo.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('à¸¢à¸­à¸”à¸£à¸§à¸¡à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸”:',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.bold)),
                          Text(
                              '${nf.format(_totalAmount.toDouble())} à¸¿', // âœ… Convert to Double for Display
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.indigo)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
