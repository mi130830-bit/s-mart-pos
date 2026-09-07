import 'package:flutter/material.dart';

class OnlineOrderStatusBadge extends StatelessWidget {
  final String status;

  const OnlineOrderStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color text;
    String label;

    switch (status.toUpperCase()) {
      case 'PENDING':
        bg = const Color(0xFFFEF3C7);
        text = const Color(0xFF92400E);
        label = '⏳ รอตรวจสอบ';
        break;
      case 'CONFIRMED':
        bg = const Color(0xFFDBEAFE);
        text = const Color(0xFF1E40AF);
        label = '✅ ยืนยันแล้ว';
        break;
      case 'DISPATCHED':
        bg = const Color(0xFFFEF9C3);
        text = const Color(0xFF854D0E);
        label = '🚚 กำลังจัดส่ง';
        break;
      case 'COMPLETED':
        bg = const Color(0xFFDCFCE7);
        text = const Color(0xFF166534);
        label = '🎉 สำเร็จแล้ว';
        break;
      case 'CANCELLED':
        bg = const Color(0xFFFEE2E2);
        text = const Color(0xFF991B1B);
        label = '❌ ยกเลิก';
        break;
      default:
        bg = const Color(0xFFF1F5F9);
        text = const Color(0xFF475569);
        label = status;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: text,
        ),
      ),
    );
  }
}

class OnlineOrderDeliveryBadge extends StatelessWidget {
  final bool isDelivery;
  final String gpsLocation;
  final VoidCallback? onOpenMap;

  const OnlineOrderDeliveryBadge({
    super.key,
    required this.isDelivery,
    this.gpsLocation = '',
    this.onOpenMap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: isDelivery ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isDelivery ? const Color(0xFFA7F3D0) : const Color(0xFFCBD5E1),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isDelivery ? Icons.local_shipping : Icons.store,
                size: 14,
                color: isDelivery ? const Color(0xFF059669) : const Color(0xFF475569),
              ),
              const SizedBox(width: 4),
              Text(
                isDelivery ? 'จัดส่งถึงที่' : 'รับเองที่ร้าน',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDelivery ? const Color(0xFF059669) : const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
        if (gpsLocation.isNotEmpty && onOpenMap != null) ...[
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: onOpenMap,
            icon: const Icon(Icons.map, size: 14, color: Color(0xFF059669)),
            label: const Text(
              'ดูแผนที่ GPS',
              style: TextStyle(fontSize: 11, color: Color(0xFF059669)),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              side: const BorderSide(color: Color(0xFFA7F3D0)),
            ),
          ),
        ],
      ],
    );
  }
}
