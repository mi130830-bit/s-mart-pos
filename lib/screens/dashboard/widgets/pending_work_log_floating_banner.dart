import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../state/auth_provider.dart';
import '../../../state/navigation_provider.dart';
import '../../../state/pending_work_log_provider.dart';

class PendingWorkLogFloatingBanner extends ConsumerStatefulWidget {
  const PendingWorkLogFloatingBanner({super.key});

  @override
  ConsumerState<PendingWorkLogFloatingBanner> createState() =>
      _PendingWorkLogFloatingBannerState();
}

class _PendingWorkLogFloatingBannerState
    extends ConsumerState<PendingWorkLogFloatingBanner>
    with SingleTickerProviderStateMixin {
  int _dismissedCount = 0;
  String _dismissedSyncId = '';
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _loadDismissedState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  Future<void> _loadDismissedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _dismissedCount = prefs.getInt('dismissed_work_log_count') ?? 0;
          _dismissedSyncId = prefs.getString('dismissed_work_log_sync_id') ?? '';
        });
      }
    } catch (_) {}
  }

  Future<void> _dismissCurrent(int count, String syncId) async {
    setState(() {
      _dismissedCount = count;
      _dismissedSyncId = syncId;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('dismissed_work_log_count', count);
      await prefs.setString('dismissed_work_log_sync_id', syncId);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _navigateToStockAdjustment() {
    // 0. ซ่อนแบนเนอร์ทันทีเมื่อกดตรวจรับ และจำค่าถาวร
    final workLogState = ref.read(pendingWorkLogProvider);
    _dismissCurrent(workLogState.pendingCount, workLogState.latestSyncId);

    // 1. สลับเมนูหลักของ POS ไปที่ "สินค้า/คลัง" (index 1)
    ref.read(mainNavigationProvider.notifier).state = 1;
    // 2. สลับหน้าย่อยของสินค้า/คลัง ไปที่ "เช็ค/ปรับปรุงสต็อก (ADJUST)"
    ref.read(productManagementViewProvider.notifier).state = 'ADJUST';
    // 3. สั่งเปิด CloudStockImportDialog อัตโนมัติในหน้าปรับปรุงสต็อก
    ref.read(triggerCloudStockImportProvider.notifier).state = true;
  }

  @override
  Widget build(BuildContext context) {
    // 🔒 1. เช็คสิทธิ์ผู้ใช้: แสดงเฉพาะ Admin หรือผู้ใช้ที่มีสิทธิ์ adjust_stock เท่านั้น
    final authState = ref.watch(authProvider);
    final canAdjustStock =
        authState.isAdmin || authState.hasPermission('adjust_stock');
    if (!canAdjustStock) {
      return const SizedBox.shrink();
    }

    // 🖥️ 2. เช็คหน้าจอปัจจุบัน: หากผู้ใช้อยู่ในหน้า "สินค้า/คลัง -> เช็ค/ปรับปรุงสต็อก" อยู่แล้ว ให้ซ่อนแบนเนอร์อัตโนมัติ
    final currentNav = ref.watch(mainNavigationProvider);
    final currentSubView = ref.watch(productManagementViewProvider);
    if (currentNav == 1 && currentSubView == 'ADJUST') {
      return const SizedBox.shrink();
    }

    final workLogState = ref.watch(pendingWorkLogProvider);
    final pendingCount = workLogState.pendingCount;

    if (pendingCount <= 0) {
      return const SizedBox.shrink();
    }

    final isSameJobDismissed = workLogState.latestSyncId.isNotEmpty &&
        workLogState.latestSyncId == _dismissedSyncId;
    final isCountDismissed = pendingCount <= _dismissedCount;

    if (isSameJobDismissed || isCountDismissed) {
      return const SizedBox.shrink();
    }

    return Material(
      color: Colors.transparent,
      elevation: 8,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFD97706), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Pulsing Notification Icon with Badge
            ScaleTransition(
              scale: _pulseAnimation,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  shape: BoxShape.circle,
                ),
                child: Badge(
                  label: Text(
                    pendingCount.toString(),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                  backgroundColor: Colors.deepOrange.shade700,
                  child: const Icon(
                    Icons.construction,
                    color: Color(0xFFD97706),
                    size: 24,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Content Column
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'เช็คของหลังบ้านส่งมาใหม่!',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'จาก: ${workLogState.latestDeliverer} ($pendingCount ใบงาน)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),

            // Action Button: Navigate to Stock Adjustment & Open Cloud Import
            ElevatedButton.icon(
              onPressed: _navigateToStockAdjustment,
              icon: const Icon(Icons.check_circle_outline, size: 16),
              label: const Text('ตรวจรับเลย'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 4),

            // Dismiss Button
            IconButton(
              icon: const Icon(Icons.close, size: 18, color: Colors.grey),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'ปิดการแจ้งเตือนนี้',
              onPressed: () {
                _dismissCurrent(pendingCount, workLogState.latestSyncId);
              },
            ),
          ],
        ),
      ),
    );
  }
}
