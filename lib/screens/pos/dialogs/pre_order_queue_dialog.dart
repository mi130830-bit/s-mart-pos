import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../repositories/pre_order_repository.dart';
import '../../../services/alert_service.dart';

/// หน้าต่างจัดการคิว Pre-Order / รอของ (ติดตามยอดสั่งทำ, ของมาแล้ว, ปิดคิวส่งมอบ)
class PreOrderQueueDialog extends StatefulWidget {
  const PreOrderQueueDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      builder: (_) => const PreOrderQueueDialog(),
    );
  }

  @override
  State<PreOrderQueueDialog> createState() => _PreOrderQueueDialogState();
}

class _PreOrderQueueDialogState extends State<PreOrderQueueDialog> {
  final PreOrderRepository _repo = PreOrderRepository();
  final TextEditingController _searchCtrl = TextEditingController();
  String _statusFilter = 'ACTIVE'; // ACTIVE (WAITING+READY), WAITING, READY, COMPLETED
  bool _loading = true;
  List<PreOrderQueueItem> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await _repo.getQueueItems(
        status: _statusFilter == 'ACTIVE' ? 'ALL' : _statusFilter,
        search: _searchCtrl.text,
      );
      final filtered = _statusFilter == 'ACTIVE'
          ? list
              .where((i) => i.status == 'WAITING' || i.status == 'READY')
              .toList()
          : list;
      if (mounted) {
        setState(() {
          _items = filtered;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        AlertService.show(
          context: context,
          message: 'โหลดคิว Pre-Order ไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _changeStatus(PreOrderQueueItem item, String newStatus) async {
    try {
      await _repo.updateStatus(item.id, newStatus);
      await _load();
      if (mounted) {
        final label = newStatus == 'READY'
            ? 'อัปเดตสถานะเป็น "ของมาแล้ว / พร้อมส่ง"'
            : (newStatus == 'COMPLETED'
                ? 'ปิดคิวส่งมอบสินค้าเรียบร้อย'
                : 'ยกเลิกคิว Pre-Order แล้ว');
        AlertService.show(context: context, message: label, type: 'success');
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'อัปเดตสถานะไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }

  Widget _filterChip(String value, String label) {
    final selected = _statusFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: Colors.orange.shade100,
      onSelected: (_) {
        _statusFilter = value;
        _load();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 860,
        height: 620,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_note, color: Colors.orange.shade700, size: 28),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'คิว Pre-Order / สินค้ารอรับ-รอผลิต',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'รีเฟรช',
                  onPressed: _load,
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'ค้นหาชื่อลูกค้า, เบอร์โทร, ชื่อสินค้า หรือเลขบิล...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10)),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onSubmitted: (_) => _load(),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _load,
                  child: const Text('ค้นหา'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                _filterChip('ACTIVE', 'ที่ค้างอยู่ทั้งหมด'),
                _filterChip('WAITING', 'รอของ / รอทำ'),
                _filterChip('READY', 'ของมาแล้ว / พร้อมส่ง'),
                _filterChip('COMPLETED', 'ส่งมอบแล้ว'),
                _filterChip('CANCELLED', 'ยกเลิก'),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _items.isEmpty
                      ? const Center(
                          child: Text(
                            'ไม่มีรายการคิว Pre-Order ในหมวดนี้',
                            style: TextStyle(color: Colors.grey, fontSize: 15),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _items.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (ctx, i) {
                            final item = _items[i];
                            final dateStr = DateFormat('dd/MM/yyyy')
                                .format(item.promisedDate);
                            final isOverdue = item.status == 'WAITING' &&
                                item.promisedDate.isBefore(today);

                            Color badgeColor;
                            String statusLabel;
                            switch (item.status) {
                              case 'READY':
                                badgeColor = Colors.green.shade700;
                                statusLabel = 'ของมาแล้ว / พร้อมส่ง';
                                break;
                              case 'COMPLETED':
                                badgeColor = Colors.blueGrey;
                                statusLabel = 'ส่งมอบแล้ว';
                                break;
                              case 'CANCELLED':
                                badgeColor = Colors.red.shade700;
                                statusLabel = 'ยกเลิก';
                                break;
                              default:
                                badgeColor = isOverdue
                                    ? Colors.red.shade700
                                    : Colors.orange.shade700;
                                statusLabel =
                                    isOverdue ? 'เลยกำหนดนัด!' : 'รอของ / รอทำ';
                            }

                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: item.status == 'READY'
                                    ? Colors.green.shade50
                                    : (isOverdue
                                        ? Colors.red.shade50
                                        : Colors.grey.shade50),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: item.status == 'READY'
                                      ? Colors.green.shade300
                                      : (isOverdue
                                          ? Colors.red.shade300
                                          : Colors.grey.shade300),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: badgeColor,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Text(
                                                statusLabel,
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.bold),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                '${item.productName} × ${NumberFormat('#,##0.##').format(item.qtyOrdered)}',
                                                style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '👤 ${item.customerName}'
                                          '${item.customerPhone != null && item.customerPhone!.isNotEmpty ? " (${item.customerPhone})" : ""}'
                                          '  |  🧾 บิล #${item.orderId}'
                                          '  |  📅 นัดวันที่ $dateStr',
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                        if (item.qtyFulfilled > 0 &&
                                            item.status == 'WAITING')
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 4),
                                            child: Text(
                                              'เข้าแล้วบางส่วน: ${NumberFormat('#,##0.##').format(item.qtyFulfilled)} / ${NumberFormat('#,##0.##').format(item.qtyOrdered)}',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.orange.shade900,
                                                  fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  if (item.status == 'WAITING') ...[
                                    OutlinedButton(
                                      onPressed: () =>
                                          _changeStatus(item, 'READY'),
                                      child: const Text('ของมาแล้ว'),
                                    ),
                                    const SizedBox(width: 6),
                                    ElevatedButton(
                                      onPressed: () =>
                                          _changeStatus(item, 'COMPLETED'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.green.shade700,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: const Text('ส่งมอบแล้ว'),
                                    ),
                                    const SizedBox(width: 4),
                                    IconButton(
                                      icon: const Icon(Icons.cancel_outlined,
                                          color: Colors.red),
                                      tooltip: 'ยกเลิกคิว',
                                      onPressed: () =>
                                          _changeStatus(item, 'CANCELLED'),
                                    ),
                                  ] else if (item.status == 'READY') ...[
                                    ElevatedButton.icon(
                                      onPressed: () =>
                                          _changeStatus(item, 'COMPLETED'),
                                      icon: const Icon(Icons.check, size: 16),
                                      label: const Text('ลูกค้ามารับ/ส่งแล้ว'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.green.shade700,
                                        foregroundColor: Colors.white,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
