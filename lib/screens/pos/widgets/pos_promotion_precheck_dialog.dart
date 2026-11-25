import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../models/product.dart';
import '../../../repositories/product_repository.dart';
import '../../../services/sales/price_calculation_service.dart';
import '../../../utils/barcode_utils.dart';
import '../pos_state_manager.dart';

/// หน้าต่างแจ้งเตือนของแถมก่อนชำระเงิน (แบบ CJ)
/// - ถ้าในตะกร้ามีของครบแล้ว (`pendingFreeItems.isEmpty`) จะคืนค่า `true` ทันทีไม่เด้งกวน
/// - ถ้ายิงมาไม่ครบ จะขึ้นรายการของแถมที่เลือกได้ พร้อมช่องยิงบาร์โค้ดและปุ่มคลิกหยิบเข้าบิล
class PosPromotionPrecheckDialog extends ConsumerStatefulWidget {
  const PosPromotionPrecheckDialog({super.key});

  /// ตรวจความพร้อมก่อนเปิดหน้าชำระเงิน คืน `true` เพื่อเข้าชำระเงินต่อ หรือ `false` เพื่อกลับไปแก้บิล
  static Future<bool> ensureReadyBeforePayment(
    BuildContext context,
    PosStateNotifier posState,
  ) async {
    if (posState.editingOrderId != null || posState.pendingFreeItems.isEmpty) {
      return true;
    }
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PosPromotionPrecheckDialog(),
    );
    return result == true;
  }

  @override
  ConsumerState<PosPromotionPrecheckDialog> createState() =>
      _PosPromotionPrecheckDialogState();
}

