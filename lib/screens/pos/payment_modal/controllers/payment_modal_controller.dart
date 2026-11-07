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

  /// แยกตะกร้าเป็น กอง A (COMPANY - สต๊อกบริษัทพอ) และ กอง B (PERSONAL_OLD / สต๊อกบริษัทไม่พอ)
  /// หากอยู่ในโหมดช่วงเปลี่ยนผ่าน (พ.ย.-ธ.ค. 69: หัวบิลเป็นร้านบุคคลธรรมดา) จะขายในนามบุคคลธรรมดาเป็นหลัก
  /// และแจ้งเตือนทันทีหากรายการใดมีสต๊อกบุคคลไม่พอและกำลังหยิบสต๊อกที่แยกไว้ให้บริษัทมาขาย!
  ({
    List<OrderItem> companyItems,
    List<OrderItem> personalItems,
    List<OrderItem> shortageCompanyItems,
    List<OrderItem> encroachingCompanyItems,
    double companyTotal,
    double personalTotal,
    bool hasCompanyItems,
    bool hasPersonalItems,
    bool isMixedCart,
    bool isPurePersonalCart,
    bool isTransitionPersonalMode,
  }) classifyCartSplit(List<OrderItem> cart) {
    final isTransitionPersonalMode = !SettingsService().shopName.contains('บริษัท');
    final companyItems = <OrderItem>[];
    final personalItems = <OrderItem>[];
    final shortageCompanyItems = <OrderItem>[];
    final encroachingCompanyItems = <OrderItem>[];

    for (final item in cart) {
      if (item.quantity == Decimal.zero) continue;
      final p = item.product;
      final isReturn = item.quantity < Decimal.zero;
      final reqBaseQty = item.quantity.toDouble() * item.conversionFactor;

      if (isTransitionPersonalMode) {
        // ช่วง พ.ย. - ธ.ค. 69: ขายหน้าร้านในนามบุคคลธรรมดา (หักเฉพาะสต๊อกบุคคล ไม่ไปลด company_stock_qty)
        if (p != null && p.companyStockQty > 0 && !isReturn && reqBaseQty > p.personalStockQty + 0.0001) {
          encroachingCompanyItems.add(item);
        }
        // ในช่วงเปลี่ยนผ่าน ให้ถือเป็นรายการขายหน้าร้านปกติ (ไม่บังคับแยก 2 บิลจนกว่าจะสลับเป็นโหมดบริษัท 1 ม.ค. 70)
        companyItems.add(item);
      } else {
        // โหมดบริษัทเต็มตัว (ตั้งแต่ 1 ม.ค. 70): แยก กอง A (บริษัท) ออกจาก กอง B (ของเก่าบุคคล) อัตโนมัติ
        final isComp = p != null ? p.isCompanyProduct : true;
        final hasEnoughCompStock = p == null || isReturn || (p.companyStockQty + 0.0001 >= reqBaseQty);

        if (isComp && hasEnoughCompStock) {
          companyItems.add(item);
        } else {
          personalItems.add(item);
          if (isComp && !hasEnoughCompStock) {
            shortageCompanyItems.add(item);
          }
        }
      }
    }

    final companyTotal = companyItems.fold<double>(0.0, (s, i) => s + i.total.toDouble());
    final personalTotal = personalItems.fold<double>(0.0, (s, i) => s + i.total.toDouble());
    return (
      companyItems: companyItems,
      personalItems: personalItems,
      shortageCompanyItems: shortageCompanyItems,
      encroachingCompanyItems: encroachingCompanyItems,
      companyTotal: companyTotal,
      personalTotal: personalTotal,
      hasCompanyItems: companyItems.isNotEmpty,
      hasPersonalItems: personalItems.isNotEmpty,
      isMixedCart: companyItems.isNotEmpty && personalItems.isNotEmpty,
      isPurePersonalCart: companyItems.isEmpty && personalItems.isNotEmpty,
      isTransitionPersonalMode: isTransitionPersonalMode,
    );
  }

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

    final Decimal grandTotal = Decimal.parse(posState.grandTotal.toString());
    if (posState.paymentDue <= 0) {
      _paymentApprovalTimer?.cancel();
      posState.updateCustomerDisplay();
      return;
    }
    Decimal change = Decimal.zero;
    if (totalCaptured > grandTotal) {
      change = totalCaptured - grandTotal;
    }

    if (session.selectedPaymentType == PaymentType.qr) {
      final split = classifyCartSplit(posState.cart);
      if (split.isPurePersonalCart) {
        // 🚫 กอง B ล้วน ห้ามแสดง QR บริษัทเด็ดขาด
        _paymentApprovalTimer?.cancel();
        posState.updateCustomerDisplay(
            received: totalCaptured.toDouble(), change: change.toDouble());
        return;
      }
      // 📱 QR/โอนเงิน → แสดง QR PromptPay + ยอดที่ต้องโอนบนจอ ESP32 (เฉพาะยอด กอง A บริษัท)
      double qrAmount = split.isMixedCart
          ? split.companyTotal
          : currentInput.toDouble();
      if (qrAmount <= 0) {
        qrAmount = (grandTotal - totalPaidInList).toDouble();
      }
      if (qrAmount <= 0) {
        qrAmount = grandTotal.toDouble();
      }
      posState.showPaymentQr(qrAmount);
      _startPaymentApprovalPolling(posState, qrAmount);
    } else {
      _paymentApprovalTimer?.cancel();
      if (session.selectedPaymentType == PaymentType.credit) {
        // ✍️ แคชเชียร์เลือกลงบัญชี -> สั่งให้จอ ESP32 สลับไปหน้า SIGN ขอลายเซ็นทันที!
        HardwareService().requestSignature(
          customerName: posState.currentCustomer?.name ?? 'ลูกค้าลงบัญชี',
          total: grandTotal.toDouble(),
        );
        // ⚠️ ข้อควรระวัง: ห้ามเรียก posState.updateCustomerDisplay() ตรงนี้
        // เพราะ updateCart() ส่ง signatureRequired: false จะไปทับและยกเลิกคำสั่งขอเซ็นทันที!
      } else {
        posState.updateCustomerDisplay(
            received: totalCaptured.toDouble(), change: change.toDouble());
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
    String billEntity = 'COMPANY',
    String? customBillNo,
  }) async {
    try {
      bool hasCash = payments.any((p) =>
          p.method.toUpperCase().contains('CASH') ||
          p.method.toUpperCase().contains('TRANSFER') ||
          p.method.toUpperCase().contains('QR') ||
          p.method == 'เงินสด' ||
          p.method.contains('โอน'));

      bool isCreditOnly = grandTotal >= 0 && !hasCash &&
          payments.any((p) =>
              p.method.toUpperCase().contains('CREDIT') ||
              p.method == 'เงินเชื่อ' ||
              p.method == 'Credit');

      if (isCreditOnly && customer != null && billEntity != 'PERSONAL_OLD') {
        final sigBytes = await HardwareService().fetchLatestSignature();
        await receiptService.printDeliveryNote(
          orderId: orderId,
          items: items,
          customer: customer,
          discount: discount,
          remark: remark,
          signatureBytes: sigBytes,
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
          billEntity: billEntity,
          customBillNo: customBillNo,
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
      final bool hasCredit = grandTotal >= 0 && ((payments?.any((p) =>
              p.method.toUpperCase().contains('CREDIT') ||
              p.method == 'เงินเชื่อ' ||
              p.method == 'Credit') ??
          false) ||
          ((grandTotal - received) > 0.01));

      LoggerService.info('PaymentModal',
          '📤 [Line] Capturing receipt/delivery image for #$orderId (hasCredit=$hasCredit)');

      Uint8List? imageBytes;
      if (hasCredit) {
        final sigBytes = await HardwareService().fetchLatestSignature();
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
  }) async {
    if (_isFinishing) return;
    _isFinishing = true;
    try {
      await _processFinishLocked(posState,
        isTaxInvoiceRequested: isTaxInvoiceRequested,
        taxInvoicePaperFormat: taxInvoicePaperFormat,
        canIssueTaxInvoiceDirectly: canIssueTaxInvoiceDirectly);
    } finally {
      _isFinishing = false;
    }
  }

  Future<void> _processFinishLocked(
    PosStateNotifier posState, {
    bool isTaxInvoiceRequested = false,
    String taxInvoicePaperFormat = 'a4',
    bool canIssueTaxInvoiceDirectly = false,
  }) async {
    final session = ref.read(paymentSessionProvider);
    final sessionNotifier = ref.read(paymentSessionProvider.notifier);

    if (session.isLoading) return;

    Customer? effCustomer = posState.currentCustomer;
    final cartSplit = classifyCartSplit(posState.cart);

    // 🛡️ Company Stock Guard: ห้ามออกใบกำกับภาษีบริษัทถ้าสต๊อกบริษัทไม่พอ หรือมีแต่ของเก่า กอง B
    if (isTaxInvoiceRequested) {
      if (cartSplit.shortageCompanyItems.isNotEmpty) {
        final names = cartSplit.shortageCompanyItems
            .map((i) => '• ${i.productName} (สต๊อกบริษัทเหลือ ${i.product?.companyStockQty.toStringAsFixed(0) ?? 0} / ต้องการ ${(i.quantity.toDouble() * i.conversionFactor).toStringAsFixed(0)})')
            .join('\n');
        showError(
          '🚫 สต๊อกบัญชีบริษัทไม่พอ ห้ามออกใบกำกับภาษีบริษัท!\n\n$names\n\n'
          'ทางแก้หน้างาน: กรุณาคีย์ใบรับซื้อสินค้าจากกรรมการเข้าบริษัทในระบบก่อน แล้วค่อยกดออกบิลขายให้ลูกค้า (หรือเอาติ๊กใบกำกับภาษีออกเพื่อแยกออกเป็นบิลเงินสด)',
        );
        return;
      }
      if (cartSplit.isPurePersonalCart) {
        showError(
          '🚫 สินค้าในตะกร้าเป็นกลุ่ม กอง B (ของเก่าบุคคล / สินค้าเสมือน) ทั้งหมด\n'
          'ห้ามออกใบกำกับภาษีในชื่อบริษัทเด็ดขาด กรุณาออกเป็นบิลเงินสดเท่านั้น',
        );
        return;
      }
    }

    // 🚫 กอง B ล้วน ห้ามรับชำระด้วย QR บัญชีบริษัทเด็ดขาด
    if (cartSplit.isPurePersonalCart &&
        (session.selectedPaymentType == PaymentType.qr ||
            session.payments.any((p) => p.method.toUpperCase().contains('QR') || p.method.toUpperCase().contains('TRANSFER')))) {
      showError('🚫 บิลของเก่า/บุคคล (กอง B) รับเฉพาะเงินสด (แยกกระเป๋า) เท่านั้น ห้ามสแกน QR เข้าบัญชีบริษัท!');
      return;
    }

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
    final receiptNote = returnReferenceOrderId == null ? noteCtrl.text.trim()
        : 'คืนสินค้า อ้างอิงบิล #$returnReferenceOrderId\n${noteCtrl.text.trim()}'.trim();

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
      final rawNote = noteCtrl.text.trim();
      final finalDbNote = _isEsp32Approved
          ? (rawNote.isEmpty ? '[ESP32 Confirmed]' : '[ESP32 Confirmed] $rawNote')
          : (rawNote.isEmpty ? null : rawNote);

      // 🔀 กรณีตะกร้าผสม (กอง A บริษัท + กอง B ของเก่า/สต๊อกบริษัทไม่พอ) -> แยกบันทึกและพิมพ์ 2 บิลอัตโนมัติ!
      if (cartSplit.isMixedCart && grandTotal >= Decimal.zero) {
        final compSubtotal = cartSplit.companyTotal;
        final persSubtotal = cartSplit.personalTotal;
        final compGrand = (compSubtotal - snapshotDiscount).clamp(0.0, double.infinity);
        final persGrand = persSubtotal;

        // บิล 1: กอง A (COMPANY)
        final compPayments = <PaymentRecord>[
          PaymentRecord(
            method: session.selectedPaymentType == PaymentType.qr
                ? PaymentType.qr.name
                : (session.selectedPaymentType == PaymentType.credit
                    ? PaymentType.credit.name
                    : PaymentType.cash.name),
            amount: compGrand,
          ),
        ];
        final compOrderId = await posState.saveOrder(
          payments: compPayments,
          idempotencyKey: '${_orderIdempotencyKey}_A',
          deliveryType: session.deliveryType,
          note: finalDbNote,
          returnReferenceOrderId: returnReferenceOrderId,
          billEntity: 'COMPANY',
          enforceCompanyStockGuard: true,
          itemsOverride: cartSplit.companyItems,
          totalOverride: compSubtotal,
          discountOverride: snapshotDiscount,
          grandTotalOverride: compGrand,
          clearCartAfterSave: false,
        );

        // บิล 2: กอง B (PERSONAL_OLD - บิลเงินสดแยกกระเป๋า)
        final persPayments = <PaymentRecord>[
          PaymentRecord(
            method: session.selectedPaymentType == PaymentType.credit
                ? PaymentType.credit.name
                : PaymentType.cash.name,
            amount: persGrand,
          ),
        ];
        final persOrderId = await posState.saveOrder(
          payments: persPayments,
          idempotencyKey: '${_orderIdempotencyKey}_B',
          deliveryType: session.deliveryType,
          note: finalDbNote == null ? '[บิลเงินสด กอง B]' : '$finalDbNote [บิลเงินสด กอง B]',
          billEntity: 'PERSONAL_OLD',
          enforceCompanyStockGuard: false,
          itemsOverride: cartSplit.personalItems,
          totalOverride: persSubtotal,
          discountOverride: 0.0,
          grandTotalOverride: persGrand,
          clearCartAfterSave: true,
        );
        final persCashBillNo = 'CS-${persOrderId.toString().padLeft(6, '0')}';

        if (mounted) {
          Navigator.of(context).pop(true);
        }

        HardwareService().showIdle();
        HardwareService().clearSignature();

        final String cashierName = posState.currentUser?.displayName ?? 'Staff';
        if (session.shouldPrint) {
          // พิมพ์บิลใบที่ 1 (กอง A - บริษัท)
          await printReceipt(
            orderId: compOrderId,
            items: cartSplit.companyItems,
            customer: snapshotCustomer,
            total: compSubtotal,
            discount: snapshotDiscount,
            grandTotal: compGrand,
            received: compGrand,
            change: 0.0,
            payments: compPayments,
            cashierName: cashierName,
            remark: receiptNote,
            billEntity: 'COMPANY',
          );
          // พิมพ์บิลใบที่ 2 (กอง B - บิลเงินสด / ใบรับเงิน CS-xxxxxx)
          await printReceipt(
            orderId: persOrderId,
            items: cartSplit.personalItems,
            customer: snapshotCustomer,
            total: persSubtotal,
            discount: 0.0,
            grandTotal: persGrand,
            received: (totalReceived.toDouble() - compGrand).clamp(persGrand, double.infinity),
            change: change.toDouble(),
            payments: persPayments,
            cashierName: cashierName,
            remark: receiptNote,
            billEntity: 'PERSONAL_OLD',
            customBillNo: persCashBillNo,
          );
        }

        // ออกใบกำกับภาษีเต็มรูปเฉพาะรายการ กอง A (บริษัท) เท่านั้น!
        if (isTaxInvoiceRequested) {
          final Customer effectiveTaxCustomer = effCustomer ??
              snapshotCustomer ??
              Customer(
                id: 0,
                memberCode: '-',
                firstName: 'ลูกค้าทั่วไป (สด)',
                currentPoints: 0,
              );
          const double vatRate = 7.0;
          final double netBeforeVat =
              ((compGrand * 100 / (100 + vatRate)) * 100).round() / 100;
          final double vatAmount =
              ((compGrand - netBeforeVat) * 100).round() / 100;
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
                orderId: compOrderId,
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
                grandTotal: compGrand,
                vatRate: vatRate,
                paperFormat: taxInvoicePaperFormat,
                cashierName: cashierName,
                remark: receiptNote,
                status: 'COMPLETED',
              );

              await receiptService.printTaxInvoice(
                orderId: compOrderId,
                items: cartSplit.companyItems,
                total: compSubtotal,
                discount: snapshotDiscount,
                grandTotal: compGrand,
                vatRate: vatRate,
                customer: effectiveTaxCustomer,
                pageFormatOverride: taxInvoicePaperFormat == 'a5'
                    ? PdfPageFormat.a5
                    : PdfPageFormat.a4,
                cashierName: cashierName,
                remark: receiptNote,
                isCopy: false,
                invoiceNumberOverride: officialInvoiceNum,
              );
            } catch (e, st) {
              LoggerService.error(
                  'PaymentModal', '❌ ออกใบกำกับภาษีเต็มรูป (Split A) ผิดพลาด: $e', e, st);
              showError('บันทึกบิลสำเร็จ แต่ออกใบกำกับภาษีไม่สำเร็จ: $e');
            }
          } else {
            try {
              await TaxInvoiceService().recordPendingTaxInvoice(
                orderId: compOrderId,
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
                grandTotal: compGrand,
                vatRate: vatRate,
                paperFormat: taxInvoicePaperFormat,
                cashierName: cashierName,
                remark: receiptNote,
              );
            } catch (_) {}
          }
        }

        final rootContext = AlertService.navigatorKey.currentContext;
        if (rootContext != null && rootContext.mounted) {
          SnackbarUtils.showLeft(
            rootContext,
            '🔀 แยกออก 2 บิลสำเร็จ: บิลบริษัท #$compOrderId (฿${NumberFormat('#,##0.00').format(compGrand)}) + บิลเงินสด $persCashBillNo (฿${NumberFormat('#,##0.00').format(persGrand)})',
          );
        }
        return;
      }

      final String singleBillEntity = cartSplit.isTransitionPersonalMode
          ? 'PERSONAL_OLD'
          : (cartSplit.isPurePersonalCart ? 'PERSONAL_OLD' : 'COMPANY');

      final orderId = await posState.saveOrder(
        payments: finalPayments,
        idempotencyKey: _orderIdempotencyKey,
        deliveryType: session.deliveryType,
        note: finalDbNote,
        returnReferenceOrderId: returnReferenceOrderId,
        billEntity: singleBillEntity,
        enforceCompanyStockGuard: singleBillEntity == 'COMPANY' && isTaxInvoiceRequested,
      );
      final String? singleCustomBillNo = (!cartSplit.isTransitionPersonalMode && singleBillEntity == 'PERSONAL_OLD')
          ? 'CS-${orderId.toString().padLeft(6, '0')}'
          : null;

      if (grandTotal < Decimal.zero && session.selectedPaymentType == PaymentType.cash) {
        HardwareService().openDrawer();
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
          billEntity: cartSplit.isTransitionPersonalMode ? 'COMPANY' : singleBillEntity,
          customBillNo: singleCustomBillNo,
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

        final double vatRate = 7.0;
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
              invoiceNumberOverride: officialInvoiceNum,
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
          finalPayments.any((p) =>
              p.method.toUpperCase().contains('CREDIT') ||
              p.method == 'เงินเชื่อ' ||
              p.method == 'Credit');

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
          );
        }
      } else {
        LoggerService.info('PaymentModal',
            'ℹ️ [Reprint] isCreditOnlyReprint=true — ข้าม Reprint Dialog');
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
