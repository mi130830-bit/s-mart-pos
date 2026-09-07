import 'package:flutter/material.dart';

class OnlineOrderEmptyState extends StatelessWidget {
  const OnlineOrderEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.inbox_outlined, size: 64, color: Color(0xFFCBD5E1)),
          const SizedBox(height: 12),
          const Text(
            'ยังไม่มีรายการสั่งซื้อในหมวดหมู่นี้',
            style: TextStyle(
              fontSize: 16,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'เมื่อลูกค้าสั่งซื้อผ่าน LINE OA หรือ Web Shop รายการจะเด้งขึ้นที่นี่ทันที',
            style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
          ),
        ],
      ),
    );
  }
}
