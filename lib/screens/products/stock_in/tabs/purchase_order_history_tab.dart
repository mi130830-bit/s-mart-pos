import 'dart:io';
import 'package:excel/excel.dart' as xl;
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import '../../../../services/slip_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../services/alert_service.dart';
import '../../../../models/supplier.dart';
import '../../../../widgets/common/custom_buttons.dart';
import '../../../../widgets/dialogs/admin_pin_dialog.dart';
import '../../widgets/supplier_search_dialog.dart';
import '../dialogs/edit_received_qty_dialog.dart';
import '../pages/stock_in_create_page.dart';
import '../../controllers/purchase_order_history_controller.dart';
import '../../../../state/auth_provider.dart';
part 'purchase_order_history_actions_part.dart';
part 'purchase_order_history_batch_part.dart';
part 'purchase_order_history_slip_part.dart';
part 'purchase_order_history_summary_part.dart';

class PurchaseOrderHistoryTab extends ConsumerStatefulWidget {
  const PurchaseOrderHistoryTab({super.key});

  @override
  ConsumerState<PurchaseOrderHistoryTab> createState() =>
      _PurchaseOrderHistoryTabState();
}

class _PurchaseOrderHistoryTabState
    extends ConsumerState<PurchaseOrderHistoryTab> {
  final Set<int> _selectedOrderIds = {};

  void _toggleSelectAllUnpaid(List<Map<String, dynamic>> orders) {
    final unpaidIds = orders
        .where((o) => (int.tryParse(o['isPaid']?.toString() ?? '0') ?? 0) == 0)
        .map((o) => int.tryParse(o['id']?.toString() ?? '0') ?? 0)
        .where((id) => id > 0)
        .toSet();

    if (unpaidIds.isEmpty) return;

    setState(() {
      final allSelected = unpaidIds.every((id) => _selectedOrderIds.contains(id));
      if (allSelected) {
        _selectedOrderIds.removeAll(unpaidIds);
      } else {
        _selectedOrderIds.addAll(unpaidIds);
      }
    });
  }

  void _toggleSelectOrder(int poId) {
    setState(() {
      if (_selectedOrderIds.contains(poId)) {
        _selectedOrderIds.remove(poId);
      } else {
        _selectedOrderIds.add(poId);
      }
    });
  }
  Future<void> _pickSupplier(
      BuildContext context, PurchaseOrderHistoryController controller) async {
    final Supplier? selected = await showDialog<Supplier>(
      context: context,
      builder: (context) => const SupplierSearchDialog(),
    );
    if (selected != null) {
      controller.setSupplier(selected);
    }
  }

  Future<void> _pickMonthYear(
      BuildContext context, PurchaseOrderHistoryState state, PurchaseOrderHistoryController controller) async {
    final DateTime initial = state.selectedDate ?? DateTime.now();
    int selectedMonth = initial.month;
    int selectedYear = initial.year;

    final result = await showDialog<DateTime>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('เลือกเดือนและปี'),
              content: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButton<int>(
                    value: selectedMonth,
                    items: List.generate(12, (index) {
                      return DropdownMenuItem(
                        value: index + 1,
                        child: Text(DateFormat('MMMM', 'th').format(DateTime(2020, index + 1))),
                      );
                    }),
                    onChanged: (val) {
                      if (val != null) setState(() => selectedMonth = val);
                    },
                  ),
                  const SizedBox(width: 16),
                  DropdownButton<int>(
                    value: selectedYear,
                    items: List.generate(10, (index) {
                      final year = DateTime.now().year - index;
                      return DropdownMenuItem(
                        value: year,
                        child: Text('${year + 543}'),
                      );
                    }),
                    onChanged: (val) {
                      if (val != null) setState(() => selectedYear = val);
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ยกเลิก')),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, DateTime(selectedYear, selectedMonth, 1)),
                  child: const Text('ตกลง'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null && (state.selectedDate == null || result.month != state.selectedDate!.month || result.year != state.selectedDate!.year)) {
      controller.setDate(result);
    }
  }

  void _applyState(VoidCallback fn) { if (mounted) setState(fn); }

@override
  Widget build(BuildContext context) {
    final state = ref.watch(purchaseOrderHistoryProvider);
    final controller = ref.read(purchaseOrderHistoryProvider.notifier);
    
    ref.listen<PurchaseOrderHistoryState>(purchaseOrderHistoryProvider, (prev, next) {
      if (next.errorMessage != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            AlertService.show(
                context: context,
                message: next.errorMessage!,
                type: 'error');
            controller.clearError();
          }
        });
      }
    });

    if (state.isLoading && state.orders.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    
    final displayOrders = state.orders;
    final unpaidOrders = displayOrders
        .where((o) => (int.tryParse(o['isPaid']?.toString() ?? '0') ?? 0) == 0)
        .toList();
    final bool isAllUnpaidSelected = unpaidOrders.isNotEmpty &&
        unpaidOrders.every((o) => _selectedOrderIds.contains(int.tryParse(o['id']?.toString() ?? '0')));
    final bool isSomeSelected = _selectedOrderIds.isNotEmpty && !isAllUnpaidSelected;

    return Column(
      children: [
        // 🔎 Filter Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => _pickMonthYear(context, state, controller),
                icon: const Icon(Icons.calendar_month),
                label: Text(state.selectedDate == null
                    ? 'ทุกเดือน (All Time)'
                    : 'เดือน: ${DateFormat('MMMM yyyy', 'th').format(state.selectedDate!)}'),
              ),
              if (state.selectedDate != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear, color: Colors.red),
                  tooltip: 'ล้างวันที่',
                  onPressed: () => controller.setDate(null),
                ),
              ],
              const SizedBox(width: 16),
              const VerticalDivider(),
              const SizedBox(width: 16),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickSupplier(context, controller),
                  icon: const Icon(Icons.store),
                  label: Text(
                    state.selectedSupplierId == null
                        ? 'ผู้ขาย: ทั้งหมด (All Suppliers)'
                        : 'ผู้ขาย: ${state.selectedSupplierName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
              ),
              if (state.selectedSupplierId != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear, color: Colors.red),
                  tooltip: 'ล้างผู้ขาย',
                  onPressed: () => controller.clearSupplier(),
                ),
              ],
              const SizedBox(width: 12),
              Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade400),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: state.paymentFilter,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(
                          value: 'ALL', child: Text('สถานะการเงิน: ทั้งหมด')),
                      DropdownMenuItem(
                          value: 'UNPAID',
                          child: Text('⚠️ ค้างจ่าย',
                              style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold))),
                      DropdownMenuItem(
                          value: 'PAID',
                          child: Text('✅ จ่ายแล้ว',
                              style: TextStyle(
                                  color: Colors.green,
                                  fontWeight: FontWeight.bold))),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        controller.setPaymentFilter(val);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () =>
                    _showMonthlySummaryDialog(context, state, controller),
                icon: const Icon(Icons.bar_chart, size: 18),
                label: const Text('สรุปรายเดือน'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ],
          ),
        ),

        _buildSummaryStrip(state),

        if (displayOrders.isEmpty) ...[
          const SizedBox(height: 50),
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.history, size: 64, color: Colors.grey[300]),
                const SizedBox(height: 16),
                const Text('ไม่พบประวัติการรับเข้าตามเงื่อนไข',
                    style: TextStyle(color: Colors.grey)),
              ],
            ),
          )
        ] else ...[
          // Table Header
          Container(
            color: Colors.indigo,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 65,
                  child: Row(
                    children: [
                      Tooltip(
                        message: isAllUnpaidSelected
                            ? 'ยกเลิกการเลือกทั้งหมด'
                            : 'เลือกบิลค้างจ่ายทั้งหมดในหน้านี้',
                        child: Theme(
                          data: ThemeData(
                            unselectedWidgetColor: Colors.white70,
                          ),
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: isAllUnpaidSelected
                                  ? true
                                  : (isSomeSelected ? null : false),
                              tristate: true,
                              activeColor: Colors.tealAccent.shade400,
                              checkColor: Colors.black87,
                              onChanged: (_) => _toggleSelectAllUnpaid(displayOrders),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Text('#',
                          style: TextStyle(
                              color: Colors.white, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
                const Expanded(
                    flex: 2,
                    child: Text('วันที่',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 2,
                    child: Text('เลขที่เอกสาร',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 3,
                    child: Text('ผู้ขาย',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 1,
                    child: Text('รายการ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 1,
                    child: Text('จ่ายเงิน',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const Expanded(
                    flex: 2,
                    child: Text('ยอดรวม',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold))),
                const SizedBox(width: 96),
              ],
            ),
          ),
          // List Body
          Expanded(
            child: ListView.builder(
              itemCount: displayOrders.length,
              itemBuilder: (ctx, i) {
                final order = displayOrders[i];
                final dt = DateTime.parse(order['createdAt'].toString());
                bool isNewMonth = false;
                if (i == 0) {
                  isNewMonth = true;
                } else {
                  final prevDt = DateTime.parse(
                      displayOrders[i - 1]['createdAt'].toString());
                  if (dt.month != prevDt.month || dt.year != prevDt.year) {
                    isNewMonth = true;
                  }
                }

                final poId = int.tryParse(order['id']?.toString() ?? '0') ?? 0;
                final isSelected = _selectedOrderIds.contains(poId);

                final itemWidget = InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                              title: Text(
                                  'รายละเอียดใบรับเข้า #${order['documentNo'] ?? order['id']}')),
                          body: StockInCreatePage(
                              existingPoId:
                                  int.tryParse(order['id'].toString())),
                        ),
                      ),
                    ).then((_) => controller.loadData());
                  },
                  child: Container(
                    color: isSelected
                        ? Colors.teal.shade50.withValues(alpha: 0.7)
                        : (i % 2 == 0
                            ? Colors.white
                            : Colors.indigo.withValues(alpha: 0.05)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 65,
                          child: Row(
                            children: [
                              SizedBox(
                                width: 24,
                                height: 24,
                                child: Checkbox(
                                  value: isSelected,
                                  activeColor: Colors.teal,
                                  onChanged: (_) => _toggleSelectOrder(poId),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text('${i + 1}',
                                  style: const TextStyle(color: Colors.grey)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Builder(builder: (context) {
                            final updatedAtRaw = order['updatedAt'];
                            final createdAtRaw = order['createdAt'];
                            bool isModified = false;
                            String modifiedDateStr = '';
                            if (updatedAtRaw != null && createdAtRaw != null) {
                              try {
                                final updatedAt = DateTime.parse(
                                    updatedAtRaw.toString());
                                final createdAt = DateTime.parse(
                                    createdAtRaw.toString());
                                isModified = updatedAt
                                        .difference(createdAt)
                                        .inSeconds
                                        .abs() >=
                                    2;
                                if (isModified) {
                                  modifiedDateStr = DateFormat('dd/MM/yy HH:mm')
                                      .format(updatedAt);
                                }
                              } catch (_) {}
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(DateFormat('dd/MM/yyyy HH:mm').format(dt)),
                                if (isModified)
                                  Tooltip(
                                    message: 'แก้ไขล่าสุด: $modifiedDateStr',
                                    child: Container(
                                      margin: const EdgeInsets.only(top: 3),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.orange
                                            .withValues(alpha: 0.15),
                                        border: Border.all(
                                            color: Colors.orange.shade400,
                                            width: 0.8),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.edit,
                                              size: 10,
                                              color: Colors.orange.shade700),
                                          const SizedBox(width: 3),
                                          Text('ถูกแก้ไข',
                                              style: TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.orange.shade800,
                                                  fontWeight: FontWeight.w600)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          }),
                        ),
                        Expanded(
                            flex: 2,
                            child: Text(order['documentNo'] ?? '-',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))),
                        Expanded(
                            flex: 3,
                            child: Text(order['supplierName'] ?? 'ไม่ระบุ')),
                        Expanded(
                            flex: 1,
                            child: Text('${order['itemCount']}',
                                textAlign: TextAlign.center)),
                        Expanded(
                          flex: 1,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              InkWell(
                                onTap: () =>
                                    _togglePaymentStatus(context, controller, order),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: (int.tryParse(
                                                    order['isPaid'].toString()) ??
                                                0) ==
                                            1
                                        ? Colors.green.withValues(alpha: 0.1)
                                        : Colors.red.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: (int.tryParse(order['isPaid']
                                                      .toString()) ??
                                                  0) ==
                                              1
                                          ? Colors.green
                                          : Colors.red,
                                    ),
                                  ),
                                  child: Text(
                                    (int.tryParse(order['isPaid'].toString()) ??
                                                0) ==
                                            1
                                        ? 'จ่ายแล้ว'
                                        : 'ค้างจ่าย',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: (int.tryParse(
                                                      order['isPaid'].toString()) ??
                                                  0) ==
                                              1
                                          ? Colors.green
                                          : Colors.red,
                                    ),
                                  ),
                                ),
                              ),
                              if ((int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 1 &&
                                  order['paidAt'] != null) ...[
                                const SizedBox(height: 2),
                                Builder(builder: (_) {
                                  final paid = DateTime.tryParse(order['paidAt'].toString());
                                  if (paid == null) return const SizedBox.shrink();
                                  final paidStr = DateFormat('dd/MM/yy').format(paid);
                                  return Text(
                                    'จ่าย: $paidStr',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.green.shade700,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  );
                                }),
                                if (order['slipImageUrl'] != null && order['slipImageUrl'].toString().isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  InkWell(
                                    onTap: () => _showSlipViewerDialog(
                                      context,
                                      order['slipImageUrl'].toString(),
                                      order['documentNo']?.toString() ?? '#${order['id']}',
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.teal.shade50,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.teal.shade300),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.receipt_long, size: 10, color: Colors.teal),
                                          SizedBox(width: 2),
                                          Text('ดูสลิป', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.teal)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  const SizedBox(height: 2),
                                  InkWell(
                                    onTap: () => _showAttachSlipQuickDialog(context, controller, order),
                                    child: const Text('⚠️ ยังไม่มีสลิป', style: TextStyle(fontSize: 9, color: Colors.orange, decoration: TextDecoration.underline)),
                                  ),
                                ],
                                if (order['paymentNote'] != null &&
                                    (order['paymentNote'].toString().contains('รายการไม่ครบ') ||
                                     order['paymentNote'].toString().contains('ยอดไม่ตรง'))) ...[
                                  const SizedBox(height: 2),
                                  Tooltip(
                                    message: order['paymentNote'].toString(),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade100,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: Colors.orange.shade700, width: 0.6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.warning_amber_rounded, size: 8, color: Colors.orange.shade900),
                                          const SizedBox(width: 2),
                                          Text(
                                            'รายการไม่ครบ',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.orange.shade900,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                              if ((int.tryParse(order['isPaid']?.toString() ?? '0') ?? 0) == 0 &&
                                  order['dueDate'] != null) ...[
                                const SizedBox(height: 2),
                                Builder(builder: (_) {
                                  final due = DateTime.tryParse(order['dueDate'].toString());
                                  if (due == null) return const SizedBox.shrink();
                                  final dueStr = DateFormat('dd/MM/yy').format(due);
                                  final now = DateTime.now();
                                  final today = DateTime(now.year, now.month, now.day);
                                  final isOverdue = today.isAfter(DateTime(due.year, due.month, due.day));
                                  return Text(
                                    'ครบ $dueStr',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: isOverdue ? FontWeight.bold : FontWeight.normal,
                                      color: isOverdue ? Colors.red.shade900 : Colors.orange.shade900,
                                    ),
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            NumberFormat('#,##0.00').format(double.tryParse(
                                    order['totalAmount'].toString()) ??
                                0),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Builder(builder: (context) {
                          final now = DateTime.now();
                          final isSameDay = dt.year == now.year &&
                              dt.month == now.month &&
                              dt.day == now.day;
                          return SizedBox(
                            width: 40,
                            child: IconButton(
                              icon: Icon(
                                isSameDay ? Icons.edit : Icons.edit_note,
                                color: isSameDay
                                    ? Colors.indigo
                                    : Colors.deepOrange.shade600,
                                size: 20,
                              ),
                              onPressed: () =>
                                  _editReceivedOrder(context, controller, order),
                              tooltip: isSameDay
                                  ? 'แก้ไขรายการ (ภายในวัน)'
                                  : 'แก้ไขบิลย้อนหลัง (เฉพาะ Admin)',
                            ),
                          );
                        }),
                        SizedBox(
                          width: 40,
                          child: IconButton(
                            icon: const Icon(Icons.delete,
                                color: Colors.red, size: 20),
                            onPressed: () => _deleteOrder(context, controller, order),
                            tooltip: 'ลบและคืนสต็อก',
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                if (isNewMonth) {
                  final monthYearLabel =
                      '${DateFormat('MMMM', 'th').format(dt)} ${dt.year + 543}';
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (i > 0) const Divider(height: 1, thickness: 2),
                      Container(
                        color: Colors.indigo.shade50,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        child: Text(monthYearLabel,
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.indigo.shade800)),
                      ),
                      itemWidget,
                    ],
                  );
                }
                return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [const Divider(height: 1), itemWidget]);
              },
            ),
          ),
          // Batch Payment Action Bar
          if (_selectedOrderIds.isNotEmpty) ...[
            Builder(builder: (context) {
              final selectedOrders = displayOrders
                  .where((o) => _selectedOrderIds.contains(int.tryParse(o['id']?.toString() ?? '0')))
                  .toList();
              final selectedTotalAmt = selectedOrders.fold<double>(
                  0.0,
                  (s, o) =>
                      s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));
              final supplierNames = selectedOrders
                  .map((o) => o['supplierName']?.toString() ?? 'ไม่ระบุ')
                  .toSet()
                  .toList();
              final supplierSummary = supplierNames.length <= 2
                  ? supplierNames.join(', ')
                  : '${supplierNames.take(2).join(', ')} และอื่นๆ อีก ${supplierNames.length - 2} ราย';

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.teal.shade800, const Color(0xFF00382E)],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.playlist_add_check, color: Colors.tealAccent, size: 28),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'เลือกแล้ว ${_selectedOrderIds.length} รายการ (ผู้ขาย: $supplierSummary)',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'ยอดรวมบิลที่เลือก: ฿${NumberFormat('#,##0.00').format(selectedTotalAmt)}',
                          style: TextStyle(
                            color: Colors.tealAccent.shade100,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.close, color: Colors.white70, size: 16),
                      label: const Text('ยกเลิกที่เลือก', style: TextStyle(color: Colors.white70)),
                      onPressed: () => setState(() => _selectedOrderIds.clear()),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade400,
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        elevation: 4,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.payments, size: 20, color: Colors.black87),
                      label: Text(
                        '💳 บันทึกจ่ายเงินรวม (${_selectedOrderIds.length} รายการ)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      onPressed: () => _openBatchPaymentDialog(context, controller, displayOrders),
                    ),
                  ],
                ),
              );
            }),
          ],
          // Summary Footer
          if (state.orders.isNotEmpty) ...[
            Builder(builder: (context) {
              final totalAll = state.orders.fold<double>(
                  0,
                  (s, o) =>
                      s +
                      (double.tryParse(o['totalAmount']?.toString() ?? '0') ??
                          0));
              final totalUnpaid = state.orders
                  .where((o) =>
                      (int.tryParse(o['isPaid']?.toString() ?? '0') ?? 0) == 0)
                  .fold<double>(
                      0,
                      (s, o) =>
                          s +
                          (double.tryParse(
                                  o['totalAmount']?.toString() ?? '0') ??
                              0));
              final totalPaid = totalAll - totalUnpaid;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    border: Border(
                        top: BorderSide(
                            color: Colors.indigo.shade100, width: 2))),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade300)),
                      child: Row(children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: Colors.red, size: 18),
                        const SizedBox(width: 6),
                        const Text('ค้างจ่าย: ',
                            style: TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.bold)),
                        Text(
                            '฿${NumberFormat('#,##0.00').format(totalUnpaid)}',
                            style: const TextStyle(
                                color: Colors.red,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                      ]),
                    ),
                    const SizedBox(width: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade300)),
                      child: Row(children: [
                        const Icon(Icons.check_circle,
                            color: Colors.green, size: 18),
                        const SizedBox(width: 6),
                        const Text('จ่ายแล้ว: ',
                            style: TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold)),
                        Text('฿${NumberFormat('#,##0.00').format(totalPaid)}',
                            style: const TextStyle(
                                color: Colors.green,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                      ]),
                    ),
                    const Spacer(),
                    const Text('รวมยอดสุทธิ: ',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.indigo)),
                    Text('฿${NumberFormat('#,##0.00').format(totalAll)}',
                        style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.green)),
                    const SizedBox(width: 96),
                  ],
                ),
              );
            }),
          ],
          // Pagination
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: state.currentPage > 1
                      ? () => controller.prevPage()
                      : null,
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('หน้าก่อนหน้า'),
                ),
                const SizedBox(width: 16),
                Text('หน้า ${state.currentPage}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(width: 16),
                OutlinedButton(
                  onPressed: state.hasNextPage
                      ? () => controller.nextPage()
                      : null,
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('หน้าถัดไป'),
                    SizedBox(width: 8),
                    Icon(Icons.chevron_right)
                  ]),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

}
