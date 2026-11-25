import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';

import '../../../models/order_item.dart';
import '../../../models/product.dart';
import '../../../models/promotion.dart';
import '../../../repositories/promotion_repository.dart';
import '../../../repositories/sales_repository.dart';
import '../../../repositories/product_repository.dart';
import '../../../services/sales/promo_return_calculator.dart';
import '../../../state/auth_provider.dart';
import '../../../widgets/dialogs/admin_auth_dialog.dart';
import '../pos_state_manager.dart';
part 'pos_return_logic_part.dart';
part 'pos_return_steps_part.dart';
part 'pos_return_items_part.dart';

/// Dialog สำหรับค้นหาบิลและเลือกรายการรับคืนสินค้า (Phase 2 Safe Linked Returns)
class PosReturnSelectionDialog extends ConsumerStatefulWidget {
  final PosStateNotifier posState;
  final Product? preselectedProduct;
  final int? preselectedCustomerId;

  const PosReturnSelectionDialog({
    super.key,
    required this.posState,
    this.preselectedProduct,
    this.preselectedCustomerId,
  });

  static Future<void> show(
    BuildContext context, {
    required PosStateNotifier posState,
    Product? preselectedProduct,
    int? preselectedCustomerId,
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PosReturnSelectionDialog(
        posState: posState,
        preselectedProduct: preselectedProduct,
        preselectedCustomerId: preselectedCustomerId,
      ),
    );
  }

  @override
  ConsumerState<PosReturnSelectionDialog> createState() =>
      _PosReturnSelectionDialogState();
}

