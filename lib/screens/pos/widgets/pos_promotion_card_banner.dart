import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../repositories/product_repository.dart';
import '../../../services/sales/price_calculation_service.dart';
import '../pos_state_manager.dart';
import 'pos_promotion_precheck_dialog.dart';

/// แถบการ์ดแจ้งเตือนโปรโมชันและของแถมหน้าจอแคชเชียร์ (แบบ CJ + ซ้อนโปร)
class PosPromotionCardBanner extends StatefulWidget {
  final PosStateNotifier posState;

  const PosPromotionCardBanner({
    super.key,
    required this.posState,
  });

  @override
  State<PosPromotionCardBanner> createState() => _PosPromotionCardBannerState();
}

class _PosPromotionCardBannerState extends State<PosPromotionCardBanner> {
  final ProductRepository _productRepo = ProductRepository();
  final Map<int, String> _productNames = {};
  final Set<int> _loadingIds = {};

  @override
  void initState() {
    super.initState();
    _resolvePendingProductNames();
  }

  @override
  void didUpdateWidget(covariant PosPromotionCardBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _resolvePendingProductNames();
  }

  Future<void> _resolvePendingProductNames() async {
    final pending = widget.posState.pendingFreeItems;
    for (final req in pending) {
      for (final pid in req.eligibleProductIds) {
        if (_productNames.containsKey(pid) || _loadingIds.contains(pid)) {
          continue;
        }
        _loadingIds.add(pid);
        try {
          final product = await _productRepo.getProductById(pid);
          if (mounted && product != null) {
            setState(() {
              _productNames[pid] = product.name;
            });
          }
        } catch (_) {
        } finally {
          _loadingIds.remove(pid);
        }
      }
    }
  }

  String _formatFreeItemsSummary(List<FreeItemRequest> items) {
    final qtyFmt = NumberFormat('#,##0.##');
    return items.map((req) {
      if (req.eligibleProductIds.length > 1) {
        final previewNames = req.eligibleProductIds
            .take(2)
            .map((id) => _productNames[id] ?? '#$id')
            .join(' / ');
        final extra = req.eligibleProductIds.length > 2
            ? ' (+${req.eligibleProductIds.length - 2})'
            : '';
        return 'เลือก $previewNames$extra x ${qtyFmt.format(req.quantity)}';
      }
      final name = _productNames[req.productId] ?? 'สินค้ารหัส #${req.productId}';
      return '$name x ${qtyFmt.format(req.quantity)}';
    }).join(', ');
  }

  Future<void> _handleAddPending(BuildContext context) async {
    final pending = widget.posState.pendingFreeItems;
    final hasMultiChoice =
        pending.any((req) => req.eligibleProductIds.length > 1);
    if (hasMultiChoice) {
      await PosPromotionPrecheckDialog.ensureReadyBeforePayment(
          context, widget.posState);
      return;
    }

    final err = await widget.posState.acceptPendingFreeItems();
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('⚠️ $err'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appliedList = widget.posState.appliedPromotions;
    final promo = widget.posState.appliedPromotion;
    final pendingFree = widget.posState.pendingFreeItems;
    final hasDismissedOrDeclined =
        widget.posState.dismissedPromoIds.isNotEmpty ||
            widget.posState.declinedFreeGiftPromoIds.isNotEmpty;

    if (promo == null && appliedList.isEmpty) {
      if (hasDismissedOrDeclined && widget.posState.cart.isNotEmpty) {
        return Container(
          margin: const EdgeInsets.fromLTRB(8, 4, 8, 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: Colors.grey.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ปิดสิทธิ์โปรโมชัน/ของแถมในบิลนี้อยู่',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade800),
                ),
              ),
              TextButton.icon(
                onPressed: () => widget.posState.restoreDismissedPromotions(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('เปิดใช้โปรอีกครั้ง'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
            ],
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final hasDiscount = widget.posState.promoDiscount > 0;
    final hasPendingGift = pendingFree.isNotEmpty;
    final moneyFmt = NumberFormat('#,##0.00');
    final promoNames = appliedList.isNotEmpty
        ? appliedList.map((p) => p.name).join(' + ')
        : (promo?.name ?? '');

    return Container(
      margin: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: hasPendingGift ? Colors.green.shade50 : Colors.purple.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color:
              hasPendingGift ? Colors.green.shade400 : Colors.purple.shade300,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                hasPendingGift ? Icons.card_giftcard : Icons.local_offer,
                size: 18,
                color: hasPendingGift
                    ? Colors.green.shade800
                    : Colors.purple.shade800,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '🎯 โปรโมชัน${appliedList.length > 1 ? ' (${appliedList.length} โปร)' : ''}: $promoNames',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: hasPendingGift
                        ? Colors.green.shade900
                        : Colors.purple.shade900,
                  ),
                ),
              ),
              if (hasDiscount) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.purple.shade700,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'ส่วนลดโปร -฿${moneyFmt.format(widget.posState.promoDiscount)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (!hasPendingGift && hasDismissedOrDeclined) ...[
                TextButton(
                  onPressed: () => widget.posState.restoreDismissedPromotions(),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('เปิดรับของแถม',
                      style: TextStyle(fontSize: 12)),
                ),
              ],
              TextButton.icon(
                onPressed: () => widget.posState.dismissCurrentPromotion(),
                icon: const Icon(Icons.close, size: 15, color: Colors.redAccent),
                label: const Text(
                  'ปิดโปรบิลนี้',
                  style: TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
          if (hasPendingGift) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '🎁 ยังขาดของแถม: ${_formatFreeItemsSummary(pendingFree)} (ระบบจะแจ้งก่อนชำระเงินด้วย)',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: Colors.green.shade900,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () => _handleAddPending(context),
                  icon: const Icon(Icons.qr_code_scanner, size: 16),
                  label: const Text('เลือก/สแกนของแถม'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () => widget.posState.declinePendingFreeItems(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.grey.shade800,
                    side: BorderSide(color: Colors.grey.shade400),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                  ),
                  child: const Text('ไม่แถม'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
