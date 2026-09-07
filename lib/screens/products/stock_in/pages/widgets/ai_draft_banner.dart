import 'package:flutter/material.dart';

class AiDraftBanner extends StatelessWidget {
  const AiDraftBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.purple.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.purple.shade200),
      ),
      child: Row(
        children: [
          Icon(
            Icons.smart_toy_rounded,
            color: Colors.purple.shade700,
            size: 20,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'รายการนี้สร้างจากรูปถ่ายบิลโดย AI (น้องเจนนี่) - สามารถคลิกแก้ไข "จำนวน", "ราคาทุน" และ "ราคาขาย" ได้ตามจริงก่อนกดรับสินค้า',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.purple,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
