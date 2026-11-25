import '../../../../repositories/shortage_repository.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../../../services/alert_service.dart';
import '../../../../models/product.dart';
import '../../../../models/supplier.dart';
import '../../../../models/unit.dart';
import '../../../../repositories/product_repository.dart';
import '../../../../repositories/stock_repository.dart';
import '../../../../repositories/supplier_repository.dart';
import '../../../../repositories/unit_repository.dart';
import '../../product_multi_selection_dialog.dart';
import '../../dialogs/product_form/product_form_dialog.dart';
import '../../../../widgets/common/confirm_dialog.dart';
import '../../../../utils/barcode_utils.dart';
import '../models/stock_in_item.dart';
import '../models/stock_in_totals.dart';
import '../dialogs/partial_receive_dialog.dart';
import 'widgets/stock_in_table_row.dart';
import 'widgets/stock_in_table_header.dart';
import 'widgets/stock_in_header_bar.dart';
import 'widgets/ai_draft_banner.dart';
import 'widgets/stock_in_settings_panel.dart';
import 'widgets/stock_in_summary_panel.dart';

export '../models/stock_in_totals.dart';

class StockInCreatePage extends StatefulWidget {
  final int? existingPoId;
  const StockInCreatePage({super.key, this.existingPoId});

  @override
  State<StockInCreatePage> createState() => _StockInCreatePageState();
}

class _StockInCreatePageState extends State<StockInCreatePage> {
  final ProductRepository _productRepo = ProductRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final StockRepository _stockRepo = StockRepository();
  final UnitRepository _unitRepo = UnitRepository();

  final List<StockInItem> _stockInItems = [];
  final Map<int, Map<String, TextEditingController>> _itemControllers = {};
  final TextEditingController _docNoCtrl = TextEditingController();
  final TextEditingController _barcodeCtrl = TextEditingController();
  final FocusNode _barcodeFocusNode = FocusNode();
  // One key survives retries for this newly-created PO page only.
  final String _purchaseOrderIdempotencyKey = const Uuid().v4();
  // A receipt action keeps its key after a transient failure, but a completed
  // receipt gets a new key for the next legitimate delivery.
  String? _fullReceiptOperationKey;
  String? _partialReceiptOperationKey;
  String? _newReceiptOperationKey;
  final ValueNotifier<StockInTotals> _totalsNotifier = ValueNotifier(
    StockInTotals(subtotal: 0.0, vatAmount: 0.0, grandTotal: 0.0),
  );

  List<Supplier> _suppliers = [];
  List<Unit> _units = [];
  int? _selectedSupplierId;
  String _poStatus = 'NEW'; // NEW, DRAFT, ORDERED, RECEIVED
  String _ownerType = 'PERSONAL_OLD'; // 'PERSONAL_OLD' (ร้านเดิม - ค่าเริ่มต้น) or 'COMPANY' (บริษัทใหม่)
  int _vatType = 2; // 0=Included, 1=Excluded, 2=NoVAT
  bool _isPaid = false;
  int _creditDays = 0;
  DateTime? _dueDate;
  final TextEditingController _creditDaysCtrl = TextEditingController(text: '0');
  bool _isLoading = false;
  bool _isFromAi = false; // ✅ Track if PO was drafted by AI (Nong Jennie)
  Timer? _barcodeDebounce;
  int _barcodeRequestId = 0;
  bool _isBarcodeLookupInProgress = false;
  bool _ignoreBarcodeChange = false;
  bool _hasPendingBarcode = false;

  Map<String, TextEditingController> _createControllersForItem(
      StockInItem item) {
    final qtyStr = item.quantity > 0
        ? item.quantity.toString().replaceAll(RegExp(r"([.]*0+)(?!.*\d)"), "")
        : "";
    final costStr = item.costPrice
        .toStringAsFixed(4)
        .replaceAll(RegExp(r"([.]*0+)(?!.*\d)"), "");
    return {
      'qty': TextEditingController(text: qtyStr),
      'cost': TextEditingController(text: costStr),
      'retail':
          TextEditingController(text: _formatNumber(item.product.retailPrice)),
      'total': TextEditingController(text: _formatTotal(item.total)),
    };
  }

