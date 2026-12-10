import '../../../../state/shortage_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../models/supplier.dart';
import '../../../../repositories/stock_repository.dart';
import '../../../../services/logger_service.dart';

final poHistoryStockRepoProvider = Provider((ref) => StockRepository());

class PurchaseOrderHistoryState {
  final List<Map<String, dynamic>> orders;
  final bool isLoading;
  final DateTime? selectedDate;
  final int? selectedSupplierId;
  final String? selectedSupplierName;
  final String paymentFilter;
  final int currentPage;
  final bool hasNextPage;
  final int summaryBillCount;
  final double summaryTotalAmount;
  final double summaryPaidAmount;
  final double summaryUnpaidAmount;
  final String? errorMessage;

  PurchaseOrderHistoryState({
    this.orders = const [],
    this.isLoading = false,
    this.selectedDate,
    this.selectedSupplierId,
    this.selectedSupplierName,
    this.paymentFilter = 'ALL',
    this.currentPage = 1,
    this.hasNextPage = false,
    this.summaryBillCount = 0,
    this.summaryTotalAmount = 0.0,
    this.summaryPaidAmount = 0.0,
    this.summaryUnpaidAmount = 0.0,
    this.errorMessage,
  });

  PurchaseOrderHistoryState copyWith({
    List<Map<String, dynamic>>? orders,
    bool? isLoading,
    DateTime? selectedDate,
    bool clearDate = false,
    int? selectedSupplierId,
    String? selectedSupplierName,
    bool clearSupplier = false,
    String? paymentFilter,
    int? currentPage,
    bool? hasNextPage,
    int? summaryBillCount,
    double? summaryTotalAmount,
    double? summaryPaidAmount,
    double? summaryUnpaidAmount,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PurchaseOrderHistoryState(
      orders: orders ?? this.orders,
      isLoading: isLoading ?? this.isLoading,
      selectedDate: clearDate ? null : (selectedDate ?? this.selectedDate),
      selectedSupplierId: clearSupplier ? null : (selectedSupplierId ?? this.selectedSupplierId),
      selectedSupplierName: clearSupplier ? null : (selectedSupplierName ?? this.selectedSupplierName),
      paymentFilter: paymentFilter ?? this.paymentFilter,
      currentPage: currentPage ?? this.currentPage,
      hasNextPage: hasNextPage ?? this.hasNextPage,
      summaryBillCount: summaryBillCount ?? this.summaryBillCount,
      summaryTotalAmount: summaryTotalAmount ?? this.summaryTotalAmount,
      summaryPaidAmount: summaryPaidAmount ?? this.summaryPaidAmount,
      summaryUnpaidAmount: summaryUnpaidAmount ?? this.summaryUnpaidAmount,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final purchaseOrderHistoryProvider = AutoDisposeNotifierProvider<PurchaseOrderHistoryController, PurchaseOrderHistoryState>(
  () => PurchaseOrderHistoryController(),
);

class PurchaseOrderHistoryController extends AutoDisposeNotifier<PurchaseOrderHistoryState> {
  late final StockRepository _stockRepo;
  final int _limit = 25;
  bool _mounted = true;

  @override
  PurchaseOrderHistoryState build() {
    _stockRepo = ref.read(poHistoryStockRepoProvider);
    _mounted = true;
    ref.onDispose(() => _mounted = false);
    
    Future.microtask(() {
      if (_mounted) loadData();
    });
    
    return PurchaseOrderHistoryState();
  }

  void clearError() {
    if (_mounted) state = state.copyWith(clearError: true);
  }

  void setDate(DateTime? date) {
    if (!_mounted) return;
    state = state.copyWith(
      selectedDate: date,
      clearDate: date == null,
      currentPage: 1,
    );
    loadData();
  }

  void setSupplier(Supplier? supplier) {
    if (supplier != null) {
      if (supplier.id == state.selectedSupplierId) return;
      if (!_mounted) return;
      state = state.copyWith(
        selectedSupplierId: supplier.id,
        selectedSupplierName: supplier.name,
        currentPage: 1,
      );
      loadData();
    }
  }

  void clearSupplier() {
    if (!_mounted) return;
    state = state.copyWith(
      clearSupplier: true,
      currentPage: 1,
    );
    loadData();
  }

  void setPaymentFilter(String filter) {
    if (filter != state.paymentFilter) {
      if (!_mounted) return;
      state = state.copyWith(
        paymentFilter: filter,
        currentPage: 1,
      );
      loadData();
    }
  }
  
  void nextPage() {
    if (state.hasNextPage) {
      if (!_mounted) return;
      state = state.copyWith(currentPage: state.currentPage + 1);
      loadData();
    }
  }
  
  void prevPage() {
    if (state.currentPage > 1) {
      if (!_mounted) return;
      state = state.copyWith(currentPage: state.currentPage - 1);
      loadData();
    }
  }

  Future<void> loadData() async {
    if (!_mounted) return;
    state = state.copyWith(isLoading: true);

    try {
      DateTime? startDate;
      DateTime? endDate;
      if (state.selectedDate != null) {
        startDate = DateTime(state.selectedDate!.year, state.selectedDate!.month, 1, 0, 0, 0);
        final nextMonth = DateTime(state.selectedDate!.year, state.selectedDate!.month + 1, 1);
        endDate = nextMonth.subtract(const Duration(seconds: 1));
      }
      
      bool? isPaidFilter;
      if (state.paymentFilter == 'UNPAID') isPaidFilter = false;
      if (state.paymentFilter == 'PAID') isPaidFilter = true;

      final results = await Future.wait([
        _stockRepo.getPurchaseOrders(
          status: 'RECEIVED',
          startDate: startDate,
          endDate: endDate,
          supplierId: state.selectedSupplierId,
          isPaid: isPaidFilter,
          limit: _limit + 1,
          offset: (state.currentPage - 1) * _limit,
        ),
        _stockRepo.getPurchaseOrderSummary(
          status: 'RECEIVED',
          startDate: startDate,
          endDate: endDate,
          supplierId: state.selectedSupplierId,
          isPaid: isPaidFilter,
        ),
      ]);

      final received = List<Map<String, dynamic>>.from(
        results[0] as List<Map<String, dynamic>>,
      );
      final summary = results[1] as Map<String, dynamic>;

      bool hasNext = false;
      if (received.length > _limit) {
        hasNext = true;
        received.removeLast();
      }

      received.sort((a, b) => b['createdAt'].compareTo(a['createdAt']));

      if (_mounted) {
        state = state.copyWith(
          orders: received,
          hasNextPage: hasNext,
          summaryBillCount: int.tryParse(summary['billCount']?.toString() ?? '0') ?? 0,
          summaryTotalAmount: double.tryParse(summary['totalAmount']?.toString() ?? '0') ?? 0.0,
          summaryPaidAmount: double.tryParse(summary['paidAmount']?.toString() ?? '0') ?? 0.0,
          summaryUnpaidAmount: double.tryParse(summary['unpaidAmount']?.toString() ?? '0') ?? 0.0,
          isLoading: false,
        );
      }
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to load data', e, stackTrace);
      if (_mounted) {
        state = state.copyWith(
          errorMessage: 'ไม่สามารถโหลดข้อมูลได้: $e',
          isLoading: false,
        );
      }
    }
  }

  Future<bool> deleteOrder(
    int poId, {
    int? userId,
    String? userName,
    String? reason,
  }) async {
    try {
      await _stockRepo.deleteReceivedPurchaseOrder(
        poId: poId,
        userId: userId,
        userName: userName,
        reason: reason,
      );
      await loadData();
      return true;
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to delete PO $poId', e, stackTrace);
      if (_mounted) {
        final message = e is StateError ? e.message : 'เกิดข้อผิดพลาดในการลบ: $e';
        state = state.copyWith(errorMessage: message);
      }
      return false;
    }
  }

  Future<bool> togglePaymentStatus(
    Map<String, dynamic> order, {
    DateTime? paidAt,
    String? paymentMethod,
    String? paymentBank,
    String? slipImageUrl,
    String? paymentNote,
  }) async {
    final poId = int.tryParse(order['id'].toString()) ?? 0;
    if (poId == 0) return false;
    
    final currentStatus =
        (int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 1;
    final newStatus = !currentStatus;
    final actualPaidAt = newStatus ? (paidAt ?? DateTime.now()) : null;

    try {
      await _stockRepo.updatePaymentStatus(
        poId,
        newStatus,
        paidAt: actualPaidAt,
        paymentMethod: newStatus ? paymentMethod : null,
        paymentBank: newStatus ? paymentBank : null,
        slipImageUrl: newStatus ? slipImageUrl : null,
        paymentNote: newStatus ? paymentNote : null,
      );
      // Update local state by rebuilding the list
      if (_mounted) {
        final newOrders = List<Map<String, dynamic>>.from(state.orders);
        final index = newOrders.indexWhere((o) => o['id'] == order['id']);
        if (index != -1) {
          final updatedOrder = Map<String, dynamic>.from(newOrders[index]);
          updatedOrder['isPaid'] = newStatus ? 1 : 0;
          updatedOrder['paidAt'] = actualPaidAt?.toIso8601String().replaceAll('T', ' ').split('.').first;
          updatedOrder['paymentMethod'] = newStatus ? paymentMethod : null;
          updatedOrder['paymentBank'] = newStatus ? paymentBank : null;
          updatedOrder['slipImageUrl'] = newStatus ? slipImageUrl : null;
          updatedOrder['paymentNote'] = newStatus ? paymentNote : null;
          newOrders[index] = updatedOrder;
          final amt = double.tryParse(order['totalAmount']?.toString() ?? '0') ?? 0.0;
          state = state.copyWith(
            orders: newOrders,
            summaryPaidAmount: state.summaryPaidAmount + (newStatus ? amt : -amt),
            summaryUnpaidAmount: state.summaryUnpaidAmount + (newStatus ? -amt : amt),
          );
        }
      }
      return newStatus;
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to toggle payment $poId', e, stackTrace);
      state = state.copyWith(errorMessage: 'เกิดข้อผิดพลาดในการเปลี่ยนสถานะการจ่ายเงิน: $e');
      return currentStatus;
    }
  }

  /// Loads monthly receiving totals across all years for the current supplier & payment filter.
  Future<List<Map<String, dynamic>>> getMonthlySummary() async {
    bool? isPaidFilter;
    if (state.paymentFilter == 'UNPAID') isPaidFilter = false;
    if (state.paymentFilter == 'PAID') isPaidFilter = true;

    return _stockRepo.getPurchaseOrderMonthlySummary(
      status: 'RECEIVED',
      supplierId: state.selectedSupplierId,
      isPaid: isPaidFilter,
    );
  }

  Future<bool> updateBatchPaymentStatus(
    List<int> poIds, {
    required bool isPaid,
    DateTime? paidAt,
    String? paymentMethod,
    String? paymentBank,
    String? slipImageUrl,
    String? paymentNote,
  }) async {
    if (poIds.isEmpty) return false;
    try {
      await _stockRepo.updateBatchPaymentStatus(
        poIds,
        isPaid,
        paidAt: paidAt,
        paymentMethod: paymentMethod,
        paymentBank: paymentBank,
        slipImageUrl: slipImageUrl,
        paymentNote: paymentNote,
      );
      await loadData();
      return true;
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to update batch payment', e, stackTrace);
      if (_mounted) {
        state = state.copyWith(errorMessage: 'เกิดข้อผิดพลาดในการบันทึกจ่ายเงินกลุ่ม: $e');
      }
      return false;
    }
  }
  
  Future<List<Map<String, dynamic>>> getOrderItems(int poId) async {
    try {
      return await _stockRepo.getPurchaseOrderItems(poId);
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to get order items', e, stackTrace);
      if (_mounted) {
        state = state.copyWith(errorMessage: 'ไม่สามารถโหลดรายการสินค้าได้: $e');
      }
      return [];
    }
  }
  
  Future<List<Map<String, dynamic>>> previewEditNegativeStock(
    int poId,
    List<Map<String, dynamic>> items,
  ) async {
    try {
      return await _stockRepo.previewPoEditNegativeStockImpacts(
        poId: poId,
        newItems: items,
      );
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to preview negative stock impacts', e, stackTrace);
      return const [];
    }
  }

  Future<bool> updateReceivedOrder(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> items, {
    int? supplierId,
    String? documentNo,
    String? supplierInvoiceNo,
    DateTime? taxInvoiceDate,
    bool clearTaxInvoiceDate = false,
    bool? isDisallowedVat,
    String? ownerType,
    int? vatType,
    int? creditDays,
    DateTime? dueDate,
    bool clearDueDate = false,
    String? note,
    int? userId,
    String? userName,
    bool allowRetroactiveAdmin = true,
    String? editReason,
  }) async {
    try {
      final poId = int.tryParse(order['id'].toString()) ?? 0;
      if (poId == 0) return false;

      final effectiveVatType =
          vatType ?? (int.tryParse(order['vatType']?.toString() ?? '0') ?? 0);
      final isPaid = (int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 1;
      final effectiveDocNo = documentNo ?? order['documentNo']?.toString();

      double subtotal = items.fold(0.0, (s, item) {
        final qty = double.tryParse(item['quantity'].toString()) ?? 0.0;
        final cost = double.tryParse(item['costPrice'].toString()) ?? 0.0;
        return s + (qty * cost);
      });

      double totalWithVat = subtotal;
      if (effectiveVatType == 1) totalWithVat = subtotal * 1.07;

      await _stockRepo.updateReceivedPurchaseOrderQty(
        poId: poId,
        newItems: items,
        totalAmount: totalWithVat,
        supplierId: supplierId,
        documentNo: effectiveDocNo,
        supplierInvoiceNo: supplierInvoiceNo,
        taxInvoiceDate: taxInvoiceDate,
        clearTaxInvoiceDate: clearTaxInvoiceDate,
        isDisallowedVat: isDisallowedVat,
        ownerType: ownerType,
        creditDays: creditDays,
        dueDate: dueDate,
        clearDueDate: clearDueDate,
        note: note,
        vatType: effectiveVatType,
        isPaid: isPaid,
        userId: userId,
        userName: userName,
        allowRetroactiveAdmin: allowRetroactiveAdmin,
        editReason: editReason,
      );
      await loadData();
      try {
        final productNames = items.map((e) => e['productName']?.toString() ?? '').where((n) => n.isNotEmpty).toList();
        final productIds = items.map((e) => int.tryParse(e['productId']?.toString() ?? '0') ?? 0).where((id) => id > 0).toList();
        await ref.read(shortageProvider.notifier).autoMarkShortagesAsOrdered(productNames, productIds: productIds);
      } catch (e) {
        LoggerService.error('POHistory', 'Error auto-marking shortages in updateReceivedOrder', e);
      }
      return true;
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to update received PO', e, stackTrace);
      if (_mounted) {
        final message = e is StateError ? e.message : 'เกิดข้อผิดพลาดในการแก้ไข: $e';
        state = state.copyWith(errorMessage: message);
      }
      return false;
    }
  }

  Future<bool> updateSlip(Map<String, dynamic> order, String slipUrl) async {
    final poId = int.tryParse(order['id'].toString()) ?? 0;
    if (poId == 0) return false;
    try {
      final isPaid = (int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 1;
      await _stockRepo.updatePaymentStatus(
        poId,
        isPaid,
        paidAt: DateTime.tryParse(order['paidAt']?.toString() ?? '') ?? DateTime.now(),
        paymentMethod: order['paymentMethod']?.toString(),
        paymentBank: order['paymentBank']?.toString(),
        slipImageUrl: slipUrl,
        paymentNote: order['paymentNote']?.toString(),
      );
      if (_mounted) {
        final newOrders = List<Map<String, dynamic>>.from(state.orders);
        final index = newOrders.indexWhere((o) => o['id'] == order['id']);
        if (index != -1) {
          final updatedOrder = Map<String, dynamic>.from(newOrders[index]);
          updatedOrder['slipImageUrl'] = slipUrl;
          newOrders[index] = updatedOrder;
          state = state.copyWith(orders: newOrders);
        }
      }
      return true;
    } catch (e, stackTrace) {
      LoggerService.error('POHistory', 'Failed to update slip for PO $poId', e, stackTrace);
      return false;
    }
  }
}