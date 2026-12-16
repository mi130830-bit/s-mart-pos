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
          _dismissedSyncId = prefs.getString('dismissed_work_log_sync_id') ?? '';
        });
      }
    } catch (_) {}
  }

  Future<void> _dismissCurrent(String syncId) async {
    setState(() {
      _dismissedSyncId = syncId;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('dismissed_work_log_sync_id', syncId);
    } catch (_) {}
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _navigateToStockAdjustment() {
    // 1. สลับเมนูหลักของ POS ไปที่ "สินค้า/คลัง" (index 1)
    ref.read(mainNavigationProvider.notifier).state = 1;
    // 2. สลับหน้าย่อยของสินค้า/คลัง ไปที่ "เช็ค/ปรับปรุงสต็อก (ADJUST)"
    ref.read(productManagementViewProvider.notifier).state = 'ADJUST';
    // 3. สั่งเปิด CloudStockImportDialog อัตโนมัติในหน้าปรับปรุงสต็อก
    ref.read(triggerCloudStockImportProvider.notifier).state = true;
  }

  @override
  Widget build(BuildContext context) {
    // 🔒 1. เช็คสิทธิ์ผู้ใช้: แสดงเฉพาะ Admin เท่านั้น (แคชเชียร์ไม่ต้องเห็น)
    final authState = ref.watch(authProvider);
    if (!authState.isAdmin) {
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
      if (_dismissedSyncId.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _dismissCurrent('');
        });
      }
      return const SizedBox.shrink();
    }

    final isSameJobDismissed = workLogState.latestSyncId.isNotEmpty &&
        workLogState.latestSyncId == _dismissedSyncId;

    if (isSameJobDismissed) {
      return const SizedBox.shrink();
    }

    final String titleText = switch (workLogState.latestLogType) {
      'production' => 'มีใบงานหล่อ (+) ใหม่',
      'material_used' => 'มีใบใช้วัสดุ (-) ใหม่',
      _ => 'มีใบเช็คสต๊อกใหม่',
    };

    return Material(
      color: Colors.transparent,
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 310),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFD97706), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: _pulseAnimation,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  shape: BoxShape.circle,
                ),
                child: Badge(
                  label: Text(
                    pendingCount.toString(),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                  backgroundColor: Colors.deepOrange.shade700,
                  child: const Icon(
                    Icons.construction,
                    color: Color(0xFFD97706),
                    size: 18,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleText,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  Text(
                    'จาก: ${workLogState.latestDeliverer} ($pendingCount ใบ)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _navigateToStockAdjustment,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 30),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                textStyle: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              child: const Text('ตรวจรับ'),
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.close, size: 16, color: Colors.grey),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              tooltip: 'ปิดชั่วคราว',
              onPressed: () {
                _dismissCurrent(workLogState.latestSyncId);
              },
            ),
          ],
        ),
      ),
    );
  }
}
