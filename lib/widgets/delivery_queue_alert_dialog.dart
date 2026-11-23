import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/integration/delivery_queue_service.dart';

class DeliveryQueueAlertDialog {
  /// แสดงหน้าต่างแจ้งเตือนคิวจัดส่งค้างก่อนยืนยันส่งของ
  /// - รองรับสลับตัวกรอง วันนี้ / สัปดาห์นี้ / เดือนนี้ ในหน้าต่างได้เลย
  /// - ถ้า [onlyWhenHasPending] == true และไม่มีคิวค้างวันนี้ (0 เจ้า) จะคืน true ทันทีโดยไม่เด้งกวน
  static Future<bool> showAndConfirm(
    BuildContext context, {
    bool onlyWhenHasPending = true,
    bool showProceedButton = true,
    String proceedLabel = 'รับทราบและส่งของต่อ',
    DeliveryQueueRange initialRange = DeliveryQueueRange.today,
  }) async {
    final initialSummary = await DeliveryQueueService()
        .fetchPendingDeliveryQueue(range: initialRange);
    if (!context.mounted) return false;
    if (onlyWhenHasPending && !initialSummary.hasPending) return true;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => _DeliveryQueueDialogBody(
        initialRange: initialRange,
        initialSummary: initialSummary,
        showProceedButton: showProceedButton,
        proceedLabel: proceedLabel,
      ),
    );

    return result ?? false;
  }
}

class _DeliveryQueueDialogBody extends StatefulWidget {
  final DeliveryQueueRange initialRange;
  final PendingDeliveryQueueSummary initialSummary;
  final bool showProceedButton;
  final String proceedLabel;

  const _DeliveryQueueDialogBody({
    required this.initialRange,
    required this.initialSummary,
    required this.showProceedButton,
    required this.proceedLabel,
  });

  @override
  State<_DeliveryQueueDialogBody> createState() =>
      _DeliveryQueueDialogBodyState();
}

class _DeliveryQueueDialogBodyState extends State<_DeliveryQueueDialogBody> {
  late DeliveryQueueRange _range;
  late PendingDeliveryQueueSummary _summary;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _range = widget.initialRange;
    _summary = widget.initialSummary;
  }

  Future<void> _selectRange(DeliveryQueueRange next) async {
    if (_range == next) return;
    setState(() {
      _range = next;
      _isLoading = true;
    });
    final updated =
        await DeliveryQueueService().fetchPendingDeliveryQueue(range: next);
    if (mounted) {
      setState(() {
        _summary = updated;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPending = _summary.hasPending;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      title: Row(
        children: [
          Icon(
            hasPending ? Icons.warning_amber_rounded : Icons.check_circle,
            color: hasPending ? Colors.orange.shade800 : Colors.green.shade700,
            size: 28,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasPending
                  ? 'มีคิวจัดส่งค้างอยู่ ${_summary.totalCount} เจ้า (${_range.label})'
                  : 'ไม่มีคิวจัดส่งค้าง (${_range.label})',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color:
                    hasPending ? Colors.orange.shade900 : Colors.green.shade800,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: DeliveryQueueRange.values.map((r) {
                final selected = _range == r;
                return ChoiceChip(
                  label: Text(r.label),
                  selected: selected,
                  selectedColor: Colors.indigo.shade100,
                  labelStyle: TextStyle(
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    color: selected ? Colors.indigo.shade900 : Colors.black87,
                  ),
                  onSelected: (_) => _selectRange(r),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (hasPending) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    _buildStatusPill(
                      'รอจัดส่ง ${_summary.pendingCount} เจ้า',
                      Colors.orange.shade800,
                      Colors.orange.shade100,
                    ),
                    const SizedBox(width: 8),
                    _buildStatusPill(
                      'กำลังวิ่งส่ง ${_summary.inProgressCount} เจ้า',
                      Colors.blue.shade800,
                      Colors.blue.shade100,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'กรุณาแจ้งลูกค้าให้ทราบคิวส่งก่อนยืนยัน เพื่อไม่ให้แจ้งเวลาผิดครับ:',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _summary.jobs.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final job = _summary.jobs[index];
                    final timeStr = job.createdAt != null
                        ? (_range == DeliveryQueueRange.today
                            ? '${DateFormat('HH:mm').format(job.createdAt!)} น.'
                            : DateFormat('dd/MM HH:mm').format(job.createdAt!))
                        : '-';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 11,
                            backgroundColor: job.isInProgress
                                ? Colors.blue.shade100
                                : Colors.orange.shade100,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: job.isInProgress
                                    ? Colors.blue.shade900
                                    : Colors.orange.shade900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${job.customerName} (#${job.orderId})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${job.statusLabel} • $timeStr',
                            style: TextStyle(
                              fontSize: 12,
                              color: job.isInProgress
                                  ? Colors.blue.shade700
                                  : Colors.orange.shade800,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ] else
              Text(
                'ไม่พบงานจัดส่งค้างในช่วง${_range.label} สามารถแจ้งลูกค้าว่าจัดส่งได้เลยครับ 🟢',
                style: const TextStyle(fontSize: 14),
              ),
          ],
        ),
      ),
      actions: [
        if (widget.showProceedButton) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.local_shipping, size: 18),
            label: Text(widget.proceedLabel),
          ),
        ] else
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ปิด'),
          ),
      ],
    );
  }

  static Widget _buildStatusPill(String text, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: textColor,
        ),
      ),
    );
  }
}

/// ป้ายแสดงจำนวนคิวจัดส่งค้างแบบสดบนหน้าขาย POS (กดดูรายชื่อลูกค้าค้างส่งและสลับช่วงเวลาได้ทันที)
class DeliveryQueueBadge extends StatefulWidget {
  const DeliveryQueueBadge({super.key});

  @override
  State<DeliveryQueueBadge> createState() => _DeliveryQueueBadgeState();
}

class _DeliveryQueueBadgeState extends State<DeliveryQueueBadge> {
  PendingDeliveryQueueSummary _summary =
      const PendingDeliveryQueueSummary(jobs: []);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final summary = await DeliveryQueueService()
        .fetchPendingDeliveryQueue(range: DeliveryQueueRange.today);
    if (mounted) {
      setState(() => _summary = summary);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _summary.totalCount;
    final hasPending = count > 0;
    return SizedBox(
      height: 47,
      child: OutlinedButton.icon(
        onPressed: () async {
          await _refresh();
          if (!context.mounted) return;
          await DeliveryQueueAlertDialog.showAndConfirm(
            context,
            onlyWhenHasPending: false,
            showProceedButton: false,
          );
          _refresh();
        },
        icon: Icon(
          Icons.local_shipping,
          size: 18,
          color: hasPending ? Colors.orange.shade800 : Colors.green.shade700,
        ),
        label: Text(
          hasPending ? 'คิวส่งค้าง $count เจ้า' : 'คิวส่งว่าง',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: hasPending ? Colors.orange.shade900 : Colors.green.shade800,
          ),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor:
              hasPending ? Colors.orange.shade50 : Colors.green.shade50,
          side: BorderSide(
            color: hasPending ? Colors.orange.shade400 : Colors.green.shade300,
            width: hasPending ? 1.5 : 1,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }
}
