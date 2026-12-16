import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../repositories/shortage_repository.dart';
import '../../../../state/shortage_provider.dart';
import '../../../stock/dialogs/similar_shortage_confirm_dialog.dart';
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
part 'stock_in_create_helpers_part.dart';
part 'stock_in_create_actions_part.dart';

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
  final TextEditingController _supplierInvoiceNoCtrl = TextEditingController();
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
  DateTime? _taxInvoiceDate;
  bool _isDisallowedVat = false;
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

  double _round2(double v) => (v * 100).roundToDouble() / 100;

  void _updateTotals() {
    final subtotal = _round2(_stockInItems.fold(0.0, (sum, item) => sum + item.total));
    double vatAmount = 0.0;
    double grandTotal = subtotal;
    if (_vatType == 1) {
      // Excluded: subtotal is base before VAT
      vatAmount = _round2(subtotal * 0.07);
      grandTotal = _round2(subtotal + vatAmount);
    } else if (_vatType == 0) {
      // Included: subtotal already includes 7% VAT
      vatAmount = _round2(subtotal * 7 / 107);
      grandTotal = subtotal;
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
    _supplierInvoiceNoCtrl.dispose();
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

  void _applyState(VoidCallback fn) { if (mounted) setState(fn); }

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
  double get _poVatAmount => _totalsNotifier.value.vatAmount;
  double get _poVatBaseAmount => _vatType == 0
      ? _round2(_totalsNotifier.value.grandTotal - _totalsNotifier.value.vatAmount)
      : _round2(_totalsNotifier.value.subtotal);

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
                                          if (_poStatus == 'PARTIAL' &&
                                              item.receivedQuantity > 0.000001) {
                                            AlertService.show(
                                              context: context,
                                              message:
                                                  'รายการนี้รับเข้าสต็อกแล้ว ไม่สามารถลบออกจากบิลได้',
                                              type: 'warning',
                                            );
                                            return;
                                          }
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
                    supplierInvoiceNoCtrl: _supplierInvoiceNoCtrl,
                    taxInvoiceDate: _taxInvoiceDate,
                    isDisallowedVat: _isDisallowedVat,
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
                    onTaxInvoiceDateChanged: (d) =>
                        setState(() => _taxInvoiceDate = d),
                    onDisallowedVatChanged: (v) =>
                        setState(() => _isDisallowedVat = v),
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
