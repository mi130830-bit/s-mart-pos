import 'dart:async';
import 'package:pos_desktop/utils/snackbar_utils.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:intl/intl.dart';
import 'package:decimal/decimal.dart';
import 'package:pasteboard/pasteboard.dart';
import '../../../../services/alert_service.dart';
import '../../../../services/settings_service.dart';
import '../../../../services/mysql_service.dart';
import '../../../../services/firebase_service.dart';
import '../../../../services/logger_service.dart';
import '../../../../services/cashier_feed_service.dart';
import '../../../../services/payment_voice_service.dart';
import '../../../../services/printing/receipt_service.dart';
import '../../../../services/system/hardware_service.dart';
import '../../../../models/payment_record.dart';
import '../../../../models/delivery_type.dart';
import '../../../../models/order_item.dart';
import '../../../../models/customer.dart';
import '../../pos_state_manager.dart';
import '../../../../models/payment/payment_type.dart';
import '../../../../widgets/common/confirm_dialog.dart';
import '../../../../widgets/dialogs/point_redemption_dialog.dart';
import '../../../../utils/pos_reprint_barcode_router.dart';
import '../../../../state/payment/payment_session_notifier.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'slip_verification_controller.dart';
import '../widgets/reprint_dialog.dart';
import '../../../../services/tax_invoice_service.dart';
import '../../../../services/order_signature_service.dart';
import '../../../../services/sales/payment_totals_service.dart';
import '../dialogs/customer_tax_info_dialog.dart';
import 'package:pdf/pdf.dart';
import '../dialogs/return_credit_dialog.dart';

