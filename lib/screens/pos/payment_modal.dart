import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:decimal/decimal.dart';

import 'pos_state_manager.dart';
import 'pos_payment_panel.dart';

import 'payment_modal/widgets/payment_summary_section.dart';
import 'payment_modal/widgets/payment_coupon_section.dart';
import 'payment_modal/widgets/payment_point_section.dart';
import 'payment_modal/widgets/payment_method_input_section.dart';
import 'payment_modal/widgets/payments_list_footer.dart';
import 'payment_modal/widgets/payment_tax_invoice_section.dart';

import 'payment_modal/controllers/coupon_controller.dart';
import 'payment_modal/controllers/slip_verification_controller.dart';
import 'payment_modal/controllers/payment_modal_controller.dart';

import 'dart:async';
import '../../services/settings_service.dart';
import '../../services/alert_service.dart';
import '../../services/system/hardware_service.dart';
import '../../services/cashier_feed_service.dart';
import '../../state/payment/payment_session_notifier.dart';
import '../../state/auth_provider.dart';
import '../../utils/snackbar_utils.dart';


class PaymentModal extends ConsumerStatefulWidget {
  final VoidCallback onPaymentSuccess;

  const PaymentModal({super.key, required this.onPaymentSuccess});

  @override
  ConsumerState<PaymentModal> createState() => _PaymentModalState();
}

