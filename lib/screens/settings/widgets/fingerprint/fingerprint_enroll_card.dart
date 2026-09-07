import 'package:flutter/material.dart';

class FingerprintEnrollProgressCard extends StatelessWidget {
  final int enrollStep;
  final String enrollStatus;
  final VoidCallback onCancel;

  const FingerprintEnrollProgressCard({
    super.key,
    required this.enrollStep,
    required this.enrollStatus,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    // Progress 0-6: 3 มุม x 2 ครั้ง
    final progress = enrollStep / 6.0;
    return Card(
      color: Colors.blue.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.blue.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'กำลังลงทะเบียนลายนิ้วมือ...',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        enrollStatus,
                        style: TextStyle(color: Colors.blue.shade700),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: onCancel,
                  child: const Text(
                    'ยกเลิก',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Progress bar
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: Colors.blue.shade100,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.blue),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  enrollStep > 0 ? 'ขั้นตอนที่ $enrollStep/6' : '',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.blue.shade600,
                  ),
                ),
                Text(
                  '${(enrollStep / 6 * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue.shade700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
