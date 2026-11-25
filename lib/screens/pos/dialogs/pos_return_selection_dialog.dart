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
  Future<void> _searchOrders() async {
    setState(() => _isLoadingOrders = true);
    try {
      final results = await _salesRepo.findEligibleOrdersForReturn(
        customerId: _filterCustomerId,
        productId: _filterProduct?.id,
        query: _searchCtrl.text.trim(),
        limit: 40,
      );
      if (mounted) {
        setState(() {
          _foundOrders = results;
          _isLoadingOrders = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingOrders = false);
    }
  }

  // --- Step 2: เลือกบิลและคำนวณโควตา/ส่วนลดเฉลี่ย ---
  Future<void> _selectOrder(Map<String, dynamic> order) async {
    _clearRowQtyCtrls();
    setState(() {
      _isLoadingItems = true;
      _selectedOrder = order;
      _currentStep = 2;
      _itemSelected.clear();
      _itemReturnQty.clear();
      _allocatedDiscounts.clear();
      _maxReturnableQuotas.clear();
      _netUnitRefunds.clear();
      _originalPurchasedQtys.clear();
      _previouslyReturnedQtys.clear();
      _previouslyRefundedTotals.clear();
      _netItemTotals.clear();
      _promoRecords = const [];
      _hasPromotion = false;
    });

    final orderId = int.tryParse(order['id']?.toString() ?? '') ?? 0;
    final details = await _salesRepo.getOrderReturnQuotaDetails(orderId);

    if (details == null || !mounted) {
      setState(() => _isLoadingItems = false);
      return;
    }

    final rawItems = List<Map<String, dynamic>>.from(details['items'] as List);
    final returnedQtyMap = Map<int, double>.from(details['returnedQtyMap'] as Map);
    final refundedTotalMap = Map<int, double>.from((details['refundedTotalMap'] as Map?) ?? {});

    final couponCount = int.tryParse(order['couponCount']?.toString() ?? '') ?? 0;
    final pointCount = int.tryParse(order['pointUsageCount']?.toString() ?? '') ?? 0;

    _hasCouponOrPoints = (couponCount > 0) || (pointCount > 0);

    final rawPromoUsages = (details['promoUsages'] as List?) ?? const [];
    _promoRecords = rawPromoUsages
        .whereType<Map>()
        .map((m) => OrderPromoUsageRecord.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    _hasPromotion = _promoRecords.isNotEmpty;

    // ตรวจสอบประวัติ unlinked return ของลูกค้า
    final custId = int.tryParse(order['customerId']?.toString() ?? '');
    if (custId != null && custId > 0 && _filterProduct != null) {
      _hasUnlinkedProductReturnHistory = await _salesRepo
          .checkCustomerUnlinkedReturnHistory(
              customerId: custId, productId: _filterProduct!.id);
    } else {
      _hasUnlinkedProductReturnHistory = false;
    }

    // --- กติกาจัดสรรส่วนลดเฉลี่ยท้ายบิล (Hamilton / Largest Remainder) ---
    final double billDiscount =
        double.tryParse(order['discount']?.toString() ?? '') ?? 0.0;
    
    // 1. หาผลรวมเฉพาะรายการที่มีสิทธิ์รับส่วนลด (เฉพาะรายการซื้อบวกที่มีมูลค่า ไม่รวมรายการติดลบ/ของแถม 0)
    double eligibleItemsSubtotal = 0.0;
    for (var it in rawItems) {
      final q = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
      final t = double.tryParse(it['total']?.toString() ?? '') ?? 0.0;
      if (q > 0 && t > 0) {
        eligibleItemsSubtotal += t;
      }
    }

    final totalDiscountCents = (billDiscount * 100).round();
    int distributedCents = 0;
    final Map<int, int> itemDiscountCents = {};
    final List<Map<String, dynamic>> remainderList = [];

    for (var it in rawItems) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final q = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
      final itemTotal = double.tryParse(it['total']?.toString() ?? '') ?? 0.0;

      // จัดสรรส่วนลดเฉพาะรายการที่มีสิทธิ์ (q > 0 && itemTotal > 0)
      if (eligibleItemsSubtotal > 0 && billDiscount > 0 && q > 0 && itemTotal > 0) {
        final exactShareCents =
            (itemTotal / eligibleItemsSubtotal) * totalDiscountCents;
        final flooredCents = exactShareCents.floor();
        itemDiscountCents[itemId] = flooredCents;
        distributedCents += flooredCents;
        remainderList.add({
          'id': itemId,
          'remainder': exactShareCents - flooredCents,
        });
      } else {
        itemDiscountCents[itemId] = 0;
      }
    }

    // แจกเศษสตางค์ให้รายการที่มีเศษสูงสุด (Tie-breaker: orderitem.id ASC)
    int remainingCents = totalDiscountCents - distributedCents;
    remainderList.sort((a, b) {
      final remCmp = (b['remainder'] as double).compareTo(a['remainder'] as double);
      if (remCmp != 0) return remCmp;
      return (a['id'] as int).compareTo(b['id'] as int); // Tie-breaker ASC
    });

    for (var r in remainderList) {
      if (remainingCents <= 0) break;
      final itemId = r['id'] as int;
      itemDiscountCents[itemId] = (itemDiscountCents[itemId] ?? 0) + 1;
      remainingCents--;
    }

    // บันทึก quota และข้อมูลสะสม
    for (var it in rawItems) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
      final purchasedQty = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
      final itemPrice = double.tryParse(it['price']?.toString() ?? '') ?? 0.0;
      final itemTotal = double.tryParse(it['total']?.toString() ?? '') ?? 0.0;
      final alreadyReturned = returnedQtyMap[itemId] ?? returnedQtyMap[pid] ?? 0.0;
      final alreadyRefunded = refundedTotalMap[itemId] ?? refundedTotalMap[pid] ?? 0.0;

      final quota = math.max(0.0, purchasedQty - alreadyReturned);
      _maxReturnableQuotas[itemId] = Decimal.parse(quota.toString());

      final allocatedDisc = Decimal.parse(
          ((itemDiscountCents[itemId] ?? 0) / 100.0).toStringAsFixed(2));
      _allocatedDiscounts[itemId] = allocatedDisc;

      final origQtyDec = Decimal.parse(purchasedQty.toString());
      final prevQtyDec = Decimal.parse(alreadyReturned.toString());
      final prevRefDec = Decimal.parse(alreadyRefunded.toString());
      final netItemTotal = Decimal.parse(itemTotal.toString()) - allocatedDisc;

      _originalPurchasedQtys[itemId] = origQtyDec;
      _previouslyReturnedQtys[itemId] = prevQtyDec;
      _previouslyRefundedTotals[itemId] = prevRefDec;
      _netItemTotals[itemId] = netItemTotal;

      if (purchasedQty > 0) {
        final netUnit = (netItemTotal / Decimal.parse(purchasedQty.toString()))
            .toDecimal(scaleOnInfinitePrecision: 10);
        _netUnitRefunds[itemId] = netUnit;
      } else {
        _netUnitRefunds[itemId] = Decimal.parse(itemPrice.toString());
      }

      // Default: ไม่เลือกจนกว่าผู้ใช้จะติ๊ก
      _itemSelected[itemId] = false;
      _itemReturnQty[itemId] = quota > 0 ? Decimal.one : Decimal.zero;
    }

    // ถ้ามี preselected product ให้เลือกตัวนั้นอัตโนมัติ
    if (_filterProduct != null) {
      for (var it in rawItems) {
        final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
        final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
        if (pid == _filterProduct!.id && (_maxReturnableQuotas[itemId] ?? Decimal.zero) > Decimal.zero) {
          _itemSelected[itemId] = true;
          break;
        }
      }
    }

    setState(() {
      _orderItems = rawItems;
      _isLoadingItems = false;
    });
  }

  PromoReturnEvaluation _buildPromoEvaluation() {
    final billDiscount =
        double.tryParse(_selectedOrder?['discount']?.toString() ?? '') ?? 0.0;
    final lines = <PromoReturnLineInput>[];
    final selectedMap = <int, Decimal>{};

    for (final it in _orderItems) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
      final pName = it['productName']?.toString() ?? '';
      final origQty = _originalPurchasedQtys[itemId] ?? Decimal.zero;
      final unitPrice = Decimal.tryParse(it['price']?.toString() ?? '0') ?? Decimal.zero;
      final itemTotal = Decimal.tryParse(it['total']?.toString() ?? '0') ?? Decimal.zero;
      final prevQty = _previouslyReturnedQtys[itemId] ?? Decimal.zero;
      final prevRef = _previouslyRefundedTotals[itemId] ?? Decimal.zero;
      final netTotal = _netItemTotals[itemId] ?? Decimal.zero;

      final isSel = _itemSelected[itemId] == true;
      final selQty = isSel ? (_itemReturnQty[itemId] ?? Decimal.zero) : Decimal.zero;
      if (selQty > Decimal.zero) {
        selectedMap[itemId] = selQty;
      }

      final proRata = selQty > Decimal.zero
          ? OrderItem.calculateCumulativeRefund(
              originalPurchasedQty: origQty,
              netItemTotal: netTotal,
              previouslyReturnedQty: prevQty,
              previouslyRefundedTotal: prevRef,
              returnQtyThisTime: selQty,
            )
          : Decimal.zero;

      lines.add(PromoReturnLineInput(
        itemId: itemId,
        productId: pid,
        productName: pName,
        purchasedQty: origQty,
        unitPrice: unitPrice,
        itemTotal: itemTotal,
        previouslyReturnedQty: prevQty,
        previouslyRefundedTotal: prevRef,
        proRataLineRefund: proRata,
      ));
    }

    return _promoReturnCalc.evaluate(
      orderBillDiscount: billDiscount,
      lines: lines,
      selectedReturnQtyByItemId: selectedMap,
      promoRecords: _promoRecords,
    );
  }

  void _selectAllPromoItems(Set<int> promoItemIds) {
    setState(() {
      for (final it in _orderItems) {
        final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
        final quota = _maxReturnableQuotas[itemId] ?? Decimal.zero;
        if (quota <= Decimal.zero) continue;
        if (promoItemIds.isEmpty || promoItemIds.contains(itemId)) {
          _itemSelected[itemId] = true;
          _itemReturnQty[itemId] = quota;
        }
      }
    });
  }

  // --- ยืนยันการเพิ่มรายการคืนลงตะกร้า (Step 2) ---
  Future<void> _confirmLinkedReturn() async {
    final authState = ref.read(authProvider);
    final currentUser = authState.currentUser;

    // ตรวจสอบ Hard Stop: คูปอง / แต้ม / บิลติดโปรโมชัน (ต้องให้ Admin อนุมัติ)
    if (_hasCouponOrPoints || _hasPromotion) {
      if (!authState.isAdmin) {
        final approved = await AdminAuthDialog.show(context);
        if (!approved || !mounted) return;
      }
    }

    if (!mounted) return;

    final selectedRows = _orderItems.where((it) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      return _itemSelected[itemId] == true &&
          (_itemReturnQty[itemId] ?? Decimal.zero) > Decimal.zero;
    }).toList();

    if (selectedRows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('กรุณาเลือกรายการสินค้าและระบุจำนวนที่ต้องการคืนอย่างน้อย 1 รายการ'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final promoEval = _buildPromoEvaluation();
    final List<OrderItem> returnOrderItems = [];
    final orderId = int.tryParse(_selectedOrder?['id']?.toString() ?? '') ?? 0;
    final orderNum = _selectedOrder?['orderNumber']?.toString() ?? '$orderId';

    for (var it in selectedRows) {
      final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
      final pid = int.tryParse(it['productId']?.toString() ?? '') ?? 0;
      final pName = it['productName']?.toString() ?? '';
      final qty = _itemReturnQty[itemId] ?? Decimal.one;
      final maxQuota = _maxReturnableQuotas[itemId] ?? Decimal.zero;
      final cost = Decimal.parse(it['costPrice']?.toString() ?? '0');
      final factor = double.tryParse(it['conversionFactor']?.toString() ?? '') ?? 1.0;
      final allocatedDisc = _allocatedDiscounts[itemId] ?? Decimal.zero;

      final origQty = _originalPurchasedQtys[itemId] ?? Decimal.zero;
      final netTotal = _netItemTotals[itemId] ?? Decimal.zero;
      final prevQty = _previouslyReturnedQtys[itemId] ?? Decimal.zero;
      final prevRef = _previouslyRefundedTotals[itemId] ?? Decimal.zero;

      final netLineRefund = promoEval.hasPromotions
          ? (promoEval.allocatedRefundByItemId[itemId] ?? Decimal.zero)
          : OrderItem.calculateCumulativeRefund(
              originalPurchasedQty: origQty,
              netItemTotal: netTotal,
              previouslyReturnedQty: prevQty,
              previouslyRefundedTotal: prevRef,
              returnQtyThisTime: qty,
            );

      final effectiveUnitPrice = qty > Decimal.zero
          ? (netLineRefund / qty).toDecimal(scaleOnInfinitePrecision: 10)
          : Decimal.zero;

      // สร้าง OrderItem เป็นจำนวนติดลบ (สำหรับบิลโปรโมชัน ล็อกโควตาและราคาตามที่คำนวณหักสิทธิ์โปรแล้ว)
      final returnItem = OrderItem(
        productId: pid,
        productName: pName,
        quantity: -qty,
        price: effectiveUnitPrice,
        discount: Decimal.zero,
        total: -netLineRefund,
        costPrice: cost,
        conversionFactor: factor,
        comment: _noteCtrl.text.trim(),
        originalOrderItemId: itemId,
        originalOrderId: orderId,
        originalOrderNumber: orderNum,
        maxReturnableQty: promoEval.hasPromotions ? qty : maxQuota,
        allocatedBillDiscount: promoEval.hasPromotions ? Decimal.zero : allocatedDisc,
        originalPurchasedQty: promoEval.hasPromotions ? null : origQty,
        previouslyReturnedQty: promoEval.hasPromotions ? null : prevQty,
        previouslyRefundedTotal: promoEval.hasPromotions ? null : prevRef,
        netItemTotal: promoEval.hasPromotions ? null : netTotal,
        returnReason: _returnReason,
        returnApprovedBy: currentUser?.id,
      );

      returnOrderItems.add(returnItem);
    }

    // เพิ่มรายการคืนลงในตะกร้า POS
    widget.posState.addReturnItems(returnOrderItems);

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ เพิ่มรายการคืนสินค้าจากบิล #$orderNum (${returnOrderItems.length} รายการ) ลงในตะกร้าแล้ว'),
          backgroundColor: Colors.green.shade800,
        ),
      );
    }
  }

  // --- ยืนยันการคืนแบบไม่มีบิล ---
  Future<void> _confirmNoReceiptReturn() async {
    final authState = ref.read(authProvider);
    final currentUser = authState.currentUser;

    if (!authState.isAdmin) {
      final approved = await AdminAuthDialog.show(context);
      if (!approved || !mounted) return;
    }

    if (!mounted) return;

    if (_noReceiptProduct == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('กรุณาเลือกสินค้าที่ต้องการรับคืน'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final qty = Decimal.tryParse(_noReceiptQtyCtrl.text.trim()) ?? Decimal.zero;
    if (qty <= Decimal.zero) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('จำนวนคืนต้องมากกว่า 0'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final price = Decimal.tryParse(_noReceiptPriceCtrl.text.trim()) ?? Decimal.zero;
    final totalRefund = price * qty;

    final returnItem = OrderItem(
      productId: _noReceiptProduct!.id,
      productName: _noReceiptProduct!.name,
      quantity: -qty,
      price: price,
      discount: Decimal.zero,
      total: -totalRefund,
      costPrice: _noReceiptProduct!.costPriceDecimal,
      conversionFactor: 1.0,
      comment: _noReceiptNoteCtrl.text.trim(),
      returnReason: _noReceiptReason,
      returnApprovedBy: currentUser?.id,
    );

    widget.posState.addReturnItem(returnItem);

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ เพิ่มรายการคืนแบบไม่มีบิล: ${_noReceiptProduct!.name} ลงในตะกร้าแล้ว'),
          backgroundColor: Colors.green.shade800,
        ),
      );
    }
  }

  // --- ค้นหาสินค้าสำหรับคืนไม่มีบิล ---
  Future<void> _searchNoReceiptProducts(String q) async {
    if (q.trim().isEmpty) return;
    setState(() => _isLoadingProducts = true);
    try {
      final list = await _productRepo.getProductsPaginated(1, 20, searchTerm: q.trim());
      if (mounted) {
        setState(() {
          _noReceiptProductSuggestions = list;
          _isLoadingProducts = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingProducts = false);
    }
  }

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
                      setState(() => _filterProduct = null);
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
                      setState(() => _filterCustomerId = null);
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
  Widget _buildStep2SelectItems(bool isDark) {
    if (_isLoadingItems) {
      return const Center(child: CircularProgressIndicator());
    }

    final orderNum = _selectedOrder?['orderNumber'] ?? _selectedOrder?['id'] ?? '';
    final custName = '${_selectedOrder?['firstName'] ?? ''} ${_selectedOrder?['lastName'] ?? ''}'.trim();
    final grandTotal = double.tryParse(_selectedOrder?['grandTotal']?.toString() ?? '') ?? 0.0;
    final billDiscount = double.tryParse(_selectedOrder?['discount']?.toString() ?? '') ?? 0.0;
    final promoEval = _buildPromoEvaluation();
    final totalRefund = promoEval.totalRefundThisTime;

    return Column(
      children: [
        // Subheader: Back Button & Selected Order Info
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.shade900 : Colors.blue.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('เลือกบิลอื่น'),
                onPressed: () => setState(() => _currentStep = 1),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'บิล #$orderNum',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(width: 10),
                        Text('ลูกค้า: ${custName.isNotEmpty ? custName : 'Walk-in'}',
                            style: const TextStyle(fontSize: 13, color: Colors.grey)),
                        const Spacer(),
                        Text(
                          'ยอดรวมบิล: ฿${NumberFormat('#,##0.00').format(grandTotal)}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (billDiscount > 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            '(ส่วนลดท้ายบิล: ฿${NumberFormat('#,##0.00').format(billDiscount)})',
                            style: const TextStyle(fontSize: 12, color: Colors.red),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Hard Stop / Audit Warnings
        if (_hasPromotion)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: promoEval.isPromoBrokenByPartialReturn
                  ? Colors.red.shade50
                  : Colors.pink.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: promoEval.isPromoBrokenByPartialReturn
                    ? Colors.red.shade400
                    : Colors.pink.shade300,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      promoEval.isPromoBrokenByPartialReturn
                          ? Icons.gpp_maybe_rounded
                          : Icons.card_giftcard,
                      color: promoEval.isPromoBrokenByPartialReturn
                          ? Colors.red.shade800
                          : Colors.pink.shade800,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🎁 บิลนี้ใช้โปรโมชัน: ${_promoRecords.map((r) => r.promotionName).join(' + ')} (ต้องอนุมัติโดย Admin ก่อนรับคืน)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: promoEval.isPromoBrokenByPartialReturn
                              ? Colors.red.shade900
                              : Colors.pink.shade900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _selectAllPromoItems(promoEval.promoLinkedItemIds),
                      icon: const Icon(Icons.done_all, size: 15),
                      label: const Text('เลือกคืนครบชุดโปรโมชัน',
                          style: TextStyle(fontSize: 11.5)),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: Colors.pink.shade900,
                        side: BorderSide(color: Colors.pink.shade400),
                      ),
                    ),
                  ],
                ),
                if (promoEval.warningMessage != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '⚠️ ${promoEval.warningMessage}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.red.shade800,
                    ),
                  ),
                ],
              ],
            ),
          ),

        if (_hasCouponOrPoints)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.shade400),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '⚠️ บิลนี้มีการใช้คูปองหรือแต้มสะสม: ต้องได้รับการอนุมัติโดย Admin เท่านั้นก่อนบันทึกรับคืน',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                  ),
                ),
              ],
            ),
          ),

        if (_hasUnlinkedProductReturnHistory)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.purple.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.purple.shade300),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: Colors.purple.shade800, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ℹ️ ลูกค้ารายนี้เคยมีประวัติคืนสินค้านี้จากบิลอื่น กรุณาตรวจสอบให้แน่ใจว่าไม่ใช่การคืนซ้ำ',
                    style: TextStyle(fontSize: 12, color: Colors.purple.shade900),
                  ),
                ),
              ],
            ),
          ),

        const SizedBox(height: 10),

        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(6),
          ),
          child: const Row(
            children: [
              SizedBox(width: 36, child: Text('เลือก', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              Expanded(flex: 3, child: Text('รายการสินค้า', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 70, child: Text('ซื้อ', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 70, child: Text('คืนแล้ว', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 70, child: Text('คืนได้', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 80, child: Text('ราคาเดิม', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 90, child: Text('หักลดบิล/ชิ้น', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 90, child: Text('คืนสุทธิ/ชิ้น', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 140, child: Text('จำนวนที่คืน', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
              SizedBox(width: 90, child: Text('รวมเงินคืน', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
            ],
          ),
        ),

        // Items List
        Expanded(
          child: ListView.separated(
            itemCount: _orderItems.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final it = _orderItems[i];
              final itemId = int.tryParse(it['id']?.toString() ?? '') ?? 0;
              final pName = it['productName']?.toString() ?? '';
              final barcode = it['barcode']?.toString() ?? '';
              final purchasedQty = double.tryParse(it['quantity']?.toString() ?? '') ?? 0.0;
              final maxQuota = _maxReturnableQuotas[itemId] ?? Decimal.zero;
              final isZeroQuota = maxQuota <= Decimal.zero;

              final price = double.tryParse(it['price']?.toString() ?? '') ?? 0.0;
              final allocatedDisc = _allocatedDiscounts[itemId] ?? Decimal.zero;
              final netUnitRefund = _netUnitRefunds[itemId] ?? Decimal.zero;

              final isSelected = _itemSelected[itemId] ?? false;
              final currentReturnQty = _itemReturnQty[itemId] ?? Decimal.zero;

              // คำนวณ line total สำหรับแถวนี้ (ตามสูตรสะสม)
              final origQty = _originalPurchasedQtys[itemId] ?? Decimal.zero;
              final netTotal = _netItemTotals[itemId] ?? Decimal.zero;
              final prevQty = _previouslyReturnedQtys[itemId] ?? Decimal.zero;
              final prevRef = _previouslyRefundedTotals[itemId] ?? Decimal.zero;

              final lineRefund = promoEval.hasPromotions
                  ? (promoEval.allocatedRefundByItemId[itemId] ?? Decimal.zero)
                  : OrderItem.calculateCumulativeRefund(
                      originalPurchasedQty: origQty,
                      netItemTotal: netTotal,
                      previouslyReturnedQty: prevQty,
                      previouslyRefundedTotal: prevRef,
                      returnQtyThisTime: currentReturnQty,
                    );
              final rowBadges = promoEval.itemPromoBadges[itemId] ?? const [];

              final alreadyReturned = math.max(0.0, purchasedQty - maxQuota.toDouble());

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: isSelected
                    ? (isDark ? const Color(0xFF2A1517) : const Color(0xFFFFF0F0))
                    : (isZeroQuota ? (isDark ? Colors.grey.shade900 : Colors.grey.shade100) : Colors.transparent),
                child: Row(
                  children: [
                    // Checkbox
                    SizedBox(
                      width: 36,
                      child: Checkbox(
                        value: isSelected,
                        onChanged: isZeroQuota
                            ? null
                            : (v) {
                                setState(() {
                                  _itemSelected[itemId] = v ?? false;
                                  if (v == true && currentReturnQty <= Decimal.zero) {
                                    _itemReturnQty[itemId] = Decimal.one;
                                  }
                                });
                              },
                      ),
                    ),
                    // Product Name
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: isZeroQuota ? Colors.grey : null,
                            ),
                          ),
                          if (barcode.isNotEmpty)
                            Text(barcode, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          if (rowBadges.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Wrap(
                              spacing: 4,
                              runSpacing: 2,
                              children: rowBadges.map((b) {
                                final isGift = b.startsWith('🎁');
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: isGift
                                        ? Colors.pink.shade50
                                        : Colors.indigo.shade50,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: isGift
                                          ? Colors.pink.shade300
                                          : Colors.indigo.shade200,
                                    ),
                                  ),
                                  child: Text(
                                    b,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: isGift
                                          ? Colors.pink.shade900
                                          : Colors.indigo.shade900,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    // Purchased Qty
                    SizedBox(
                      width: 70,
                      child: Text(
                        NumberFormat('#.##').format(purchasedQty),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    // Already Returned Qty
                    SizedBox(
                      width: 70,
                      child: Text(
                        alreadyReturned > 0 ? NumberFormat('#.##').format(alreadyReturned) : '-',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: alreadyReturned > 0 ? Colors.red.shade700 : Colors.grey,
                          fontWeight: alreadyReturned > 0 ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                    // Available Quota
                    SizedBox(
                      width: 70,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isZeroQuota ? Colors.grey.shade300 : Colors.green.shade100,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isZeroQuota ? 'หมด' : NumberFormat('#.##').format(maxQuota.toDouble()),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isZeroQuota ? Colors.grey.shade700 : Colors.green.shade900,
                          ),
                        ),
                      ),
                    ),
                    // Price
                    SizedBox(
                      width: 80,
                      child: Text(
                        '฿${NumberFormat('#,##0.00').format(price)}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    // Allocated Discount per item
                    SizedBox(
                      width: 90,
                      child: Text(
                        allocatedDisc > Decimal.zero
                            ? '-฿${allocatedDisc.toStringAsFixed(2)}'
                            : '-',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          color: allocatedDisc > Decimal.zero ? Colors.red.shade700 : Colors.grey,
                        ),
                      ),
                    ),
                    // Net Unit Refund
                    SizedBox(
                      width: 90,
                      child: Text(
                        '฿${NumberFormat('#,##0.00').format(netUnitRefund.toDouble())}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue.shade800,
                        ),
                      ),
                    ),
                    // Return Qty Stepper
                    SizedBox(
                      width: 140,
                      child: isZeroQuota
                          ? const Center(
                              child: Text('คืนครบแล้ว', style: TextStyle(fontSize: 11, color: Colors.grey)))
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: isSelected && currentReturnQty > Decimal.one
                                      ? () {
                                          setState(() {
                                            _itemReturnQty[itemId] = currentReturnQty - Decimal.one;
                                          });
                                        }
                                      : null,
                                ),
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: 42,
                                  height: 28,
                                  child: TextField(
                                    enabled: isSelected,
                                    textAlign: TextAlign.center,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                    decoration: const InputDecoration(
                                      contentPadding: EdgeInsets.zero,
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    controller: _qtyControllerFor(
                                        itemId, currentReturnQty),
                                    onSubmitted: (v) {
                                      final parsed = Decimal.tryParse(v.trim());
                                      if (parsed != null && parsed > Decimal.zero) {
                                        final clamped = parsed > maxQuota ? maxQuota : parsed;
                                        setState(() => _itemReturnQty[itemId] = clamped);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline, size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onPressed: isSelected && currentReturnQty < maxQuota
                                      ? () {
                                          setState(() {
                                            _itemReturnQty[itemId] = currentReturnQty + Decimal.one;
                                          });
                                        }
                                      : null,
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: isSelected
                                      ? () => setState(() => _itemReturnQty[itemId] = maxQuota)
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.blueAccent, width: 0.8),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: const Text('ทั้งหมด', style: TextStyle(fontSize: 9, color: Colors.blueAccent)),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    // Line Refund Total
                    SizedBox(
                      width: 90,
                      child: Text(
                        isSelected ? '฿${NumberFormat('#,##0.00').format(lineRefund.toDouble())}' : '-',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isSelected ? Colors.green.shade800 : Colors.grey,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        const Divider(height: 16),

        // Footer: Reason, Summary & Action
        Row(
          children: [
            // Reason Dropdown
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _returnReason,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'เหตุผลการคืน',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: _returnReasons
                    .map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _returnReason = v);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                  hintText: 'หมายเหตุเพิ่มเติม (ถ้ามี)...',
                  isDense: true,
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ),
            const SizedBox(width: 16),
            // Total Refund Badge
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('ยอดเงินคืนสุทธิ:', style: TextStyle(fontSize: 12, color: Colors.grey)),
                Text(
                  '฿${NumberFormat('#,##0.00').format(totalRefund.toDouble())}',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade800,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),
            ElevatedButton.icon(
              icon: const Icon(Icons.add_shopping_cart, size: 18),
              label: const Text('เพิ่มลงตะกร้า'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade800,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: totalRefund > Decimal.zero ? _confirmLinkedReturn : null,
            ),
          ],
        ),
      ],
    );
  }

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
                    onPressed: () => setState(() => _noReceiptProduct = null),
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
                          setState(() {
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
            items: _returnReasons
                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _noReceiptReason = v);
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