class _PosPromotionPrecheckDialogState
    extends ConsumerState<PosPromotionPrecheckDialog> {
  final ProductRepository _productRepo = ProductRepository();
  final TextEditingController _barcodeCtrl = TextEditingController();
  final FocusNode _barcodeFocus = FocusNode();

  final Map<int, Product> _products = {};
  final Set<int> _loadingIds = {};
  String? _statusMessage;
  bool _isError = false;
  bool _isBusy = false;
  bool _autoClosing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadEligibleProducts();
      _barcodeFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    _barcodeFocus.dispose();
    super.dispose();
  }

  Future<void> _loadEligibleProducts() async {
    final pending = ref.read(posProvider).pendingFreeItems;
    final ids = <int>{};
    for (final req in pending) {
      ids.addAll(req.eligibleProductIds);
    }
    for (final id in ids) {
      if (_products.containsKey(id) || _loadingIds.contains(id)) continue;
      _loadingIds.add(id);
      try {
        final p = await _productRepo.getProductById(id);
        if (mounted && p != null) {
          setState(() {
            _products[id] = p;
          });
        }
      } catch (_) {
      } finally {
        _loadingIds.remove(id);
      }
    }
  }

  Future<void> _handleBarcodeScan(String rawCode) async {
    final trimmed = BarcodeUtils.fixThaiInput(rawCode.trim());
    _barcodeCtrl.clear();
    if (trimmed.isEmpty || _isBusy) {
      _barcodeFocus.requestFocus();
      return;
    }

    setState(() {
      _isBusy = true;
      _statusMessage = null;
      _isError = false;
    });

    try {
      Product? match = await _productRepo.getProductByExactBarcode(trimmed);
      if (match == null) {
        final unitMatch = await _productRepo.findProductBarcode(trimmed);
        if (unitMatch != null) {
          final factor =
              double.tryParse(unitMatch['quantity']?.toString() ?? '1') ?? 1.0;
          if (factor > 1.0001) {
            if (mounted) {
              setState(() {
                _isError = true;
                _statusMessage =
                    'บาร์โค้ด "$trimmed" เป็นหน่วยแพ็ค/ลัง (x$factor) กรุณายิงบาร์โค้ดหน่วยย่อยของสินค้าแถม';
              });
            }
            return;
          }
          final pId = int.tryParse(unitMatch['productId'].toString()) ?? 0;
          if (pId > 0) match = await _productRepo.getProductById(pId);
        }
      }

      if (match == null) {
        if (mounted) {
          setState(() {
            _isError = true;
            _statusMessage = 'ไม่พบสินค้ารหัสบาร์โค้ด "$trimmed" ในระบบ';
          });
        }
        return;
      }

      final pending = ref.read(posProvider).pendingFreeItems;
      final isEligible = pending.any(
        (req) => req.eligibleProductIds.contains(match!.id),
      );

      if (!isEligible) {
        if (mounted) {
          setState(() {
            _isError = true;
            _statusMessage =
                'สินค้า "${match!.name}" ไม่ได้อยู่ในรายการของแถมที่รับสิทธิ์ได้';
          });
        }
        return;
      }

      await _addGiftUnit(match.id, qty: 1.0);
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
        _barcodeFocus.requestFocus();
      }
    }
  }

  Future<void> _addGiftUnit(int productId, {double qty = 1.0}) async {
    final posNotifier = ref.read(posProvider.notifier);
    final err = await posNotifier.addFreeGiftProductToCart(
      productId,
      quantity: qty,
    );
    if (!mounted) return;

    if (err != null) {
      setState(() {
        _isError = true;
        _statusMessage = err;
      });
      return;
    }

    // Refresh product snapshot (updated remaining stock preview)
    try {
      final fresh = await _productRepo.getProductById(productId);
      if (fresh != null && mounted) {
        setState(() => _products[productId] = fresh);
      }
    } catch (_) {}

    if (!mounted) return;
    final remainingPending = ref.read(posProvider).pendingFreeItems;
    if (remainingPending.isEmpty && !_autoClosing) {
      _autoClosing = true;
      Navigator.of(context).pop(true);
    } else {
      final name = _products[productId]?.name ?? '#$productId';
      setState(() {
        _isError = false;
        _statusMessage = 'เพิ่มของแถม "$name" แล้ว และหักส่วนลดโปรโมชันเรียบร้อย';
      });
      _loadEligibleProducts();
    }
  }

  @override
  Widget build(BuildContext context) {
    final posState = ref.watch(posProvider);
    final pending = posState.pendingFreeItems;
    final qtyFmt = NumberFormat('#,##0.##');
    final moneyFmt = NumberFormat('#,##0.00');

    // If all pending items just became fulfilled, resolve cleanly
    if (pending.isEmpty && !_autoClosing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_autoClosing) {
          _autoClosing = true;
          Navigator.of(context).pop(true);
        }
      });
    }

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.green.shade100,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.card_giftcard, color: Colors.green.shade800),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'แจ้งเตือนโปรโมชันของแถม (ยังหยิบไม่ครบ)',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  'ยิงบาร์โค้ดของแถม หรือคลิกเลือกสินค้าด้านล่างเพื่อแถมลงบิล (หักส่วนลดอัตโนมัติ)',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 680,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Barcode scanner box
            TextField(
              controller: _barcodeCtrl,
              focusNode: _barcodeFocus,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'ยิงบาร์โค้ดของแถมที่นี่ (Enter เพื่อเพิ่มทีละ 1 ชิ้น)',
                prefixIcon: const Icon(Icons.qr_code_scanner, color: Colors.green),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.keyboard_return),
                  onPressed: () => _handleBarcodeScan(_barcodeCtrl.text),
                ),
                border: const OutlineInputBorder(),
                filled: true,
                fillColor: Colors.green.shade50.withValues(alpha: 0.4),
              ),
              onSubmitted: _handleBarcodeScan,
            ),

            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _isError ? Colors.red.shade50 : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        _isError ? Colors.red.shade300 : Colors.green.shade300,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isError ? Icons.error_outline : Icons.check_circle,
                      size: 18,
                      color:
                          _isError ? Colors.red.shade700 : Colors.green.shade700,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _isError
                              ? Colors.red.shade900
                              : Colors.green.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            // List of pending promotions & eligible free items
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: SingleChildScrollView(
                child: Column(
                  children: pending
                      .map((req) => _buildPendingBlock(req, qtyFmt, moneyFmt))
                      .toList(),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('กลับไปแก้ไขบิล',
              style: TextStyle(color: Colors.grey)),
        ),
        OutlinedButton.icon(
          onPressed: () {
            ref.read(posProvider.notifier).declinePendingFreeItems();
            Navigator.of(context).pop(true);
          },
          icon: const Icon(Icons.skip_next),
          label: const Text('ไม่รับของแถม / ไปชำระเงินต่อ'),
        ),
      ],
    );
  }

  Widget _buildPendingBlock(
    FreeItemRequest req,
    NumberFormat qtyFmt,
    NumberFormat moneyFmt,
  ) {
    final promoName = req.promotion?.name ?? 'โปรโมชันของแถม';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_offer, size: 16, color: Colors.green),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  promoName,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 14.5),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.orange.shade100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'ยังขาด ${qtyFmt.format(req.quantity)} ชิ้น',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: Colors.orange.shade900,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          ...req.eligibleProductIds.map((pid) {
            final p = _products[pid];
            if (p == null) {
              return ListTile(
                dense: true,
                title: Text('กำลังโหลดสินค้ารหัส #$pid...'),
              );
            }
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: Colors.green.shade100,
                child: Icon(Icons.inventory_2,
                    size: 18, color: Colors.green.shade800),
              ),
              title: Text(p.name,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                'บาร์โค้ด: ${(p.barcode == null || p.barcode!.isEmpty) ? '-' : p.barcode} | ราคาปกติ ฿${moneyFmt.format(p.retailPrice)} | ${p.trackStock && p.stockQuantity <= 0 ? '⚠️ สต๊อกหมด (${qtyFmt.format(p.stockQuantity)})' : 'คงเหลือ ${qtyFmt.format(p.stockQuantity)} ${p.unit}'}',
                style: TextStyle(
                  fontSize: 12,
                  color: (p.trackStock && p.stockQuantity <= 0)
                      ? Colors.red.shade700
                      : null,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton.icon(
                    onPressed:
                        _isBusy ? null : () => _addGiftUnit(pid, qty: 1.0),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('+1 ชิ้น'),
                  ),
                  if (req.quantity > 1.0001) ...[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: _isBusy
                          ? null
                          : () => _addGiftUnit(pid, qty: req.quantity),
                      style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      child: Text('รับทั้งหมด (${qtyFmt.format(req.quantity)})'),
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
