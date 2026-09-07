import 'package:flutter/material.dart';
import '../../../../models/hr/employee_profile.dart';

class FingerprintEmployeeTile extends StatelessWidget {
  final EmployeeProfile employee;
  final int? baseSlot;
  final bool isCurrentlyEnrolling;
  final bool isEnrollingGlobal;
  final VoidCallback onEnroll;
  final VoidCallback onRemove;

  const FingerprintEmployeeTile({
    super.key,
    required this.employee,
    required this.baseSlot,
    required this.isCurrentlyEnrolling,
    required this.isEnrollingGlobal,
    required this.onEnroll,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasFingerprint = baseSlot != null;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: hasFingerprint
            ? Colors.green.shade100
            : Colors.grey.shade200,
        child: Icon(
          Icons.fingerprint,
          color: hasFingerprint ? Colors.green : Colors.grey,
        ),
      ),
      title: Text(
        employee.displayName ?? 'ไม่ระบุชื่อ',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: hasFingerprint
          ? Text(
              '✅ ลงทะเบียนแล้ว  |  Slots #$baseSlot–#${baseSlot! + 3}',
              style: const TextStyle(color: Colors.green),
            )
          : const Text(
              '❌ ยังไม่ได้ลงทะเบียน',
              style: TextStyle(color: Colors.grey),
            ),
      trailing: isCurrentlyEnrolling
          ? const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ปุ่มลงทะเบียน / ลงทะเบียนใหม่
                ElevatedButton.icon(
                  icon: Icon(
                    hasFingerprint ? Icons.refresh : Icons.fingerprint,
                    size: 15,
                  ),
                  label: Text(hasFingerprint ? 'ลงทะเบียนใหม่' : 'ลงทะเบียน'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: hasFingerprint
                        ? Colors.blue.shade50
                        : Colors.blue,
                    foregroundColor: hasFingerprint
                        ? Colors.blue
                        : Colors.white,
                    elevation: hasFingerprint ? 0 : 2,
                    side: hasFingerprint
                        ? BorderSide(color: Colors.blue.shade200)
                        : null,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: isEnrollingGlobal ? null : onEnroll,
                ),

                // ปุ่มลบ (แสดงเฉพาะเมื่อลงทะเบียนแล้ว)
                if (hasFingerprint) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Colors.red,
                    ),
                    tooltip: 'ลบลายนิ้วมือ',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.red.shade50,
                    ),
                    onPressed: isEnrollingGlobal ? null : onRemove,
                  ),
                ],
              ],
            ),
    );
  }
}
