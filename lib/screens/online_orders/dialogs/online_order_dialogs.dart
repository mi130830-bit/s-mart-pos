import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../state/online_orders_provider.dart';
import '../../../services/alert_service.dart';

class OnlineOrderDialogs {
  static Future<void> showCancelOrderDialog({
    required BuildContext context,
    required int orderId,
    required Future<void> Function(int, String) onUpdateStatus,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันยกเลิกออเดอร์'),
        content: const Text('คุณต้องการยกเลิกคำสั่งซื้อนี้ใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ไม่ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('ยืนยันยกเลิก'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await onUpdateStatus(orderId, 'CANCELLED');
    }
  }

  static Future<void> showDeleteOrderDialog({
    required BuildContext context,
    required int orderId,
    required WidgetRef ref,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_forever, color: Colors.red),
            SizedBox(width: 8),
            Text('ยืนยันลบออเดอร์ถาวร'),
          ],
        ),
        content: const Text(
          'คุณต้องการลบออเดอร์นี้ออกจากฐานข้อมูลถาวรใช่หรือไม่?\n(เมื่อลบแล้วจะไม่สามารถกู้คืนได้)',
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
            child: const Text('ลบถาวร'),
          ),
        ],
      ),
    );

    if (confirm == true && context.mounted) {
      final success = await ref
          .read(onlineOrdersProvider.notifier)
          .deleteOrder(orderId);
      if (success && context.mounted) {
        AlertService.show(
          context: context,
          message: 'ลบออเดอร์ออกจากระบบเรียบร้อยแล้ว',
          type: 'success',
        );
      }
    }
  }

  static void showShopQrDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.qr_code_2, color: Color(0xFF059669)),
            SizedBox(width: 8),
            Text('QR Code หน้าร้านออนไลน์ (Web Shop)'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'ให้ลูกค้าสแกนเพื่อเปิดแค็ตตาล็อกสินค้าและสั่งซื้อบนมือถือได้ทันที',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Image.network(
                'https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=https://api.namecheap.work/shop/',
                width: 200,
                height: 200,
                loadingBuilder: (ctx, child, progress) => progress == null
                    ? child
                    : const SizedBox(
                        width: 200,
                        height: 200,
                        child: Center(child: CircularProgressIndicator())),
              ),
            ),
            const SizedBox(height: 12),
            const SelectableText(
              'https://api.namecheap.work/shop/',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: Color(0xFF059669),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final uri = Uri.parse('https://api.namecheap.work/shop/');
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('เปิดดูหน้าเว็บ'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