  String _formatNumber(double value) =>
      value.toStringAsFixed(4).replaceAll(RegExp(r"([.]*0+)(?!.*\d)"), '');

  String _formatTotal(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(2).replaceAll(RegExp(r"([.]*0+)(?!.*\d)"), '');
  }

  void _updateTotals() {
    double subtotal = _stockInItems.fold(0.0, (sum, item) => sum + item.total);
    double vatAmount = 0.0;
    if (_vatType == 1) {
      // Excluded
      vatAmount = subtotal * 0.07;
    } else if (_vatType == 0) {
      // Included
      vatAmount = subtotal * 7 / 107;
    }

    double grandTotal = subtotal;
    if (_vatType == 1) {
      // Excluded: Add 7%
      grandTotal = subtotal * 1.07;
    }

    _totalsNotifier.value = StockInTotals(
      subtotal: subtotal,
      vatAmount: vatAmount,
      grandTotal: grandTotal,
    );
  }

  void _calculateTotals() {
    for (var item in _stockInItems) {
      final ctrls = _itemControllers[item.product.id];
      if (ctrls != null) {
        final qtyCtrl = ctrls['qty'];
        final costCtrl = ctrls['cost'];
        final retailCtrl = ctrls['retail'];
        if (qtyCtrl != null) {
          item.quantity =
              double.tryParse(qtyCtrl.text.replaceAll(',', '')) ?? 0.0;
        }
        if (costCtrl != null) {
          item.costPrice =
              double.tryParse(costCtrl.text.replaceAll(',', '')) ?? 0.0;
        }
        final totalCtrl = ctrls['total'];
        if (totalCtrl != null) {
          final t = double.tryParse(totalCtrl.text.replaceAll(',', ''));
          if (t != null && t > 0) {
            item.total = t;
            if (item.quantity > 0) {
              item.costPrice = t / item.quantity;
            }
          }
        }
        if (retailCtrl != null) {
          final retail =
              double.tryParse(retailCtrl.text.replaceAll(',', '')) ?? 0.0;
          if (retail > 0) {
            item.product = item.product.copyWith(retailPrice: retail);
          }
        }
      }
    }
    _updateTotals();
  }

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _barcodeDebounce?.cancel();
    _docNoCtrl.dispose();
    _creditDaysCtrl.dispose();
    _barcodeCtrl.dispose();
    _barcodeFocusNode.dispose();
    for (var ctrls in _itemControllers.values) {
      ctrls['qty']?.dispose();
      ctrls['cost']?.dispose();
      ctrls['retail']?.dispose();
      ctrls['total']?.dispose();
    }
    _itemControllers.clear();
    _totalsNotifier.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final s = await _supplierRepo.getAllSuppliers();
    final u = await _unitRepo.getAllUnits();

    if (widget.existingPoId != null) {
      await _loadPoData(widget.existingPoId!);
    }