class _PosReturnSelectionDialogState
    extends ConsumerState<PosReturnSelectionDialog> {
  final SalesRepository _salesRepo = SalesRepository();
  final ProductRepository _productRepo = ProductRepository();
  final PromotionRepository _promoRepo = PromotionRepository();
  final PromoReturnCalculator _promoReturnCalc = PromoReturnCalculator();

  // Mode: 0 = คืนอ้างอิงบิล (Linked Return), 1 = คืนไม่มีบิล (No-receipt Return)
  int _selectedTab = 0;

  // Step 1: ค้นหาและเลือกบิล
  int _currentStep = 1; // 1 = Search Orders, 2 = Select Items
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _foundOrders = [];
  bool _isLoadingOrders = false;
  Product? _filterProduct;
  int? _filterCustomerId;

  // Step 2: เลือกรายการและคำนวณโควตา
  Map<String, dynamic>? _selectedOrder;
  List<Map<String, dynamic>> _orderItems = [];
  bool _isLoadingItems = false;
  final Map<int, bool> _itemSelected = {};
  final Map<int, Decimal> _itemReturnQty = {};
  final Map<int, Decimal> _allocatedDiscounts = {};
  final Map<int, Decimal> _maxReturnableQuotas = {};
  final Map<int, Decimal> _netUnitRefunds = {};
  final Map<int, Decimal> _originalPurchasedQtys = {};
  final Map<int, Decimal> _previouslyReturnedQtys = {};
  final Map<int, Decimal> _previouslyRefundedTotals = {};
  final Map<int, Decimal> _netItemTotals = {};
  String _returnReason = 'สินค้าชำรุด / เสียหาย';
  final TextEditingController _noteCtrl = TextEditingController();
  final Map<int, TextEditingController> _rowQtyCtrls = {};

  void _clearRowQtyCtrls() {
    for (final ctrl in _rowQtyCtrls.values) {
      ctrl.dispose();
    }
    _rowQtyCtrls.clear();
  }

  TextEditingController _qtyControllerFor(int itemId, Decimal qty) {
    final formatted = NumberFormat('#.##').format(qty.toDouble());
    final existing = _rowQtyCtrls[itemId];
    if (existing == null) {
      final ctrl = TextEditingController(text: formatted);
      _rowQtyCtrls[itemId] = ctrl;
      return ctrl;
    }
    if (existing.text != formatted) {
      existing.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
    return existing;
  }

  // Hard stop flags
  bool _hasCouponOrPoints = false;
  bool _hasPromotion = false;
  List<OrderPromoUsageRecord> _promoRecords = const [];
  List<Promotion> _allPromotions = const [];
  bool _hasUnlinkedProductReturnHistory = false;

  // Mode 1 (คืนไม่มีบิล)
  Product? _noReceiptProduct;
  final TextEditingController _noReceiptSearchCtrl = TextEditingController();
  List<Product> _noReceiptProductSuggestions = [];
  bool _isLoadingProducts = false;
  final TextEditingController _noReceiptQtyCtrl = TextEditingController(text: '1');
  final TextEditingController _noReceiptPriceCtrl = TextEditingController(text: '0');
  String _noReceiptReason = 'สินค้าชำรุด / เสียหาย';
  final TextEditingController _noReceiptNoteCtrl = TextEditingController();

  static const List<String> _returnReasons = [
    'สินค้าชำรุด / เสียหาย',
    'ลูกค้าซื้อผิดสเปก / ผิดขนาด',
    'ลูกค้าเปลี่ยนใจ',
    'สินค้าไม่ตรงตามที่ตกลง',
    'อื่นๆ (ระบุในหมายเหตุ)',
  ];

  @override
  void initState() {
    super.initState();
    _filterProduct = widget.preselectedProduct;
    _filterCustomerId = widget.preselectedCustomerId;
    if (_filterProduct != null) {
      _noReceiptProduct = _filterProduct;
      _noReceiptPriceCtrl.text = NumberFormat('#.##').format(_filterProduct!.retailPrice);
    }
    _allPromotions = ref.read(posProvider).activePromotions;
    _loadAllPromotionsForWarning();
    _searchOrders();
  }

  Future<void> _loadAllPromotionsForWarning() async {
    try {
      final list = await _promoRepo.getAllPromotions();
      if (mounted && list.isNotEmpty) {
        setState(() => _allPromotions = list);
      }
    } catch (_) {}
  }


  @override
  void dispose() {
    _clearRowQtyCtrls();
    _searchCtrl.dispose();
    _noteCtrl.dispose();
    _noReceiptSearchCtrl.dispose();
    _noReceiptQtyCtrl.dispose();
    _noReceiptPriceCtrl.dispose();
    _noReceiptNoteCtrl.dispose();
    super.dispose();
  }

  // --- Step 1: ค้นหาบิล ---
  void _applyState(VoidCallback fn) { if (mounted) setState(fn); }


  @override

  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 880,
        height: 640,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
        ),
        child: Column(
          children: [
            // Top Navigation & Tab Bar
            _buildDialogHeader(isDark),
            const Divider(height: 20),

            // Content Body: Linked Return vs No-receipt Return
            Expanded(
              child: _selectedTab == 0
                  ? (_currentStep == 1 ? _buildStep1FindOrders(isDark) : _buildStep2SelectItems(isDark))
                  : _buildNoReceiptView(isDark),
            ),
          ],
        ),
      ),
    );
  }

  // --- Dialog Header with Tabs & Close ---
  Widget _buildDialogHeader(bool isDark) {
    return Row(
      children: [
        Icon(Icons.assignment_return_rounded,
            color: Colors.red.shade700, size: 28),
        const SizedBox(width: 10),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'รับคืนสินค้า (POS Safe Return)',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text(
              'เชื่อมโยงบิลเดิม ตรวจสอบสิทธิ์ และแยกรายการคืนอัตโนมัติ',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        const Spacer(),
        // Tab Selector: คืนอ้างอิงบิล vs คืนไม่มีบิล
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.receipt_long, size: 16),
              label: Text('คืนอ้างอิงบิล'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.warning_amber_rounded, size: 16),
              label: Text('คืนไม่มีบิล'),
            ),
          ],
          selected: {_selectedTab},
          onSelectionChanged: (val) {
            setState(() {
              _selectedTab = val.first;
              if (_selectedTab == 0 && _currentStep == 2) {
                // Keep step 2 if returning to linked tab
              }
            });
          },
        ),
        const SizedBox(width: 12),
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'ปิดหน้าต่าง',
        ),
      ],
    );
  }

  // --- Step 1 View: Search & Select Orders ---
}
