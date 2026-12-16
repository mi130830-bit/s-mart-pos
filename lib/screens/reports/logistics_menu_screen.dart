import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../services/integration/delivery_integration_service.dart';
import '../../state/auth_provider.dart';
import '../../widgets/common/pos_hub_menu_grid.dart';
import 'delivery_dashboard_screen.dart';
import 'delivery_report_screen.dart';

class LogisticsMenuScreen extends ConsumerWidget {
  final DeliveryIntegrationService? deliveryService;

  const LogisticsMenuScreen({super.key, this.deliveryService});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final bool canDashboard =
        auth.hasSubPermission('view_delivery_report', 'delivery_dashboard');
    final bool canReport =
        auth.hasSubPermission('view_delivery_report', 'delivery_report');

    final List<Widget> cards = [
      if (canDashboard)
        PosHubMenuCard(
          title: 'ติดตามงานส่ง',
          subtitle: 'สถานะงานส่งเรียลไทม์',
          icon: Icons.local_shipping_outlined,
          color: Colors.blue,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DeliveryDashboardScreen(
                  deliveryService: deliveryService,
                ),
              ),
            );
          },
        ),
      if (canReport)
        PosHubMenuCard(
          title: 'รายงานขนส่ง',
          subtitle: 'ประวัติและสถิติตามรถ',
          icon: Icons.analytics_outlined,
          color: Colors.green,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DeliveryReportScreen(
                  deliveryService: deliveryService,
                ),
              ),
            );
          },
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ระบบขนส่ง (Logistics)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: cards.isEmpty
          ? const Center(
              child: Text(
                'ยังไม่ได้รับสิทธิ์เข้าถึงการ์ดใดในหมวดระบบขนส่ง',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            )
          : PosHubMenuGrid(children: cards),
    );
  }
}
