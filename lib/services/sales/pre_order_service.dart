import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../repositories/pre_order_repository.dart';
import '../alert_service.dart';
import '../logger_service.dart';

class PreOrderService {
  static final PreOrderService _instance = PreOrderService._internal();
  factory PreOrderService() => _instance;
  PreOrderService._internal();

  final PreOrderRepository _repo = PreOrderRepository();

  /// สร้างข้อความหมายเหตุมาตรฐานสำหรับพิมพ์บนสลิป/ใบเสร็จ
  static String formatPromisedLabel(DateTime promisedDate) {
    return 'รอของ — นัดวันที่ ${DateFormat('dd/MM/yyyy').format(promisedDate)}';
  }

  /// รวมหมายเหตุ Pre-Order เข้ากับ comment เดิมโดยไม่ซ้ำซ้อน
  static String buildPreOrderComment(DateTime promisedDate,
      {String? existingComment}) {
    final label = formatPromisedLabel(promisedDate);
    final cleaned = stripPreOrderComment(existingComment ?? '');
    return cleaned.isEmpty ? label : '$cleaned | $label';
  }

  /// ลบข้อความรอของเดิมออก (ใช้ตอนยกเลิก Pre-Order หรือเปลี่ยนวันนัด)
  static String stripPreOrderComment(String comment) {
    return comment
        .replaceAll(
            RegExp(r'\s*\|\s*รอของ\s*—\s*นัดวันที่\s*\d{2}/\d{2}/\d{4}'), '')
        .replaceAll(
            RegExp(r'รอของ\s*—\s*นัดวันที่\s*\d{2}/\d{2}/\d{4}\s*\|\s*'), '')
        .replaceAll(RegExp(r'รอของ\s*—\s*นัดวันที่\s*\d{2}/\d{2}/\d{4}'), '')
        .trim();
  }

  /// คำนวณการจัดสรรยอดรับเข้าให้คิวรอของแบบ FIFO (Pure function สำหรับ Unit Test)
  static List<PreOrderFulfillMatch> allocateFifoFulfillment(
    List<PreOrderQueueItem> waitingQueue,
    double addedQty,
  ) {
    if (addedQty <= 0.0001 || waitingQueue.isEmpty) return const [];
    final sorted = List<PreOrderQueueItem>.from(waitingQueue)
      ..sort((a, b) {
        final c = a.promisedDate.compareTo(b.promisedDate);
        return c != 0 ? c : a.id.compareTo(b.id);
      });

    final matches = <PreOrderFulfillMatch>[];
    double remaining = addedQty;
    for (final item in sorted) {
      if (remaining <= 0.0001) break;
      if (item.status != 'WAITING') continue;
      final need = item.remainingQty;
      if (need <= 0.0001) continue;
      final alloc = remaining >= need ? need : remaining;
      final newFulfilled = item.qtyFulfilled + alloc;
      final isReady = newFulfilled >= item.qtyOrdered - 0.0001;
      matches.add(PreOrderFulfillMatch(
        queueId: item.id,
        orderId: item.orderId,
        productId: item.productId,
        productName: item.productName,
        customerName: item.customerName,
        customerPhone: item.customerPhone,
        allocatedQty: alloc,
        qtyOrdered: item.qtyOrdered,
        newQtyFulfilled: isReady ? item.qtyOrdered : newFulfilled,
        isFullyReady: isReady,
        promisedDate: item.promisedDate,
      ));
      remaining -= alloc;
    }
    return matches;
  }

  /// เรียกเมื่อมีการรับสินค้าเข้า / เพิ่มสต็อก เพื่อตัดคิว Pre-Order อัตโนมัติและแจ้งเตือน
  Future<List<PreOrderFulfillMatch>> onStockIncreased(
    int productId,
    double addedQty, {
    bool showDialogAlert = true,
  }) async {
    if (productId <= 0 || addedQty <= 0.0001) return const [];
    try {
      final matches =
          await _repo.matchWaitingOrdersOnStockIn(productId, addedQty);
      if (matches.isNotEmpty && showDialogAlert) {
        showReadyMatchesAlert(matches);
      }
      return matches;
    } catch (e, st) {
      LoggerService.error('PreOrderService', 'onStockIncreased error: $e', e, st);
      return const [];
    }
  }

  void showReadyMatchesAlert(List<PreOrderFulfillMatch> matches) {
    if (matches.isEmpty) return;
    final ctx = AlertService.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;

    showDialog(
      context: ctx,
      builder: (dCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.notifications_active, color: Colors.orange.shade700, size: 28),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                '📦 มีคิว Pre-Order รอสินค้านี้!',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ระบบจับคู่ตัดคิว Pre-Order ให้ลูกค้าตามลำดับวันนัดแล้ว กรุณาแยกของไว้ส่ง/โทรแจ้งลูกค้า:',
                  style: TextStyle(fontSize: 13, color: Colors.black87),
                ),
                const SizedBox(height: 12),
                ...matches.map((m) {
                  final dateStr = DateFormat('dd/MM/yyyy').format(m.promisedDate);
                  final qtyStr = NumberFormat('#,##0.##').format(m.allocatedQty);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: m.isFullyReady
                          ? Colors.green.shade50
                          : Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: m.isFullyReady
                            ? Colors.green.shade300
                            : Colors.orange.shade300,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${m.customerName} ${m.customerPhone != null && m.customerPhone!.isNotEmpty ? "(${m.customerPhone})" : ""}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 14),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: m.isFullyReady
                                    ? Colors.green.shade700
                                    : Colors.orange.shade700,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                m.isFullyReady ? 'ครบจำนวนแล้ว' : 'เข้าบางส่วน',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '• ${m.productName} (+$qtyStr) | บิล #${m.orderId} | นัดวันที่ $dateStr',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(dCtx),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
            ),
            child: const Text('รับทราบ'),
          ),
        ],
      ),
    );
  }
}
