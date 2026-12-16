import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../services/mysql_service.dart';
import '../../services/alert_service.dart';
import '../../services/integration/delivery_integration_service.dart';
import '../../repositories/sales_repository.dart';
import '../../models/order_item.dart';
import '../../repositories/expense_repository.dart';
import '../../models/expense.dart';
import '../../state/navigation_provider.dart';
import '../pos/pos_state_manager.dart';

import 'delivery_coordinator.dart';
import 'widgets/delivery_dashboard/delivery_display_item.dart';
import 'widgets/delivery_dashboard/delivery_summary_cards.dart';
import 'widgets/delivery_dashboard/delivery_search_filter_bar.dart';
import 'widgets/delivery_dashboard/delivery_records_table.dart';

class DeliveryDashboardScreen extends ConsumerStatefulWidget {
  final DeliveryIntegrationService? deliveryService;
  const DeliveryDashboardScreen({super.key, this.deliveryService});

  @override
  ConsumerState<DeliveryDashboardScreen> createState() =>
      _DeliveryDashboardScreenState();
}

class _DeliveryDashboardScreenState
    extends ConsumerState<DeliveryDashboardScreen> {
  final DeliveryCoordinator _coordinator = DeliveryCoordinator();
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = false;
  bool _isSyncing = false;

  List<Map<String, dynamic>> _activeJobs = [];
  List<Map<String, dynamic>> _historyRecords = [];
  List<Map<String, dynamic>> _allVehicles = [];

  String _statusFilter = 'ALL'; // 'ALL', 'PENDING', 'SHIPPING', 'COMPLETED'
  String? _selectedVehicle;

  DateTime _startDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _endDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      // 1. ดึงงานค้างส่ง (Active Jobs) จาก Cloud Firebase
      List<Map<String, dynamic>> activeJobs = [];
      if (widget.deliveryService != null) {
        try {
          activeJobs = await widget.deliveryService!.fetchActiveDeliveryJobs();
        } catch (e) {
          debugPrint('⚠️ Fetch active delivery jobs failed: $e');
        }
      }

      // 2. ดึงประวัติงานส่งเสร็จสิ้นจาก MySQL delivery_history
      final data = await _coordinator.loadDashboardData(_startDate, _endDate);

      if (mounted) {
        setState(() {
          _activeJobs = activeJobs;
          _historyRecords = data.records;
          _allVehicles = data.vehicles;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        AlertService.show(
          context: context,
          message: 'โหลดข้อมูลไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _syncFromCloud() async {
    if (widget.deliveryService == null) {
      AlertService.show(
        context: context,
        message: 'ไม่พบระบบ Sync — กรุณา Restart แอป',
        type: 'warning',
      );
      return;
    }
    setState(() => _isSyncing = true);
    try {
      await widget.deliveryService!.syncNow();
      await _loadData();
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ดึงข้อมูลล่าสุดจาก Cloud สำเร็จ!',
          type: 'success',
        );
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'Sync ล้มเหลว: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart
          ? _startDate
          : (_endDate.isBefore(_startDate) ? _startDate : _endDate),
      firstDate: isStart ? DateTime(2020) : _startDate,
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          dialogTheme: DialogThemeData(
            backgroundColor: Theme.of(context).colorScheme.surface,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      DateTime newStart = isStart ? picked : _startDate;
      DateTime newEnd = isStart ? _endDate : picked;
      if (newEnd.isBefore(newStart)) newEnd = newStart;

      setState(() {
        _startDate = newStart;
        _endDate = newEnd;
      });
      await _loadData();
    }
  }

  void _applyDateRange(DateTimeRange range) {
    setState(() {
      _startDate = range.start;
      _endDate = range.end;
    });
    _loadData();
  }

  // ── Vehicle Plate Management ──────────────────────────────────────
  String _normalizePlate(String raw) {
    if (raw.trim().isEmpty) return 'ไม่ระบุ';
    final normalized = raw.trim().toUpperCase();
    for (var v in _allVehicles) {
      final p = (v['vehicle_plate']?.toString() ?? '').trim().toUpperCase();
      final t = (v['vehicle_type']?.toString() ?? '').trim().toUpperCase();
      if (p.isNotEmpty && (normalized == p || (t.isNotEmpty && normalized == t))) {
        return p;
      }
    }
    return normalized;
  }

  Future<void> _updateVehiclePlate(DeliveryDisplayItem item, String newPlate) async {
    final plate = newPlate.trim().toUpperCase();
    try {
      if (item.isActive) {
        await MySQLService().execute(
          'UPDATE delivery_jobs SET vehicleIdsJson = :vids WHERE orderId = :oid OR firebaseJobId = :fid',
          {'vids': jsonEncode([plate]), 'oid': item.orderId, 'fid': item.id},
        );
      } else {
        final historyId = int.tryParse(item.id) ?? 0;
        if (historyId > 0) {
          await MySQLService().execute(
            'UPDATE delivery_history SET vehiclePlate = :plate WHERE id = :id',
            {'plate': plate, 'id': historyId},
          );
        }
      }

      if (mounted) {
        AlertService.show(
          context: context,
          message: '✅ ปรับรถ "$newPlate" เรียบร้อย',
          type: 'success',
        );
        await _loadData();
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'ผิดพลาด: $e', type: 'error');
      }
    }
  }

  void _showAssignVehicleDialog(BuildContext context, DeliveryDisplayItem item) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('เลือกรถสำหรับงานขนส่ง'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.vehiclePlate.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'รถปัจจุบัน: ${item.vehiclePlate}',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                    ),
                  ),
                ..._allVehicles.map((v) {
                  final plate = v['vehicle_plate']?.toString() ?? '';
                  final name = v['vehicle_type']?.toString() ?? '';
                  final label = name.isNotEmpty ? '$name ($plate)' : plate;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.directions_car, color: Colors.indigo),
                    title: Text(label),
                    subtitle: plate.isNotEmpty && name.isNotEmpty
                        ? Text(plate, style: const TextStyle(fontSize: 12))
                        : null,
                    onTap: () {
                      Navigator.pop(ctx);
                      _updateVehiclePlate(item, plate);
                    },
                  );
                }),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.clear, color: Colors.red),
                  title: const Text('ลบข้อมูลรถ'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _updateVehiclePlate(item, '');
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ยกเลิก'),
            ),
          ],
        );
      },
    );
  }

  // ── Delete Job ────────────────────────────────────────────────────
  Future<void> _deleteJob(DeliveryDisplayItem item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบงาน'),
        content: Text(
          item.isActive
              ? 'คุณแน่ใจหรือไม่ว่าต้องการลบงานรอส่งนี้ออกจากระบบ Cloud? \n(บิล #${item.orderId} - ลูกค้า: ${item.customerName})'
              : 'คุณแน่ใจหรือไม่ว่าต้องการลบงานนี้ออกจากประวัติขนส่ง? \n(บิล #${item.orderId} - ลูกค้า: ${item.customerName})',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('ลบงาน'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() => _isLoading = true);
      try {
        if (item.isActive) {
          await MySQLService().execute(
            "UPDATE delivery_jobs SET status = 'CANCELLED' WHERE orderId = :oid OR firebaseJobId = :fid",
            {'oid': item.orderId, 'fid': item.id},
          );
          if (mounted) {
            AlertService.show(
              context: context,
              message: 'ลบงานในคิวสำเร็จ',
              type: 'success',
            );
          }
        } else {
          final historyId = int.tryParse(item.id) ?? 0;
          final success = await _coordinator.deleteJob(historyId);
          if (success && mounted) {
            AlertService.show(
              context: context,
              message: 'ลบประวัติงานสำเร็จ',
              type: 'success',
            );
          } else if (mounted) {
            AlertService.show(
              context: context,
              message: 'ลบประวัติงานไม่สำเร็จ',
              type: 'error',
            );
          }
        }
        await _loadData();
      } catch (e) {
        if (mounted) {
          AlertService.show(
            context: context,
            message: 'เกิดข้อผิดพลาด: $e',
            type: 'error',
          );
          setState(() => _isLoading = false);
        }
      }
    }
  }

  // ── POS Edit Action ───────────────────────────────────────────────
  Future<void> _editOrderInPos(int orderId) async {
    if (orderId <= 0) return;
    final success = await ref
        .read(posProvider.notifier)
        .loadOrderForEditing(orderId);
    if (success) {
      ref.read(mainNavigationProvider.notifier).state = 0; // Go to POS
    } else {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ไม่สามารถโหลดบิล #$orderId เพื่อแก้ไขได้',
          type: 'error',
        );
      }
    }
  }

  // ── Show Order Detail (Bill Popup) ────────────────────────────────
  Future<void> _showOrderDetail(int orderId) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(child: CircularProgressIndicator()),
    );

    final result = await SalesRepository().getOrderWithItems(orderId);
    if (!mounted) return;
    Navigator.pop(context); // ปิด Loading

    if (result == null) {
      AlertService.show(
        context: context,
        message: 'ไม่พบบิลเลขที่ $orderId',
        type: 'error',
      );
      return;
    }

    final items = result['items'] as List<OrderItem>;
    final order = result['order'];
    final dt = DateTime.parse(order['createdAt'].toString());
    final moneyFormat = NumberFormat('#,##0.00');
    final dateFormat = DateFormat('dd/MM/yyyy HH:mm');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'รายละเอียดบิล #$orderId\n${dateFormat.format(dt)}',
          textAlign: TextAlign.center,
        ),
        content: SizedBox(
          width: 420,
          height: 420,
          child: Column(
            children: [
              Expanded(
                child: ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (ctx, i) => const Divider(),
                  itemBuilder: (ctx, i) {
                    final item = items[i];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item.productName),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${item.quantity} x ${moneyFormat.format(item.price.toDouble())}',
                          ),
                          if (item.discount.toDouble() > 0)
                            Text(
                              'ส่วนลด: -${moneyFormat.format(item.discount.toDouble())}',
                              style: const TextStyle(color: Colors.red, fontSize: 12),
                            ),
                        ],
                      ),
                      trailing: Text(
                        moneyFormat.format(item.total.toDouble()),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
        ],
      ),
    );
  }

  // ── Fuel Cost to Expense ──────────────────────────────────────────
  Future<void> _saveFuelCostToExpense() async {
    if (_totalFuelCost <= 0) {
      AlertService.show(
        context: context,
        message: 'ไม่มียอดค่าน้ำมันที่ต้องบันทึก',
        type: 'warning',
      );
      return;
    }

    final moneyFormat = NumberFormat('#,##0.00');
    final dateFormat = DateFormat('dd/MM/yyyy');
    final startStr = dateFormat.format(_startDate);
    final endStr = dateFormat.format(_endDate);

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('บันทึกค่าน้ำมันลงบัญชีรายจ่าย'),
        content: Text(
          'คุณต้องการบันทึกค่าน้ำมันรวม ฿${moneyFormat.format(_totalFuelCost)} \n(รอบวันที่ $startStr ถึง $endStr)\nลงในบัญชีรายจ่ายการตั้งค่าหรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.indigo,
              foregroundColor: Colors.white,
            ),
            child: const Text('บันทึกยอด'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final repo = ExpenseRepository();
      await repo.initTable();

      final expense = Expense(
        id: 0,
        title: 'ค่าน้ำมันในการขนส่ง',
        amount: _totalFuelCost,
        category: 'ค่าเดินทาง',
        date: DateTime.now(),
        note: 'สรุปค่าน้ำมันรอบ $startStr - $endStr',
        type: 'EXPENSE',
      );

      await repo.saveExpense(expense);
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'บันทึกค่าน้ำมันในการขนส่งลงบัญชีรายจ่ายเรียบร้อย',
          type: 'success',
        );
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาด: $e',
          type: 'error',
        );
      }
    }
  }

  // ── Data Transformation & Computed Props ──────────────────────────
  List<DeliveryDisplayItem> get _allDisplayItems {
    final List<DeliveryDisplayItem> list = [];

    // 1. Active Jobs จาก Cloud
    for (final job in _activeJobs) {
      list.add(DeliveryDisplayItem.fromActiveJob(job));
    }

    // 2. Completed History จาก MySQL
    for (final r in _historyRecords) {
      final fuelCost =
          double.tryParse(r['_calculatedFuelCost']?.toString() ?? '0') ?? 0.0;
      list.add(DeliveryDisplayItem.fromHistoryRecord(r, fuelCost));
    }

    return list;
  }

  List<DeliveryDisplayItem> get _filteredDisplayItems {
    var list = _allDisplayItems;

    // Filter by Status
    if (_statusFilter == 'PENDING') {
      list = list
          .where((i) =>
              i.isActive &&
              (i.rawStatus == 'pending' ||
                  i.rawStatus == 'preparing' ||
                  i.rawStatus == 'accepted'))
          .toList();
    } else if (_statusFilter == 'SHIPPING') {
      list = list
          .where((i) =>
              i.isActive &&
              (i.rawStatus == 'shipping' ||
                  i.rawStatus == 'enroute' ||
                  i.rawStatus == 'en_route'))
          .toList();
    } else if (_statusFilter == 'COMPLETED') {
      list = list.where((i) => !i.isActive || i.rawStatus == 'completed').toList();
    }

    // Filter by Vehicle
    if (_selectedVehicle != null) {
      list = list
          .where((i) => _normalizePlate(i.vehiclePlate) == _selectedVehicle)
          .toList();
    }

    // Filter by Search Query
    final query = _searchController.text.trim().toLowerCase();
    if (query.isNotEmpty) {
      list = list.where((item) {
        final name = item.customerName.toLowerCase();
        final phone = item.customerPhone.toLowerCase();
        final order = item.orderId.toString();
        final driver = item.driverName.toLowerCase();
        final plate = item.vehiclePlate.toLowerCase();
        final addr = item.customerAddress.toLowerCase();
        final details = item.details.toLowerCase();
        final note = item.note.toLowerCase();

        return name.contains(query) ||
            phone.contains(query) ||
            order.contains(query) ||
            driver.contains(query) ||
            plate.contains(query) ||
            addr.contains(query) ||
            details.contains(query) ||
            note.contains(query);
      }).toList();
    }

    // Sort: Active jobs first (newest date first), then Completed jobs (newest date first)
    list.sort((a, b) {
      if (a.isActive && !b.isActive) return -1;
      if (!a.isActive && b.isActive) return 1;

      final dateA = a.dateTime;
      final dateB = b.dateTime;
      if (dateA == null && dateB == null) return 0;
      if (dateA == null) return 1;
      if (dateB == null) return -1;
      return dateB.compareTo(dateA);
    });

    return list;
  }

  // Summary Metrics
  int get _pendingCount => _allDisplayItems
      .where((i) =>
          i.isActive &&
          (i.rawStatus == 'pending' ||
              i.rawStatus == 'preparing' ||
              i.rawStatus == 'accepted'))
      .length;

  double get _pendingAmount => _allDisplayItems
      .where((i) =>
          i.isActive &&
          (i.rawStatus == 'pending' ||
              i.rawStatus == 'preparing' ||
              i.rawStatus == 'accepted'))
      .fold(0.0, (s, i) => s + i.totalAmount);

  int get _shippingCount => _allDisplayItems
      .where((i) =>
          i.isActive &&
          (i.rawStatus == 'shipping' ||
              i.rawStatus == 'enroute' ||
              i.rawStatus == 'en_route'))
      .length;

  double get _shippingAmount => _allDisplayItems
      .where((i) =>
          i.isActive &&
          (i.rawStatus == 'shipping' ||
              i.rawStatus == 'enroute' ||
              i.rawStatus == 'en_route'))
      .fold(0.0, (s, i) => s + i.totalAmount);

  int get _completedCount =>
      _allDisplayItems.where((i) => !i.isActive || i.rawStatus == 'completed').length;

  double get _completedAmount => _allDisplayItems
      .where((i) => !i.isActive || i.rawStatus == 'completed')
      .fold(0.0, (s, i) => s + i.totalAmount);

  double get _totalAmount =>
      _allDisplayItems.fold(0.0, (s, i) => s + i.totalAmount);

  double get _totalFuelCost => _historyRecords.fold(
      0.0,
      (s, r) =>
          s +
          (double.tryParse(r['_calculatedFuelCost']?.toString() ?? '0') ??
              0.0));

  double get _totalDistance => _historyRecords.fold(
      0.0,
      (s, r) =>
          s + (double.tryParse(r['distanceKm']?.toString() ?? '0') ?? 0.0));

  int get _missingDistanceCount => _historyRecords
      .where((r) =>
          (double.tryParse(r['distanceKm']?.toString() ?? '0') ?? 0.0) == 0.0)
      .length;

  Map<String, int> get _countByVehicle {
    final map = <String, int>{};
    for (var v in _allVehicles) {
      final plate = (v['vehicle_plate']?.toString() ?? '').trim().toUpperCase();
      if (plate.isNotEmpty) {
        map[plate] = 0;
      }
    }
    for (var item in _allDisplayItems) {
      final plate = _normalizePlate(item.vehiclePlate);
      if (plate != 'ไม่ระบุ') {
        map[plate] = (map[plate] ?? 0) + 1;
      }
    }
    map.removeWhere((k, v) => v == 0);
    return map;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ติดตามงานขนส่ง (Delivery Tracking)'),
        backgroundColor: Colors.indigo.shade700,
        foregroundColor: Colors.white,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: OutlinedButton.icon(
              onPressed: (_isLoading || _totalFuelCost <= 0)
                  ? null
                  : _saveFuelCostToExpense,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              icon: const Icon(Icons.local_gas_station, size: 18),
              label: const Text('สรุปค่าน้ำมันลงรายจ่าย'),
            ),
          ),
          if (widget.deliveryService != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton.icon(
                onPressed: (_isSyncing || _isLoading) ? null : _syncFromCloud,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
                icon: _isSyncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cloud_sync_outlined, size: 18),
                label: Text(_isSyncing ? 'กำลัง Sync...' : 'ดึงข้อมูลจาก Cloud'),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: (_isLoading || _isSyncing) ? null : _loadData,
            tooltip: 'รีเฟรชข้อมูล',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Summary Cards (ด้านบน) ─────────────────────────────────
          DeliverySummaryCards(
            pendingCount: _pendingCount,
            pendingAmount: _pendingAmount,
            shippingCount: _shippingCount,
            shippingAmount: _shippingAmount,
            completedCount: _completedCount,
            completedAmount: _completedAmount,
            totalAmount: _totalAmount,
            totalFuelCost: _totalFuelCost,
            totalDistance: _totalDistance,
            missingDistanceCount: _missingDistanceCount,
            selectedStatusFilter: _statusFilter,
            onStatusFilterChanged: (filter) {
              setState(() => _statusFilter = filter);
            },
          ),

          // ── Search & Filter Bar ────────────────────────────────────
          DeliverySearchFilterBar(
            searchController: _searchController,
            onSearchChanged: (_) => setState(() {}),
            onClearSearch: () {
              setState(() => _searchController.clear());
            },
            selectedStatusFilter: _statusFilter,
            onStatusFilterChanged: (filter) {
              setState(() => _statusFilter = filter);
            },
            totalCount: _allDisplayItems.length,
            pendingCount: _pendingCount,
            shippingCount: _shippingCount,
            completedCount: _completedCount,
            startDate: _startDate,
            endDate: _endDate,
            onPickStartDate: () => _pickDate(isStart: true),
            onPickEndDate: () => _pickDate(isStart: false),
            onDateRangeChanged: _applyDateRange,
            selectedVehicle: _selectedVehicle,
            countByVehicle: _countByVehicle,
            allVehicles: _allVehicles,
            onVehicleSelected: (v) => setState(() => _selectedVehicle = v),
          ),

          // ── Delivery Records Table (ตาราง/การ์ดงานขนส่ง) ───────────
          Expanded(
            child: DeliveryRecordsTable(
              items: _filteredDisplayItems,
              isLoading: _isLoading,
              onChangeDateRange: () => _pickDate(isStart: true),
              onAssignVehicle: (item) => _showAssignVehicleDialog(context, item),
              onViewOrderDetails: (orderId) => _showOrderDetail(orderId),
              onEditOrderInPos: (orderId) => _editOrderInPos(orderId),
              onDeleteJob: (item) => _deleteJob(item),
            ),
          ),
        ],
      ),
    );
  }
}
