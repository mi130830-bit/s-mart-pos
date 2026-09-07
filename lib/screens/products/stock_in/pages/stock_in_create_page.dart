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
import '../../../../widgets/common/custom_buttons.dart';
import '../../../../widgets/common/confirm_dialog.dart';
import '../../../../utils/barcode_utils.dart';
import '../models/stock_in_item.dart';
import '../dialogs/partial_receive_dialog.dart';
import 'widgets/stock_in_table_row.dart';
import 'widgets/stock_in_settings_panel.dart';
import 'widgets/stock_in_summary_panel.dart';

class StockInTotals {
  final double subtotal;
  final double vatAmount;
  final double grandTotal;

  StockInTotals({
    required this.subtotal,
    required this.vatAmount,
    required this.grandTotal,
  });
}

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
  int _vatType = 2; // 0=Included, 1=Excluded, 2=NoVAT
  bool _isPaid = false;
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
      'total': TextEditingController(text: _formatNumber(item.total)),
    };
  }

  String _formatNumber(double value) =>
      value.toStringAsFixed(4).replaceAll(RegExp(r"([.]*0+)(?!.*\d)"), '');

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
        _vatType = int.tryParse(header['vatType'].toString()) ?? 0;
        _isPaid = (int.tryParse(header['isPaid'].toString()) ?? 0) == 1;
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

          if (p != null) {
            final effectiveProduct = (savedRetail != null && savedRetail > 0)
                ? p.copyWith(retailPrice: savedRetail)
                : p;
            final newItem = StockInItem(
              product: effectiveProduct,
              quantity: qty,
              costPrice: double.tryParse(item['costPrice'].toString()) ?? 0,
              vatType: effectiveProduct.vatType,
              receivedQuantity: received, // ✅ Added
            );
            _stockInItems.add(newItem);
            _itemControllers[p.id] = _createControllersForItem(newItem);
          } else {
            // ✅ Fallback for Deleted Product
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
              receivedQuantity: received, // ✅ Added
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

    // Use Multi Selection Dialog
    final List<Product>? pickedList = await showDialog<List<Product>>(
      context: context,
      builder: (context) => ProductMultiSelectionDialog(
        initialSelectedIds: [], // No pre-selection for new add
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
        disableStockInput: true, // ✅ Force stock to 0, save instantly
      ),
    );

    if (newProduct != null && mounted) {
      // Product is already saved with a real ID > 0.
      _addOrIncrementProducts([newProduct]);
    }
  }

  /// Adds scanned, manually selected, and newly created products consistently.
  /// This only changes the in-memory purchase-order draft; it never writes stock.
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
          _itemControllers[product.id]?['qty']?.text =
              _formatNumber(item.quantity);
          _itemControllers[product.id]?['total']?.text =
              _formatNumber(item.total);
        } else {
          final newItem = StockInItem(
            product: product,
            quantity: 1,
            costPrice: product.costPrice,
            vatType: product.vatType,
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
    // Invalidate any result that belongs to the previous contents immediately.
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
    // A submit may race the idle timer; it always becomes the newest request.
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
      // Keep only the most recent complete scan. The active request has already
      // been invalidated by _onBarcodeChanged/_submitBarcodeLookup.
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
        // Re-read the field so an even newer scan cannot be replaced by a
        // result that was still running when its input changed.
        unawaited(_handleBarcodeScan());
      }
    }
  }

  // ✅ New Method: Edit Product Details from Stock In Screen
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

        // Find all items with this product ID and update them
        for (var i = 0; i < _stockInItems.length; i++) {
          if (_stockInItems[i].product.id == oldId) {
            final oldItem = _stockInItems[i];
            final updatedCost = updatedProduct.costPrice > 0
                ? updatedProduct.costPrice
                : oldItem.costPrice;
            _stockInItems[i] = StockInItem(
              product: updatedProduct,
              quantity: oldItem.quantity,
              costPrice: updatedCost,
              vatType: updatedProduct.vatType,
              receivedQuantity: oldItem.receivedQuantity,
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
              ctrls['total']?.text = _formatNumber(_stockInItems[i].total);
            }
          }
        }
      });
      _updateTotals();
    }
  }

  void _processAction(String targetStatus) async {
    if (_stockInItems.isEmpty) return;

    // ✅ Validation: Check Supplier
    if (_selectedSupplierId == null || _selectedSupplierId == 0) {
      AlertService.show(
        context: context,
        message: 'กรุณาเลือกผู้ขายก่อน',
        type: 'warning',
      );
      return;
    }

    // ✅ 0. Auto-Save Pending Products (Delayed Save)
    // Find items with ID <= 0 and save them now
    final pendingItems = _stockInItems.where((i) => i.product.id <= 0).toList();
    if (pendingItems.isNotEmpty) {
      setState(() => _isLoading = true);

      try {
        for (var item in pendingItems) {
          final oldId = item.product.id;
          int newId = await _productRepo.saveProduct(item.product);
          if (newId > 0) {
            // Update item with new ID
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
        if (mounted) setState(() => _isLoading = false); // Close loading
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

    // ✅ 2. Partial Receive Logic Switch
    if (widget.existingPoId != null &&
        (_poStatus == 'ORDERED' ||
            _poStatus == 'PARTIAL' ||
            _poStatus == 'DRAFT') &&
        targetStatus == 'RECEIVED') {
      if (!mounted) return;
      // Ask User: Full or Partial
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

    // Confirmation (Normal Flow)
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

    // Process
    setState(() => _isLoading = true);

    try {
      _calculateTotals(); // Ensure latest retail/cost prices from all controllers are synced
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
          totalAmount: _totalCost,
          items: itemsMap,
          documentNo: _docNoCtrl.text,
          status: targetStatus,
          vatType: _vatType,
          isPaid: _isPaid,
        );
      } else {
        // Create the PO first, then receive through the same guarded receipt
        // path used by existing POs. Both keys survive a retry, so a lost
        // response cannot create stock/ledger records twice.
        final poId = await _stockRepo.createPurchaseOrder(
          idempotencyKey: _purchaseOrderIdempotencyKey,
          supplierId: _selectedSupplierId!,
          totalAmount: _totalCost,
          items: itemsMap,
          documentNo: _docNoCtrl.text,
          status: targetStatus == 'RECEIVED' ? 'ORDERED' : targetStatus,
          vatType: _vatType,
          isPaid: _isPaid,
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

      if (mounted) {
        setState(() => _isLoading = false);
        AlertService.show(
          context: context,
          message:
              'บันทึก ${targetStatus == 'ORDERED' ? 'ใบสั่งซื้อ' : 'รับสินค้า'} เรียบร้อยแล้ว',
          type: 'success',
        );
        Navigator.pop(context, targetStatus); // Return status string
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

  // ✅ UI สำหรับเลือกรับบางรายการ (Partial Receive)
  Future<void> _handleFullReceive() async {
    if (widget.existingPoId == null || !mounted) return;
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
      // ✅ 1. Sync latest on-screen inputs (Quantity, Cost, Retail Price)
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

      // ✅ 2. Update PO items in DB so latest on-screen retailPrice and costPrice are stored
      await _stockRepo.updatePurchaseOrder(
        poId: widget.existingPoId!,
        totalAmount: _totalCost,
        items: itemsMap,
        documentNo: _docNoCtrl.text,
        status: 'ORDERED',
        vatType: _vatType,
        isPaid: _isPaid,
      );

      // ✅ 3. Receive remaining purchase order
      _fullReceiptOperationKey ??= const Uuid().v4();
      await _stockRepo.receiveRemainingPurchaseOrder(
        poId: widget.existingPoId!,
        operationKey: _fullReceiptOperationKey!,
      );
      _fullReceiptOperationKey = null;
      if (!mounted) return;
      setState(() => _isLoading = false);
      AlertService.show(
        context: context,
        message: '✅ รับสินค้าคงเหลือเข้าสต็อกเรียบร้อยแล้ว',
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
    // ✅ Sync latest on-screen inputs first before showing selection dialog
    _calculateTotals();

    // 1. Show Selection Dialog
    final List<Map<String, dynamic>>? selectedItems =
        await showDialog<List<Map<String, dynamic>>>(
      context: context,
      barrierDismissible: false, // Prevent accidental close
      builder: (context) => PartialReceiveDialog(items: _stockInItems),
    );

    if (selectedItems == null || selectedItems.isEmpty) return;

    // 2. Validate
    if (!mounted) return;

    // Give UI time to close the previous dialog completely
    await Future.delayed(const Duration(milliseconds: 300));

    // 3. Process
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      // ✅ Update PO items with on-screen inputs (including new retailPrice)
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
      await _stockRepo.updatePurchaseOrder(
        poId: widget.existingPoId!,
        totalAmount: _totalCost,
        items: itemsMap,
        documentNo: _docNoCtrl.text,
        status: 'ORDERED',
        vatType: _vatType,
        isPaid: _isPaid,
      );

      _partialReceiptOperationKey ??= const Uuid().v4();
      await _stockRepo.receivePartialPurchaseOrder(
        originalPoId: widget.existingPoId!,
        receivedItems: selectedItems,
        operationKey: _partialReceiptOperationKey!,
      );
      _partialReceiptOperationKey = null;

      if (mounted) {
        setState(() => _isLoading = false);

        AlertService.show(
          context: context,
          message: '✅ บันทึกยอดรับสินค้าเรียบร้อยแล้ว (Updated Received Qty)',
          type: 'success',
        );

        // Wait slightly before closing page to let SnackBar appear logic settle (optional but safe)
        await Future.delayed(const Duration(milliseconds: 100));

        if (mounted) {
          Navigator.of(context)
              .pop('RECEIVED'); // Return 'RECEIVED' to force tab switch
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
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existingPoId != null
                          ? 'จัดการใบสั่งซื้อ #${widget.existingPoId} (${_getThaiStatus(_poStatus)})'
                          : 'สร้างใบรับสินค้า (Goods Receipt)',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (_poStatus == 'NEW' ||
                      _poStatus == 'DRAFT' ||
                      _poStatus == 'RECEIVED' ||
                      _poStatus == 'PARTIAL') ...[
                    SizedBox(
                      width: 360,
                      child: TextField(
                        key: const Key('stock-in-barcode-input'),
                        controller: _barcodeCtrl,
                        focusNode: _barcodeFocusNode,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'สแกนบาร์โค้ดเพื่อเพิ่มสินค้า',
                          hintText: 'สแกนแล้วเพิ่มรายการทันที',
                          prefixIcon: const Icon(Icons.qr_code_scanner),
                          suffixIcon: _isBarcodeLookupInProgress
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : null,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: _onBarcodeChanged,
                        onSubmitted: (_) => _submitBarcodeLookup(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    CustomButton(
                      onPressed: _createNewProduct,
                      icon: Icons.add_box,
                      label: 'สร้างสินค้าใหม่',
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                    ),
                    const SizedBox(width: 10),
                    CustomButton(
                      onPressed: _addProductToStockIn,
                      icon: Icons.add_shopping_cart,
                      label: 'เพิ่มสินค้า (F1)',
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                    ),
                  ]
                ],
              ),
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
                          if (_isFromAi)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                  vertical: 8, horizontal: 12),
                              decoration: BoxDecoration(
                                color: Colors.purple.shade50,
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: Colors.purple.shade200),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.smart_toy_rounded,
                                      color: Colors.purple.shade700, size: 20),
                                  const SizedBox(width: 8),
                                  Text(
                                    'รายการนี้สร้างจากรูปถ่ายบิลโดย AI (น้องเจนนี่) - สามารถคลิกแก้ไข "จำนวน", "ราคาทุน" และ "ราคาขาย" ได้ตามจริงก่อนกดรับสินค้า',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.purple.shade900,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          // Header Row
                          Container(
                            decoration: const BoxDecoration(
                              color: Colors.indigo, // Use app primary color
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(8),
                                topRight: Radius.circular(8),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                                vertical: 12, horizontal: 16),
                            child: const Row(
                              children: [
                                SizedBox(
                                    width: 40,
                                    child: Text('#',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                Expanded(
                                    flex: 3,
                                    child: Text('ชื่อสินค้า',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                Expanded(
                                    flex: 1,
                                    child: Text('จำนวน',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                Expanded(
                                    flex: 1,
                                    child: Text('หน่วย',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                Expanded(
                                    flex: 2,
                                    child: Text('ทุน/หน่วย',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                Expanded(
                                    flex: 2,
                                    child: Text('ราคาปลีก',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                Expanded(
                                    flex: 1,
                                    child: Text('รวม',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white))),
                                SizedBox(
                                    width: 50,
                                    child: Center(
                                        child: Text('ลบ',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Colors.white)))),
                              ],
                            ),
                          ),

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
                                          totalCtrl.text =
                                              _formatNumber(item.total);
                                          _updateTotals();
                                        },
                                        onCostChanged: (val) {
                                          item.costPrice = double.tryParse(
                                                  val.replaceAll(',', '')) ??
                                              0.0;
                                          totalCtrl.text =
                                              _formatNumber(item.total);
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
                                          if (item.quantity <= 0) return;
                                          item.costPrice =
                                              total / item.quantity;
                                          costCtrl.text =
                                              _formatNumber(item.costPrice);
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
                  StockInSettingsPanel(
                    suppliers: _suppliers,
                    selectedSupplierId: _selectedSupplierId,
                    vatType: _vatType,
                    docNoCtrl: _docNoCtrl,
                    isPaid: _isPaid,
                    onSupplierChanged: (s) =>
                        setState(() => _selectedSupplierId = s?.id),
                    onVatChanged: (val) {
                      if (val != null) {
                        setState(() => _vatType = val);
                        _updateTotals();
                      }
                    },
                    onPaymentToggle: () => setState(() => _isPaid = !_isPaid),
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