class _PaymentModalState extends ConsumerState<PaymentModal>
    with
        CouponControllerMixin,
        SlipVerificationControllerMixin,
        PaymentModalControllerMixin {
  bool _isTaxInvoiceRequested = false;
  String _taxInvoicePaperFormat = 'a4';
  StreamSubscription? _paymentSub;

  @override
  void initState() {
    super.initState();
    initializeCouponFromPosState(ref.read(posProvider.notifier));

    // 💰 ดักฟังยอดเงินเข้าแบบ Real-time: หากมีแจ้งเตือนเงินเข้า ให้ Auto-fill ช่องรับเงินทันที!
    _paymentSub = CashierFeedService().onPaymentReceived.listen((event) {
      if (!mounted) return;
      final double amount = (event['amount'] as num?)?.toDouble() ?? 0.0;
      if (amount > 0) {
        final posState = ref.read(posProvider.notifier);
        if (posState.paymentDue <= 0) return;
        final sessionNotifier = ref.read(paymentSessionProvider.notifier);
        sessionNotifier.setReceivedAmount(Decimal.parse(amount.toString()));
        amountCtrl.text = (amount == amount.truncateToDouble())
            ? amount.toInt().toString()
            : amount.toStringAsFixed(2);
        amountCtrl.selection =
            TextSelection(baseOffset: 0, extentOffset: amountCtrl.text.length);
        updateDisplayToCustomer(posState);
      }
    });

    amountFocusNode.onKeyEvent = (node, event) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.space) {
          final posState = ref.read(posProvider.notifier);
          final grandTotal = Decimal.parse(posState.paymentDue.toString());
          ref
              .read(paymentSessionProvider.notifier)
              .fillRemainingAmount(grandTotal);
          final session = ref.read(paymentSessionProvider);
          if (session.receivedAmount > Decimal.zero) {
            amountCtrl.text = session.receivedAmount
                .toDouble()
                .toStringAsFixed(2)
                .replaceAll(RegExp(r'\.00$'), '');
            amountCtrl.selection = TextSelection(
                baseOffset: 0, extentOffset: amountCtrl.text.length);
          }
          updateDisplayToCustomer(posState);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.keyV &&
            HardwareKeyboard.instance.isControlPressed) {
          final posState = ref.read(posProvider.notifier);
          handlePaste(posState);
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      amountFocusNode.requestFocus();
      final posState = ref.read(posProvider.notifier);
      final split = classifyCartSplit(posState.cart);
      if (split.isPurePersonalCart &&
          ref.read(paymentSessionProvider).selectedPaymentType == PaymentType.qr) {
        ref.read(paymentSessionProvider.notifier).setPaymentType(PaymentType.cash);
      }
      final grandTotal = Decimal.parse(posState.paymentDue.toString());
      ref.read(paymentSessionProvider.notifier).fillRemainingAmount(grandTotal);
      final session = ref.read(paymentSessionProvider);
      if (session.receivedAmount > Decimal.zero) {
        amountCtrl.text = session.receivedAmount
            .toDouble()
            .toStringAsFixed(2)
            .replaceAll(RegExp(r'\.00$'), '');
        amountCtrl.selection =
            TextSelection(baseOffset: 0, extentOffset: amountCtrl.text.length);
      }
      updateDisplayToCustomer(posState);
    });
  }

  void _handleClose(BuildContext context, PosStateNotifier posState) {
    // 🔙 กดยกเลิก/ปิดหน้าคิดเงิน (X หรือ ESC):
    // สั่งรีเซ็ตสถานะหน้าจอกลับเป็นหน้าคิดเงินตามปกติ และเคลียร์ลายเซ็นค้าง
    posState.resetDisplay();
    HardwareService().clearSignature();
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _paymentSub?.cancel();
    disposePaymentController();
    disposeCouponController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(posProvider);
    final posState = ref.read(posProvider.notifier);
    final session = ref.watch(paymentSessionProvider);
    final sessionNotifier = ref.read(paymentSessionProvider.notifier);
    final Decimal grandTotal = Decimal.parse(posState.paymentDue.toString());

    final Decimal totalPaidInList = sessionNotifier.totalPaid;
    final Decimal currentlyTyping = session.receivedAmount;
    final Decimal totalCaptured = totalPaidInList + currentlyTyping;

    Decimal remaining = Decimal.zero;
    Decimal change = Decimal.zero;

    if (grandTotal < Decimal.zero) {
      // ✅ กรณีบิลติดลบ (คืนของมากกว่าซื้อใหม่ → คืนเงินลูกค้า)
      remaining = Decimal.zero;
      change = grandTotal.abs();
    } else if (totalCaptured < grandTotal) {
      remaining = grandTotal - totalCaptured;
    } else {
      change = totalCaptured - grandTotal;
    }

    // Tolerance check for "Fully Paid"
    final bool isFullyPaid = grandTotal < Decimal.zero || remaining <= Decimal.parse('0.01');

    final auth = ref.watch(authProvider);
    final bool canIssueTaxInvoiceDirectly =
        auth.hasPermission('issue_tax_invoice');
    final cartSplit = classifyCartSplit(posState.cart);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            _handleClose(context, posState);
          },
          const SingleActivator(LogicalKeyboardKey.f12): () {
            if (!session.isLoading) {
              sessionNotifier.setShouldPrint(false);
              processFinish(
                posState,
                isTaxInvoiceRequested: _isTaxInvoiceRequested,
                taxInvoicePaperFormat: _taxInvoicePaperFormat,
                canIssueTaxInvoiceDirectly: canIssueTaxInvoiceDirectly,
              );
            }
          },
        },
        child: Focus(
          autofocus: true,
          child: Container(
            width: 700,
            constraints: const BoxConstraints(maxHeight: 800, minHeight: 600),
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('ชำระเงิน',
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.bold)),
                    IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => _handleClose(context, posState))
                  ],
                ),
                const Divider(),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        PaymentSummarySection(
                          grandTotal: grandTotal,
                          originalGrandTotal:
                              Decimal.parse(posState.grandTotal.toString()),
                          alreadyPaid: Decimal.parse(
                              posState.editingOriginalReceived.toString()),
                          isEditing: posState.editingOrderId != null,
                          totalPaid: totalCaptured,
                          remaining: remaining,
                          change: change,
                          isFullyPaid: isFullyPaid,
                        ),
                        const SizedBox(height: 12),
                        PaymentPointSection(
                          customer: posState.currentCustomer,
                          pointsToRedeem: posState.pointsToRedeem.toInt(),
                          pointDiscountAmount: posState.pointDiscountAmount,
                          onOpenRedemptionDialog: () {
                            if (couponApplied) {
                              if (!clearCoupon(posState)) return;
                              SnackbarUtils.showLeft(context,
                                  'ล้างคูปองแล้ว เพราะใช้ร่วมกับการแลกแต้มไม่ได้');
                            }
                            final settings = SettingsService();
                            openPointRedemptionDialog(posState, settings);
                          },
                        ),
                        PaymentCouponSection(
                          couponCtrl: couponCtrl,
                          couponApplied: couponApplied,
                          couponLocked: posState.isSourceCouponLocked,
                          isValidatingCoupon: isValidatingCoupon,
                          couponResult: couponResult,
                          onClearCoupon: () {
                            clearCoupon(posState);
                          },
                          onValidateCoupon: () =>
                              validateAndApplyCoupon(posState, () {
                            final gt =
                                Decimal.parse(posState.paymentDue.toString());
                            sessionNotifier.fillRemainingAmount(gt);
                            updateDisplayToCustomer(posState);
                          }),
                          onChanged: (v) => setState(() => couponResult = null),
                        ),
                        const SizedBox(height: 8),

                        // 🛡️ แบนเนอร์แจ้งเตือนแยกตะกร้า / ล็อกสต๊อกบริษัท / บิลเงินสดแยกกระเป๋า (กอง A vs กอง B)
                        if (cartSplit.encroachingCompanyItems.isNotEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.red.shade600, width: 2),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.warning_amber_rounded, color: Colors.red.shade900, size: 22),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '🚨 เตือน! สต๊อกฝั่งบุคคลไม่พอ (${cartSplit.encroachingCompanyItems.length} รายการ) — กำลังหยิบสต๊อกที่โอน/รับเข้าบริษัทมาขาย!',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: Colors.red.shade900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ...cartSplit.encroachingCompanyItems.map((it) {
                                  final p = it.product;
                                  final persQty = p?.personalStockQty ?? 0.0;
                                  final compQty = p?.companyStockQty ?? 0.0;
                                  final reqQty = it.quantity.toDouble() * it.conversionFactor;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Text(
                                      '• ${it.productName}: ต้องการขาย ${reqQty.toStringAsFixed(0)} | 🏠 สต๊อกบุคคลเหลือ ${persQty.toStringAsFixed(0)} | 🏢 สต๊อกบริษัทที่ห้ามแตะ ${compQty.toStringAsFixed(0)}',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.red.shade900),
                                    ),
                                  );
                                }),
                                const SizedBox(height: 4),
                                Text(
                                  'หมายเหตุ: ระบบจะหักเฉพาะยอดสต๊อกบุคคลธรรมดา และล็อกยอดสต๊อกบัญชีบริษัท (${cartSplit.encroachingCompanyItems.length} รายการนี้) ไว้ไม่ให้ลดลง แต่กรุณาตรวจสอบของจริงในโกดังไม่ให้ต่ำกว่ายอดสต๊อกบริษัท ณ วันตรวจนับ 1 ม.ค. 70',
                                  style: TextStyle(fontSize: 11.5, color: Colors.red.shade800),
                                ),
                              ],
                            ),
                          ),

                        if (cartSplit.shortageCompanyItems.isNotEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.red.shade400, width: 1.5),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.gpp_bad_rounded, color: Colors.red.shade800, size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '⚠️ สต๊อกบัญชีบริษัทไม่พอ (${cartSplit.shortageCompanyItems.length} รายการ) — ห้ามออกใบกำกับภาษีบริษัท!',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: Colors.red.shade900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'รายการที่สต๊อกบริษัทไม่พอจะถูกปัดไปออก "บิลเงินสด (CS-xxxx)" อัตโนมัติเพื่อไม่ให้สต๊อกบัญชีบริษัทติดลบ หากลูกค้าต้องการใบกำกับภาษีบริษัท ให้คีย์ใบรับซื้อสินค้าจากกรรมการเข้าบริษัทก่อน',
                                  style: TextStyle(fontSize: 12, color: Colors.red.shade800),
                                ),
                              ],
                            ),
                          ),

                        if (cartSplit.isMixedCart)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.indigo.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.indigo.shade300, width: 1.5),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.call_split_rounded, color: Colors.indigo.shade800, size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '🔀 ระบบแยกตะกร้า / แยกพิมพ์ 2 บิลอัตโนมัติ (ป้องกันสต๊อกปนกัน)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: Colors.indigo.shade900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '• บิลใบที่ 1 (กอง A - บริษัท): ${cartSplit.companyItems.length} รายการ = ฿${cartSplit.companyTotal.toStringAsFixed(2)} (ออกหัวบิลบริษัท / รับ QR บริษัทได้)\n'
                                  '• บิลใบที่ 2 (กอง B - ของเก่า): ${cartSplit.personalItems.length} รายการ = ฿${cartSplit.personalTotal.toStringAsFixed(2)} (หัวบิล "บิลเงินสด / ใบรับเงิน" CS-xxxx — รับเฉพาะเงินสดแยกกระเป๋า)',
                                  style: TextStyle(fontSize: 12.5, color: Colors.indigo.shade900, height: 1.4),
                                ),
                              ],
                            ),
                          ),

                        if (cartSplit.isPurePersonalCart)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.red.shade600, width: 2),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.money_off_csred_rounded, color: Colors.red.shade800, size: 26),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '💵 บิลกลุ่ม กอง B (ของเก่าบุคคล / สินค้าเสมือน)\n'
                                    'รับเฉพาะเงินสด (แยกกระเป๋า) — ซ่อน QR Code บริษัท และห้ามออกหัวบิลบริษัทเด็ดขาด',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: Colors.red.shade900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // 🧾 ส่วนเลือกออกใบกำกับภาษีเต็มรูป (Full Tax Invoice) — ซ่อนเมื่อเป็นบิล กอง B ล้วน
                        if (!cartSplit.isPurePersonalCart)
                          PaymentTaxInvoiceSection(
                            customer: posState.currentCustomer,
                            isTaxInvoiceRequested: _isTaxInvoiceRequested,
                            paperFormat: _taxInvoicePaperFormat,
                            canIssueDirectly: canIssueTaxInvoiceDirectly,
                            onToggleRequested: (val) {
                              if (val && cartSplit.shortageCompanyItems.isNotEmpty) {
                                AlertService.show(
                                  context: context,
                                  message: '🚫 สต๊อกบัญชีบริษัทไม่พอ ห้ามออกใบกำกับภาษีบริษัท กรุณาคีย์รับสต๊อกเข้าบริษัทก่อน',
                                  type: 'error',
                                );
                                return;
                              }
                              setState(() {
                                _isTaxInvoiceRequested = val;
                              });
                            },
                            onPaperFormatChanged: (fmt) {
                              setState(() {
                                _taxInvoicePaperFormat = fmt;
                              });
                            },
                            onCustomerUpdated: (updatedCust) {
                              posState.selectCustomer(updatedCust);
                              setState(() {});
                            },
                          ),
                        const SizedBox(height: 12),

                        PaymentMethodInputSection(
                          isRefund: grandTotal < Decimal.zero,
                          isCashOnlyLocked: cartSplit.isPurePersonalCart,
                          amountCtrl: amountCtrl,
                          amountFocusNode: amountFocusNode,
                          selectedPaymentType: session.selectedPaymentType,
                          isVerifyingSlip: isVerifyingSlip,
                          slipVerificationMsg: slipVerificationMsg,
                          slipVerificationSuccess: slipVerificationSuccess,
                          noteCtrl: noteCtrl,
                          onAmountChanged: (val) {
                            if (val.isEmpty) {
                              sessionNotifier.setReceivedAmount(Decimal.zero);
                            } else {
                              sessionNotifier.setReceivedAmount(
                                  Decimal.tryParse(val) ?? Decimal.zero);
                            }
                            updateDisplayToCustomer(posState);
                          },
                          onAmountSubmitted: (_) => processFinish(
                            posState,
                            isTaxInvoiceRequested: _isTaxInvoiceRequested,
                            taxInvoicePaperFormat: _taxInvoicePaperFormat,
                            canIssueTaxInvoiceDirectly:
                                canIssueTaxInvoiceDirectly,
                          ),
                          onPaymentTypeChanged: (type) {
                            if (type == PaymentType.credit) {
                              final cust = posState.currentCustomer;
                              if (cust == null ||
                                  cust.id == 0 ||
                                  cust.name.trim().isEmpty) {
                                AlertService.show(
                                  context: context,
                                  message:
                                      '⚠️ กรุณาเลือกลูกค้าก่อนทำรายการเงินเชื่อ / ลงบัญชี',
                                  type: 'warning',
                                );
                                return;
                              }
                              sessionNotifier.setPaymentType(type);
                              sessionNotifier.setReceivedAmount(Decimal.zero);
                              amountCtrl.clear();
                              FocusScope.of(context).unfocus();
                            } else {
                              sessionNotifier.setPaymentType(type);
                              amountFocusNode.requestFocus();
                            }
                            updateDisplayToCustomer(posState);
                          },
                          onVerifySlip: () => pickAndVerifySlip(
                            posState: posState,
                            receivedAmount: session.receivedAmount,
                            totalPaid: sessionNotifier.totalPaid,
                            onValidAmountApplied: (amount) {
                              sessionNotifier.setReceivedAmount(amount);
                              amountCtrl.text =
                                  amount.toDouble().toStringAsFixed(2);
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
                PaymentsListFooter(
                  isRefund: grandTotal < Decimal.zero,
                  payments: session.payments,
                  deliveryType: session.deliveryType,
                  shouldPrint: session.shouldPrint,
                  isLoading: session.isLoading,
                  isFullyPaid: isFullyPaid,
                  selectedPaymentType: session.selectedPaymentType,
                  receivedAmount: session.receivedAmount,
                  isTaxInvoiceRequested: _isTaxInvoiceRequested,
                  canIssueTaxInvoiceDirectly: canIssueTaxInvoiceDirectly,
                  onRemovePayment: (i) {
                    sessionNotifier.removePayment(i);
                    final gt = Decimal.parse(posState.paymentDue.toString());
                    sessionNotifier.fillRemainingAmount(gt);
                    updateDisplayToCustomer(posState);
                  },
                  onDeliveryTypeChanged: (val) =>
                      sessionNotifier.setDeliveryType(val),
                  onShouldPrintChanged: (val) =>
                      sessionNotifier.setShouldPrint(val ?? true),
                  onProcessFinish: () => processFinish(
                    posState,
                    isTaxInvoiceRequested: _isTaxInvoiceRequested,
                    taxInvoicePaperFormat: _taxInvoicePaperFormat,
                    canIssueTaxInvoiceDirectly: canIssueTaxInvoiceDirectly,
                  ),
                  onAddPayment: () {
                    sessionNotifier.addPayment();
                    final gt = Decimal.parse(posState.paymentDue.toString());
                    sessionNotifier.fillRemainingAmount(gt);
                    updateDisplayToCustomer(posState);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
