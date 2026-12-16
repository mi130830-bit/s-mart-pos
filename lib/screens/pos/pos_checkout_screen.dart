import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/alert_service.dart';
import '../../services/payment_voice_service.dart';
import 'pos_state_manager.dart';
import 'pos_control_bar.dart';
import 'pos_cart_list.dart';
import 'pos_payment_panel.dart';

// Extracted widgets & dialogs
import 'widgets/pos_shortcut_bar.dart';
import 'widgets/pos_layout_selector.dart';
import 'widgets/pos_promotion_card_banner.dart';
import 'dialogs/pos_quantity_dialog.dart';
import 'dialogs/pos_edit_item_dialog.dart';
import 'dialogs/pos_return_selection_dialog.dart';
import '../../models/product.dart';
import 'mixins/pos_barcode_handler_mixin.dart';

class PosCheckoutScreen extends ConsumerStatefulWidget {
  const PosCheckoutScreen({super.key});

  @override
  ConsumerState<PosCheckoutScreen> createState() => _PosCheckoutScreenState();
}

class _PosCheckoutScreenState extends ConsumerState<PosCheckoutScreen> with PosBarcodeHandlerMixin {
  // ── Lifecycle ────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    initBarcodeHandler();
  }

  @override
  void dispose() {
    PaymentVoiceService().cancelPrefetch();
    disposeBarcodeHandler();
    super.dispose();
  }

  void _openReturnDialog({Product? preselectedProduct}) {
    final posState = ref.read(posProvider.notifier);
    PosReturnSelectionDialog.show(
      context,
      posState: posState,
      preselectedProduct: preselectedProduct,
      preselectedCustomerId: posState.currentCustomer?.id,
    ).then((_) => barcodeFocusNode.requestFocus());
  }

  Map<LogicalKeyboardKey, VoidCallback> _shortcutActions(
      PosStateNotifier posState) => {
        LogicalKeyboardKey.f1: () =>
            PosQuantityDialog.show(context, onConfirm: applyQuantity)
                .then((_) => barcodeFocusNode.requestFocus()),
        LogicalKeyboardKey.f2: () => showCustomerDialog(posState),
        LogicalKeyboardKey.f3: () => showSearchDialog(posState),
        LogicalKeyboardKey.f4: () => showQuickMenuDialog(posState),
        LogicalKeyboardKey.f5: () => resetTransaction(),
        LogicalKeyboardKey.f6: () => _openReturnDialog(),
        LogicalKeyboardKey.f9: () => openPaymentModal(),
        LogicalKeyboardKey.escape: () {
          if (barcodeCtrl.text.isNotEmpty) {
            setState(() => barcodeCtrl.clear());
          }
        },
      };

  @override
  void handlePosShortcutKey(LogicalKeyboardKey key) {
    final posState = ref.read(posProvider.notifier);
    _shortcutActions(posState)[key]?.call();
  }

  // ── Build ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.listen<PosState>(posProvider, (prev, next) {
      final notifier = ref.read(posProvider.notifier);
      if (notifier.cart.isNotEmpty && notifier.paymentDue > 0) {
        PaymentVoiceService().schedulePrefetchCheckoutTotal(notifier.paymentDue);
      } else {
        PaymentVoiceService().cancelPrefetch();
      }
    });
    ref.watch(posProvider);
    final posState = ref.watch(posProvider.notifier);
    final actions = _shortcutActions(posState);

    return CallbackShortcuts(
      bindings: {
        for (final e in actions.entries) SingleActivator(e.key): e.value,
      },
      child: Focus(
        autofocus: true,
        canRequestFocus: true,
        descendantsAreFocusable: true,
        child: Stack(
          children: [
            Scaffold(
              body: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  if (MediaQuery.of(context).viewInsets.bottom == 0) {
                    barcodeFocusNode.requestFocus();
                  }
                },
                child: PosLayoutSelector(
                  controlBar: PosControlBar(
                    barcodeCtrl: barcodeCtrl,
                    qtyCtrl: qtyCtrl,
                    barcodeFocusNode: barcodeFocusNode,
                    onScan: (val) => val.isEmpty
                        ? openPaymentModal()
                        : handleBarcodeSubmit(val, posState),
                    onSearch: () => showSearchDialog(posState),
                    onQtyTap: () => PosQuantityDialog.show(context,
                        onConfirm: applyQuantity),
                  ),
                  cartList: _buildCartList(posState),
                  shortcutBar: const PosShortcutBar(),
                  paymentPanel: PosPaymentPanel(
                    onPaymentSuccess: resetTransaction,
                    onClear: resetTransaction,
                    onHoldSuccess: () {
                      posState.selectCustomer(null);
                      setState(() => qtyCtrl.text = '1');
                      barcodeFocusNode.requestFocus();
                    },
                  ),
                ),
              ),
            ),

          ],
        ),
      ),
    );
  }

  Widget _buildCartList(PosStateNotifier posState) {
    final editId = ref.watch(posProvider).editingOrderId;
    return Column(
      children: [
        // ✅ [NEW] Banner แจ้งเตือนโหมดแก้ไขบิล
        if (editId != null)
          Material(
            color: Colors.orange.shade700,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.edit_note, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '⚠️ กำลังแก้ไขบิล #$editId — เพิ่ม/ลดรายการแล้วกดชำระเงินเพื่อบันทึกส่วนเพิ่ม',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.close, color: Colors.white, size: 16),
                    label: const Text('ยกเลิกการแก้ไข',
                        style: TextStyle(color: Colors.white)),
                    onPressed: () => posState.cancelOrderEditing(),
                  ),
                ],
              ),
            ),
          ),
        PosPromotionCardBanner(posState: posState),
        Expanded(
          child: PosCartList(
      items: posState.cart,
      customerId: posState.currentCustomer?.id,
      onReturnTap: (index) {
        final item = posState.cart[index];
        _openReturnDialog(preselectedProduct: item.product);
      },
      onEdit: (index) => PosEditItemDialog.show(context,
          posState: posState,
          index: index,
          checkPermission: checkPermission)
          .then((_) => barcodeFocusNode.requestFocus()),
      onDelete: (index) async {
        if (!checkPermission('void_item', 'ลบรายการสินค้า')) return;
        await posState.removeItem(index);
        barcodeFocusNode.requestFocus();
      },
      onUpdateQuantity: (index, newQty) async {
        try {
          await posState.updateItemQuantity(index, newQty);
          barcodeFocusNode.requestFocus();
        } catch (e) {
          if (mounted) {
            AlertService.show(
              context: context,
              message: e.toString().replaceAll('Exception: ', ''),
              type: 'error',
              duration: const Duration(seconds: 3),
            );
            setState(() {});
          }
          barcodeFocusNode.requestFocus();
        }
      },
      onUpdatePrice: (index, newPrice) async {
        if (!posState.allowPriceEdit) {
          if (!checkPermission('price_edit', 'แก้ไขราคา')) {
            setState(() {});
            barcodeFocusNode.requestFocus();
            return;
          }
        }
        await posState.updateItemPrice(index, newPrice);
        barcodeFocusNode.requestFocus();
      },
      onUpdateDiscount: (index, newDiscount) {
        posState.updateItemDiscount(index, newDiscount.toDouble());
        barcodeFocusNode.requestFocus();
      },
      onAddProduct: (product) async {
        try {
          await posState.addProductToCart(product);
        } catch (e) {
          if (mounted) {
            final msg = e.toString().replaceAll('Exception: ', '');
            AlertService.show(
              context: context,
              message: msg,
              type: msg.contains('สต๊อกสินค้า') ? 'warning' : 'error',
              duration: const Duration(seconds: 3),
            );
          }
        }
        barcodeFocusNode.requestFocus();
      },
    ),
        ), // close Expanded
      ],    // close Column children
    );     // close Column
  }
}