    if (!mounted) return;
    setState(() {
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

          if (p != null) {
            final effectiveProduct = (savedRetail != null && savedRetail > 0)
                ? p.copyWith(retailPrice: savedRetail)
                : p;
            final newItem = StockInItem(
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
    setState(() {
      for (final product in products) {
        final existingIndex = _stockInItems.indexWhere(
          (item) => item.product.id == product.id,
        );
        if (existingIndex >= 0) {
          final item = _stockInItems[existingIndex];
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
    setState(() => _isBarcodeLookupInProgress = true);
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
        setState(() => _isBarcodeLookupInProgress = false);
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
      setState(() {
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
    setState(() => _isLoading = true);
    try {
      for (final item in missing) {
        final autoBarcode = await _productRepo.generateUniqueBarcode();
        final updatedProduct = item.product.copyWith(barcode: autoBarcode);
        await _productRepo.saveProduct(updatedProduct);
        item.product = updatedProduct;
      }
      setState(() {});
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
      if (mounted) setState(() => _isLoading = false);
    }
  }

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

    if (targetStatus == 'RECEIVED') {
      final barcodeOk = await _checkAndHandleMissingBarcodes();
      if (!barcodeOk || !mounted) return;
    }

    final pendingItems = _stockInItems.where((i) => i.product.id <= 0).toList();
    if (pendingItems.isNotEmpty) {
      setState(() => _isLoading = true);

      try {
        for (var item in pendingItems) {
          final oldId = item.product.id;
          int newId = await _productRepo.saveProduct(item.product);
          if (newId > 0) {
            setState(() {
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
        if (mounted) setState(() => _isLoading = false);
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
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

    final bool? confirm = await ConfirmDialog.show(
      context,
      title: targetStatus == 'RECEIVED'
          ? (isEditingReceived
              ? 'ยืนยันการแก้ไขข้อมูลรับเข้า?'
              : 'ยืนยันการรับเข้าสินค้า?')
          : 'บันทึกใบสั่งซื้อ?',
      content: targetStatus == 'RECEIVED'
          ? (isEditingReceived
              ? 'ระบบจะทำการหักลบยอดเดิมออกทั้งหมด และบันทึกยอดใหม่เข้าไปแทน\n(สต็อกจะถูกปรับให้ตรงกับยอดใหม่)'
              : 'สินค้าจะถูกเพิ่มเข้าสต็อกทันทีและราคาทุนจะถูกอัปเดต')
          : 'บันทึกเป็นใบสั่งซื้อ (ยังไม่เข้าสต็อก)',
      confirmText: 'ยืนยัน',
      cancelText: 'ยกเลิก',
    );

    if (confirm != true) return;
    if (!mounted) return;

    setState(() => _isLoading = true);

    try {
      _calculateTotals();
      final itemsMap = _stockInItems
          .map((item) => {
                'productId': item.product.id,
                'productName': item.product.name,
                'quantity': item.quantity,
                'costPrice': item.costPrice,
                'retailPrice': item.product.retailPrice,
                'total': item.total,
              })
          .toList();

      if (widget.existingPoId != null) {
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

      // Auto-mark matching open shortages as 'ordered' (Option A)
      List<String> resolvedShortages = [];
      try {
        final productNames = _stockInItems.map((e) => e.product.name).toList();
        resolvedShortages = await ShortageRepository().autoMarkShortagesAsOrdered(productNames);
      } catch (e) {
        debugPrint('Non-fatal error auto-marking shortages: $e');
      }

      if (mounted) {
        setState(() => _isLoading = false);
        final shortageNotice = resolvedShortages.isNotEmpty
            ? '\n(ออโต้ตัดของขาดให้แล้ว ${resolvedShortages.length} รายการ: ${resolvedShortages.join(', ')})'
            : '';
        AlertService.show(
          context: context,
          message:
              'บันทึก ${targetStatus == 'ORDERED' ? 'ใบสั่งซื้อ' : 'รับสินค้า'} เรียบร้อยแล้ว$shortageNotice',
          type: 'success',
        );
        Navigator.pop(context, targetStatus);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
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
    setState(() => _isLoading = true);
    try {
      _calculateTotals();
      final itemsMap = _stockInItems
          .map((item) => {
                'productId': item.product.id,
                'productName': item.product.name,
                'quantity': item.quantity,
                'costPrice': item.costPrice,
                'retailPrice': item.product.retailPrice,
                'total': item.total,
              })
          .toList();

      final bool hasPartialReceipts = _poStatus == 'PARTIAL' ||
          _stockInItems.any((i) => i.receivedQuantity > 0);
      if (hasPartialReceipts) {
        await _stockRepo.updatePurchaseOrderHeaderMetadata(
          poId: widget.existingPoId!,
          supplierId: _selectedSupplierId,
          documentNo: _docNoCtrl.text,
          vatType: _vatType,
          isPaid: _isPaid,
          creditDays: _creditDays,
          dueDate: _dueDate,
          ownerType: _ownerType,
        );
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
        );
      }

      _fullReceiptOperationKey ??= const Uuid().v4();
      await _stockRepo.receiveRemainingPurchaseOrder(
        poId: widget.existingPoId!,
        operationKey: _fullReceiptOperationKey!,
      );
      _fullReceiptOperationKey = null;

      // Auto-mark matching open shortages as 'ordered' (Option A)
      List<String> resolvedShortages = [];
      try {
        final productNames = _stockInItems.map((e) => e.product.name).toList();
        resolvedShortages = await ShortageRepository().autoMarkShortagesAsOrdered(productNames);
      } catch (e) {
        debugPrint('Non-fatal error auto-marking shortages: $e');
      }

      if (!mounted) return;
      setState(() => _isLoading = false);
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
      setState(() => _isLoading = false);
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
    setState(() => _isLoading = true);

    try {
      final itemsMap = _stockInItems
          .map((item) => {
                'productId': item.product.id,
                'productName': item.product.name,
                'quantity': item.quantity,
                'costPrice': item.costPrice,
                'retailPrice': item.product.retailPrice,
                'total': item.total,
              })
          .toList();
      final bool hasPartialReceipts = _poStatus == 'PARTIAL' ||
          _stockInItems.any((i) => i.receivedQuantity > 0);
      if (hasPartialReceipts) {
        await _stockRepo.updatePurchaseOrderHeaderMetadata(
          poId: widget.existingPoId!,
          supplierId: _selectedSupplierId,
          documentNo: _docNoCtrl.text,
          vatType: _vatType,
          isPaid: _isPaid,
          creditDays: _creditDays,
          dueDate: _dueDate,
          ownerType: _ownerType,
        );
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
        );
      }

      _partialReceiptOperationKey ??= const Uuid().v4();
      await _stockRepo.receivePartialPurchaseOrder(
        originalPoId: widget.existingPoId!,
        receivedItems: selectedItems,
        operationKey: _partialReceiptOperationKey!,
      );
      _partialReceiptOperationKey = null;

      // Auto-mark matching open shortages as 'ordered' (Option A)
      List<String> resolvedShortages = [];
      try {
        final productNames = selectedItems
            .map((e) => e['productName']?.toString() ?? '')
            .where((n) => n.isNotEmpty)
            .toList();
        resolvedShortages = await ShortageRepository().autoMarkShortagesAsOrdered(productNames);
      } catch (e) {
        debugPrint('Non-fatal error auto-marking shortages: $e');
      }

      if (mounted) {
        setState(() => _isLoading = false);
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
        setState(() => _isLoading = false);
        AlertService.show(
            context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
      }
    }
  }

  void _onCreditDaysChanged(int days) {
    setState(() {
      _creditDays = days;
      if (days > 0) {
        final now = DateTime.now();
        _dueDate = DateTime(now.year, now.month, now.day).add(Duration(days: days));
      } else {
        _dueDate = null;
      }
    });
  }

  void _onDueDateChanged(DateTime? date) {
    setState(() {
      _dueDate = date;
      if (date != null) {
        final now = DateTime.now();
        final startOfToday = DateTime(now.year, now.month, now.day);
        final startOfDueDate = DateTime(date.year, date.month, date.day);
        final diff = startOfDueDate.difference(startOfToday).inDays;
        _creditDays = diff >= 0 ? diff : 0;
        _creditDaysCtrl.text = _creditDays.toString();
      }
    });
  }

  double get _totalCost => _totalsNotifier.value.grandTotal;

  String _getThaiStatus(String status) {
    switch (status) {
      case 'NEW':
        return 'สร้างใหม่';
      case 'DRAFT':
        return 'ร่าง';
      case 'ORDERED':
        return 'สั่งซื้อแล้ว';
      case 'RECEIVED':
        return 'รับแล้ว';
      case 'PARTIAL':
        return 'รับบางส่วน';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final showActions = _poStatus == 'NEW' ||
        _poStatus == 'DRAFT' ||
        _poStatus == 'ORDERED' ||
        _poStatus == 'RECEIVED' ||
        _poStatus == 'PARTIAL';

    final title = widget.existingPoId != null
        ? 'จัดการใบสั่งซื้อ #${widget.existingPoId} (${_getThaiStatus(_poStatus)})'
        : 'สร้างใบรับสินค้า (Goods Receipt)';

    return Stack(
      children: [
        Column(
          children: [
            StockInHeaderBar(
              title: title,
              showActionControls: showActions,
              barcodeCtrl: _barcodeCtrl,
              barcodeFocusNode: _barcodeFocusNode,
              isBarcodeLookupInProgress: _isBarcodeLookupInProgress,
              onBarcodeChanged: _onBarcodeChanged,
              onSubmitBarcode: _submitBarcodeLookup,
              onCreateNewProduct: _createNewProduct,
              onAddProduct: _addProductToStockIn,
            ),

            // Horizontal Scroll wrapper for Table Header and List View
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final double tableWidth =
                      constraints.maxWidth > 1020 ? constraints.maxWidth : 1020;
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: tableWidth,
                      child: Column(
                        children: [
                          if (_isFromAi) const AiDraftBanner(),
                          const StockInTableHeader(),

                          // List View
                          Expanded(
                            child: _stockInItems.isEmpty
                                ? const Center(
                                    child: Text('ยังไม่มีรายการสินค้า',
                                        style: TextStyle(color: Colors.grey)))
                                : ListView.separated(
                                    itemCount: _stockInItems.length,
                                    separatorBuilder: (ctx, i) =>
                                        const Divider(height: 1),
                                    itemBuilder: (ctx, index) {
                                      final item = _stockInItems[index];
                                      final unitName = _units
                                          .firstWhere(
                                            (u) => u.id == item.product.unitId,
                                            orElse: () =>
                                                Unit(id: 0, name: '-'),
                                          )
                                          .name;
                                      final ctrls =
                                          _itemControllers.putIfAbsent(
                                        item.product.id,
                                        () => _createControllersForItem(item),
                                      );
                                      final qtyCtrl = ctrls['qty']!;
                                      final costCtrl = ctrls['cost']!;
                                      final retailCtrl = ctrls['retail']!;
                                      final totalCtrl = ctrls['total']!;

                                      return StockInTableRow(
                                        item: item,
                                        index: index,
                                        unitName: unitName,
                                        poStatus: _poStatus,
                                        isFromAi: _isFromAi,
                                        qtyCtrl: qtyCtrl,
                                        costCtrl: costCtrl,
                                        retailCtrl: retailCtrl,
                                        totalCtrl: totalCtrl,
                                        vatType: _vatType,
                                        onEdit: () => _editProductDetail(item),
                                        onDelete: () {
                                          setState(() {
                                            final deletedCtrls =
                                                _itemControllers
                                                    .remove(item.product.id);
                                            deletedCtrls?['qty']?.dispose();
                                            deletedCtrls?['cost']?.dispose();
                                            deletedCtrls?['retail']?.dispose();
                                            deletedCtrls?['total']?.dispose();
                                            _stockInItems.removeAt(index);
                                            _calculateTotals();
                                          });
                                        },
                                        onQtyChanged: (val) {
                                          item.quantity = double.tryParse(
                                                  val.replaceAll(',', '')) ??
                                              0.0;
                                          final calcTotal = item.quantity * item.costPrice;
                                          item.total = double.parse(calcTotal.toStringAsFixed(2));
                                          totalCtrl.text =
                                              _formatTotal(item.total);
                                          _updateTotals();
                                        },
                                        onCostChanged: (val) {
                                          item.costPrice = double.tryParse(
                                                  val.replaceAll(',', '')) ??
                                              0.0;
                                          final calcTotal = item.quantity * item.costPrice;
                                          item.total = double.parse(calcTotal.toStringAsFixed(2));
                                          totalCtrl.text =
                                              _formatTotal(item.total);
                                          _updateTotals();
                                        },
                                        onRetailChanged: (val) {
                                          final retailPrice = double.tryParse(
                                                  val.replaceAll(',', '')) ??
                                              0.0;
                                          setState(() {
                                            item.product = item.product
                                                .copyWith(
                                                    retailPrice: retailPrice);
                                          });
                                        },
                                        onTotalChanged: (val) {
                                          final total = double.tryParse(
                                                  val.replaceAll(',', '')) ??
                                              0.0;
                                          item.total = total;
                                          if (item.quantity > 0) {
                                            item.costPrice =
                                                total / item.quantity;
                                            costCtrl.text =
                                                _formatNumber(item.costPrice);
                                          }
                                          _updateTotals();
                                        },
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.all(16),
              color: Colors.indigo.shade50,
              child: Column(
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _ownerType == 'COMPANY'
                          ? Colors.blue.shade50
                          : Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _ownerType == 'COMPANY'
                            ? Colors.blue.shade300
                            : Colors.orange.shade300,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _ownerType == 'COMPANY'
                              ? Icons.business_rounded
                              : Icons.storefront_rounded,
                          color: _ownerType == 'COMPANY'
                              ? Colors.blue.shade800
                              : Colors.orange.shade800,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'รับเข้าคลังสต๊อก / ภาษีซื้อของ:',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 12),
                        ChoiceChip(
                          label: const Text('🏠 กอง B: ร้านเดิม (PERSONAL_OLD - ค่าเริ่มต้น)'),
                          selected: _ownerType == 'PERSONAL_OLD',
                          selectedColor: Colors.orange.shade700,
                          labelStyle: TextStyle(
                            color: _ownerType == 'PERSONAL_OLD' ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (selected) {
                            if (selected) setState(() => _ownerType = 'PERSONAL_OLD');
                          },
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('🏢 กอง A: บริษัทใหม่ (COMPANY - เคลม VAT)'),
                          selected: _ownerType == 'COMPANY',
                          selectedColor: Colors.blue.shade600,
                          labelStyle: TextStyle(
                            color: _ownerType == 'COMPANY' ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.bold,
                          ),
                          onSelected: (selected) {
                            if (selected) setState(() => _ownerType = 'COMPANY');
                          },
                        ),
                      ],
                    ),
                  ),
                  StockInSettingsPanel(
                    suppliers: _suppliers,
                    selectedSupplierId: _selectedSupplierId,
                    vatType: _vatType,
                    docNoCtrl: _docNoCtrl,
                    isPaid: _isPaid,
                    creditDays: _creditDays,
                    dueDate: _dueDate,
                    creditDaysCtrl: _creditDaysCtrl,
                    onSupplierChanged: (s) =>
                        setState(() => _selectedSupplierId = s?.id),
                    onVatChanged: (val) {
                      if (val != null) {
                        setState(() => _vatType = val);
                        _updateTotals();
                      }
                    },
                    onPaymentToggle: () {
                      setState(() {
                        _isPaid = !_isPaid;
                        if (_isPaid) {
                          _creditDays = 0;
                          _creditDaysCtrl.text = '0';
                          _dueDate = null;
                        }
                      });
                    },
                    onCreditDaysChanged: _onCreditDaysChanged,
                    onDueDateChanged: _onDueDateChanged,
                  ),
                  const SizedBox(height: 10),

                  // ✅ VAT Calculation Display
                  ValueListenableBuilder<StockInTotals>(
                    valueListenable: _totalsNotifier,
                    builder: (context, totals, child) {
                      return StockInSummaryPanel(
                        subtotal: totals.subtotal,
                        vatAmount: totals.vatAmount,
                        grandTotal: totals.grandTotal,
                        vatType: _vatType,
                        poStatus: _poStatus,
                        hasItems: _stockInItems.isNotEmpty,
                        onSaveOrder: () => _processAction('ORDERED'),
                        onReceiveStock: () => _processAction('RECEIVED'),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_isLoading) ...[
          const ModalBarrier(
            dismissible: false,
            color: Colors.black26,
          ),
          const Center(
            child: CircularProgressIndicator(),
          ),
        ],
      ],
    );
  }
}