mixin PaymentModalControllerMixin<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, SlipVerificationControllerMixin<T> {
  final ReceiptService receiptService = ReceiptService();
  final TextEditingController amountCtrl = TextEditingController();
  final TextEditingController noteCtrl = TextEditingController();
  final FocusNode amountFocusNode = FocusNode();
  // Retained for this open payment dialog, including a retry after an unknown
  // network outcome.  A new checkout dialog intentionally creates a new key.
  final String _orderIdempotencyKey = const Uuid().v4();
  Timer? _paymentApprovalTimer;
  bool _isEsp32Approved = false;
  bool _isFinishing = false;

  void disposePaymentController() {
    _paymentApprovalTimer?.cancel();
    amountCtrl.dispose();
    noteCtrl.dispose();
    amountFocusNode.dispose();
  }

  Future<void> handlePaste(PosStateNotifier posState) async {
    if (posState.paymentDue <= 0) return;
    if (isVerifyingSlip) return;
    final sessionNotifier = ref.read(paymentSessionProvider.notifier);
    if (ref.read(paymentSessionProvider).selectedPaymentType !=
        PaymentType.qr) {
      sessionNotifier.setPaymentType(PaymentType.qr);
    }

    try {
      final imageBytes = await Pasteboard.image;
      if (imageBytes != null) {
        verifySlipFromBytes(
          bytes: imageBytes,
          posState: posState,
          receivedAmount: ref.read(paymentSessionProvider).receivedAmount,
          totalPaid: sessionNotifier.totalPaid,
          onValidAmountApplied: (amount) {
            sessionNotifier.setReceivedAmount(amount);
            amountCtrl.text = amount.toDouble().toStringAsFixed(2);
          },
        );
      }
    } catch (e, stackTrace) {
      LoggerService.error('PaymentModal', 'Paste Error: $e', e, stackTrace);
      showError('ไม่สามารถดึงรูปภาพสลิปจากคลิปบอร์ดได้: $e');
    }
  }

  void updateDisplayToCustomer(PosStateNotifier posState) {
    final session = ref.read(paymentSessionProvider);
    final sessionNotifier = ref.read(paymentSessionProvider.notifier);

    final Decimal currentInput = session.receivedAmount;
    final Decimal totalPaidInList = sessionNotifier.totalPaid;
    final Decimal totalCaptured = totalPaidInList + currentInput;

    if (posState.paymentDue <= 0) {
      _paymentApprovalTimer?.cancel();
      posState.updateCustomerDisplay();
      return;
    }

    final Decimal dueDec = Decimal.parse(posState.paymentDue.toString());
    Decimal change = Decimal.zero;
    if (totalCaptured > dueDec) {
      change = totalCaptured - dueDec;
    }

    double qrAmount = (dueDec - totalPaidInList).toDouble();
    if (qrAmount <= 0) {
      qrAmount = posState.paymentDue;
    }

    if (session.selectedPaymentType == PaymentType.qr) {
      // 📱 QR/โอนเงิน → แสดงหน้าคิดเงิน + QR PromptPay ทั้งบนจอที่ 2 และจอ ESP32
      if (currentInput > Decimal.zero) {
        qrAmount = currentInput.toDouble();
      }
      posState.showPaymentQr(qrAmount);
      _startPaymentApprovalPolling(posState, qrAmount);
    } else {
      _paymentApprovalTimer?.cancel();
      // 🖥️ จอที่ 2 (Customer Display): แสดงหน้าสรุปคิดเงินสไตล์ CJ พร้อม QR PromptPay ทันที
      // ไม่ว่าจะเลือกชำระเงินสดหรือวิธีอื่น
      posState.showCheckoutOnCustomerDisplay(
        qrAmount: qrAmount,
        received: totalCaptured.toDouble(),
        change: change.toDouble(),
      );

      // 📟 จอ ESP32 ตัวเล็ก: ทำงานแยกตามประเภทการจ่ายเงินเหมือนเดิม
      if (session.selectedPaymentType == PaymentType.credit &&
          session.deliveryType != DeliveryType.delivery) {
        // ✍️ แคชเชียร์เลือกลงบัญชี (และรับเอง ไม่ได้เลือกส่งของ) -> สั่งให้จอ ESP32 สลับไปหน้า SIGN ขอลายเซ็นทันที!
        HardwareService().requestSignature(
          customerName: posState.currentCustomer?.name ?? 'ลูกค้าลงบัญชี',
          total: posState.paymentDue,
        );
      } else {
        CashierFeedService().updateCart(
          total: posState.paymentDue,
          itemCount: posState.cart.length,
          received: totalCaptured.toDouble(),
          change: change.toDouble(),
          customerName: posState.currentCustomer?.name ?? '-',
        );
      }
    }
  }

  /// 📡 ดักฟังคำสั่งยืนยันเงินเข้าจากหน้าจอ ESP32 (ที่พี่ติกดยืนยัน)
  void _startPaymentApprovalPolling(PosStateNotifier posState, double qrAmount) {
    _paymentApprovalTimer?.cancel();
    _paymentApprovalTimer =
        Timer.periodic(const Duration(milliseconds: 1200), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final approved = await CashierFeedService().checkPaymentApproved();
      if (!mounted || posState.paymentDue <= 0) {
        timer.cancel();
        return;
      }
      if (approved) {
        timer.cancel();
        _isEsp32Approved = true;
        debugPrint(
            '💰 [PaymentModal] Auto-confirming payment from ESP32: ฿$qrAmount');

        // 1. เพิ่มยอดชำระแบบ QR เข้า session
        final sessionNotifier = ref.read(paymentSessionProvider.notifier);
        sessionNotifier.setReceivedAmount(Decimal.parse(qrAmount.toString()));
        sessionNotifier.addPayment();

        // 2. ส่งเสียงพูดภาษาไทยแจ้งเตือนเงินเข้า
        PaymentVoiceService().speakPaymentReceived(qrAmount);

        // 3. จบบิลและสั่งพิมพ์สลิปอัตโนมัติ
        final currentPosState = ref.read(posProvider.notifier);
        await processFinish(currentPosState);
      }
    });
  }

  void showError(String msg) {
    final activeContext =
        mounted ? context : AlertService.navigatorKey.currentContext;
    if (activeContext != null) {
      AlertService.show(context: activeContext, message: msg, type: 'error');
    } else {
      LoggerService.warning('PaymentModal',
          'Cannot show error dialog (unmounted and no root context): $msg');
    }
  }

  Future<void> openPointRedemptionDialog(
      PosStateNotifier posState, SettingsService settings) async {
    if (posState.currentCustomer == null) return;
    if (!settings.pointEnabled) return;

    final result = await showDialog<int>(
      context: context,
      builder: (_) => PointRedemptionDialog(
        customer: posState.currentCustomer!,
        grandTotal: posState.pointRedemptionBase,
        pointRedemptionRate: settings.pointRedemptionRate,
        currentPointsUsed: posState.pointsToRedeem.toInt(),
      ),
    );

    if (result != null && mounted) {
      // The payment screen clears its own coupon input before opening this dialog.
      posState.applyPointDiscount(result);
      final gt = Decimal.parse(posState.grandTotal.toString());
      ref.read(paymentSessionProvider.notifier).fillRemainingAmount(gt);
      updateDisplayToCustomer(posState);
      if (posState.pointDiscountAmount > 0) {
        unawaited(PaymentVoiceService().speakDiscountAndRemaining(
          posState.pointDiscountAmount,
          posState.paymentDue,
        ));
      } else if (posState.paymentDue > 0) {
        unawaited(PaymentVoiceService().speakCheckoutTotal(posState.paymentDue));
      }
    }
  }

  Future<void> printReceipt({
    required int orderId,
    required List<OrderItem> items,
    required Customer? customer,
    required double total,
    required double discount,
    required double grandTotal,
    required double received,
    required double change,
    required List<PaymentRecord> payments,
    String? cashierName,
    String? remark,
    Uint8List? signatureBytes,
  }) async {
    try {
      bool hasCash = payments.any((p) =>
          p.method.toUpperCase().contains('CASH') ||
          p.method.toUpperCase().contains('TRANSFER') ||
          p.method.toUpperCase().contains('QR') ||
          p.method == 'เงินสด' ||
          p.method.contains('โอน'));

      bool isCreditOnly = grandTotal >= 0 && !hasCash &&
          payments.any((p) => PaymentTotalsService.isCreditMethod(p.method));

      if (isCreditOnly && customer != null) {
        await receiptService.printDeliveryNote(
          orderId: orderId,
          items: items,
          customer: customer,
          discount: discount,
          remark: remark,
          signatureBytes: signatureBytes,
        );
      } else {
        await receiptService.printReceipt(
          orderId: orderId,
          items: items,
          total: total,
          discount: discount,
          grandTotal: grandTotal,
          received: received,
          change: change,
          payments: payments,
          customer: customer,
          cashierName: cashierName,
          remark: remark,
        );
      }
    } catch (e, stackTrace) {
      LoggerService.error('PaymentModal', 'Print Error: $e', e, stackTrace);
      showError('พิมพ์ใบเสร็จไม่สำเร็จ: $e');
    }
  }

  Future<void> sendLineNotifications({
    required int orderId,
    required Customer customer,
    required List<OrderItem> items,
    required double total,
    required double grandTotal,
    required double received,
    required double change,
    List<PaymentRecord>? payments,
    String? cashierName,
  }) async {
    final String lineUserId = customer.lineUserId!;
    final db = MySQLService();
    final firebaseSvc = FirebaseService();
    final settings = SettingsService();

    try {
      if (!db.isConnected()) await db.connect();

      // ✅ ถ้ามีรายการเงินเชื่อ หรือมียอดค้างชำระ (รวมถึงกรณีจ่ายผสม) ให้ออกเป็นใบส่งของชั่วคราว
      final bool hasCredit = grandTotal >= 0 &&
          ((payments?.any(
                      (p) => PaymentTotalsService.isCreditMethod(p.method)) ??
                  false) ||
              ((grandTotal - received) > 0.01));

      LoggerService.info('PaymentModal',
          '📤 [Line] Capturing receipt/delivery image for #$orderId (hasCredit=$hasCredit)');

      Uint8List? imageBytes;
      if (hasCredit) {
        final sigBytes = await OrderSignatureService().getOrderSignature(orderId) ??
            await HardwareService().fetchLatestSignature();
        imageBytes = await receiptService.captureDeliveryNoteImage(
          orderId: orderId,
          items: items,
          customer: customer,
          discount: 0,
          signatureBytes: sigBytes,
        );
      } else {
        imageBytes = await receiptService.captureReceiptImage(
          orderId: orderId,
          items: items,
          total: total,
          grandTotal: grandTotal,
          received: received,
          change: change,
          payments: payments,
          customer: customer,
          cashierName: cashierName,
        );
      }

      if (imageBytes == null) {
        LoggerService.warning('PaymentModal',
            '⚠️ [Line] Receipt image capture returned null for #$orderId');
        showError('ไม่สามารถสร้างรูปภาพสลิปเพื่อส่ง Line ได้');
        return;
      }

      final base64Image = base64Encode(imageBytes);
      String baseUrl = settings.apiUrl;
      if (baseUrl.endsWith('/api/v1')) {
        baseUrl = baseUrl.substring(0, baseUrl.length - 7);
      } else if (baseUrl.endsWith('/')) {
        baseUrl = baseUrl.substring(0, baseUrl.length - 1);
      }
      final url = Uri.parse('$baseUrl/api/v1/line-internal/push-receipt-image');

      LoggerService.info('PaymentModal',
          '📤 [Line] Sending receipt image for #$orderId → $lineUserId');
      final result = await firebaseSvc.sendLineReceiptImageDirect(
        db: db,
        orderId: orderId,
        lineUserId: lineUserId,
        url: url,
        base64Image: base64Image,
      );
      if (!result) {
        showError(
            'ส่งสลิปผ่าน Line ไม่สำเร็จ กรุณาตรวจสอบการเชื่อมต่ออินเทอร์เน็ต');
      }
    } catch (e, stackTrace) {
      LoggerService.error('PaymentModal',
          '❌ [Line] sendLineNotifications error: $e', e, stackTrace);
      showError('ไม่สามารถส่ง Line ใบเสร็จได้: $e');
    }
  }

  Future<void> processFinish(
    PosStateNotifier posState, {
    bool isTaxInvoiceRequested = false,
    String taxInvoicePaperFormat = 'a4',
    bool canIssueTaxInvoiceDirectly = false,
    int creditDays = 0,
    bool applyLateFee = true,
  }) async {
    if (_isFinishing) return;
    _isFinishing = true;
    try {
      await _processFinishLocked(posState,
        isTaxInvoiceRequested: isTaxInvoiceRequested,
        taxInvoicePaperFormat: taxInvoicePaperFormat,
        canIssueTaxInvoiceDirectly: canIssueTaxInvoiceDirectly,
        creditDays: creditDays,
        applyLateFee: applyLateFee);
    } finally {
      _isFinishing = false;
    }
  }

  Future<void> _processFinishLocked(
    PosStateNotifier posState, {
    bool isTaxInvoiceRequested = false,
    String taxInvoicePaperFormat = 'a4',
    bool canIssueTaxInvoiceDirectly = false,
    int creditDays = 0,
    bool applyLateFee = true,
  }) async {
    final session = ref.read(paymentSessionProvider);
    final sessionNotifier = ref.read(paymentSessionProvider.notifier);

    if (session.isLoading) return;

    Customer? effCustomer = posState.currentCustomer;
    if (isTaxInvoiceRequested) {
      final String taxId = (effCustomer?.taxId ?? effCustomer?.nationalId ?? '').replaceAll(RegExp(r'\D'), '');
      final String address = effCustomer?.address?.trim() ?? '';
      final String custName = effCustomer?.name.isNotEmpty == true 
          ? effCustomer!.name 
          : (effCustomer?.firstName ?? '');

      if (effCustomer == null || 
          effCustomer.id == 0 || 
          custName.isEmpty || 
          custName == 'ลูกค้าทั่วไป (สด)' || 
          taxId.length != 13 || 
          address.isEmpty) {
        if (!mounted) return;
        final updated = await CustomerTaxInfoDialog.show(context, customer: effCustomer);
        if (!mounted) return;
        if (updated == null) {
          return;
        }
        posState.selectCustomer(updated);
        effCustomer = updated;
      }
    }

    final double grandTotalDouble = posState.grandTotal;
    final double paymentDueDouble = posState.paymentDue;
    final Decimal grandTotal = Decimal.parse(paymentDueDouble.toString());

    final snapshotItems = List<OrderItem>.from(posState.cart);
    final snapshotCustomer = posState.currentCustomer;
    final snapshotDiscount = posState.discountAmount;
    final snapshotTotal = posState.grandTotal + snapshotDiscount;

    Decimal currentInput = session.receivedAmount;
    Decimal totalPaidSoFar = sessionNotifier.totalPaid + currentInput;
    Decimal remaining = (grandTotal - totalPaidSoFar);

    List<PaymentRecord> finalPayments = List.from(session.payments);
    int? returnReferenceOrderId;

    if (session.selectedPaymentType == PaymentType.credit || remaining > Decimal.parse('0.01')) {
      if (posState.currentCustomer == null ||
          posState.currentCustomer!.id == 0 ||
          posState.currentCustomer!.name.trim().isEmpty) {
        showError('⚠️ รายการเงินเชื่อ / ลงบัญชี ต้องระบุลูกค้าสมาชิกเท่านั้น');
        return;
      }
    }

    if (posState.cart.any((i) => i.isPreOrder && !i.isReturn)) {
      if (posState.currentCustomer == null ||
          posState.currentCustomer!.id == 0 ||
          posState.currentCustomer!.name.trim().isEmpty) {
        showError('⚠️ บิลที่มีรายการ Pre-Order / รอของ ต้องระบุลูกค้า (ชื่อ-เบอร์โทร) เพื่อใช้ติดตามคิว');
        return;
      }
    }

    if (session.deliveryType != DeliveryType.none) {
      if (posState.currentCustomer == null ||
          posState.currentCustomer?.id == 0) {
        if (session.deliveryType == DeliveryType.delivery) {
          showError('การจัดส่ง (Delivery) ต้องระบุลูกค้าสมาชิกเท่านั้น');
          return;
        }
      }
    }

    if (grandTotal < Decimal.zero) {
      // ✅ กรณีบิลติดลบ (คืนของมากกว่าซื้อใหม่)
      final isCreditRefund = session.selectedPaymentType == PaymentType.credit;
      if (isCreditRefund) {
        final linkedId = posState.cart
            .where((i) => i.originalOrderId != null)
            .map((i) => i.originalOrderId)
            .firstOrNull;
        returnReferenceOrderId = linkedId;
        if (returnReferenceOrderId == null) {
          returnReferenceOrderId = await showDialog<int>(context: context,
            builder: (_) => ReturnCreditDialog(customerId: snapshotCustomer!.id,
              refund: grandTotalDouble.abs()));
          if (!mounted || returnReferenceOrderId == null) return;
        }
      } else if (session.selectedPaymentType != PaymentType.cash) {
        final confirmed = await ConfirmDialog.show(context,
          title: 'ยืนยันคืนเงิน', content: 'คืนผ่าน ${session.selectedPaymentType.label} จำนวน ${grandTotal.abs()} บาทแล้วใช่หรือไม่?',
          confirmText: 'คืนเงินแล้ว', cancelText: 'ยกเลิก');
        if (!mounted || confirmed != true) return;
      }
      finalPayments = [PaymentRecord(method: session.selectedPaymentType.name,
        amount: grandTotalDouble)];
      amountCtrl.clear();
      sessionNotifier.setReceivedAmount(Decimal.zero);
    } else if (remaining > Decimal.parse('0.01')) {
      bool? confirmDebt = await ConfirmDialog.show(
        context,
        title: '⚠️ ยอดเงินไม่ครบ',
        content:
            'รับเงินมา: ${NumberFormat('#,##0.00').format(totalPaidSoFar.toDouble())}\n'
            'ขาดอีก: ${NumberFormat('#,##0.00').format(remaining.toDouble())}\n\n'
            'ต้องการบันทึกส่วนที่เหลือเป็น "หนี้ค้างจ่าย" ใช่หรือไม่?',
        confirmText: 'ใช่, บันทึกเป็นหนี้',
        cancelText: 'ไม่, กลับไปแก้ไข',
        isDestructive: false,
      );

      if (!mounted) return;
      if (confirmDebt != true) return;

      if (currentInput > Decimal.zero) {
        finalPayments.add(PaymentRecord(
            method: session.selectedPaymentType.name,
            amount: currentInput.toDouble()));
      }
      finalPayments.add(PaymentRecord(
          method: PaymentType.credit.name, amount: remaining.toDouble()));

      amountCtrl.clear();
      sessionNotifier.setReceivedAmount(Decimal.zero);
    } else {
      if (currentInput > Decimal.zero) {
        finalPayments.add(PaymentRecord(
          method: session.selectedPaymentType.name,
          amount: currentInput.toDouble(),
        ));
        amountCtrl.clear();
        sessionNotifier.setReceivedAmount(Decimal.zero);
      }
    }

    Decimal totalReceived = finalPayments.where((p) => p.method.toUpperCase() != 'CREDIT').fold(
        Decimal.zero, (sum, p) => sum + Decimal.parse(p.amount.toString()));
    Decimal change = Decimal.zero;
    if (grandTotal < Decimal.zero) {
      change = Decimal.zero;
    } else if (totalReceived > grandTotal) {
      change = totalReceived - grandTotal;
    }

    if (mounted) {
      sessionNotifier.retainCheckoutPayments(finalPayments);
      sessionNotifier.setLoading(true);
    }
    final bool hasCreditInBill = grandTotal >= Decimal.zero &&
        finalPayments.any((p) => PaymentTotalsService.isCreditMethod(p.method));

    String creditClause = '';
    if (hasCreditInBill) {
      final dueDate = DateTime.now().add(Duration(days: creditDays));
      final dueStr = DateFormat('dd/MM/yyyy').format(dueDate);
      final termText = creditDays == 0
          ? 'เงื่อนไข: ชำระเมื่อรับสินค้า (เครดิต 0 วัน / ครบกำหนด $dueStr)'
          : 'เงื่อนไข: เครดิต $creditDays วัน (ครบกำหนด $dueStr)';
      final penaltyText = applyLateFee
          ? ' | หากชำระล่าช้าเกินกำหนด บริษัทขอคิดเบี้ยปรับ/ดอกเบี้ยผิดนัดอัตราร้อยละ 1.25 ต่อเดือน'
          : '';
      creditClause = '$termText$penaltyText';
    }

    final baseNote = noteCtrl.text.trim();
    final combinedNote = [
      if (returnReferenceOrderId != null)
        'คืนสินค้า อ้างอิงบิล #$returnReferenceOrderId',
      if (baseNote.isNotEmpty) baseNote,
      if (creditClause.isNotEmpty) creditClause,
    ].join('\n');
    final receiptNote = combinedNote.trim();

    try {
      // ✅ [NEW] โหมดแก้ไขบิล UNPAID — Flow แยกต่างหาก ไม่แตะ Flow เดิม
      if (posState.editingOrderId != null) {
        final previouslyReceived = posState.editingOriginalReceived;
        final editedOrderId =
            await posState.saveOrderAsEdit(payments: finalPayments);
        if (mounted) {
          Navigator.of(context).pop(true);
          SnackbarUtils.showLeft(
              context, '✅ บันทึกการแก้ไขบิล #$editedOrderId เรียบร้อย');
        }
        if (session.shouldPrint) {
          final String cashierName =
              posState.currentUser?.displayName ?? 'Staff';
          await printReceipt(
            orderId: editedOrderId,
            items: snapshotItems,
            customer: snapshotCustomer,
            total: snapshotTotal,
            discount: snapshotDiscount,
            grandTotal: grandTotalDouble,
            received: previouslyReceived +
                finalPayments
                    .where((p) => p.method.toUpperCase() != 'CREDIT')
                    .fold<double>(0, (sum, p) => sum + p.amount),
            change: change.toDouble(),
            payments: finalPayments,
            cashierName: cashierName,
            remark: receiptNote,
          );
        }
        return;
      }

      // ✅ ถ้าได้รับสัญญาณยืนยันจาก ESP32 ให้บันทึก [ESP32 Confirmed] ในฐานข้อมูล (ถูกกรองทิ้งตอนพิมพ์สลิปตามคำสั่งพี่ติ)
      final rawNote = [
        if (baseNote.isNotEmpty) baseNote,
        if (creditClause.isNotEmpty) creditClause,
      ].join('\n').trim();
      final finalDbNote = _isEsp32Approved
          ? (rawNote.isEmpty ? '[ESP32 Confirmed]' : '[ESP32 Confirmed] $rawNote')
          : (rawNote.isEmpty ? null : rawNote);

      final orderId = await posState.saveOrder(
        payments: finalPayments,
        idempotencyKey: _orderIdempotencyKey,
        deliveryType: session.deliveryType,
        note: finalDbNote,
        returnReferenceOrderId: returnReferenceOrderId,
      );

      if (grandTotal < Decimal.zero && session.selectedPaymentType == PaymentType.cash) {
        HardwareService().openDrawer();
      }

      // ✍️ ดึงลายเซ็นจาก ESP32 เก็บผูกกับ orderId ก่อน reset จอและล้างลายเซ็นบน Backend
      Uint8List? capturedSignature;
      if (session.deliveryType != DeliveryType.delivery) {
        capturedSignature = await HardwareService().fetchLatestSignature();
        if (capturedSignature != null && capturedSignature.isNotEmpty) {
          await OrderSignatureService().saveOrderSignature(
            orderId: orderId,
            signatureBytes: capturedSignature,
            source: 'ESP32',
            signerName: snapshotCustomer?.name,
          );
        }
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }

      // ✅ Reset ESP32 display + ล้างลายเซ็นที่ค้างบน Backend เสมอ
      // ไม่ว่าจะเซ็นหรือไม่ ป้องกันลายเซ็นเก่าติดไปบิลถัดไป
      HardwareService().showIdle();
      HardwareService().clearSignature();

      if (session.shouldPrint) {
        final String cashierName = posState.currentUser?.displayName ?? 'Staff';

        printReceipt(
          orderId: orderId,
          items: snapshotItems,
          customer: snapshotCustomer,
          total: snapshotTotal,
          discount: snapshotDiscount,
          grandTotal: grandTotalDouble,
          received: totalReceived.toDouble(),
          change: change.toDouble(),
          payments: finalPayments,
          cashierName: cashierName,
          remark: receiptNote,
          signatureBytes: capturedSignature,
        );
      }

      // 🧾 จัดการระบบออกใบกำกับภาษีเต็มรูป (Full Tax Invoice)
      if (isTaxInvoiceRequested) {
        final Customer effectiveTaxCustomer = effCustomer ??
            snapshotCustomer ??
            Customer(
              id: 0,
              memberCode: '-',
              firstName: 'ลูกค้าทั่วไป (สด)',
              currentPoints: 0,
            );

        final stateVatRate = ref.read(posProvider).vatRate;
        final double vatRate =
            stateVatRate > 0 ? stateVatRate : SettingsService().vatRate;
        final double finalGrand = grandTotalDouble > 0
            ? grandTotalDouble
            : (snapshotTotal - snapshotDiscount);
        final double netBeforeVat =
            ((finalGrand * 100 / (100 + vatRate)) * 100).round() / 100;
        final double vatAmount =
            ((finalGrand - netBeforeVat) * 100).round() / 100;
        final String cashierNameStr =
            posState.currentUser?.displayName ?? 'Staff';
        final String custName = effectiveTaxCustomer.name.isNotEmpty
            ? effectiveTaxCustomer.name
            : (effectiveTaxCustomer.firstName.isNotEmpty
                ? effectiveTaxCustomer.firstName
                : 'ลูกค้าทั่วไป');

        if (canIssueTaxInvoiceDirectly) {
          try {
            final nextSeqData =
                await TaxInvoiceService().getNextInvoiceNumberAndIncrement();
            final String officialInvoiceNum =
                nextSeqData['invoiceNumber'] as String;
            final int bookNum = nextSeqData['bookNumber'] as int;
            final int seqNum = nextSeqData['seqNumber'] as int;

            await TaxInvoiceService().recordTaxInvoice(
              invoiceNumber: officialInvoiceNum,
              bookNumber: bookNum,
              seqNumber: seqNum,
              orderId: orderId,
              customerId: effectiveTaxCustomer.id > 0
                  ? effectiveTaxCustomer.id
                  : null,
              customerName: custName,
              customerTaxId: effectiveTaxCustomer.taxId ??
                  effectiveTaxCustomer.nationalId,
              customerBranch:
                  effectiveTaxCustomer.branch ?? 'สำนักงานใหญ่',
              customerAddress: effectiveTaxCustomer.address,
              customerPhone: effectiveTaxCustomer.phone,
              totalBeforeVat: netBeforeVat,
              vatAmount: vatAmount,
              grandTotal: finalGrand,
              vatRate: vatRate,
              paperFormat: taxInvoicePaperFormat,
              cashierName: cashierNameStr,
              remark: receiptNote,
              status: 'COMPLETED',
            );

            // พิมพ์ใบกำกับภาษีเต็มรูปอัตโนมัติ
            await receiptService.printTaxInvoice(
              orderId: orderId,
              items: snapshotItems,
              total: snapshotTotal,
              discount: snapshotDiscount,
              grandTotal: finalGrand,
              vatRate: vatRate,
              customer: effectiveTaxCustomer,
              pageFormatOverride: taxInvoicePaperFormat == 'a5'
                  ? PdfPageFormat.a5
                  : PdfPageFormat.a4,
              cashierName: cashierNameStr,
              remark: receiptNote,
              isCopy: false,
              isCreditSale: hasCreditInBill,
              invoiceNumberOverride: officialInvoiceNum,
              issuedAt: DateTime.now(),
              signatureBytes: capturedSignature,
            );
          } catch (e, st) {
            LoggerService.error(
                'PaymentModal', '❌ ออกใบกำกับภาษีเต็มรูปผิดพลาด: $e', e, st);
            showError('บันทึกบิลสำเร็จ แต่ออกใบกำกับภาษีไม่สำเร็จ: $e');
          }
        } else {
          // พนักงานไม่มีสิทธิ์ออกเอง -> บันทึกคำขอเป็น PENDING รอเจ้าของร้านอนุมัติและสั่งพิมพ์
          try {
            await TaxInvoiceService().recordPendingTaxInvoice(
              orderId: orderId,
              customerId: effectiveTaxCustomer.id > 0
                  ? effectiveTaxCustomer.id
                  : null,
              customerName: custName,
              customerTaxId: effectiveTaxCustomer.taxId ??
                  effectiveTaxCustomer.nationalId,
              customerBranch:
                  effectiveTaxCustomer.branch ?? 'สำนักงานใหญ่',
              customerAddress: effectiveTaxCustomer.address,
              customerPhone: effectiveTaxCustomer.phone,
              totalBeforeVat: netBeforeVat,
              vatAmount: vatAmount,
              grandTotal: finalGrand,
              vatRate: vatRate,
              paperFormat: taxInvoicePaperFormat,
              cashierName: cashierNameStr,
              remark: receiptNote,
            );
            final rootCtx = AlertService.navigatorKey.currentContext;
            if (rootCtx != null && rootCtx.mounted) {
              SnackbarUtils.showLeft(
                rootCtx,
                '📋 บันทึกคำขอออกใบกำกับภาษีแล้ว (รอผู้มีสิทธิ์อนุมัติ & สั่งพิมพ์)',
              );
            }
          } catch (e, st) {
            LoggerService.error(
                'PaymentModal', '❌ บันทึกคำขอใบกำกับภาษีผิดพลาด: $e', e, st);
          }
        }
      }

      Customer? lineCustomer = effCustomer ?? snapshotCustomer;
      bool hasLineId = lineCustomer?.lineUserId != null &&
          lineCustomer!.lineUserId!.isNotEmpty;

      if (!hasLineId && lineCustomer != null && lineCustomer.id != 0) {
        try {
          final db = MySQLService();
          if (!db.isConnected()) await db.connect();
          final res = await db.query(
              'SELECT line_user_id FROM customer WHERE id = :cid',
              {'cid': lineCustomer.id});
          if (res.isNotEmpty &&
              res.first['line_user_id'] != null &&
              res.first['line_user_id'].toString().isNotEmpty) {
            lineCustomer = lineCustomer.copyWith(
                lineUserId: res.first['line_user_id'].toString());
            hasLineId = true;
          }
        } catch (e, stackTrace) {
          LoggerService.error(
              'PaymentModal', '⚠️ Fetch DB Line ID Error: $e', e, stackTrace);
        }
      }

      if (hasLineId && lineCustomer != null) {
        final String cashierName = posState.currentUser?.displayName ?? 'Staff';
        sendLineNotifications(
          orderId: orderId,
          customer: lineCustomer,
          items: snapshotItems,
          total: snapshotTotal,
          grandTotal: grandTotalDouble,
          received: totalReceived.toDouble(),
          change: change.toDouble(),
          payments: finalPayments,
          cashierName: cashierName,
        );
      }

      final bool hasCashPayment = finalPayments.any((p) =>
          p.method.toUpperCase().contains('CASH') ||
          p.method.toUpperCase().contains('TRANSFER') ||
          p.method.toUpperCase().contains('QR') ||
          p.method == 'เงินสด' ||
          p.method.contains('โอน'));
      final bool isCreditOnlyReprint = !hasCashPayment &&
          finalPayments
              .any((p) => PaymentTotalsService.isCreditMethod(p.method));

      if (!isCreditOnlyReprint) {
        final rootContext = AlertService.navigatorKey.currentContext;
        if (rootContext != null && rootContext.mounted) {
          final cashierNameStr = posState.currentUser?.displayName ?? 'Staff';
          final paymentsSnapshot = List<PaymentRecord>.from(finalPayments);

          showDialog(
            context: rootContext,
            builder: (_) => ReprintDialog(
              orderId: orderId,
              items: snapshotItems,
              customer: snapshotCustomer,
              total: snapshotTotal,
              discount: snapshotDiscount,
              grandTotal: grandTotalDouble,
              received: totalReceived.toDouble(),
              change: change.toDouble(),
              payments: paymentsSnapshot,
              cashierName: cashierNameStr,
              receiptService: receiptService,
              remark: receiptNote,
              onBarcodeScanned: (barcode, _) {
                Future.delayed(const Duration(milliseconds: 150), () {
                  LoggerService.info('PaymentModal',
                      '📦 [Reprint Dialog] Forwarding barcode to POS: $barcode');
                  PosReprintBarcodeRouter.broadcast(barcode);
                });
              },
            ),
          ).then((_) => PosReprintBarcodeRouter.requestPosFocus());
        }
      } else {
        LoggerService.info('PaymentModal',
            'ℹ️ [Reprint] isCreditOnlyReprint=true — ข้าม Reprint Dialog');
        PosReprintBarcodeRouter.requestPosFocus();
      }
    } catch (e, stackTrace) {
      LoggerService.error(
          'PaymentModal', 'เกิดข้อผิดพลาดในการบันทึกบิล: $e', e, stackTrace);
      showError('เกิดข้อผิดพลาด: $e');
      if (mounted) {
        sessionNotifier.setLoading(false);
      }
    }
  }
}
