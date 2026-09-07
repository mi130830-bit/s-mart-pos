import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../state/online_orders_provider.dart';
import '../../services/alert_service.dart';
import 'widgets/online_order_filter_tabs.dart';
import 'widgets/online_order_empty_state.dart';
import 'widgets/online_order_card.dart';
import 'dialogs/online_order_dialogs.dart';
import 'helpers/online_order_cart_transfer_helper.dart';

class OnlineOrdersScreen extends ConsumerStatefulWidget {
  const OnlineOrdersScreen({super.key});

  @override
  ConsumerState<OnlineOrdersScreen> createState() => _OnlineOrdersScreenState();
}

class _OnlineOrdersScreenState extends ConsumerState<OnlineOrdersScreen> {
  final _currencyFormat = NumberFormat('#,##0.00', 'th_TH');
  final _dateFormat = DateFormat('dd/MM/yyyy HH:mm', 'th_TH');

  Future<void> _updateOrderStatus(int orderId, String status) async {
    final notifier = ref.read(onlineOrdersProvider.notifier);
    final success = await notifier.updateStatus(orderId, status);
    if (success && mounted) {
      AlertService.show(
        context: context,
        message: 'อัปเดตสถานะเป็น $status เรียบร้อยแล้ว',
        type: 'success',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(onlineOrdersProvider);
    final notifier = ref.read(onlineOrdersProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
        elevation: 1,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: const Icon(
                Icons.shopping_bag_outlined,
                color: Color(0xFF059669),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'จัดการออเดอร์ออนไลน์ (LINE OA & Web)',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(width: 12),
            if (state.pendingCount > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.red.shade600,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'รอตรวจสอบ ${state.pendingCount} รายการ',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code, color: Color(0xFF059669)),
            tooltip: 'เปิด QR Code หน้าร้านออนไลน์',
            onPressed: () => OnlineOrderDialogs.showShopQrDialog(context),
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Color(0xFF64748B)),
            tooltip: 'รีเฟรชรายการ',
            onPressed: () => notifier.fetchOrders(),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          // Filter Tabs Bar
          OnlineOrderFilterTabs(
            selectedFilter: state.selectedFilter,
            pendingCount: state.pendingCount,
            onFilterSelected: notifier.setFilter,
          ),

          // Main Content
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator())
                : state.orders.isEmpty
                    ? const OnlineOrderEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: state.orders.length,
                        itemBuilder: (context, index) {
                          final order = state.orders[index];
                          return OnlineOrderCard(
                            order: order,
                            currencyFormat: _currencyFormat,
                            dateFormat: _dateFormat,
                            onTransferToPos: () =>
                                OnlineOrderCartTransferHelper.transferToPosCart(
                              context: context,
                              ref: ref,
                              order: order,
                            ),
                            onUpdateStatus: (status) =>
                                _updateOrderStatus(order.id, status),
                            onCancelOrder: () =>
                                OnlineOrderDialogs.showCancelOrderDialog(
                              context: context,
                              orderId: order.id,
                              onUpdateStatus: _updateOrderStatus,
                            ),
                            onDeleteOrder: () =>
                                OnlineOrderDialogs.showDeleteOrderDialog(
                              context: context,
                              orderId: order.id,
                              ref: ref,
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
